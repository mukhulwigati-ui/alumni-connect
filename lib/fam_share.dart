import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'fam_share_platform.dart' if (dart.library.js_interop) 'fam_share_web.dart';

enum _ShareAction { copy, destinations }

class FamShareButton extends StatelessWidget {
  const FamShareButton({super.key, required this.link, required this.isPublic});

  final Uri link;
  final bool isPublic;

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: link.toString()));
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tautan postingan disalin.')),
      );
    } on PlatformException {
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
            SelectableText(value, maxLines: 3),
            if (!isPublic) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Isi dan foto hanya dapat dibuka oleh anggota FAM yang disetujui.'),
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
                    } on PlatformException {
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
