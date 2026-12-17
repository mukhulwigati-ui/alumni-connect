import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

final bool inlineYoutubeAvailable = Platform.isAndroid;

Widget buildYoutubePlayer(String id) {
  if (!inlineYoutubeAvailable || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
    return const SizedBox.shrink();
  }
  return _AndroidYoutubePlayer(key: ValueKey(id), id: id);
}

class _AndroidYoutubePlayer extends StatefulWidget {
  const _AndroidYoutubePlayer({super.key, required this.id});
  final String id;

  @override
  State<_AndroidYoutubePlayer> createState() => _AndroidYoutubePlayerState();
}

class _AndroidYoutubePlayerState extends State<_AndroidYoutubePlayer>
    with WidgetsBindingObserver {
  bool paused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    paused = WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      final next = state == AppLifecycleState.paused;
      if (mounted && next != paused) setState(() => paused = next);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => paused ? const SizedBox.shrink() : AndroidView(
    viewType: 'fam-youtube-player',
    creationParams: widget.id,
    creationParamsCodec: const StandardMessageCodec(),
  );
}
