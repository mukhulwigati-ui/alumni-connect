// Browser platform view uses YouTube's official privacy-enhanced embed.
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';

const inlineYoutubeAvailable = true;
bool _registered = false;

Widget buildYoutubePlayer(String id) {
  if (!_registered) {
    ui_web.platformViewRegistry.registerViewFactory(
      'fam-youtube-player',
      (int viewId, {Object? params}) {
        final videoId = params is String ? params : '';
        final frame = html.IFrameElement()
          ..style.width = '100%'
          ..style.height = '100%'
          ..style.border = '0'
          ..title = 'YouTube video'
          ..allowFullscreen = true
          ..allow = 'encrypted-media; picture-in-picture; fullscreen'
          ..setAttribute('referrerpolicy', 'strict-origin-when-cross-origin');
        if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
          frame.src = 'https://www.youtube-nocookie.com/embed/$videoId?autoplay=0&playsinline=1';
        }
        return frame;
      },
    );
    _registered = true;
  }
  return HtmlElementView(
    key: ValueKey(id),
    viewType: 'fam-youtube-player',
    creationParams: id,
  );
}
