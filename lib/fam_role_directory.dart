import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'fam_management_center.dart';

String _label(String role) => switch (role) {
  'super_admin' => 'Super Admin',
  'admin' => 'Admin',
  'moderator' => 'Moderator',
  _ => 'Anggota',
};

class FamRoleDirectory extends StatefulWidget {
  const FamRoleDirectory({super.key, required this.sid, required this.role});
  final String sid;
  final FamManagementRole role;
  @override
  State<FamRoleDirectory> createState() => _FamRoleDirectoryState();
}

class _FamRoleDirectoryState extends State<FamRoleDirectory> {
  final db = Supabase.instance.client;
  List<Map<String,dynamic>> rows = [];
  bool loading = false, more = false;
  String? error;

  @override
  void initState() { super.initState(); load(); }

  Future<void> load({bool append = false}) async {
    if (loading) return;
    final viewer = db.auth.currentUser?.id;
    setState(() { loading = true; error = null; if (!append) rows = []; });
    try {
      final result = await db.rpc('fam_management_members', params: {
        'sid': widget.sid, 'page_offset': append ? rows.length : 0,
      });
      final next = (result as List).map((r) => Map<String,dynamic>.from(r as Map)).toList();
      if (!mounted || db.auth.currentUser?.id != viewer) return;
      setState(() { rows = append ? [...rows, ...next] : next; more = next.length == 30; });
    } catch (_) {
      if (mounted) setState(() => error = 'Daftar tidak dapat dimuat. Periksa izin dan koneksi.');
    } finally { if (mounted) setState(() => loading = false); }
  }

  Future<void> edit(Map<String,dynamic> row) async {
    if (loading) return;
    final viewer = db.auth.currentUser?.id;
    final current = row['management_role'].toString();
    final options = widget.role == FamManagementRole.superAdmin
      ? ['member','moderator','admin','super_admin'] : ['member','moderator'];
    if (!options.contains(current)) return;
    var selected = current;
    var reason = '';
    final change = await showDialog<(String,String)>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: Text('Ubah jabatan ${row['display_name']}'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Perubahan hak akses berlaku langsung dan tercatat dalam audit.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: current,
            decoration: const InputDecoration(labelText: 'Jabatan baru'),
            items: options.map((v) => DropdownMenuItem(value: v, child: Text(_label(v)))).toList(),
            onChanged: (v) => update(() => selected = v ?? current),
          ),
          TextField(
            maxLength: 240,
            decoration: const InputDecoration(labelText: 'Alasan perubahan', helperText: 'Minimal 8 karakter'),
            onChanged: (v) => update(() => reason = v.trim()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: reason.length < 8 || selected == current ? null :
            () => Navigator.pop(ctx,(selected,reason)), child: const Text('Terapkan')),
        ],
      )),
    );
    if (change == null || !mounted || loading || db.auth.currentUser?.id != viewer) return;
    setState(() { loading = true; error = null; });
    try {
      await db.rpc('fam_change_management_role', params: {
        'sid': widget.sid, 'target_id': row['user_id'], 'requested_role': change.$1, 'reason': change.$2,
      });
      if (!mounted || db.auth.currentUser?.id != viewer) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Jabatan diperbarui.')));
      setState(() => loading = false);
      await load();
    } catch (_) {
      if (mounted) setState(() => error = 'Perubahan ditolak atau koneksi terputus. Muat ulang sebelum mencoba lagi.');
    } finally { if (mounted) setState(() => loading = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kelola jabatan'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Anggota terverifikasi', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const Text('Pilih anggota untuk mengatur jabatan sesuai kewenangan Anda.'),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
        if (!loading && error == null && rows.isEmpty) const Text('Tidak ada anggota yang dapat dikelola.'),
        for (final row in rows)
          Card(child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(row['display_name'].toString()),
            subtitle: Text(_label(row['management_role'].toString())),
            trailing: const Icon(Icons.edit_outlined),
            onTap: loading ? null : () => edit(row),
          )),
        if (more) OutlinedButton(onPressed: loading ? null : () => load(append: true), child: const Text('Muat berikutnya')),
      ]),
    )),
  );
}

class FamRoleAudit extends StatefulWidget {
  const FamRoleAudit({super.key, required this.sid});
  final String sid;
  @override
  State<FamRoleAudit> createState() => _FamRoleAuditState();
}

class _FamRoleAuditState extends State<FamRoleAudit> {
  List<Map<String,dynamic>> rows = [];
  bool loading = false, more = false;
  String? error;
  @override
  void initState() { super.initState(); load(); }

  Future<void> load({bool append = false}) async {
    if (loading) return;
    final db = Supabase.instance.client;
    final viewer = db.auth.currentUser?.id;
    final cursor = append && rows.isNotEmpty ? rows.last['id'] : null;
    setState(() { loading = true; error = null; if (!append) rows = []; });
    try {
      final result = await db.rpc('fam_management_audit', params: {
        'sid': widget.sid, 'before_id': cursor,
      });
      final next = (result as List).map((r) => Map<String,dynamic>.from(r as Map)).toList();
      if (!mounted || db.auth.currentUser?.id != viewer) return;
      setState(() { rows = append ? [...rows,...next] : next; more = next.length == 30; });
    } catch (_) {
      if (mounted) setState(() => error = 'Riwayat tidak tersedia. Periksa izin dan koneksi.');
    } finally { if (mounted) setState(() => loading = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Riwayat audit'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Perubahan jabatan', style: TextStyle(fontSize: 22,fontWeight: FontWeight.bold)),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (!loading && error == null && rows.isEmpty) const Text('Belum ada perubahan jabatan.'),
        for (final row in rows) Card(child: ListTile(
          leading: const Icon(Icons.history),
          title: Text('${_label(row['previous_role'].toString())} → ${_label(row['new_role'].toString())}'),
          subtitle: Text("${row['reason']}\n${DateTime.tryParse(row['changed_at'].toString())?.toLocal() ?? ''}\nPelaku: ${row['actor_id']}\nTarget: ${row['target_id']}"),
          isThreeLine: true,
        )),
        if (more) OutlinedButton(onPressed: loading ? null : () => load(append: true), child: const Text('Muat berikutnya')),
      ]),
    )),
  );
}
