import 'fam_theme.dart';
import 'fam_update_notice.dart';
import 'fam_egress.dart';
import 'package:http/http.dart' as http;
import 'push.dart';
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'online.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://wkcqdolvkggokbpiyelc.supabase.co');
  await Supabase.initialize(
    url: supabaseUrl,
    // The native App Link handler validates and explicitly consumes callbacks.
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: kIsWeb),
    httpClient: FamEgressHttpClient(http.Client(), Uri.parse(supabaseUrl), famEgressMeter),
    anonKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY',
      defaultValue: 'sb_publishable_FK6YYlRkh-B6uuOHnEGgLA_fjpKLbjs'),
  );
  final prefs = await SharedPreferences.getInstance();
  await Push.initialize();
  runApp(AlumniConnectApp(prefs: prefs));
}

class StablePageTransitions extends PageTransitionsBuilder {
  const StablePageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context,
      Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => child;
}

class AlumniConnectApp extends StatefulWidget {
  const AlumniConnectApp({super.key, required this.prefs});
  final SharedPreferences prefs;

  @override
  State<AlumniConnectApp> createState() => _AlumniConnectAppState();
}

class _AlumniConnectAppState extends State<AlumniConnectApp> {
  static const themePreference = 'fam.darkMode';
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _updateRoutes = FamUpdateRouteObserver();
  late bool dark = widget.prefs.getBool(themePreference) ?? false;

  void toggleTheme() {
    setState(() => dark = !dark);
    widget.prefs.setBool(themePreference, dark);
  }

  @override
  Widget build(BuildContext context) {
    final transitions = PageTransitionsTheme(builders: {
      for (final platform in TargetPlatform.values) platform: const StablePageTransitions(),
    });
    return MaterialApp(
      title: 'FAM FAALUJA',
      scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
      debugShowCheckedModeBanner: false,
      theme: famTheme().copyWith(pageTransitionsTheme: transitions),
      darkTheme: famTheme(brightness: Brightness.dark).copyWith(pageTransitionsTheme: transitions),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      navigatorKey: _navigatorKey,
      navigatorObservers: [_updateRoutes],
      builder: (context, child) => FamUpdateNotice(
        child: child ?? const SizedBox.shrink(),
        navigatorKey: _navigatorKey,
        routeObserver: _updateRoutes,
      ),
      home: OnlineHome(onToggleTheme: toggleTheme),
    );
  }
}

class AlumniHome extends StatefulWidget {
  const AlumniHome({super.key, required this.prefs});
  final SharedPreferences prefs;

  @override
  State<AlumniHome> createState() => _AlumniHomeState();
}

class _AlumniHomeState extends State<AlumniHome> {
  int tab = 0;
  String query = '';
  late Map<String, dynamic> profile;
  late List<Map<String, dynamic>> posts;
  late List<String> agenda;

