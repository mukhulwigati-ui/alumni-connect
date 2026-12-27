import 'dart:async';

import 'package:alumni_connect/fam_update_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('fam/play-update');

  Future<GlobalKey<NavigatorState>> mount(WidgetTester tester, {bool dark = false}) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final key = GlobalKey<NavigatorState>();
    final observer = FamUpdateRouteObserver();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [observer],
      darkTheme: ThemeData.dark(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (_, child) => FamUpdateNotice(
        child: child!, navigatorKey: key, routeObserver: observer,
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('FAMEDIA')),
        body: const TextField(decoration: InputDecoration(labelText: 'Isi profil')),
      ),
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    return key;
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('positive Play version offers optional official update and keeps user input', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    int? available;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'availableVersion' ? available : true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    await tester.enterText(find.byType(TextField), 'Jangan hilang');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    available = 5015;
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    expect(find.text('Perbarui di Google Play'), findsOneWidget);
    await tester.tap(find.text('Perbarui di Google Play'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method).toList(), ['availableVersion', 'availableVersion', 'openUpdate']);
    expect(calls.last.arguments, 5015);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    expect(find.text('Jangan hilang'), findsOneWidget);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('dismiss is per version, stale result clears on background and resume is throttled', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var available = 5015;
    var checks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      checks++;
      return available;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti saja'));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(checks, 1);
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(checks, 2);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    available = 5016;
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    await tester.pumpAndSettle();
    expect(checks, 3);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('no update, invalid platform payload, or Play error has no notice', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final value in <Object?>[null, 0, -1, 'not a version', PlatformException(code: 'PLAY_UNAVAILABLE')]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (value is PlatformException) throw value;
        return value;
      });
      await mount(tester);
      expect(find.text('Pembaruan tersedia'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      await dispose(tester);
    }
  }, skip: kIsWeb);

  testWidgets('slow Play response does not block using app or show belated notice', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final response = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) => response.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    await tester.enterText(find.byType(TextField), 'Tetap berfungsi');
    expect(find.text('Tetap berfungsi'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    response.complete(5015);
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('Play confirms a delayed positive before the deadline', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return 5015;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti saja'));
    await tester.pumpAndSettle();
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('unsupported platforms never call Play or show an update', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final messenger = tester.binding.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        return 5015;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await mount(tester);
      expect(calls, 0);
      expect(find.text('Pembaruan tersedia'), findsNothing);
      await dispose(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Play recheck rejecting update tap hides notice and no fallback', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'availableVersion' ? 5015 : false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    await tester.tap(find.text('Perbarui di Google Play'));
    await tester.pumpAndSettle();
    expect(calls, ['availableVersion', 'openUpdate']);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await dispose(tester);
  }, skip: kIsWeb);
  testWidgets('existing modal is not covered; a fresh Play check after close shows one dialog', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    int? available;
    var checks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      checks++;
      return available;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final key = await mount(tester);
    unawaited(key.currentState!.push(DialogRoute<void>(
      context: key.currentContext!,
      builder: (_) => const AlertDialog(title: Text('Dialog lain')),
    )));
    await tester.pumpAndSettle();
    available = 5015;
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Dialog lain'), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(checks, 3);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('typing defers pop-up until focus clears and availability is refreshed', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    int? available;
    var checks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      checks++;
      return available;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    await tester.enterText(find.byType(TextField), 'Sedang mengetik');
    available = 5015;
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    expect(find.text('Sedang mengetik'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(checks, 3);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti saja'));
    await tester.pumpAndSettle();
    expect(find.text('Sedang mengetik'), findsOneWidget);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('programmatic navigation removes only update route and does not repeat', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => 5015);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final key = await mount(tester);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    unawaited(key.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Halaman baru')),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Halaman baru'), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('FAMEDIA'), findsOneWidget);
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pembaruan tersedia'), findsNothing);
    await dispose(tester);
  }, skip: kIsWeb);

  testWidgets('small dark-theme pop-up is dismissible with Back and never forces update', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 5015;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, dark: true);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Nanti saja'), findsOneWidget);
    expect(find.text('Perbarui di Google Play'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(calls, ['availableVersion']);
    await dispose(tester);
  }, skip: kIsWeb);

}
