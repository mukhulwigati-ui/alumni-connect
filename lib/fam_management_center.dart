import 'package:flutter/material.dart';
import 'fam_statistic_navigation.dart';

/// Presentation only. Privileged actions must also be authorized by the server.
enum FamManagementRole {
  superAdmin, admin, moderator;

  static FamManagementRole? fromServer(Object? value) => switch (value) {
    'super_admin' => superAdmin,
    'admin' => admin,
    'moderator' => moderator,
    _ => null,
  };

  String get title => switch (this) {
    superAdmin => 'Super Admin Center',
    admin => 'Admin Center',
    moderator => 'Moderator Center',
  };
}

/// Distinguish an authoritative no-role response from a failed role request.
/// Never infer privileges from a failed request or a cached role.
Future<({FamManagementRole? role, bool verified})> verifyFamManagementRole(
  Future<Object?> Function() readRole, {
  List<Duration> retryDelays = const [
    Duration.zero,
    Duration(milliseconds: 250),
    Duration(milliseconds: 750),
  ],
  Duration timeout = const Duration(seconds: 6),
  bool Function()? isCurrent,
}) async {
  for (final delay in retryDelays) {
    if (delay != Duration.zero) await Future<void>.delayed(delay);
    if (isCurrent?.call() == false) break;
    try {
      final value = await readRole().timeout(timeout);
      if (isCurrent?.call() == false) break;
      final role = FamManagementRole.fromServer(value);
      if (role != null || value == null || value == 'member') {
        return (role: role, verified: true);
      }
    } catch (_) {
      // Retry bounded failures; the caller displays an unverified role.
    }
  }
  return (role: null, verified: false);
}

class FamManagementCenter extends StatefulWidget {
  const FamManagementCenter({
    super.key,
    required this.role,
    this.openAdministration,
    this.openReports,
    this.openProfileReports,
    this.openMessageReports,
    this.openRoles,
    this.openAudit,
    this.openDirectory,
    this.openPosts,
    this.openResolvedReports,
    this.loadSummary,
  });

  final FamManagementRole role;
  final Future<void> Function()? openAdministration, openReports, openRoles, openAudit;
  final Future<void> Function()? openDirectory, openPosts, openResolvedReports, openProfileReports, openMessageReports;

  final Future<Map<String,dynamic>> Function()? loadSummary;
  @override
  State<FamManagementCenter> createState() => _FamManagementCenterState();
}

class _FamManagementCenterState extends State<FamManagementCenter> {
  Map<String,dynamic> summary = {};
  bool loading = false, failed = false;
  bool opening = false;
  @override
  void initState() { super.initState(); if (widget.loadSummary != null) refresh(); }

