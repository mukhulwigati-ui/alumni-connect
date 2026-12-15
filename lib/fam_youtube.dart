import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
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

class FamYoutubeAttachment extends StatefulWidget {
  const FamYoutubeAttachment({super.key, required this.videoId, this.manual = false});
  final String videoId;
  final bool manual;

  @override
  State<FamYoutubeAttachment> createState() => _FamYoutubeAttachmentState();
}

class _FamYoutubeAttachmentState extends State<FamYoutubeAttachment> {
  bool active = false;

  @override
  void didUpdateWidget(covariant FamYoutubeAttachment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId || (!oldWidget.manual && widget.manual)) active = false;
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
    return Padding(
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
                          setState(() => active = true);
                        } else {
                          openYoutube();
                        }
                      },
                      child: Stack(fit: StackFit.expand, children: [
                        if (!widget.manual)
                          Image.network(
                            'https://i.ytimg.com/vi/${widget.videoId}/hqdefault.jpg',
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        const ColoredBox(color: Color(0x33000000)),
                        Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.play_circle_fill, size: 54, color: colors.onPrimaryContainer),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                            child: const Text('Putar YouTube', style: TextStyle(color: Colors.white)),
                          ),
                        ])),
                      ]),
                    ),
                  ),
          ),
        ),
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: openYoutube, icon: const Icon(Icons.open_in_new, size: 14), label: const Text('Buka di YouTube')),
          if (active) TextButton(onPressed: () => setState(() => active = false), child: const Text('Tutup video')),
        ]),
      ]),
    );
  }
}
