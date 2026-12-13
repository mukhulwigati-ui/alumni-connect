import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:alumni_connect/online.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:alumni_connect/alumni_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:visibility_detector/visibility_detector.dart';

const userId = '20000000-0000-4000-8000-000000000001';
const authorId = '20000000-0000-4000-8000-000000000002';
const schoolId = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
const postId = '30000000-0000-4000-8000-000000000001';
const commentId = '40000000-0000-4000-8000-000000000001';

void main() {
  final requests = <Uri>[];
  final comments = <Map<String, dynamic>>[];
  var liked = false;
  var modern = false;
  String? membershipStatus = 'approved';
  Map<String, dynamic>? membershipApplication;
  var adminAlert = false;
  var adminAlertRead = false;
  final newPhotoPosts = <Map<String, dynamic>>[];
  String? readAt;
  Completer<void>? readReceipt;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now().toUtc();
    final member = {
      'user_id': userId, 'school_id': schoolId,
      'display_name': 'Alumni uji', 'status': 'approved',
    };
    final author = {...member, 'user_id': authorId, 'display_name': 'Alumni penulis uji', 'city': 'Jepara'};
    final post = {
      'id': postId, 'school_id': schoolId, 'author_id': authorId,
      'body': 'Postingan dari skema lama', 'created_at': now.toIso8601String(),
    };
    comments.add({
      'id': commentId, 'author_id': authorId, 'post_id': postId,
      'body': 'Komentar pada notifikasi', 'created_at': now.toIso8601String(),
      'parent_id': null,
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        http.Response json(Object value, {int status = 200}) => http.Response(
          jsonEncode(value), status, request: request, headers: {'content-type': 'application/json'},
        );
        final select = request.url.queryParameters['select'] ?? '';
        switch (request.url.path) {
          case '/auth/v1/token':
            String encode(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
            final expiry = now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
            return json({
              'access_token': '${encode({'alg': 'HS256'})}.${encode({'sub': userId, 'exp': expiry})}.signature',
              'refresh_token': 'test-refresh-token',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': {'id': userId, 'aud': 'authenticated', 'email': 'alumni@example.invalid', 'created_at': now.toIso8601String()},
            });
          case '/rest/v1/schools':
            return json([{'id': schoolId, 'name': 'FAM'}]);
          case '/rest/v1/memberships':
            if (request.method == 'POST') {
              membershipApplication = jsonDecode(request.body) as Map<String, dynamic>;
              membershipStatus = 'pending';
              return http.Response('', 201, request: request);
            }
            if (!modern && select.contains('mention_handle')) {
              return json({'code': '42703', 'message': 'column memberships.mention_handle does not exist'}, status: 400);
            }
            final filter = request.url.queryParameters['user_id'];
            if (filter == 'eq.$authorId') return json(author);
            if (filter == 'eq.$userId') {
              return json([
                if (membershipStatus != null) {
                  ...member, ...?membershipApplication, 'status': membershipStatus,
                },
              ]);
            }
            if (filter?.startsWith('in.') == true) return json([author]);
            if (modern && filter == null) return json([member, author]);
            return json([member]);
          case '/rest/v1/posts':
            if (request.method == 'POST') {
              final row = {
                'id': '30000000-0000-4000-8000-00000000000${newPhotoPosts.length + 2}',
                ...jsonDecode(request.body) as Map<String, dynamic>,
                'author_id': userId,
                'created_at': now.toIso8601String(),
                'photo_attached': false,
              };
              newPhotoPosts.add(row);
              return json({'id': row['id']}, status: 201);
            }
            if (!modern && select.contains('original:original_post')) {
              return json({'code': 'PGRST200', 'message': 'Missing computed relationship'}, status: 400);
            }
            if (select.contains('post_comments(count)')) {
              return json([{
                'id': postId,
                'post_comments': [{'count': comments.length}],
                'post_likes': [{'count': liked ? 1 : 0}],
                'viewer_likes': [if (liked) {'user_id': userId}],
                'post_bookmarks': [],
              }]);
            }
            final row = modern ? {...post, 'body': 'Postingan alumni di desktop'} : post;
            final single = request.url.queryParameters['id'] == 'eq.$postId';
            if (modern && request.url.queryParameters['author_id'] != null) {
              return json(request.url.queryParameters['author_id'] == 'eq.$authorId' ? [row] : []);
            }
            return json(single ? row : [...newPhotoPosts, row]);
          case '/rest/v1/reply_notifications':
            if (request.method == 'PATCH') {
              await readReceipt?.future;
              readAt = (jsonDecode(request.body) as Map)['read_at'] as String;
              return http.Response('', 204, request: request);
            }
            return json([{'comment_id': commentId, 'read_at': readAt, 'post_comments': comments.first}]);
          case '/rest/v1/post_likes':
            liked = request.method == 'POST';
            return http.Response('', 204, request: request);
          case '/rest/v1/post_comments':
            if (request.method == 'POST') {
              comments.insert(1, {
                ...(jsonDecode(request.body) as Map<String, dynamic>),
                'id': '40000000-0000-4000-8000-000000000002',
                'author_id': userId, 'created_at': now.toIso8601String(),
              });
              return http.Response('', 204, request: request);
            }
            return json(comments);
          case '/rest/v1/rpc/fam_is_admin':
            return json(modern);
          case '/rest/v1/fam_application_notifications':
            if (request.method == 'PATCH') {
              adminAlertRead = true;
              return http.Response('', 204, request: request);
            }
            return json([
              if (adminAlert) {
                'applicant_id': '20000000-0000-4000-8000-000000000003',
                'applicant_name': 'Alumni Baru',
                'created_at': now.toIso8601String(),
                'read_at': adminAlertRead ? now.toIso8601String() : null,
              },
            ]);
          case '/rest/v1/rpc/fam_dashboard':
            return json({'approved': 2, 'pending': 0, 'posts_7d': 1});
          case '/rest/v1/alumni_events':
            return json([{
              'id': 'agenda-uji',
              'title': 'Silaturahmi uji',
              'location': 'Jepara',
              'body': 'Kegiatan alumni',
              'starts_at': now.add(const Duration(days: 7)).toIso8601String(),
            }]);
          case '/rest/v1/fam_announcements':
          case '/rest/v1/alumni_mentions':
          case '/rest/v1/rpc/fam_trending':
          case '/rest/v1/rpc/fam_post_metrics':
          case '/rest/v1/rpc/fam_record_post_views':
          case '/rest/v1/rpc/fam_pending':
          case '/rest/v1/rpc/fam_reports_pending':
            return json([]);
          case '/storage/v1/object/sign/fam-avatars':
            return json([]);
          default:
            return json({'code': 'PGRST205', 'message': 'Unexpected endpoint'}, status: 404);
        }
      }),
    );
  });

  testWidgets('password visibility starts hidden and toggles without changing the text', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Kata sandi');
    await tester.enterText(field, 'password fixture');
    expect(tester.widget<TextField>(field).obscureText, true);
    await tester.tap(find.byTooltip('Lihat kata sandi'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, false);
    expect(tester.widget<TextField>(field).controller?.text, 'password fixture');
    await tester.tap(find.byTooltip('Sembunyikan kata sandi'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, true);
  });

  testWidgets('approved user can load feed and reply inbox on the current production schema', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);

    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'alumni@example.invalid');
    await tester.enterText(find.byType(TextField).at(1), 'password fixture');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();

    expect(find.text('Postingan dari skema lama', findRichText: true), findsOneWidget);
    expect(find.text('Operasi gagal. Periksa koneksi dan izin akses.'), findsNothing);
    expect(find.byTooltip('Buat polling'), findsNothing);
    expect(requests.any((uri) => uri.path == '/rest/v1/reply_notifications'), isTrue);
    expect(requests.any((uri) => uri.path == '/rest/v1/alumni_mentions'), isFalse);
    expect(requests.any((uri) => uri.path == '/rest/v1/rpc/fam_post_metrics'), isFalse);
    await tester.tap(find.text('Alumni penulis uji'));
    await tester.pumpAndSettle();
    expect(find.text('Profil alumni'), findsOneWidget);
    expect(find.text('Jepara'), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsNothing);
    expect(find.text('Postingan dari skema lama'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['school_id'] == 'eq.$schoolId'), isTrue);
    await tester.tap(find.widgetWithText(Tab, 'Balasan'));
    await tester.pumpAndSettle();
    expect(requests.any((uri) => uri.path == '/rest/v1/post_comments' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['posts.school_id'] == 'eq.$schoolId'), isTrue);
    await tester.tap(find.text('Komentar pada notifikasi'));
    await tester.pumpAndSettle();
    expect(find.text('Detail postingan'), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup detail postingan'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlumniProfileHeader), matching: find.text('Alumni uji')), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsOneWidget);
    expect(find.byTooltip('Ganti foto profil'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Edit profil'), findsOneWidget);


    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('notification detail remains interactive and refreshes in place', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Notifikasi'));
    await tester.pumpAndSettle();
    final pendingRead = Completer<void>();
    readReceipt = pendingRead;
    addTearDown(() {
      if (!pendingRead.isCompleted) pendingRead.complete();
      readReceipt = null;
    });
    await tester.tap(find.text('Alumni penulis uji membalas percakapan Anda'));
    await tester.pumpAndSettle();

    expect(find.text('Detail postingan'), findsOneWidget);
    expect(readAt, isNull);
    final detail = find.byType(Dialog);
    final like = find.descendant(of: detail, matching: find.byTooltip('Suka'));
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(liked, isTrue);
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite)), findsOneWidget);
    pendingRead.complete();
    await tester.pumpAndSettle();
    expect(readAt, isNotNull);

    await tester.tap(find.text('Sembunyikan komentar'));
    await tester.pumpAndSettle();
    final comment = find.descendant(
      of: detail, matching: find.text('Komentar pada notifikasi', findRichText: true),
    );
    expect(comment, findsNothing);
    await tester.tap(find.text('Lihat 1 komentar'));
    await tester.pumpAndSettle();
    expect(comment, findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Balas'));
    await tester.pumpAndSettle();
    final editor = find.widgetWithText(TextField, 'Posting balasan Anda');
    await tester.enterText(editor, 'Balasan uji');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Balas'));
    await tester.pumpAndSettle();
    expect(comments.last['parent_id'], commentId);
    expect(find.text('Balasan uji', findRichText: true), findsOneWidget);
    expect(find.text('Detail postingan'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(390, 760));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup detail postingan'));
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(find.text('Alumni penulis uji membalas percakapan Anda'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop community pages keep both sidebars and show another alumni’s posts', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    addTearDown(() => modern = false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    final navigation = find.byKey(const ValueKey('community-desktop-nav'));
    final content = find.byKey(const ValueKey('community-desktop-content'));
    final discovery = find.byKey(const ValueKey('community-desktop-discovery'));
    Finder inContent(String text) => find.descendant(of: content, matching: find.text(text));
    Future<void> navigate(String label) async {
      var link = find.descendant(of: navigation, matching: find.text(label));
      if (link.evaluate().isEmpty) {
        await tester.tap(find.descendant(of: navigation, matching: find.text('Lainnya')));
        await tester.pumpAndSettle();
        link = find.text(label);
      }
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
    }
    void expectThreeColumns() {
      expect(navigation, findsOneWidget);
      expect(content, findsOneWidget);
      expect(discovery, findsOneWidget);
      expect(tester.getRect(navigation).right, lessThan(tester.getRect(content).left));
      expect(tester.getRect(content).right, lessThan(tester.getRect(discovery).left));
    }

    expectThreeColumns();
    await navigate('Alumni');
    await tester.tap(inContent('Alumni penulis uji'));
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Profil alumni'), findsOneWidget);
    expect(inContent('Postingan alumni di desktop'), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsNothing);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['school_id'] == 'eq.$schoolId' &&
        uri.queryParameters['is_repost'] == 'eq.false'), isTrue);

    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(navigation, findsNothing);
    expect(find.text('Postingan alumni di desktop'), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expectThreeColumns();

    await navigate('Pengumuman FAM');
    expectThreeColumns();
    expect(inContent('Belum ada pengumuman resmi.'), findsOneWidget);
    await navigate('Agenda alumni');
    expectThreeColumns();
    expect(inContent('Silaturahmi uji'), findsOneWidget);
    await navigate('Admin FAM');
    expectThreeColumns();
    expect(inContent('Alumni terverifikasi'), findsOneWidget);
    await tester.tap(inContent('Laporan konten'));
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Tidak ada laporan terbuka.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Statistik komunitas'), findsOneWidget);
    await navigate('Beranda');
    expectThreeColumns();
    expect(find.text('Statistik komunitas'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('membership card stays narrow and refreshes from pending to approved', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    membershipStatus = null;
    addTearDown(() { membershipStatus = 'approved'; membershipApplication = null; });
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('membership-application-card'));
    expect(tester.getSize(card).width, 480);
    expect(tester.getCenter(card).dx, closeTo(800, 1));
    final submit = find.text('Ajukan keanggotaan');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Masukkan nama lengkap.'), findsOneWidget);
    expect(membershipApplication, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Nama lengkap'), 'Alumni Baru');
    await tester.enterText(find.widgetWithText(TextFormField, 'Tahun kelulusan'), '2026');
    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(tester.getSize(card).width, lessThan(390));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(membershipApplication?['graduation_year'], 2026);
    expect(find.text('Menunggu verifikasi'), findsOneWidget);
    expect(find.text('Alumni Baru'), findsOneWidget);
    expect(find.textContaining('Status keanggotaan:'), findsNothing);

    expect(find.text('Periksa status'), findsOneWidget);
    membershipStatus = 'approved';
    await tester.tap(find.text('Periksa status'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Postingan dari skema lama', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('admin application notification opens the approval dashboard', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    adminAlert = true;
    addTearDown(() { modern = false; adminAlert = false; adminAlertRead = false; });
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Notifikasi'));
    await tester.pumpAndSettle();
    expect(find.text('Pengajuan anggota baru'), findsOneWidget);
    expect(find.textContaining('Alumni Baru'), findsOneWidget);
    await tester.tap(find.text('Pengajuan anggota baru'));
    await tester.pumpAndSettle();
    expect(adminAlertRead, isTrue);
    expect(find.text('Admin FAM'), findsOneWidget);
    expect(find.text('Pendaftaran anggota'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop and mobile publish flyers and retry R2 without duplicating posts', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    addTearDown(() { modern = false; newPhotoPosts.clear(); });
    final oldPicker = ImagePickerPlatform.instance;
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAB4AAAAUCAIAAAAVyRqTAAAAIklEQVR4nGMU8zVgoA1gopG5o0aPGj1q9KjRo0aPGk1TowGpXAC7GckZogAAAABJRU5ErkJggg==',
    );
    ImagePickerPlatform.instance = _FlyerPicker(bytes);
    addTearDown(() => ImagePickerPlatform.instance = oldPicker);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final uploads = <Uri>[];

    await http.runWithClient(() async {
      await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
      await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
      await tester.pumpAndSettle();
      final navigation = find.byKey(const ValueKey('community-desktop-nav'));
      final compose = find.descendant(of: navigation, matching: find.text('Posting'));
      await tester.ensureVisible(compose);
      await tester.tap(compose);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tambahkan foto'));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      final publish = find.descendant(of: dialog, matching: find.widgetWithText(FilledButton, 'Posting'));
      expect(find.text('flyer.png'), findsOneWidget);
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(newPhotoPosts.single['body'], 'Foto');
      expect(newPhotoPosts.single['photo_attached'], false);
      expect(find.textContaining('Postingan tersimpan.'), findsOneWidget);
      final retry = find.widgetWithText(FilledButton, 'Coba unggah lagi');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(newPhotoPosts.single['photo_attached'], true);
      expect(uploads, hasLength(2));
      expect(uploads.first, uploads.last);
      expect(find.byType(PostPhoto), findsOneWidget);

      tester.view.physicalSize = const Size(390, 760);
      await tester.pumpAndSettle();
      final inlineCaption = find.widgetWithText(TextField, 'Apa yang sedang terjadi?');
      await tester.enterText(inlineCaption, 'Flyer reuni');
      await tester.tap(find.byTooltip('Posting foto'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: dialog, matching: find.text('Flyer reuni')), findsOneWidget);
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(newPhotoPosts, hasLength(2));
      expect(newPhotoPosts.last['body'], 'Flyer reuni');
      expect(newPhotoPosts.last['photo_attached'], true);
      expect(uploads, hasLength(3));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, () => MockClient((request) async {
      if (request.method == 'GET') return http.Response.bytes(bytes, 200, request: request);
      expect(request.method, 'PUT');
      expect(request.headers['content-type'], 'image/png');
      expect(request.headers['authorization'], startsWith('Bearer '));
      expect(request.bodyBytes, bytes);
      uploads.add(request.url);
      if (uploads.length == 1) return http.Response('', 503, request: request);
      final id = request.url.pathSegments.last;
      newPhotoPosts.singleWhere((row) => row['id'] == id)['photo_attached'] = true;
      return http.Response('', 201, request: request);
    }));
  }, skip: !PostPhotoClient.enabled);

}


class _FlyerPicker extends ImagePickerPlatform {
  _FlyerPicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => _FlyerFile(bytes);
}

class _FlyerFile extends XFile {
  _FlyerFile(this.bytes) : super('flyer.png');

  final Uint8List bytes;

  @override
  String get name => 'flyer.png';

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}
