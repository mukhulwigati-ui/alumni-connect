import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_inbox_lazy_web.dart';

Widget fixture({required bool Function() current,
  required Future<void> Function() beforeLoad, required VoidCallback onRead}) =>
  MaterialApp(home: FamInboxPage(
    viewer: 'synthetic-user', isCurrent: current, beforeModuleLoad: beforeLoad,
    readThreads: (_) async { onRead(); return []; },
    readMessages: (_,__) async { onRead(); return []; },
    send: (_,__) async => false, markRead: (_,__) async {},
    report: (_,__) async {}, block: (_) async {},
    startConversation: () {}, onUnreadChanged: () {},
  ));

void main() {
  testWidgets('delayed lazy module never reads inbox after session changes', (tester) async {
    final delay = Completer<void>();
    var active = true;
    var reads = 0;
    await tester.pumpWidget(fixture(current: () => active, beforeLoad: () => delay.future,
      onRead: () => reads++));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(reads, 0);
    active = false;
    delay.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Halaman tidak tersedia.'), findsOneWidget);
    expect(reads, 0);
  });

  testWidgets('failed older module offers retry but does not reload session or read', (tester) async {
    var attempts = 0;
    var reads = 0;
    await tester.pumpWidget(fixture(current: () => true, beforeLoad: () async {
      attempts++;
      throw StateError('synthetic unavailable old chunk');
    }, onRead: () => reads++));
    await tester.pumpAndSettle();
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.textContaining('simpan draf'), findsOneWidget);
    expect(reads, 0);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(reads, 0);
  });
}