  @override
  void initState() {
    super.initState();
    profile = Map<String, dynamic>.from(jsonDecode(
      widget.prefs.getString('profile') ??
          '{"nama":"","sekolah":"","angkatan":"","kota":"","profesi":""}',
    ) as Map);
    posts = (jsonDecode(widget.prefs.getString('posts') ?? '[]') as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    agenda = (jsonDecode(widget.prefs.getString('agenda') ?? '[]') as List)
        .map((item) => item.toString())
        .toList();
  }

  Future<void> save() async {
    await Future.wait([
      widget.prefs.setString('profile', jsonEncode(profile)),
      widget.prefs.setString('posts', jsonEncode(posts)),
      widget.prefs.setString('agenda', jsonEncode(agenda)),
    ]);
  }

  Future<String?> ask(String title, String hint) async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            decoration: InputDecoration(hintText: hint),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> compose() async {
    if (profile['nama'].toString().trim().isEmpty ||
        profile['sekolah'].toString().trim().isEmpty) {
      setState(() => tab = 4);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Lengkapi nama dan sekolah di Profil terlebih dahulu.'),
      ));
      return;
    }
    final content = await ask('Buat postingan', 'Apa kabar hari ini?');
    if (!mounted || content == null || content.isEmpty) return;
    setState(() {
      posts.insert(0, {
        'nama': profile['nama'],
        'sekolah': profile['sekolah'],
        'isi': content,
        'liked': false,
        'komentar': <String>[],
      });
      tab = 0;
    });
    await save();
  }

  Widget feed() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: const Color(0xFF194D2C),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Terhubung Tanpa Batas',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'Selamat datang, ${profile['nama'].toString().isEmpty ? 'Alumni' : profile['nama']}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mode prototipe lokal — belum terhubung ke alumni lain',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: compose,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Apa kabar hari ini?'),
          ),
          if (posts.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Belum ada postingan. Mulai berbagi!')),
            ),
          for (final post in posts)
            if (post['sekolah'] == profile['sekolah'])
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(child: Icon(Icons.person)),
                        title: Text(post['nama'].toString()),
                        subtitle: Text(post['sekolah'].toString()),
                      ),
                      Text(post['isi'].toString()),
                      const Divider(),
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              setState(() =>
                                  post['liked'] = post['liked'] != true);
                              save();
                            },
                            icon: Icon(post['liked'] == true
                                ? Icons.favorite
                                : Icons.favorite_border),
                            label: Text(post['liked'] == true ? '1 Suka' : 'Suka'),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              final comment =
                                  await ask('Komentar', 'Tulis komentar');
                              if (!mounted ||
                                  comment == null ||
                                  comment.isEmpty) {
                                return;
                              }
                              setState(() {
                                (post['komentar'] as List).add(comment);
                              });
                              await save();
                            },
                            icon: const Icon(Icons.comment_outlined),
                            label: Text(
                                '${(post['komentar'] as List).length} Komentar'),
                          ),
                        ],
                      ),
                      for (final comment in post['komentar'] as List)
                        Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(comment.toString()),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      );

  Widget directory() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            onChanged: (value) => setState(() => query = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Cari nama, angkatan, kota',
            ),
          ),
          const SizedBox(height: 12),
          const Text('Direktori lokal — hanya profil perangkat ini'),
          if (profile['nama'].toString().isNotEmpty &&
              profile.values
                  .join(' ')
                  .toLowerCase()
                  .contains(query.toLowerCase()))
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(profile['nama'].toString()),
              subtitle: Text(
                '${profile['sekolah']} • ${profile['angkatan']} • ${profile['kota']}',
              ),
            ),
        ],
      );

  Widget editProfile() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.account_circle, size: 86),
          const Center(
            child: Text('Profil Alumni', style: TextStyle(fontSize: 24)),
          ),
          for (final entry in {
            'nama': 'Nama lengkap',
            'sekolah': 'Sekolah / madrasah / pesantren',
            'angkatan': 'Tahun kelulusan',
            'kota': 'Kota domisili',
            'profesi': 'Profesi',
          }.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TextFormField(
                key: ValueKey(entry.key),
                initialValue: profile[entry.key]?.toString() ?? '',
                decoration: InputDecoration(labelText: entry.value),
                onChanged: (value) => profile[entry.key] = value,
              ),
            ),
          FilledButton(
            onPressed: () async {
              await save();
              if (mounted) setState(() => tab = 0);
            },
            child: const Text('Simpan profil'),
          ),
        ],
      );

  Widget events() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () async {
              final event =
                  await ask('Agenda baru', 'Nama kegiatan, tanggal dan lokasi');
              if (!mounted || event == null || event.isEmpty) return;
              setState(() => agenda.add(event));
              await save();
            },
            icon: const Icon(Icons.add),
            label: const Text('Tambah agenda'),
          ),
          for (final event in agenda)
            ListTile(
              leading: const Icon(Icons.event),
              title: Text(event),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text(
            'ALUMNI CONNECT',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          leading: const Icon(Icons.school_outlined),
          actions: [
            IconButton(
              tooltip: 'Notifikasi',
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Notifikasi'),
                  content: const Text('Notifikasi online belum tersedia.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Tutup'),
                    ),
                  ],
                ),
              ),
              icon: const Icon(Icons.notifications_outlined),
            ),
          ],
        ),
        body: switch (tab) {
          0 => feed(),
          1 => directory(),
          2 => Center(
              child: FilledButton.icon(
                onPressed: compose,
                icon: const Icon(Icons.edit),
                label: const Text('Buat postingan'),
              ),
            ),
          3 => events(),
          _ => editProfile(),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (value) => setState(() => tab = value),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline),
              label: 'Alumni',
            ),
            NavigationDestination(
              icon: Icon(Icons.add_circle_outline),
              label: 'Posting',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              label: 'Agenda',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'Profil',
            ),
          ],
        ),
      );
}
