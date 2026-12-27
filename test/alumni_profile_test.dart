import 'dart:async';
import 'dart:convert';
import 'package:alumni_connect/alumni_profile.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  test('normalizes Indonesian local numbers and keeps explicit international numbers', () {
    expect(normalizeWhatsApp('0812-3456 7890'), '+6281234567890');
    expect(normalizeWhatsApp('62 812 3456 7890'), '+6281234567890');
    expect(normalizeWhatsApp('+1 (202) 555-0101'), '+12025550101');
    expect(normalizeWhatsApp('12025550101'), isNull);
    expect(normalizeWhatsApp('https://wa.me/6281234567890'), isNull);
    expect(normalizeWhatsApp('0812'), isNull);
    expect(whatsAppUri('+6281234567890')?.toString(), 'https://wa.me/6281234567890');
    expect(whatsAppUri('081234567890'), isNull);
  });

  testWidgets('profile shows gender and WhatsApp only when shared', (tester) async {
    await tester.pumpWidget(MaterialApp(home: AlumniProfilePage(
      readProfile: () async => {
        'display_name': 'Alumni uji',
        'gender': 'female',
        'whatsapp_number': '+12025550101',
      },
      avatarBuilder: (_) => const Icon(Icons.person),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Perempuan'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.textContaining('+12025550101'), findsNothing);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AlumniProfileDetails(profile: {}))));
    await tester.pumpAndSettle();
    expect(find.text('Perempuan'), findsNothing);
    expect(find.textContaining('WhatsApp'), findsNothing);
  });
  testWidgets('profile activity loads selected tabs on narrow screens', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <ProfileActivityTab>[];
    await tester.pumpWidget(MaterialApp(home: AlumniProfilePage(
      readProfile: () async => {
        'display_name': 'Alumni uji',
        'mention_handle': 'alumni23',
        'city': 'Jepara',
      },
      avatarBuilder: (_) => const CircleAvatar(radius: 48),
      activity: (_) => AlumniProfileActivity(
        tabs: ProfileActivityTab.values,
        readPage: (tab, offset) async {
          opened.add(tab);
          return [{'id': tab.name, 'body': 'Aktivitas ${tab.label}'}];
        },
        buildItem: (tab, row) => Text(row['body'] as String),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('@alumni23'), findsOneWidget);
    expect(find.text('Aktivitas Postingan'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(Tab, 'Balasan'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Balasan'));
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas Balasan'), findsOneWidget);
    await tester.drag(find.byType(TabBar), const Offset(-252, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Media'));
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas Media'), findsOneWidget);
    expect(opened, [ProfileActivityTab.posts, ProfileActivityTab.replies, ProfileActivityTab.media]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile activity opens the correct discussion for posts, replies and media', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <(String, String?)>[];
    await tester.pumpWidget(MaterialApp(home: AlumniProfilePage(
      readProfile: () async => {'display_name': 'Alumni uji'},
      avatarBuilder: (_) => const CircleAvatar(radius: 48),
      activity: (_) => AlumniProfileActivity(
        tabs: ProfileActivityTab.values,
        readPage: (tab, offset) async => [
          {'id': tab.name, if (tab == ProfileActivityTab.replies) 'post_id': 'original-post'},
        ],
        buildItem: (tab, row) => ProfileDiscussionAction(
          activity: tab,
          row: row,
          openDiscussion: (postId, commentId) async { opened.add((postId, commentId)); },
        ),
      ),
    )));
    await tester.pumpAndSettle();
    for (final tab in ProfileActivityTab.values) {
      await tester.ensureVisible(find.widgetWithText(Tab, tab.label));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, tab.label));
      await tester.pumpAndSettle();
      final button = find.text(tab == ProfileActivityTab.replies
          ? 'Lihat percakapan' : 'Lihat & tulis komentar');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(opened, [('posts', null), ('original-post', 'replies'), ('reposts', null), ('media', null)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discussion action cannot open an invalid or disabled target', (tester) async {
    var calls = 0;
    for (final (enabled, row) in [
      (false, <String, dynamic>{'id': 'post'}),
      (true, <String, dynamic>{}),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ProfileDiscussionAction(
        activity: ProfileActivityTab.posts,
        row: row,
        enabled: enabled,
        openDiscussion: (postId, commentId) async { calls++; },
      ))));
      expect(tester.widget<TextButton>(find.byWidgetPredicate((widget) => widget is TextButton)).onPressed, isNull);
      await tester.tap(find.text('Lihat & tulis komentar'));
    }
    expect(calls, 0);
  });

  testWidgets('profile banner waits without flashing the old or default artwork', (tester) async {
    final pending = Completer<Uint8List?>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlumniProfileHeader(
      profile: const {'display_name': 'Alumni uji'},
      avatar: const CircleAvatar(radius: 48),
      banner: AlumniBannerImage(load: () => pending.future),
    ))));
    expect(find.bySemanticsLabel('Banner default profil'), findsNothing);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Banner default profil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile photos do not request bytes until visible', (tester) async {
    final previousInterval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(() => VisibilityDetectorController.instance.updateInterval = previousInterval);
    await tester.binding.setSurfaceSize(const Size(320, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var reads = 0;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(
      controller: scroll,
      children: [
        const SizedBox(height: 600),
        ProfilePostPhoto(id: 'profile-post', manual: false, readToken: () { reads++; return null; }),
        const SizedBox(height: 500),
      ],
    ))));
    await tester.pumpAndSettle();
    expect(reads, 0);
    scroll.jumpTo(450);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('Foto gagal dimuat. Coba lagi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('profile photos preserve personal data saver and can retry', (tester) async {
    final previousInterval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(() => VisibilityDetectorController.instance.updateInterval = previousInterval);
    var reads = 0;
    Widget photo(bool manual) => MaterialApp(home: Scaffold(body: Center(
      child: ProfilePostPhoto(id: 'manual-photo', manual: manual, readToken: () { reads++; return null; }),
    )));
    await tester.pumpWidget(photo(true));
    await tester.pumpAndSettle();
    expect(reads, 0);
    expect(tester.widget<PostPhoto>(find.byType(PostPhoto)).manual, isTrue);
    await tester.tap(find.text('Tampilkan foto'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('Foto gagal dimuat. Coba lagi'), findsOneWidget);
    await tester.pumpWidget(photo(false));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(tester.widget<PostPhoto>(find.byType(PostPhoto)).manual, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('role badges use Admin label without changing other roles', (tester) async {
    for (final compact in [false, true]) {
      for (final (role, label) in [
        ('admin', 'Admin'),
        ('super_admin', 'Super Admin'),
        ('moderator', 'Moderator'),
      ]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
          child: FamProfileRoleBadge(role: role, compact: compact),
        ))));
        expect(find.text(label), findsOneWidget);
        expect(find.text('Admin FAM'), findsNothing);
      }
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
        child: FamProfileRoleBadge(role: 'member', compact: compact),
      ))));
      expect(find.text('Admin'), findsNothing);
      expect(find.text('Anggota FAM'), compact ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('premium profile adapts real details and keeps private email owner-only', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const profile = {
      'display_name': 'Nama Panjang Alumni yang Menjalankan Usaha dan Berkarya',
      'mention_handle': 'alumni_jepara',
      'nickname': 'Nama Panggilan',
      'profession': 'Pengusaha perdagangan dan industri kreatif bersama komunitas',
      'graduation_year': 2004,
      'cohort_number': 12,
      'city': 'Jepara',
      'gender': 'male',
      'email': 'hidden-in-row@example.invalid',
    };
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    for (final viewport in [const Size(320, 700), const Size(1100, 800)]) {
      await tester.binding.setSurfaceSize(viewport);
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: ListView(
          children: [
            AlumniProfileHeader(
              profile: profile,
              avatar: const CircleAvatar(radius: 48),
              email: 'owner-only@example.invalid',
            ),
          ],
        ))));
        await tester.pumpAndSettle();
        expect(find.text(profile['display_name'] as String), findsOneWidget);
        expect(find.text('Domisili'), findsOneWidget);
        expect(find.text('Jepara'), findsOneWidget);
        expect(find.text('Tahun kelulusan'), findsOneWidget);
        expect(find.text('Lulus 2004'), findsOneWidget);
        expect(find.text('owner-only@example.invalid'), findsNothing);
        expect(find.text('hidden-in-row@example.invalid'), findsNothing);
        expect(find.text('WhatsApp'), findsNothing);
        expect(find.text('Edit profil'), findsNothing);
        await tester.tap(find.byTooltip('Salin username'));
        await tester.pumpAndSettle();
        expect(copied, '@alumni_jepara');
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
      const AlumniProfileHeader(
        profile: profile,
        avatar: CircleAvatar(radius: 48),
        editable: true,
        email: 'owner-only@example.invalid',
      ),
    ]))));
    await tester.pumpAndSettle();
    expect(find.text('owner-only@example.invalid'), findsOneWidget);
    expect(find.text('hidden-in-row@example.invalid'), findsNothing);
  });

  testWidgets('empty profile activity uses the corresponding icon and keeps refresh available', (tester) async {
    var reads = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlumniProfileActivity(
      tabs: ProfileActivityTab.values,
      readPage: (tab, offset) async { reads++; return []; },
      buildItem: (tab, row) => const SizedBox.shrink(),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada postingan.'), findsOneWidget);
    expect(find.text('Aktivitas baru akan tampil di sini.'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Media'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada foto postingan.'), findsOneWidget);
    expect(find.byIcon(Icons.photo_library_outlined), findsNWidgets(2));
    await tester.tap(find.byTooltip('Muat ulang aktivitas'));
    await tester.pumpAndSettle();
    expect(reads, 3);
  });

  testWidgets('editable profile header is responsive in light and dark mode', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var editCount = 0;
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: ListView(
        children: [
          AlumniProfileHeader(
            profile: const {
              'display_name': 'Nama Anggota FAM yang Panjang',
              'verified_management_role': 'super_admin',
              'mention_handle': 'fam',
              'bio': 'Satu almamater. Sejuta cerita.',
              'city': 'Jepara',
            },
            avatar: const CircleAvatar(radius: 48),
            editable: true,
            showPreferences: true,
            onEdit: () => editCount++,
            onBannerEdit: () {},
            onAvatarEdit: () {},
            onPreferences: () {},
          ),
        ],
      ))));
      await tester.pumpAndSettle();
      expect(find.text('@fam'), findsOneWidget);
      expect(find.text('Super Admin'), findsOneWidget);
      expect(find.text('Edit profil'), findsOneWidget);
      await tester.tap(find.text('Edit profil'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(editCount, 2);
  });


  testWidgets('profile banner fills the width without rounded corners', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const bannerKey = ValueKey('custom-profile-banner');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
      AlumniProfileHeader(
        profile: const {'display_name': 'Alumni'},
        avatar: const CircleAvatar(radius: 48),
        banner: const ColoredBox(key: bannerKey, color: Colors.green),
        editable: true,
        onEdit: () {},
        onBannerEdit: () {},
      ),
    ]))));
    expect(tester.getSize(find.byKey(bannerKey)).height, greaterThanOrEqualTo(140));
    expect(tester.getSize(find.byKey(bannerKey)).width, 320);
    expect(tester.getTopLeft(find.byKey(bannerKey)).dx, 0);
    expect(find.ancestor(of: find.byKey(bannerKey),
        matching: find.byType(ClipRRect)), findsNothing);
    expect(find.ancestor(of: find.byKey(bannerKey),
        matching: find.byType(ClipRect)), findsWidgets);
    expect(tester.widget<Text>(find.text('Edit banner')).style?.fontSize, 11);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own and visitor avatars open full image; camera edits only own profile', (tester) async {
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAIAAADwyuo0AAAAEklEQVR4nGPUSQlggAEmBiQAABUqAORQuQ0JAAAAAElFTkSuQmCC');
    var edits = 0;
    var loads = 0;
    for (final editable in [true, false]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
        AlumniProfileHeader(
          profile: const {'display_name': 'Alumni'},
          avatar: const CircleAvatar(radius: 48),
          editable: editable,
          onAvatarEdit: () => edits++,
          loadAvatarPhoto: () async { loads++; return png; },
        ),
      ]))));
      await tester.tap(find.byTooltip('Lihat foto profil'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      final fullPhoto = tester.widget<Image>(find.descendant(
        of: find.byType(InteractiveViewer), matching: find.byType(Image)));
      expect(fullPhoto.fit, BoxFit.contain);
      expect(edits, 0);
      await tester.tap(find.byTooltip('Tutup foto profil'));
      await tester.pumpAndSettle();
      if (editable) {
        await tester.tap(find.byTooltip('Ganti foto profil'));
        await tester.pumpAndSettle();
        expect(edits, 1);
        edits = 0;
      } else {
        expect(find.byTooltip('Ganti foto profil'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    }
    expect(loads, 2);
  });

  testWidgets('photo viewer handles missing image', (tester) async {
    final pending = Completer<Uint8List?>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlumniProfileHeader(
      profile: const {'display_name': 'Alumni'},
      avatar: const CircleAvatar(radius: 48),
      loadAvatarPhoto: () => pending.future,
    ))));
    await tester.tap(find.byTooltip('Lihat foto profil'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Foto profil tidak tersedia.'), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup foto profil'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

}
