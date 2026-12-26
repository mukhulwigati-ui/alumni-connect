import 'dart:convert';
import 'package:alumni_connect/fam_auth_links.dart';
import 'package:alumni_connect/online.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TestPkceStorage extends GotrueAsyncStorage {
  final Map<String, String> values = {};
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }
  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}

void main() {
  final requests = <http.Request>[];
  const links = MethodChannel('fam/links');

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test-publishable-key',
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false, detectSessionInUri: false, localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: TestPkceStorage(),
      ),
      httpClient: MockClient((request) async {
        requests.add(request);
        final body = switch (request.url.path) {
          '/auth/v1/signup' => {'id': 'synthetic-user', 'aud': 'authenticated', 'email': 'alumni@example.invalid'},
          '/auth/v1/recover' => <String, dynamic>{},
          _ => {'msg': 'Synthetic expired link', 'code': 400},
        };
        return http.Response(jsonEncode(body),
          request.url.path == '/auth/v1/signup' || request.url.path == '/auth/v1/recover' ? 200 : 400,
          headers: {'content-type': 'application/json'}, request: request);
      }),
    );
  });

  setUp(() => requests.clear());

  testWidgets('native signup redirects confirmation to official app callback', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'alumni@example.invalid');
    await tester.enterText(find.byType(TextField).at(1), 'test-password-10');
    final signup = find.text('Buat akun baru');
    await tester.ensureVisible(signup);
    await tester.tap(signup);
    await tester.pumpAndSettle();
    final request = requests.singleWhere((r) => r.url.path == '/auth/v1/signup');
    expect(request.url.queryParameters['redirect_to'], kIsWeb ? 'https://famedia.web.id/' : famAuthCallback);
    expect(jsonDecode(request.body)['code_challenge_method'], 's256');
    expect(find.textContaining(kIsWeb ? 'Periksa email' : 'Buka email konfirmasi'), findsOneWidget);
  });

  testWidgets('native password recovery is requested in app, not by launching browser', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'alumni@example.invalid');
    final recovery = find.text('Buat / Lupa password');
    await tester.ensureVisible(recovery);
    await tester.tap(recovery);
    await tester.pumpAndSettle();
    final request = requests.singleWhere((r) => r.url.path == '/auth/v1/recover');
    expect(request.url.queryParameters['redirect_to'], famAuthCallback);
    expect(find.textContaining('Jika email terdaftar'), findsOneWidget);
  }, skip: kIsWeb);

  testWidgets('native email link is not consumed until explicit continuation', (tester) async {
    const token = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLM1234567890';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(links, (call) async =>
        call.method == 'initialLink' ? '$famAuthCallback#token_hash=$token&type=recovery' : null);
    addTearDown(() => messenger.setMockMethodCallHandler(links, null));
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    expect(find.text('Lanjutkan di aplikasi'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('Lanjutkan di aplikasi'));
    await tester.pumpAndSettle();
    final verify = requests.singleWhere((r) => r.url.path == '/auth/v1/verify');
    expect(jsonDecode(verify.body)['token_hash'], token);
    expect(jsonDecode(verify.body)['type'], 'recovery');
    expect(db.auth.currentUser, isNull);
    expect(find.textContaining('Tautan tidak dapat digunakan'), findsOneWidget);
  }, skip: kIsWeb);
}
