import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'fam_youtube_player_stub.dart'
    if (dart.library.js_interop) 'fam_youtube_player_web.dart';

/// Accept only actual YouTube video URLs, not arbitrary iframe HTML or hosts.
String? youtubeVideoId(String text) {
  for (final match in RegExp(r'https://[^\s<>"\x27]+', caseSensitive: false).allMatches(text)) {
    final uri = Uri.tryParse(match.group(0)!.replaceFirst(RegExp(r'[.,;!?)\]]+$'), ''));
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasPort) continue;
    final host = uri.host.toLowerCase();
    final parts = uri.pathSegments;
    String? id;
    if (host == 'youtu.be' && parts.length == 1) {
      id = parts.first;
    } else if (const ['youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com'].contains(host)) {
      if (uri.path == '/watch') {
        id = uri.queryParameters['v'];
      } else if (parts.length == 2 && const ['shorts', 'live', 'embed'].contains(parts.first)) {
        id = parts.last;
      }
    }
    if (id != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) return id;
  }
  return null;
}

String youtubeCaption(String text) => text.replaceAllMapped(
  RegExp(r'https://[^\s<>"\x27]+', caseSensitive: false),
  (match) => youtubeVideoId(match.group(0)!) != null ? '' : match.group(0)!,
).trim();

/// YouTube CDN thumbnail with quality fallback. Served by YouTube, never by FAM storage.
/// On Flutter Web the HTML <img> fallback avoids CORS failures of the CanvasKit fetch.
class FamYoutubeThumbnail extends StatefulWidget {
  const FamYoutubeThumbnail({super.key, required this.videoId, this.width, this.height, this.fallback});
  final String videoId;
  final double? width;
  final double? height;
  final Widget? fallback;
  static const qualities = ['hqdefault', 'mqdefault', 'default'];
  @override
  State<FamYoutubeThumbnail> createState() => _FamYoutubeThumbnailState();
}

class _FamYoutubeThumbnailState extends State<FamYoutubeThumbnail> {
  int quality = 0;
  @override
  void didUpdateWidget(covariant FamYoutubeThumbnail old) {
    super.didUpdateWidget(old);
    if (old.videoId != widget.videoId) quality = 0;
  }
  @override
  Widget build(BuildContext context) {
    if (quality >= FamYoutubeThumbnail.qualities.length) return widget.fallback ?? const SizedBox.shrink();
    return Image.network(
      'https://i.ytimg.com/vi/${widget.videoId}/${FamYoutubeThumbnail.qualities[quality]}.jpg',
      key: ValueKey('yt-${widget.videoId}-$quality'),
      width: widget.width, height: widget.height, fit: BoxFit.cover,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => quality++);
        });
        return const SizedBox.shrink();
      },
    );
  }
}

