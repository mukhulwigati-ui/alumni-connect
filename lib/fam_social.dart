
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const famTermsVersion = '2026-12-26';

/// Explicit opt-in, never inferred from login. The caller verifies the current
/// account and community again before saving the receipt and performing a write.
Future<bool> askFamTerms(BuildContext context, VoidCallback openTerms) async {
  if (!context.mounted) return false;
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Ketentuan & pedoman komunitas'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sebelum berbagi konten, baca dan setujui Ketentuan Layanan FAMEDIA.'),
          const SizedBox(height: 10),
          const Text('Hormati privasi dan hak cipta. Konten penipuan, pelecehan, ancaman, kebencian, eksploitasi seksual, dan perundungan tidak diperbolehkan. Gunakan laporan atau blokir jika diperlukan.'),
          TextButton.icon(onPressed: openTerms, icon: const Icon(Icons.description_outlined),
            label: const Text('Baca Ketentuan Layanan lengkap')),
          const Text('Versi 26 Desember 2026'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Nanti')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Saya setuju')),
      ],
    ),
  ) == true;
}

enum FamNotificationKind { registration, mention, reply }

class FamNotificationEntry {
  const FamNotificationEntry(this.kind, this.row);
  final FamNotificationKind kind;
  final Map<String, dynamic> row;
  bool get unread => row['read_at'] == null;
  DateTime? get time {
    final reply = row['post_comments'];
    final timestamp = kind == FamNotificationKind.reply
        ? (reply is Map ? reply['created_at'] : null)
        : row['created_at'];
    return DateTime.tryParse(timestamp.toString());
  }
}

List<FamNotificationEntry> famNotificationEntries({
  required bool isAdmin,
  required List<Map<String, dynamic>> registrations,
  required List<Map<String, dynamic>> mentions,
  required List<Map<String, dynamic>> replies,
}) {
  return [
    if (isAdmin) for (final row in registrations) FamNotificationEntry(FamNotificationKind.registration, row),
    for (final row in mentions) FamNotificationEntry(FamNotificationKind.mention, row),
    for (final row in replies) FamNotificationEntry(FamNotificationKind.reply, row),
  ]..sort((a,b) {
    if (a.unread != b.unread) return a.unread ? -1 : 1;
    return (b.time ?? DateTime.fromMillisecondsSinceEpoch(0))
        .compareTo(a.time ?? DateTime.fromMillisecondsSinceEpoch(0));
  });
}

class FamNotificationGroup extends StatelessWidget {
  const FamNotificationGroup({super.key, required this.label, required this.entries, required this.buildRow});
  final String label;
  final List<FamNotificationEntry> entries;
  final Widget Function(FamNotificationEntry) buildRow;
  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: colors.surfaceContainerLow,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: colors.onSurfaceVariant, fontWeight: FontWeight.w700))),
          Text('${entries.length}', style: TextStyle(color: colors.onSurfaceVariant)),
        ]),
      ),
      for (final entry in entries) ...[buildRow(entry), Divider(height: 1, color: colors.outlineVariant)],
    ]);
  }
}

/// Plain text only (no photos, phone fields, or consent flags). Scope by both
/// account and school. Serialize mutations so a slow save cannot restore a sent draft.
class FamLocalDraftStore {
  static String keyFor(String uid, String sid, String kind) => 'fam.draft.v1.$uid.$sid.$kind';
  Future<void> _tail = Future<void>.value();

  Future<String> read(String key) async {
    await _tail;
    try { return (await SharedPreferences.getInstance()).getString(key) ?? ''; }
    catch (_) { return ''; }
  }

  Future<void> write(String key, String text) {
    _tail = _tail.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (text.trim().isEmpty) {
          await prefs.remove(key);
        } else if (text.length <= 2000) {
          await prefs.setString(key, text);
        } else {
          await prefs.remove(key);
        }
      } catch (_) { /* The in-memory composer always remains usable. */ }
    });
    return _tail;
  }
}

const famUmkmCategories = ['Kuliner', 'Busana', 'Jasa', 'Kesehatan', 'Pendidikan', 'Lainnya'];
const famUmkmStatuses = ['Tersedia', 'Habis'];

/// New promotions retain their original prefix, product, price, and contact
/// format. Old clients and public sharing continue displaying the same text.
String? famPromotionMetadata(String body, String label, List<String> allowed) {
  if (!body.startsWith('[UMKM FAM]\n')) return null;
  // Only the fixed metadata lines immediately after product and price count.
  final lines = body.split('\n');
  final index = label == 'Kategori' ? 3 : 4;
  if (lines.length <= index || !lines[index].startsWith('$label: ')) return null;
  final value = lines[index].substring(label.length + 2).trim();
  return allowed.contains(value) ? value : null;
}

/// Display-only parsing: never rewrite stored posts. Unrecognized legacy
/// formats fall back to the original post text instead of losing information.
class FamPromotionInfo {
  const FamPromotionInfo({required this.name, required this.price,
    required this.description, this.category, this.status, this.contactUri});
  final String name;
  final String price;
  final String description;
  final String? category;
  final String? status;
  final Uri? contactUri;

