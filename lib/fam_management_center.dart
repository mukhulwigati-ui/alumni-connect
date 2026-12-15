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
    final colors = Theme.of(context).colorScheme;
    final isModerator = role == FamManagementRole.moderator;
    final isSuper = role == FamManagementRole.superAdmin;
    Widget entry(IconData icon, String title, String subtitle, Future<void> Function()? action) =>
      Card(
        child: ListTile(
          leading: Icon(icon, color: colors.primary),
          title: Text(title),
          subtitle: Text(action == null ? 'Belum tersedia' : subtitle),
          enabled: action != null,
          trailing: action == null ? const Icon(Icons.lock_outline) : const Icon(Icons.chevron_right),
          onTap: action == null ? null : () async { await action(); },
        ),
      );
    return Scaffold(
      appBar: AppBar(title: Text(role.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('FAM FALUJA', style: Theme.of(context).textTheme.headlineSmall),
              Text(role.title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              if (!isModerator)
                entry(Icons.people_outline, 'Administrasi komunitas', 'Pendaftaran dan statistik', openAdministration),
              entry(Icons.flag_outlined, 'Moderasi dan laporan', 'Tinjau laporan anggota', openReports),
              if (!isModerator)
                entry(Icons.admin_panel_settings_outlined, 'Kelola jabatan', isSuper ? 'Admin dan moderator' : 'Moderator', openRoles),
              if (isSuper)
                entry(Icons.history, 'Audit aktivitas', 'Riwayat tindakan pengelola', openAudit),
            ],
          ),
        ),
      ),
    );
  }
}
