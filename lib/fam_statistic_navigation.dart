import 'package:flutter/material.dart';

/// The statistics and their destinations are defined together so the two
/// management screens cannot silently give a metric a different meaning.
enum FamDashboardMetric {
  approved('approved', 'Alumni terverifikasi', Icons.people_outline, 'Direktori alumni'),
  pending('pending', 'Pendaftaran menunggu', Icons.how_to_reg_outlined, 'Pemeriksaan pendaftaran'),
  posts('posts_7d', 'Postingan · 7 hari', Icons.article_outlined, 'Postingan 7 hari terakhir'),
  comments('comments_7d', 'Komentar · 7 hari', Icons.chat_bubble_outline, 'Komentar 7 hari terakhir'),
  reports('open_reports', 'Laporan postingan terbuka', Icons.flag_outlined, 'Laporan konten'),
  announcements('announcements', 'Pengumuman resmi', Icons.campaign_outlined, 'Pengumuman'),
  agenda('upcoming_events', 'Agenda mendatang', Icons.event_outlined, 'Agenda alumni'),
  resolved('my_resolved_7d', 'Laporan postingan selesai · 7 hari', Icons.task_alt, 'Laporan saya selesai');

  const FamDashboardMetric(this.field, this.label, this.icon, this.destination);
  final String field, label, destination;
  final IconData icon;
}

/// An entire card is a single keyboard- and touch-activatable control.
class FamStatisticCard extends StatelessWidget {
  const FamStatisticCard({
    super.key,
    required this.metric,
    this.value,
    this.onTap,
  });
  final FamDashboardMetric metric;
  final Object? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: onTap != null ? colors.primary.withValues(alpha: 0.36) : colors.outlineVariant),
    );
    return Material(
      color: colors.surfaceContainerLow,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: onTap != null,
        enabled: onTap != null,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          focusColor: colors.primary.withValues(alpha: 0.14),
          hoverColor: colors.primary.withValues(alpha: 0.07),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 112),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(metric.icon, color: colors.primary, size: 22),
                    const Spacer(),
                    if (onTap != null)
                      Icon(Icons.chevron_right, color: colors.primary, size: 22),
                  ]),
                  const SizedBox(height: 6),
                  Text(value is num ? value.toString() : '—',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(metric.label, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared, paginated drill-down list. The caller supplies server-authorized,
/// school-scoped data and rechecks the current session before item navigation.
class FamStatisticDetailPage extends StatefulWidget {
  const FamStatisticDetailPage({
    super.key,
    required this.metric,
    required this.readPage,
    required this.openItem,
    required this.isCurrent,
  });

  static const pageSize = 30;
  final FamDashboardMetric metric;
  final Future<List<Map<String, dynamic>>> Function(DateTime snapshot, int offset) readPage;
  final Future<void> Function(Map<String, dynamic>) openItem;
  final bool Function() isCurrent;

  @override
  State<FamStatisticDetailPage> createState() => _FamStatisticDetailPageState();
}

class _FamStatisticDetailPageState extends State<FamStatisticDetailPage> {
  List<Map<String, dynamic>> rows = [];
  late DateTime snapshot;
  bool loading = false, failed = false, more = false, opening = false;

  @override
  void initState() {
    super.initState();
    snapshot = DateTime.now().toUtc();
    load();
  }

  Future<void> load({bool append = false}) async {
    if (loading || !widget.isCurrent()) return;
    if (!append) snapshot = DateTime.now().toUtc();
    setState(() {
      loading = true;
      failed = false;
      if (!append) {
        rows = [];
        more = false;
      }
    });
    try {
      final result = await widget.readPage(snapshot, append ? rows.length : 0);
      if (!mounted || !widget.isCurrent()) return;
      setState(() {
        rows = append ? [...rows, ...result] : result;
        more = result.length == FamStatisticDetailPage.pageSize;
      });
    } catch (_) {
      if (mounted) setState(() {
        // Never retain potentially stale privileged detail following failure.
        rows = [];
        more = false;
        failed = true;
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> open(Map<String, dynamic> row) async {
    if (opening || !widget.isCurrent()) return;
    setState(() => opening = true);
    try {
      await widget.openItem(row);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rincian tidak dapat dibuka. Periksa hak akses dan koneksi.')),
      );
    } finally {
      if (mounted) {
        setState(() => opening = false);
        await load();
      }
    }
  }

  String dateLabel(BuildContext context, Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final l = MaterialLocalizations.of(context);
    return '${l.formatShortDate(date)} · ${l.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final metric = widget.metric;
    final description = switch (metric) {
      FamDashboardMetric.approved => 'Anggota yang telah terverifikasi. Pilih nama untuk melihat profil.',
      FamDashboardMetric.posts => 'Postingan yang dapat diakses dari komunitas ini dalam 7 hari terakhir.',
      FamDashboardMetric.comments => 'Komentar yang dapat diakses dari komunitas ini dalam 7 hari terakhir.',
      FamDashboardMetric.resolved => 'Laporan postingan yang Anda selesaikan sendiri dalam 7 hari terakhir.',
      _ => 'Rincian aktivitas komunitas.',
    };
    final isCurrent = widget.isCurrent();
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: Text(metric.destination),
        actions: [IconButton(
          tooltip: 'Muat ulang rincian',
          onPressed: loading || opening || !isCurrent ? null : () => load(),
          icon: const Icon(Icons.refresh),
        )],
      ),
      body: !isCurrent
        ? const Center(child: Text('Halaman tidak tersedia.'))
        : SafeArea(
          child: Center(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: () => load(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Text(description, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 12),
                  if (loading) const LinearProgressIndicator(),
                  if (failed)
                    const Padding(padding: EdgeInsets.all(12), child: Text('Rincian belum dapat dimuat. Periksa hak akses dan koneksi, lalu muat ulang.')),
                  if (!loading && !failed && rows.isEmpty)
                    const Padding(padding: EdgeInsets.all(24), child: Text('Tidak ada data untuk ditampilkan.')),
                  for (final row in rows)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(metric.icon, color: colors.primary),
                        title: Text(switch (metric) {
                          FamDashboardMetric.approved => '${row['display_name'] ?? 'Alumni'}',
                          FamDashboardMetric.resolved => '${row['reason'] ?? 'Laporan postingan'}',
                          _ => row['body']?.toString().trim().isNotEmpty == true ? row['body'].toString() : 'Postingan dengan media',
                        }, maxLines: 3, overflow: TextOverflow.ellipsis),
                        subtitle: Text(metric == FamDashboardMetric.approved
                          ? [row['graduation_year'], row['city'], row['profession']]
                            .where((v) => v != null && v.toString().isNotEmpty).join(' · ')
                          : dateLabel(context, row[metric == FamDashboardMetric.resolved ? 'resolved_at' : 'created_at'])),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: opening || loading ? null : () => open(row),
                      ),
                    ),
                  if (more)
                    OutlinedButton(onPressed: loading ? null : () => load(append: true),
                      child: const Text('Muat rincian berikutnya')),
                ],
              ),
            ),
          )),
        ),
    );
  }
}
