import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'fam_share_platform.dart' if (dart.library.js_interop) 'fam_share_web.dart';

/// Use the generic site logo until an approved member opens the post.
Uri famPostShareUri({
  required String id, required String handle, required String status,
  required bool isPublic, bool hasPhoto = false,
}) {
  const domain = 'famedia.web.id';
  final numeric = RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(status);
  if (!isPublic) {
    if (hasPhoto && numeric) return Uri.https(domain, '/foto/$status');
    return Uri.https(domain, '/', numeric ? {'status': status} : {'post': id});
  }
  if (numeric && RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(handle)) {
    return Uri.https(domain, '/$handle/status/$status');
  }
  return Uri.https('fam-media-api.mukhulwigati.workers.dev', '/post/$id');
}

enum _ShareAction { copy, destinations }

class FamShareButton extends StatelessWidget {
  const FamShareButton({super.key, required this.link, required this.isPublic,
    this.publicText, this.cachedPhoto});

  final Uri link;
  final bool isPublic;
  final String? publicText;
  final Uint8List? Function()? cachedPhoto;

  Widget _preview(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final caption = publicText?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
    final bytes = cachedPhoto?.call();
    Widget placeholder() => Icon(
      cachedPhoto == null ? Icons.article_outlined : Icons.photo_outlined,
      color: colors.primary, size: 30,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox.square(dimension: 64, child: bytes == null
              ? placeholder()
              : Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 192,
                  semanticLabel: 'Foto postingan publik',
                  errorBuilder: (_, error, stack) => placeholder())),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FAMEDIA · Publik', style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: colors.primary)),
            const SizedBox(height: 4),
            Text(caption.isEmpty ? (cachedPhoto == null ? 'Postingan FAMEDIA' : 'Foto postingan') : caption,
              maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        )),
      ]),
    );
  }

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: link.toString()));
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tautan postingan disalin.')),
      );
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tautan belum bisa disalin.')),
      );
    }
  }

  void _showDestinations(BuildContext context) {
    final value = link.toString();
    final destinations = [
      ('WhatsApp', FontAwesomeIcons.whatsapp, Uri.https('wa.me', '/', {'text': value})),
      ('Telegram', FontAwesomeIcons.telegram, Uri.https('t.me', '/share/url', {'url': value})),
      ('Facebook', FontAwesomeIcons.facebook, Uri.https('www.facebook.com', '/sharer/sharer.php', {'u': value})),
      ('X', FontAwesomeIcons.xTwitter, Uri.https('x.com', '/intent/tweet', {'url': value})),
    ];
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Bagikan postingan'),
        content: SizedBox(width: 400, child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isPublic) _preview(dialog),
            SelectableText(value, maxLines: 3),
            if (isPublic) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Hanya tautan yang dibagikan. Siapa saja dapat membuka postingan ini.'),
            ),
            if (!isPublic && link.path.startsWith('/foto/')) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Teks dan komentar khusus anggota. Foto hanya tampil di tautan jika penulis mengizinkan pratinjau.'),
            ),
            if (!isPublic && !link.path.startsWith('/foto/')) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Khusus anggota FAM. Pratinjau tautan memakai logo FAMEDIA. Isi dan foto hanya dapat dibuka oleh anggota yang disetujui.'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final destination in destinations)
                OutlinedButton.icon(
                  icon: FaIcon(destination.$2, size: 18),
                  label: Text(destination.$1),
                  onPressed: () async {
                    try {
                      if (await launchUrl(destination.$3, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank')) return;
                    } catch (_) {
                      // Keep the link selectable in the dialog.
                    }
                    if (dialog.mounted) ScaffoldMessenger.of(dialog).showSnackBar(
                      const SnackBar(content: Text('Aplikasi tujuan belum bisa dibuka.')),
                    );
                  },
                ),
            ]),
          ],
        )),
        actions: [
          TextButton(onPressed: () => _copy(context), child: const Text('Salin tautan')),
          TextButton(
            onPressed: () async {
              if (await shareFamLink(link)) {
                if (dialog.mounted) Navigator.of(dialog).pop();
              } else if (dialog.mounted) {
                await _copy(context);
              }
            },
            child: const Text('Aplikasi lain'),
          ),
        ],
        scrollable: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<_ShareAction>(
    tooltip: 'Bagikan',
    position: PopupMenuPosition.over,
    icon: const Icon(Icons.ios_share, size: 19),
    iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
    onSelected: (action) {
      switch (action) {
        case _ShareAction.copy:
          _copy(context);
        case _ShareAction.destinations:
          _showDestinations(context);
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: _ShareAction.copy, child: ListTile(
        dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.link), title: Text('Salin tautan'),
      )),
      PopupMenuItem(value: _ShareAction.destinations, child: ListTile(
        dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.ios_share), title: Text('Bagikan lewat…'),
      )),
    ],
  );
}