  Future<void> refresh() async {
    final fetch = widget.loadSummary;
    if (fetch == null || loading) return;
    setState(() { loading = true; failed = false; summary = {}; });
    try {
      final result = await fetch();
      if (mounted) setState(() => summary = result);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openTask(Future<void> Function() action) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      await action();
      if (mounted) await refresh();
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final openAdministration = widget.openAdministration;
    final openReports = widget.openReports;
    final openRoles = widget.openRoles;
    final openAudit = widget.openAudit;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isModerator = role == FamManagementRole.moderator;
    final isSuper = role == FamManagementRole.superAdmin;
    final accent = isSuper ? const Color(0xFFE9C878) :
        isModerator ? const Color(0xFFB7DAF8) : const Color(0xFFB9E5C8);
    final pending = summary['pending'];
    final open = summary['open_reports'];
    final profileReports = summary['open_profile_reports'];
    final openProfileReports = widget.openProfileReports;
    final messageReports = summary['open_message_reports'];
    final openMessageReports = widget.openMessageReports;
    final description = isSuper
        ? 'Kelola kewenangan dan keamanan komunitas.'
        : isModerator ? 'Jaga diskusi alumni tetap aman dan nyaman.'
        : 'Kelola anggota dan aktivitas komunitas.';
    final entries = <(IconData, String, String, Future<void> Function()?)>[
      if (!isModerator)
        (Icons.people_outline, 'Administrasi komunitas', 'Pendaftaran anggota dan statistik', openAdministration),
      (Icons.flag_outlined, 'Moderasi dan laporan', 'Tinjau laporan dan konten anggota', openReports),
      if (!isModerator)
        (Icons.admin_panel_settings_outlined, 'Kelola jabatan', isSuper ? 'Kelola admin dan moderator' : 'Kelola moderator', openRoles),
      if (isSuper)
        (Icons.history, 'Audit aktivitas', 'Tinjau riwayat tindakan pengelola', openAudit),
    ];
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Pusat Pengelolaan FAM'),
        backgroundColor: colors.surface,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF103C2B), Color(0xFF176747)],
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(isSuper ? Icons.verified_user_outlined : isModerator
                          ? Icons.shield_outlined : Icons.admin_panel_settings_outlined,
                          color: accent, size: 24),
                        const SizedBox(width: 10),
                        Expanded(child: Text('FAM FAALUJA  /  PENGELOLAAN',
                          style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1))),
                      ]),
                      const SizedBox(height: 12),
                      Text(role.title, style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text(description, style: const TextStyle(color: Color(0xFFE0F0E7), fontSize: 16)),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                if (widget.loadSummary != null) ...[
                  Row(children: [
                    Expanded(child: Text('Ringkasan komunitas', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                    IconButton(tooltip: 'Muat ulang statistik', onPressed: loading ? null : refresh, icon: const Icon(Icons.refresh)),
                  ]),
                  if (loading) const LinearProgressIndicator(),
                  if (failed) const Text('Statistik tidak dapat dimuat. Coba muat ulang.'),
                  const SizedBox(height: 8),
                  if (!loading && !failed) ...[
                    if (!isModerator && pending is num)
                      _DashboardTask(
                        icon: Icons.person_add_alt_1_outlined,
                        title: pending > 0 ? '$pending pendaftaran perlu ditinjau' : 'Tidak ada pendaftaran tertunda',
                        subtitle: pending > 0 ? 'Tinjau calon anggota dan ambil keputusan.' : 'Daftar pemeriksaan anggota sudah kosong.',
                        urgent: pending > 0,
                        onTap: opening || openAdministration == null ? null : () => openTask(openAdministration),
                      ),
                    if (open is num)
                      _DashboardTask(
                        icon: Icons.flag_outlined,
                        title: open > 0 ? '$open laporan postingan terbuka' : 'Tidak ada laporan postingan terbuka',
                        subtitle: 'Tinjau laporan dan jaga keamanan komunitas.',
                        urgent: open > 0,
                        onTap: opening || openReports == null ? null : () => openTask(openReports),
                      ),
                    if (profileReports is num)
                      _DashboardTask(
                        icon: Icons.person_search_outlined,
                        title: profileReports > 0 ? '$profileReports laporan profil terbuka' : 'Tidak ada laporan profil terbuka',
                        subtitle: 'Tinjau laporan akun alumni secara terpisah.',
                        urgent: profileReports > 0,
                        onTap: opening || openProfileReports == null ? null : () => openTask(openProfileReports),
                      ),
                    if (messageReports is num)
                      _DashboardTask(
                        icon: Icons.mail_outline,
                        title: messageReports > 0 ? '$messageReports laporan pesan terbuka' : 'Tidak ada laporan pesan terbuka',
                        subtitle: 'Tinjau pesan yang dilaporkan saja.',
                        urgent: messageReports > 0,
                        onTap: opening || openMessageReports == null ? null : () => openTask(openMessageReports),
                      ),
                    const SizedBox(height: 16),
                  ],
                  Text('Statistik aktivitas', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text('Ketuk kartu untuk membuka rincian.'),
                  const SizedBox(height: 8),
                  LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 720 ? 3 : constraints.maxWidth >= 300 ? 2 : 1;
                    final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
                    return Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final (metric, action) in <(FamDashboardMetric, Future<void> Function()?)>[
                        if (!isModerator) ...[
                          (FamDashboardMetric.approved, widget.openDirectory),
                          (FamDashboardMetric.posts, widget.openPosts),
                        ],
                        (FamDashboardMetric.resolved, widget.openResolvedReports),
                      ])
                        SizedBox(width: width, child: FamStatisticCard(
                          key: ValueKey('center-${metric.field}'),
                          metric: metric,
                          value: summary[metric.field],
                          onTap: action == null || opening || loading || failed ? null : () => openTask(action),
                        )),
                    ]);
                  }),
                  const SizedBox(height: 24),
                ],
                Text('Menu pengelolaan', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('Pilih tugas yang ingin Anda kerjakan.', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 660 ? 2 : 1;
                  final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
                  return Wrap(spacing: 12, runSpacing: 12, children: [
                    for (final (icon, title, subtitle, action) in entries)
                      SizedBox(width: width, child: Card(
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: colors.outlineVariant),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          leading: Container(
                            width: 44, height: 44,
                            decoration: BoxDecoration(color: colors.primaryContainer, borderRadius: BorderRadius.circular(8)),
                            child: Icon(icon, color: colors.onPrimaryContainer),
                          ),
                          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          subtitle: Text(action == null ? 'Belum tersedia' : subtitle),
                          enabled: action != null && !opening,
                          trailing: Icon(action == null ? Icons.lock_outline : Icons.chevron_right),
                          onTap: action == null || opening ? null : () => openTask(action),
                        ),
                      )),
                  ]);
                }),
                const SizedBox(height: 24),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.info_outline, size: 20, color: colors.primary),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Menu mengikuti jabatan Anda. Tindakan pengelolaan memerlukan izin dari server.')),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class _DashboardTask extends StatelessWidget {
  const _DashboardTask({required this.icon, required this.title,
    required this.subtitle, required this.urgent, this.onTap});

  final IconData icon;
  final String title, subtitle;
  final bool urgent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = urgent ? colors.primaryContainer : colors.surfaceContainerLow;
    final foreground = urgent ? colors.onPrimaryContainer : colors.onSurface;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: urgent ? colors.primary : colors.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: Icon(icon, color: foreground, size: 28),
        title: Text(title, style: TextStyle(color: foreground, fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle, style: TextStyle(color: foreground)),
        trailing: onTap == null ? null : Icon(Icons.chevron_right, color: foreground),
        onTap: onTap,
      ),
    );
  }
}
