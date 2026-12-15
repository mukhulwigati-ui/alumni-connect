import 'package:flutter/material.dart';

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

class FamManagementCenter extends StatelessWidget {
  const FamManagementCenter({
    super.key,
    required this.role,
    this.openAdministration,
    this.openReports,
    this.openRoles,
    this.openAudit,
  });

  final FamManagementRole role;
  final Future<void> Function()? openAdministration, openReports, openRoles, openAudit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isModerator = role == FamManagementRole.moderator;
    final isSuper = role == FamManagementRole.superAdmin;
    final accent = isSuper ? const Color(0xFFE9C878) :
        isModerator ? const Color(0xFFB7DAF8) : const Color(0xFFB9E5C8);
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
                  padding: const EdgeInsets.all(24),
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
                        Expanded(child: Text('FAM FALUJA  /  MANAGEMENT',
                          style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1))),
                      ]),
                      const SizedBox(height: 20),
                      Text(role.title, style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text(description, style: const TextStyle(color: Color(0xFFE0F0E7), fontSize: 16)),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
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
                          enabled: action != null,
                          trailing: Icon(action == null ? Icons.lock_outline : Icons.chevron_right),
                          onTap: action == null ? null : () async { await action(); },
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
