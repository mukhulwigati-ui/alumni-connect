import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'fam_youtube_player_stub.dart'
    if (dart.library.html) 'fam_youtube_player_web.dart';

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
          const Expanded(child: Text('Video YouTube akan disematkan', style: TextStyle(fontSize: 12))),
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

  void stop() {
    if (identical(playing, this)) playing = null;
    if (mounted && active) setState(() => active = false);
  }

  @override
  void dispose() {
    if (identical(playing, this)) playing = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FamYoutubeAttachment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId || (!oldWidget.manual && widget.manual)) {
      if (identical(playing, this)) playing = null;
      active = false;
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
      onVisibilityChanged: (info) { if (info.visibleFraction == 0) stop(); },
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
                      onTap: () {
                        if (inlineYoutubeAvailable) {
                          if (!identical(playing, this)) playing?.stop();
                          playing = this;
                          setState(() => active = true);
                        } else {
                          openYoutube();
                        }
                      },
                      child: Stack(fit: StackFit.expand, children: [
                        if (!widget.manual) FamYoutubeThumbnail(videoId: widget.videoId),
                        const ColoredBox(color: Color(0x33000000)),
                        Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.play_circle_fill, size: 54, color: colors.onPrimaryContainer),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                            child: const Text('Putar YouTube', style: TextStyle(color: Colors.white, fontSize: 12)),
                          ),
                        ])),
                      ]),
                    ),
                  ),
          ),
        ),
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: openYoutube, style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 11), minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 8)), icon: const Icon(Icons.open_in_new, size: 12), label: const Text('Buka di YouTube')),
          if (active) TextButton(onPressed: stop, style: TextButton.styleFrom(textStyle: const TextStyle(fontSize: 11), minimumSize: const Size(0, 28), padding: const EdgeInsets.symmetric(horizontal: 8)), child: const Text('Tutup video')),
        ]),
      ]),
    ));
  }
}