// Reuse a lookup while the composer rebuilds and across duplicate attachments.
final _titles = <String, Future<String>>{};
Future<String> _lookupTitle(String id) async {
  try {
    final response = await http.get(Uri.https('famedia.web.id', '/youtube-title/$id'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode == 200) {
      final title = jsonDecode(utf8.decode(response.bodyBytes))['title'];
      if (title is String && title.isNotEmpty) return title;
    }
  } catch (_) { /* Preserve the clickable video when offline. */ }
  return '';
}

class _VideoTitle extends StatelessWidget {
  const _VideoTitle(this.id, this.fallback);
  final String id;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    if (_titles.length >= 50 && !_titles.containsKey(id)) _titles.remove(_titles.keys.first);
    return FutureBuilder<String>(
      key: ValueKey(id),
      future: _titles.putIfAbsent(id, () => _lookupTitle(id)),
      builder: (_, result) => Text(
        (result.data ?? '').isEmpty ? fallback : result.data!,
        maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class FamYoutubeDraftPreview extends StatelessWidget {
  const FamYoutubeDraftPreview({super.key, required this.controller, this.manual = false});
  final TextEditingController controller;
  final bool manual;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: controller,
    builder: (context, value, _) {
      final id = youtubeVideoId(value.text);
      if (id == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          if (!manual)
            ClipRRect(borderRadius: BorderRadius.circular(8), child: FamYoutubeThumbnail(
              videoId: id, width: 104, height: 64,
              fallback: const SizedBox(width: 104, height: 64, child: Icon(Icons.video_library_outlined)),
            ))
          else const SizedBox(width: 64, height: 48, child: Icon(Icons.video_library_outlined)),
          const SizedBox(width: 10),
          Expanded(child: manual
              ? const Text('Video YouTube akan disematkan', style: TextStyle(fontSize: 12))
              : _VideoTitle(id, 'Video YouTube akan disematkan')),
          IconButton(
            tooltip: 'Hapus tautan video',
            onPressed: () {
              final caption = youtubeCaption(controller.text);
              controller.value = TextEditingValue(text: caption, selection: TextSelection.collapsed(offset: caption.length));
            },
            icon: const Icon(Icons.close, size: 18),
          ),
        ]),
      );
    },
  );
}

class FamYoutubeAttachment extends StatefulWidget {
  const FamYoutubeAttachment({super.key, required this.videoId, this.manual = false});
  final String videoId;
  final bool manual;

  @override
  State<FamYoutubeAttachment> createState() => _FamYoutubeAttachmentState();
}

class _FamYoutubeAttachmentState extends State<FamYoutubeAttachment> {
  bool active = false;
  static _FamYoutubeAttachmentState? playing;
  final Object visibilityKey = Object();

  Timer? pending;
  bool dismissed = false;

  void showPlayer() {
    pending?.cancel();
    pending = null;
    if (!mounted || active) return;
    if (!inlineYoutubeAvailable) {
      unawaited(openYoutube());
      return;
    }
    playing?.stop();
    playing = this;
    setState(() => active = true);
  }

  void trackVisibility(VisibilityInfo info) {
    if (!mounted || !inlineYoutubeAvailable) return;
    if (info.visibleFraction == 0) {
      stop();
      return;
    }
    if (info.visibleFraction < .55 || widget.manual || dismissed || active) {
      pending?.cancel();
      pending = null;
      return;
    }
    // Don't start an iframe while quickly scrolling past a post.
    pending ??= Timer(const Duration(milliseconds: 650), () {
      pending = null;
      if (mounted && !widget.manual && !dismissed && playing == null &&
          (ModalRoute.of(context)?.isCurrent ?? true)) showPlayer();
    });
  }

  void stop() {
    pending?.cancel();
    pending = null;
    if (identical(playing, this)) playing = null;
    if (mounted && active) setState(() => active = false);
  }

  @override
  void dispose() {
    pending?.cancel();
    if (identical(playing, this)) playing = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FamYoutubeAttachment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId || oldWidget.manual != widget.manual) {
      pending?.cancel();
      pending = null;
      if (identical(playing, this)) playing = null;
      active = false;
      dismissed = false;
    }
  }

  Future<void> openYoutube() async {
    final url = Uri.https('www.youtube.com', '/watch', {'v': widget.videoId});
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the original post link available as a fallback.
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Video belum dapat dibuka.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return VisibilityDetector(
      key: ObjectKey(visibilityKey),
      onVisibilityChanged: trackVisibility,
      child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: active && inlineYoutubeAvailable
                ? buildYoutubePlayer(widget.videoId)
                : Material(
                    color: colors.surfaceContainerHighest,
                    child: InkWell(
                      onTap: showPlayer,
                      child: Stack(fit: StackFit.expand, children: [
                        if (!widget.manual) FamYoutubeThumbnail(videoId: widget.videoId),
                        Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Semantics(label: 'Putar YouTube', button: true, child: Container(
                            width: 64, height: 44, alignment: Alignment.center,
                            decoration: BoxDecoration(color: const Color(0xffed001b),
                              borderRadius: BorderRadius.circular(13)),
                            child: const Icon(Icons.play_arrow_rounded, size: 34, color: Colors.white),
                          )),
                          if (widget.manual) ...[
                            const SizedBox(height: 8),
                            const Text('Putar YouTube', style: TextStyle(fontSize: 12)),
                          ],
                        ])),
                      ]),
                    ),
                  ),
          ),
        ),
        if (!inlineYoutubeAvailable && !widget.manual)
          Padding(padding: const EdgeInsets.only(top: 8),
            child: _VideoTitle(widget.videoId, 'Video YouTube')),
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: openYoutube, style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 11), minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 8)), icon: const Icon(Icons.open_in_new, size: 12), label: const Text('Buka di YouTube')),
          if (active) TextButton(onPressed: () { dismissed = true; stop(); }, style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 11), minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 8)), child: const Text('Tutup video')),
        ]),
      ]),
    ));
  }
}
