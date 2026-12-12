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

void main() {
  final requests = <Uri>[];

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
                'post_comments': [{'count': 1}],
                'post_likes': [{'count': 0}],
                'viewer_likes': [],
                'post_bookmarks': [],
              }]);
            }
            return json([post]);
          case '/rest/v1/reply_notifications':
            return json([]);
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

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
