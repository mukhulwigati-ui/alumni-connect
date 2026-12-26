import 'dart:async';

import 'package:alumni_connect/fam_update_notice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('fam/play-update');

  Future<void> mount(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => FamUpdateNotice(child: child!),
      home: Scaffold(
        appBar: AppBar(title: const Text('FAMEDIA')),
        body: const TextField(decoration: InputDecoration(labelText: 'Isi profil')),
      ),
    ));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('positive Play version offers optional official update and keeps user input', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'availableVersion' ? 5015 : true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await mount(tester);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    expect(find.text('Perbarui di Google Play'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Jangan hilang');
    await tester.tap(find.text('Perbarui di Google Play'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method).toList(), ['availableVersion', 'openUpdate']);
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
}
