import 'package:alumni_connect/online.dart';
import 'package:alumni_connect/fam_bulletin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
  });

  testWidgets('signed-out users see login without member or admin controls', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    expect(find.text('Masuk ke FAM FAALUJA'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Buat akun baru'), findsOneWidget);
    expect(find.text('Buat / Lupa password'), findsOneWidget);
    expect(find.text('Kebijakan Privasi'), findsOneWidget);
    expect(find.text('Ketentuan Layanan'), findsOneWidget);
    expect(find.text('Hapus akun'), findsOneWidget);
    expect(find.text('Masuk lewat email'), findsNothing);
    expect(find.text('Admin FAM'), findsNothing);
    expect(find.text('Pengumuman'), findsNothing);
    expect(find.text('Agenda alumni'), findsNothing);
  });

  testWidgets('bulletin shortcuts fit a narrow mobile screen and open separately', (tester) async {
    var announcements = 0;
    var agenda = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 320, child: FamBulletinShortcuts(
        onAnnouncements: () => announcements++,
        onAgenda: () => agenda++,
      )),
    ))));
    final first = find.text('Pengumuman');
    final second = find.text('Agenda Alumni');
    expect(tester.getCenter(first).dy, tester.getCenter(second).dy);
    expect(tester.getSize(find.byType(FamBulletinShortcuts)).height, lessThan(90));
    await tester.tap(first);
    await tester.tap(second);
    expect(announcements, 1);
    expect(agenda, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('poll editor rejects duplicate options and saves distinct ones', (tester) async {
    (List<String>, int, String)? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => TextButton(
        child: const Text('Buka'),
        onPressed: () async {
          saved = await showDialog<(List<String>, int, String)>(
            context: context,
            builder: (_) => const PollEditor(options: ['Sabtu', 'sabtu'], hours: 24),
          );
        },
      )),
    )));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan polling'));
    await tester.pumpAndSettle();
    expect(find.text('Tuliskan pertanyaan polling terlebih dahulu.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), ' Kapan reuni? ');
    await tester.tap(find.text('Simpan polling'));
    await tester.pumpAndSettle();
    expect(find.text('Tambahkan minimal dua pilihan yang berbeda.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(2), ' Minggu ');
    await tester.tap(find.text('Simpan polling'));
    await tester.pumpAndSettle();

    expect(saved?.$1, ['Sabtu', 'Minggu']);
    expect(saved?.$2, 24);
    expect(saved?.$3, 'Kapan reuni?');
  });

  testWidgets('an offscreen post is counted only after it becomes visible', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final original = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = original);
    var views = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: Column(children: [
        const SizedBox(height: 900, width: 100),
        PostImpression(
          onVisible: () => views++,
          child: const SizedBox(height: 100, width: 100, child: Text('Postingan')),
        ),
      ])),
    )));
    await tester.pumpAndSettle();
    expect(views, 0);

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(views, greaterThan(0));
  });
}

