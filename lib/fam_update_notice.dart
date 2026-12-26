import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Optional Play-confirmed update notice. Never consult a public version file,
/// other testing tracks, or a website; Android checks the installed Play account.
class FamUpdateNotice extends StatefulWidget {
  const FamUpdateNotice({super.key, required this.child});
  final Widget child;

  @override
  State<FamUpdateNotice> createState() => _FamUpdateNoticeState();
}

class _FamUpdateNoticeState extends State<FamUpdateNotice>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('fam/play-update');
  static const _minimumInterval = Duration(minutes: 1);
  static const _foregroundInterval = Duration(minutes: 10);
  static const _timeout = Duration(seconds: 8);
  bool _active = true;
  bool _checking = false;
  bool _opening = false;
  int _generation = 0;
  int? _available;
  int? _dismissed;
  DateTime? _lastCheck;
  Timer? _timer;
  VoidCallback? _cancelOperation;

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_android) return;
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scheduleCheck();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_android) return;
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _active) return;
    _active = resumed;
    if (!resumed) {
      _generation++;
      _timer?.cancel();
      // Do not carry a stale positive decision across Play account changes,
      // app updates, or a release being withdrawn while in the background.
      if (_available != null && mounted) setState(() => _available = null);
    } else {
      _scheduleCheck();
    }
  }

  void _scheduleCheck() {
    if (!_android || !mounted || !_active || _checking || _opening) return;
    _timer?.cancel();
    final last = _lastCheck;
    final remaining = last == null
        ? Duration.zero
        : _minimumInterval - DateTime.now().difference(last);
    if (remaining > Duration.zero) {
      _timer = Timer(remaining > _minimumInterval ? _minimumInterval : remaining, _check);
    } else {
      unawaited(_check());
    }
  }

  // Unlike Future.timeout, this deadline can be cancelled when the widget
  // unmounts. A delayed native reply cannot update a disposed notice.
  Future<T?> _boundedCall<T>(String method, [Object? arguments]) {
    final done = Completer<T?>();
    Timer? deadline;
    void finish(T? value) {
      if (done.isCompleted) return;
      deadline?.cancel();
      _cancelOperation = null;
      done.complete(value);
    }

    _cancelOperation = () => finish(null);
    deadline = Timer(_timeout, () => finish(null));
    try {
      _channel.invokeMethod<T>(method, arguments).then(
        finish,
        onError: (Object _, StackTrace __) => finish(null),
      );
    } catch (_) {
      finish(null);
    }
    return done.future;
  }

  Future<void> _check() async {
    if (!mounted || !_active || _checking || _opening) return;
    _checking = true;
    _lastCheck = DateTime.now();
    final generation = _generation;
    if (_available != null) setState(() => _available = null);
    int? version;
    try {
      version = await _boundedCall<int>('availableVersion');
    } catch (_) {
      // Missing Play services, no Play-installed app, offline, or a platform
      // error are ordinary situations. Do not show a speculative update.
    } finally {
      _checking = false;
    }
    if (!mounted || !_active) return;
    if (generation != _generation) {
      _scheduleCheck();
      return;
    }
    if (version != null && version > 0 && version != _dismissed) {
      setState(() => _available = version);
    }
    _timer?.cancel();
    _timer = Timer(_foregroundInterval, _check);
  }

  Future<void> _openPlay() async {
    final version = _available;
    if (version == null || _opening || !_active) return;
    _timer?.cancel();
    setState(() => _opening = true);
    var opened = false;
    try {
      // Native code checks the same version with Play again before opening
      // only the official Play Store listing. No browser or APK fallback.
      opened = await _boundedCall<bool>('openUpdate', version) ?? false;
    } catch (_) {
      // A changed/unavailable Play account or service must never block the app.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _available = null;
    });
    // If Play opened, refresh immediately on the next resume. Otherwise
    // wait for the ordinary throttle, rather than encouraging repeated taps.
    _lastCheck = opened ? null : DateTime.now();
    if (_active) {
      _timer = Timer(_minimumInterval, _check);
    }
  }

  void _dismiss() {
    setState(() {
      _dismissed = _available;
      _available = null;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancelOperation?.call();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_android) return widget.child;
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (_available != null)
          Material(
          key: const ValueKey('fam-play-update-notice'),
          color: colors.secondaryContainer,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(Icons.system_update, color: colors.onSecondaryContainer),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Pembaruan tersedia',
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: colors.onSecondaryContainer,
                                  fontWeight: FontWeight.w700,
                                )),
                            Text('Versi terbaru FAMEDIA tersedia di Google Play.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: colors.onSecondaryContainer,
                                )),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _opening ? null : _dismiss,
                          child: Text('Nanti saja', style: TextStyle(color: colors.onSecondaryContainer)),
                        ),
                        FilledButton.tonal(
                          onPressed: _opening ? null : _openPlay,
                          child: const Text('Perbarui di Google Play'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          key: const ValueKey('fam-play-update-content'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: _available != null,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}
