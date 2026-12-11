import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  String activeSearch = '';
  bool moreDirectory = false;
  static const pageSize = 30;

  Future<List<Map<String, dynamic>>> directoryPage(String id, int offset) async {
    var q = db.from('memberships').select('user_id,display_name,graduation_year,city,profession').eq('school_id', id).eq('status', 'approved');
    final term = activeSearch.trim();
    if (term.isNotEmpty) {
      final safe = term.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim();
      if (safe.isNotEmpty) {
        final y = int.tryParse(safe);
        q = q.or('display_name.ilike.%$safe%,city.ilike.%$safe%,profession.ilike.%$safe%${y != null && y >= 1900 && y <= 2100 ? ',graduation_year.eq.$y' : ''}');
      }
    }
    return await q.order('display_name').order('user_id').range(offset, offset + pageSize - 1);
  }

  Future<void> refreshDirectory({bool append = false}) async {
    final id = school;
    final uid = db.auth.currentUser?.id;
    if (id == null || uid == null) return;
    if (!append) activeSearch = search;
    final rows = await directoryPage(id, append ? directory.length : 0);
    if (!mounted || school != id || db.auth.currentUser?.id != uid) return;
    setState(() { directory = append ? [...directory, ...rows] : rows; moreDirectory = rows.length == pageSize; });
  }
  List<Map<String, dynamic>> directory = [];
  String? school;
  int tab = 0;
  static const famId = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
  static const green = Color(0xFF164D30);
  static const gold = Color(0xFFD4AF37);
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
    final next = s.any((r) => r['id'] == famId) ? famId : null;
    final approved = m.any((r) => r['school_id'] == next && r['status'] == 'approved');
    final d = approved ? await directoryPage(next!, 0) : <Map<String,dynamic>>[];
    final p = approved ? await db.from('posts').select('id,body,created_at,author_id').eq('school_id', next!).order('created_at', ascending: false).limit(100) : <Map<String,dynamic>>[];
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { schools = s; members = m; school = next; posts = p; directory = d; moreDirectory = d.length == pageSize; loadedUser = uid; });
  }

  Widget avatar(String label, {double radius = 22}) => CircleAvatar(radius: radius, backgroundColor: const Color(0xFFDCEFE6), foregroundColor: green, child: Text(label.trim().isEmpty ? 'A' : label.trim().substring(0, 1).toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800)));

  Widget banner(String title, String subtitle) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(colors: [Color(0xFF052C23), Color(0xFF087758)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('F A M   /   J E P A R A', style: TextStyle(color: gold, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2)),
      const SizedBox(height: 14),
      Text(title, style: const TextStyle(color: Colors.white, fontSize: 27, height: 1.15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text(subtitle, style: const TextStyle(color: Color(0xFFDCEFE6), height: 1.5)),
    ]),
  );

  Widget heading(String title, String subtitle) => Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(subtitle, style: const TextStyle(color: Color(0xFF65796F), fontSize: 11, letterSpacing: 1.3, fontWeight: FontWeight.w700)), const SizedBox(height: 4), Text(title, style: const TextStyle(color: green, fontSize: 26, fontWeight: FontWeight.w800))]));

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final user = db.auth.currentUser;
      if (user != null && loadedUser != user.id && !busy && message.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !busy && loadedUser != user.id) run(load); });
      }
      final membership = members.where((r) => r['school_id'] == school && r['user_id'] == user?.id).firstOrNull;
      final approved = membership?['status'] == 'approved';
      return Scaffold(
        backgroundColor: const Color(0xFFF3F6F5),
        bottomNavigationBar: approved ? NavigationBar(selectedIndex: tab, onDestinationSelected: (v) => setState(() => tab = v), destinations: const [NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home, color: green), label: 'Beranda'), NavigationDestination(icon: Icon(Icons.people_outline), label: 'Alumni'), NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profil')]) : null,
        appBar: AppBar(toolbarHeight: 76, backgroundColor: const Color(0xFF073D30), foregroundColor: Colors.white, title: const Row(children: [CircleAvatar(backgroundColor: Color(0xFF185B47), child: Text('FAM', style: TextStyle(color: gold, fontSize: 12, fontWeight: FontWeight.w900))), SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('alumni connect', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: Colors.white), overflow: TextOverflow.ellipsis), Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(color: gold, fontSize: 9, letterSpacing: .7), overflow: TextOverflow.ellipsis)]))]), actions: [
          if (approved) IconButton(tooltip: 'Cari alumni', onPressed: () => setState(() => tab = 1), icon: const Icon(Icons.search)),
          if (user != null) IconButton(onPressed: busy ? null : () => run(() async {
            await db.auth.signOut();
            if (mounted) setState(() { schools = []; members = []; posts = []; directory = []; name.clear(); year.clear(); city.clear(); profession.clear(); post.clear(); search = ''; activeSearch = ''; school = null; loadedUser = null; tab = 0; password.clear(); });
          }), icon: const Icon(Icons.logout))
        ]),
        body: RefreshIndicator(onRefresh: () => run(load), child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(12), children: [
          if (!approved) ...[
          banner('Satu almamater.\nSejuta cerita.'.replaceAll(r'\n', '\n'), 'Forum Alumni Al Muttaqin • Merajut ukhuwah, menjaga silaturahmi'),
          ],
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
            if (loadedUser != user.id && !busy) OutlinedButton(onPressed: () => run(load), child: const Text('Coba lagi')),
            if (loadedUser == user.id) ...[
              if (school == null) const Text('Belum ada sekolah terdaftar. Hubungi pengelola.'),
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
              if (approved && tab == 0) ...[
                heading('Beranda', 'RUANG SILATURAHMI KITA'),
                Card(color: Colors.white, child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
                Row(children: [avatar(membership?['display_name']?.toString() ?? 'Alumni'), const SizedBox(width: 12), Expanded(child: TextField(controller: post, minLines: 1, maxLines: 5, decoration: const InputDecoration(hintText: 'Apa yang Anda pikirkan?')))]),
                const SizedBox(height: 12),
                const Divider(height: 1),
                FilledButton(onPressed: busy ? null : () => run(() async {
                  if (post.text.trim().isEmpty) return;
                  await db.from('posts').insert({'school_id': school, 'body': post.text.trim()});
                  post.clear();
                  await load();
                }), child: const Text('Publikasikan')),
                ]))),
                if (posts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada cerita. Mulai berbagi!'))),
                for (final p in posts) Card(color: Colors.white, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ListTile(leading: avatar(directory.where((d) => d['user_id'] == p['author_id']).firstOrNull?['display_name']?.toString() ?? 'Alumni'), title: Text(directory.where((d) => d['user_id'] == p['author_id']).firstOrNull?['display_name']?.toString() ?? 'Alumni', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(DateTime.tryParse(p['created_at'].toString())?.toLocal().toString().split('.').first ?? '')), Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), child: Text(p['body'] as String, style: const TextStyle(fontSize: 16, height: 1.55))), const Divider(height: 1), Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () async { await Clipboard.setData(ClipboardData(text: p['body'] as String)); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Teks disalin'))); }, icon: const Icon(Icons.copy_outlined, size: 18), label: const Text('Salin')))])),
              ],
              if (approved && tab == 1) ...[
                heading('Temukan alumni', 'JARINGAN FAM'),
                TextField(key: ValueKey('search-$school'), enabled: !busy, onChanged: (v) => search = v, onSubmitted: (_) => run(() => refreshDirectory()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Cari nama, angkatan, kota atau profesi')),
                OutlinedButton(onPressed: busy ? null : () => run(() => refreshDirectory()), child: const Text('Cari alumni')),
                for (final d in directory) Card(child: ListTile(leading: avatar(d['display_name'].toString()), title: Text(d['display_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text([d['graduation_year'], d['city'], d['profession']].where((v) => v != null && v.toString().isNotEmpty).join(' • ')))),
                if (moreDirectory) OutlinedButton(onPressed: busy ? null : () => run(() => refreshDirectory(append: true)), child: const Text('Muat 30 alumni berikutnya')),
              ],
              if (approved && tab == 2) ...[
                banner('Profil saya', 'Keluarga besar Forum Alumni Al Muttaqin'),
                Card(color: Colors.white, child: Column(children: [const SizedBox(height: 24), const CircleAvatar(radius: 42, backgroundColor: green, child: Icon(Icons.person, color: Colors.white, size: 42)), ListTile(title: Text(membership?['display_name']?.toString() ?? 'Alumni', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22)), subtitle: const Text('Anggota FAM', textAlign: TextAlign.center)), ListTile(leading: const Icon(Icons.email_outlined), title: Text(user.email ?? '')), ListTile(leading: const Icon(Icons.school_outlined), title: Text('Angkatan: ${membership?["graduation_year"] ?? "-"}')), ListTile(leading: const Icon(Icons.location_on_outlined), title: Text(membership?['city']?.toString() ?? '-')), ListTile(leading: const Icon(Icons.work_outline), title: Text(membership?['profession']?.toString() ?? '-'))])),
              ],
            ],
          ],
        ])),
      );
    },
  );
}
