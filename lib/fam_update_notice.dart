import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tracks the root route so an optional update never stacks on an existing
/// authentication, composer, menu or other modal.
class FamUpdateRouteObserver extends NavigatorObserver {
  Route<dynamic>? topRoute;
  final Set<VoidCallback> _listeners = {};

  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    super.didChangeTop(topRoute, previousTopRoute);
    this.topRoute = topRoute;
    for (final listener in List<VoidCallback>.of(_listeners)) {
      listener();
    }
  }
}

/// Optional Play-confirmed update pop-up. Never consult a public version file,
/// another testing track, or a website.
class FamUpdateNotice extends StatefulWidget {
  const FamUpdateNotice({
    super.key,
    required this.child,
    required this.navigatorKey,
    required this.routeObserver,
  });
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final FamUpdateRouteObserver routeObserver;

  @override
  State<FamUpdateNotice> createState() => _FamUpdateNoticeState();
}

class _FamUpdateNoticeState extends State<FamUpdateNotice>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('fam/play-update');
  static const _minimumInterval = Duration(minutes: 1);
  static const _foregroundInterval = Duration(minutes: 10);
  static const _timeout = Duration(seconds: 8);
  final Set<int> _shownVersions = {};
  bool _active = true;
  bool _checking = false;
  bool _opening = false;
  bool _pendingOffer = false;
  int _generation = 0;
  int? _dialogVersion;
  DialogRoute<bool>? _dialogRoute;
  DateTime? _lastCheck;
  Timer? _timer;
  VoidCallback? _cancelOperation;

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_android) return;
    WidgetsBinding.instance.addObserver(this);
    widget.routeObserver.addListener(_routeChanged);
    FocusManager.instance.addListener(_routeChanged);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scheduleCheck();
    });
  }

  @override
  void didUpdateWidget(covariant FamUpdateNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_android && oldWidget.routeObserver != widget.routeObserver) {
      oldWidget.routeObserver.removeListener(_routeChanged);
      widget.routeObserver.addListener(_routeChanged);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_android) return;
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _active) return;
    _active = resumed;
    if (!resumed) {
      _generation++;
      _pendingOffer = false;
      _timer?.cancel();
      // Never leave a stale update decision on screen after leaving the app.
      _closeDialog();
    } else {
      _scheduleCheck();
    }
  }

  bool get _editing {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final textFocused = focusContext != null && focusContext.mounted &&
        (focusContext.widget is EditableText ||
            focusContext.findAncestorWidgetOfExactType<EditableText>() != null);
    final navigatorContext = widget.navigatorKey.currentContext;
    final keyboardVisible = navigatorContext != null && navigatorContext.mounted &&
        (MediaQuery.maybeOf(navigatorContext)?.viewInsets.bottom ?? 0) > 0;
    return textFocused || keyboardVisible;
  }

  @override
  void didChangeMetrics() => _routeChanged();

  void _routeChanged() {
    // Navigator observers run inside route mutation. Only act after that frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = _dialogRoute;
      final top = widget.routeObserver.topRoute;
      if (current != null && current.isActive && top != current) {
        // A deep link or other programmatic navigation should win; remove
        // only our own route, never pop the newer page or another dialog.
        _closeDialog();
      }
      if (_active && _pendingOffer && !_checking && !_opening &&
          _dialogRoute == null && top is PageRoute<dynamic> && !_editing) {
        _scheduleCheck(); // A fresh Play check, never a cached positive.
      }
    });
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
    int? version;
    try {
      version = await _boundedCall<int>('availableVersion');
    } catch (_) {
      // Missing Play services, offline or platform errors are ordinary
      // situations. Do not show a speculative update.
    } finally {
      _checking = false;
    }
    if (!mounted || !_active) return;
    if (generation != _generation) {
      _scheduleCheck();
      return;
    }
    _pendingOffer = false;
    if (_dialogVersion != null && _dialogVersion != version) {
      _closeDialog();
    }
    if (version != null && version > 0 && !_shownVersions.contains(version)) {
      unawaited(_offer(version));
    }
    _timer?.cancel();
    _timer = Timer(_foregroundInterval, _check);
  }

  Future<void> _offer(int version) async {
    if (!mounted || !_active || _opening || _shownVersions.contains(version)) return;
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null || !navigator.mounted ||
        widget.routeObserver.topRoute is! PageRoute<dynamic> ||
        _dialogRoute != null || _editing) {
      // If another dialog is open or the user is typing, wait and recheck
      // instead of interrupting that task with a second modal.
      _pendingOffer = true;
      return;
    }
    _pendingOffer = false;
    final route = DialogRoute<bool>(
      context: navigator.context,
      settings: const RouteSettings(name: 'fam-play-update'),
      barrierDismissible: true,
      barrierLabel: 'Tutup informasi pembaruan',
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        icon: Icon(Icons.system_update, color: Theme.of(dialogContext).colorScheme.primary),
        title: const Text('Pembaruan tersedia'),
        content: const Text(
          'Versi terbaru FAMEDIA tersedia di Google Play. '
          'Perbarui untuk menggunakan fitur dan perbaikan terbaru. '
          'Anda juga bisa melanjutkan nanti.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Nanti saja'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Perbarui di Google Play'),
          ),
        ],
      ),
    );
    _dialogRoute = route;
    _dialogVersion = version;
    _shownVersions.add(version); // Also covers Back, outside tap and resume.
    final accepted = await navigator.push<bool>(route);
    if (identical(_dialogRoute, route)) {
      _dialogRoute = null;
      _dialogVersion = null;
    }
    if (!mounted || !_active) return;
    if (accepted == true) {
      await _openPlay(version);
    } else if (_pendingOffer) {
      _scheduleCheck();
    }
  }

  void _closeDialog() {
    final route = _dialogRoute;
    _dialogRoute = null;
    _dialogVersion = null;
    final navigator = route?.navigator;
    if (route != null && route.isActive && navigator != null && navigator.mounted) {
      navigator.removeRoute(route);
    }
  }

  Future<void> _openPlay(int version) async {
    if (_opening || !_active) return;
    _timer?.cancel();
    _opening = true;
    var opened = false;
    try {
      // The native bridge rechecks this exact version and only opens the
      // official Play Store listing. No browser or APK fallback.
      opened = await _boundedCall<bool>('openUpdate', version) ?? false;
    } catch (_) {
      // Do not block the app or repeat a declined/failed offer this session.
    }
    if (!mounted) return;
    _opening = false;
    _lastCheck = opened ? null : DateTime.now();
    if (_active) {
      _timer = Timer(_minimumInterval, _check);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancelOperation?.call();
    widget.routeObserver.removeListener(_routeChanged);
    FocusManager.instance.removeListener(_routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    // Navigator is the child and owns disposal of its routes.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
