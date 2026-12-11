import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final db = Supabase.instance.client;

class OnlineHome extends StatefulWidget {
  const OnlineHome({super.key});
  @override
  State<OnlineHome> createState() => _OnlineHomeState();
}

class _OnlineHomeState extends State<OnlineHome> {
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  final post = TextEditingController();
  final year = TextEditingController();
  final city = TextEditingController();
  final profession = TextEditingController();
  String search = '';
  List<Map<String, dynamic>> directory = [];
  String? school;
  bool busy = false;
  String message = '';
  List<Map<String, dynamic>> schools = [];
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> posts = [];
  String? loadedUser;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    post.dispose();
    year.dispose();
    city.dispose();
    profession.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; message = ''; });
    try {
      await action();
    } on AuthException catch (e) {
      if (mounted) setState(() => message = e.message);
    } catch (_) {
      if (mounted) setState(() => message = 'Operasi gagal. Periksa koneksi dan izin akses.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    final s = await db.from('schools').select('id,name').order('name');
    final m = await db.from('memberships').select().eq('user_id', uid);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    final selected = s.any((r) => r['id'] == school) ? school : null;
    final next = selected ?? (s.isEmpty ? null : s.first['id'] as String);
    final approved = m.any((r) => r['school_id'] == next && r['status'] == 'approved');
    final d = approved ? await db.from('memberships').select('user_id,display_name,graduation_year,city,profession').eq('school_id', next!).eq('status', 'approved').order('display_name').limit(500) : <Map<String,dynamic>>[];
    final p = approved ? await db.from('posts').select('id,body,created_at,author_id').eq('school_id', next!).order('created_at', ascending: false).limit(100) : <Map<String,dynamic>>[];
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { schools = s; members = m; school = next; posts = p; directory = d; loadedUser = uid; });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final user = db.auth.currentUser;
      final membership = members.where((r) => r['school_id'] == school && r['user_id'] == user?.id).firstOrNull;
      return Scaffold(
        appBar: AppBar(title: const Text('ALUMNI CONNECT'), actions: [
          if (user != null) IconButton(onPressed: busy ? null : () => run(() async {
            await db.auth.signOut();
            if (mounted) setState(() { schools = []; members = []; posts = []; directory = []; name.clear(); year.clear(); city.clear(); profession.clear(); post.clear(); search = ''; school = null; loadedUser = null; password.clear(); });
          }), icon: const Icon(Icons.logout))
        ]),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('FAM', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900, color: Color(0xFF194D2C))),
          const Text('Forum Alumni Al Muttaqin', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const Text('Pondok Pesantren Al Muttaqin • Jepara'),
          const Text('Merajut Ukhuwah, Menjaga Silaturahmi', style: TextStyle(color: Color(0xFF946B10))),
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message)),
          if (user == null) ...[
            const Text('Masuk atau daftar dengan email'),
            TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
            TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
            FilledButton(onPressed: busy ? null : () => run(() async {
              await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
              await load();
            }), child: const Text('Masuk')),
            OutlinedButton(onPressed: busy ? null : () => run(() async {
              final result = await db.auth.signUp(email: email.text.trim(), password: password.text);
              if (result.session != null) { await load(); }
              else if (mounted) { setState(() => message = 'Periksa email untuk konfirmasi, lalu masuk kembali.'); }
            }), child: const Text('Daftar')),
          ] else ...[
            Text(user.email ?? ''),
            OutlinedButton(onPressed: busy ? null : () => run(load), child: const Text('Muat / perbarui komunitas')),
            if (loadedUser == user.id) ...[
              if (schools.isEmpty) const Text('Belum ada sekolah terdaftar. Hubungi pengelola.'),
              if (schools.isNotEmpty) DropdownButtonFormField<String>(
                key: ValueKey(school),
                initialValue: school,
                decoration: const InputDecoration(labelText: 'Almamater'),
                items: schools.map((s) => DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String))).toList(),
                onChanged: busy ? null : (v) { setState(() { school = v; posts = []; directory = []; search = ''; }); run(load); },
              ),
              if (school != null && membership == null) ...[
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama alumni')),
                TextField(controller: year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tahun kelulusan')),
                TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota domisili')),
                TextField(controller: profession, decoration: const InputDecoration(labelText: 'Profesi')),
                FilledButton(onPressed: busy ? null : () => run(() async {
                  final y = int.tryParse(year.text.trim());
                  if (name.text.trim().length < 2 || (year.text.trim().isNotEmpty && (y == null || y < 1900 || y > 2100))) { setState(() => message = 'Periksa nama dan tahun kelulusan.'); return; }
                  await db.from('memberships').insert({'school_id': school, 'user_id': user.id, 'display_name': name.text.trim(), 'graduation_year': y, 'city': city.text.trim(), 'profession': profession.text.trim()});
                  await load();
                }), child: const Text('Ajukan keanggotaan')),
              ],
              if (membership != null && membership['status'] != 'approved') Text('Status keanggotaan: ${membership['status']}'),
              if (membership?['status'] == 'approved') ...[
                TextField(controller: post, maxLines: 3, decoration: const InputDecoration(labelText: 'Apa kabar hari ini?')),
                FilledButton(onPressed: busy ? null : () => run(() async {
                  if (post.text.trim().isEmpty) return;
                  await db.from('posts').insert({'school_id': school, 'body': post.text.trim()});
                  post.clear();
                  await load();
                }), child: const Text('Posting')),
                for (final p in posts) Card(child: ListTile(title: Text(p['body'] as String), subtitle: Text(directory.where((d) => d['user_id'] == p['author_id']).firstOrNull?['display_name']?.toString() ?? 'Alumni'))),
                const Divider(),
                const Text('Direktori alumni', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                TextField(key: ValueKey('search-$school'), onChanged: (v) => setState(() => search = v.toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Cari nama, angkatan, kota atau profesi')),
                for (final d in directory.where((d) => d.values.join(' ').toLowerCase().contains(search))) ListTile(leading: const CircleAvatar(child: Icon(Icons.person)), title: Text(d['display_name'].toString()), subtitle: Text([d['graduation_year'], d['city'], d['profession']].where((v) => v != null && v.toString().isNotEmpty).join(' • '))),
              ],
            ],
          ],
        ]),
      );
    },
  );
}
