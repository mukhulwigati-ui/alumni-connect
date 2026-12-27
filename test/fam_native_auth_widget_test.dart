import 'dart:convert';
import 'dart:async';
import 'package:alumni_connect/fam_auth_links.dart';
import 'package:alumni_connect/main.dart';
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
        final limited = request.url.path == '/auth/v1/resend' &&
            (jsonDecode(request.body) as Map)['email'] == 'limited@example.invalid';
        final body = switch (request.url.path) {
          '/auth/v1/signup' => {'id': 'synthetic-user', 'aud': 'authenticated', 'email': 'alumni@example.invalid'},
          '/auth/v1/recover' => <String, dynamic>{},
          '/auth/v1/resend' => limited
              ? {'msg': 'For security purposes, wait', 'error_code': 'over_email_send_rate_limit'}
              : <String, dynamic>{},
          _ => {'msg': 'Synthetic expired link', 'code': 400},
        };
        return http.Response(jsonEncode(body), limited ? 429 :
          const ['/auth/v1/signup', '/auth/v1/recover', '/auth/v1/resend'].contains(request.url.path) ? 200 : 400,
          headers: {'content-type': 'application/json'}, request: request);
      }),
    );
  });

  setUp(() => requests.clear());

  testWidgets('real app entry point shows Play-confirmed optional update on login page', (tester) async {
    const updateChannel = MethodChannel('fam/play-update');
    final messenger = tester.binding.defaultBinaryMessenger;
    final availability = Completer<Object?>();
    messenger.setMockMethodCallHandler(updateChannel, (call) async =>
        call.method == 'availableVersion' ? availability.future : false);
    addTearDown(() => messenger.setMockMethodCallHandler(updateChannel, null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(AlumniConnectApp(prefs: prefs));
    await tester.pumpAndSettle();
    final email = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Email');
    await tester.enterText(email, 'still-here@example.invalid');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    availability.complete(5015);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti saja'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    expect(find.text('still-here@example.invalid'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }, skip: kIsWeb);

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
    expect(find.textContaining('Periksa Kotak Masuk, Spam dan Promosi'), findsOneWidget);
    final resend = find.text('Kirim ulang link aktivasi');
    await tester.ensureVisible(resend);
    await tester.pumpAndSettle();
    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(find.textContaining('Tunggu minimal 60 detik'), findsOneWidget);
    expect(requests.where((r) => r.url.path == '/auth/v1/resend'), isEmpty);
  });

  testWidgets('resend activation needs only email and handles rate limits', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    final emailField = find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Email');
    final resend = find.text('Kirim ulang link aktivasi');

    Future<void> tapResend() async {
      await tester.ensureVisible(resend);
      await tester.pumpAndSettle();
      await tester.tap(resend);
      await tester.pumpAndSettle();
    }

    await tester.enterText(emailField, 'resend@example.invalid');
    await tapResend();
    final sent = requests.singleWhere((r) => r.url.path == '/auth/v1/resend');
    expect(sent.url.queryParameters['redirect_to'], kIsWeb ? 'https://famedia.web.id/' : famAuthCallback);
    final body = jsonDecode(sent.body) as Map;
    expect(body['email'], 'resend@example.invalid');
    expect(body['type'], 'signup');
    expect(body.containsKey('password'), isFalse);
    expect(find.textContaining('Periksa Kotak Masuk, Spam dan Promosi'), findsOneWidget);
    expect(Supabase.instance.client.auth.currentSession, isNull);
    await tapResend();
    expect(find.textContaining('Tunggu minimal 60 detik'), findsOneWidget);
    expect(requests.where((r) => r.url.path == '/auth/v1/resend').length, 1);
    await tester.enterText(emailField, 'limited@example.invalid');
    await tapResend();
    expect(find.textContaining('Permintaan email dibatasi sementara'), findsOneWidget);
    expect(requests.where((r) => r.url.path == '/auth/v1/resend').length, 2);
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
