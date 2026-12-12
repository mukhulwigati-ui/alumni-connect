import 'push.dart';
import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'online.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://wkcqdolvkggokbpiyelc.supabase.co'),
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

class AlumniConnectApp extends StatelessWidget {
  const AlumniConnectApp({super.key, required this.prefs});
  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FAM FALUJA',
      scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        pageTransitionsTheme: PageTransitionsTheme(builders: {
          for (final platform in TargetPlatform.values) platform: const StablePageTransitions(),
        }),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF07543D), primary: const Color(0xFF07543D), secondary: const Color(0xFFB68A35), surface: const Color(0xFFFFFFFF)),
        scaffoldBackgroundColor: Colors.white,
        dividerTheme: const DividerThemeData(color: Color(0xFFF0F2F1), thickness: 0.7, space: 1),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(elevation: 0, centerTitle: false, surfaceTintColor: Colors.transparent),
        popupMenuTheme: PopupMenuThemeData(
          color: Colors.white, surfaceTintColor: Colors.transparent,
          elevation: 6, shadowColor: const Color(0x22000000),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFECEFED))),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Color(0xFF202522)),
        ),
        dialogTheme: DialogThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
        cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: const EdgeInsets.symmetric(vertical: 6), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFF0F2F1), width: 0.7))),
        navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: const Color(0xFFDCEFE6), elevation: 0, height: 70, labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), textStyle: const TextStyle(fontWeight: FontWeight.w700))),
        inputDecorationTheme: InputDecorationTheme(
          filled: true, fillColor: const Color(0xFFF5F8F6),
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: Color(0xFF07543D), width: 1.5)),
        ),
      ),
      home: const OnlineHome(),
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