  static FamPromotionInfo? parse(String body) {
    final lines = body.replaceAll('\r\n', '\n').trimRight().split('\n');
    if (lines.length < 3 || lines.first != '[UMKM FAM]' ||
        lines[1].trim().isEmpty || !lines[2].startsWith('Harga: ') ||
        lines[2].substring(7).trim().isEmpty) return null;
    final name = lines[1].trim();
    final price = lines[2].substring(7).trim();
    final category = famPromotionMetadata(lines.join('\n'), 'Kategori', famUmkmCategories);
    final status = famPromotionMetadata(lines.join('\n'), 'Status', famUmkmStatuses);
    final hasMetadata = category != null && status != null;
    final start = hasMetadata ? 5 : 3;
    var end = lines.length;
    Uri? contact;
    // Only the final, exact, validated wa.me line is the dedicated contact.
    final match = RegExp(r'^WhatsApp: (https://wa[.]me/[1-9][0-9]{7,14})$').firstMatch(lines.last);
    if (match != null && end > start) {
      contact = Uri.parse(match[1]!);
      end--;
    }
    return FamPromotionInfo(name: name, price: price,
      category: hasMetadata ? category : null, status: hasMetadata ? status : null,
      description: lines.sublist(start, end).join('\n').trim(),
      contactUri: contact);
  }
}

class FamPromotionCard extends StatelessWidget {
  const FamPromotionCard({super.key, required this.info, this.photo,
    this.contact, this.descriptionBuilder});
  final FamPromotionInfo info;
  final Widget? photo;
  final Widget? contact;
  final Widget Function(String)? descriptionBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('fam-promotion-card'),
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(children: [
            Icon(Icons.storefront_outlined, size: 17, color: colors.primary),
            const SizedBox(width: 7),
            Expanded(child: Text('UMKM ALUMNI', style: TextStyle(
              color: colors.primary, fontSize: 11, fontWeight: FontWeight.w800,
              letterSpacing: .6))),
          ]),
        ),
        if (photo != null) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: photo!,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(info.name, style: TextStyle(color: colors.onSurface,
              fontSize: 18, fontWeight: FontWeight.w800, height: 1.25)),
            const SizedBox(height: 4),
            Text('Harga', style: TextStyle(color: colors.onSurfaceVariant,
              fontSize: 11, fontWeight: FontWeight.w600)),
            Text(info.price, key: const ValueKey('fam-promotion-price'),
              style: TextStyle(color: colors.primary, fontSize: 22,
                fontWeight: FontWeight.w800, height: 1.15)),
            if (info.category != null || info.status != null) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (info.category != null) _PromotionPill(
                  title: info.category!, icon: Icons.category_outlined,
                  background: colors.surfaceContainerLow, foreground: colors.onSurfaceVariant),
                if (info.status != null) _PromotionPill(
                  title: info.status!, icon: info.status == 'Habis' ? Icons.inventory_2_outlined : Icons.check_circle_outline,
                  background: info.status == 'Habis' ? colors.surfaceContainerHighest : colors.secondaryContainer,
                  foreground: info.status == 'Habis' ? colors.onSurfaceVariant : colors.onSecondaryContainer),
              ]),
            ],
            if (info.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.outlineVariant),
              const SizedBox(height: 10),
              Text('Deskripsi penjual', style: TextStyle(color: colors.onSurfaceVariant,
                fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              descriptionBuilder?.call(info.description) ?? Text(info.description,
                style: const TextStyle(fontSize: 14, height: 1.45)),
            ],
            if (contact != null) ...[
              const SizedBox(height: 4),
              contact!,
            ],
          ]),
        ),
      ]),
    );
  }
}

class _PromotionPill extends StatelessWidget {
  const _PromotionPill({required this.title, required this.icon,
    required this.background, required this.foreground});
  final String title;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(7)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: foreground, size: 15),
      const SizedBox(width: 5),
      Flexible(child: Text(title, style: TextStyle(color: foreground,
        fontSize: 12, fontWeight: FontWeight.w600))),
    ]),
  );
}

class FamPromotionBadges extends StatelessWidget {
  const FamPromotionBadges({super.key, required this.body});
  final String body;
  @override
  Widget build(BuildContext context) {
    final category = famPromotionMetadata(body, 'Kategori', famUmkmCategories);
    final status = famPromotionMetadata(body, 'Status', famUmkmStatuses);
    if (category == null && status == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Wrap(spacing: 6, runSpacing: 4, children: [
      if (category != null) Chip(label: Text(category), avatar: const Icon(Icons.storefront_outlined, size: 16),
        visualDensity: VisualDensity.compact),
      if (status != null) Chip(label: Text(status), avatar: Icon(status == 'Habis' ? Icons.inventory_2_outlined : Icons.check_circle_outline, size: 16),
        backgroundColor: status == 'Habis' ? colors.surfaceContainerHighest : colors.secondaryContainer,
        visualDensity: VisualDensity.compact),
    ]);
  }
}

class FamProfileActivityCounts extends StatefulWidget {
  const FamProfileActivityCounts({super.key, required this.readCounts});
  final Future<Map<String,dynamic>?> Function() readCounts;
  @override
  State<FamProfileActivityCounts> createState() => _FamProfileActivityCountsState();
}
class _FamProfileActivityCountsState extends State<FamProfileActivityCounts> {
  late final Future<Map<String,dynamic>?> result = widget.readCounts();
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String,dynamic>?>(
    future: result,
    builder: (context, snapshot) {
      final row = snapshot.data;
      if (row == null) return const SizedBox.shrink();
      final counts = [('Postingan', row['posts']), ('Balasan', row['replies']), ('Repost', row['reposts'])];
      if (counts.any((item) => item.$2 is! num || (item.$2 as num) < 0)) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Wrap(spacing: 18, runSpacing: 8, children: [
          for (final item in counts) Text.rich(TextSpan(children: [
            TextSpan(text: '${item.$2} ', style: TextStyle(fontWeight: FontWeight.w800, color: colors.onSurface)),
            TextSpan(text: item.$1, style: TextStyle(color: colors.onSurfaceVariant)),
          ])),
        ]),
      );
    },
  );
}
