import 'dart:convert';

import 'package:alumni_connect/online.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
  String? readAt;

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
            if (select.contains('mention_handle')) {
              return json({'code': '42703', 'message': 'column memberships.mention_handle does not exist'}, status: 400);
            }
            final filter = request.url.queryParameters['user_id'];
            if (filter == 'eq.$authorId') return json(author);
            if (filter?.startsWith('in.') == true) return json([author]);
            return json([member]);
          case '/rest/v1/posts':
            if (select.contains('original:original_post')) {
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
            return json(request.url.queryParameters['id'] == 'eq.$postId' ? post : [post]);
          case '/rest/v1/reply_notifications':
            if (request.method == 'PATCH') {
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
            return json(false);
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
    expect(find.text('Alumni uji'), findsOneWidget);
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
    await tester.tap(find.text('Alumni penulis uji membalas percakapan Anda'));
    await tester.pumpAndSettle();

    expect(find.text('Detail postingan'), findsOneWidget);
    expect(readAt, isNotNull);
    final detail = find.byType(Dialog);
    final like = find.descendant(of: detail, matching: find.byTooltip('Suka'));
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(liked, isTrue);
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite)), findsOneWidget);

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

}
