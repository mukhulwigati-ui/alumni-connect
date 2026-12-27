import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_inbox.dart';

void main() {
  for (final width in [320.0, 1100.0]) {
    testWidgets('Messenger-style text room fits narrow and wide themes at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var reads = 0;
      var preferences = 0;
      var blocks = 0;
      final photoRequests = <List<String>>[];
      final scheme = ColorScheme.fromSeed(seedColor: Colors.green, brightness: width < 500 ? Brightness.light : Brightness.dark);
      final rows = <Map<String,dynamic>>[
        {'id':3,'sender_id':'me','body':'Pesan keluar terakhir','created_at':'2020-01-02T09:05:00'},
        {'id':2,'sender_id':'me','body':'Pesan keluar sebelumnya','created_at':'2020-01-02T09:04:00'},
        {'id':1,'sender_id':'peer','body':'Pesan masuk satu','created_at':'2020-01-01T08:03:00'},
      ];
      const name = 'Alumni Nama Panjang Untuk Percakapan';
      await tester.pumpWidget(MaterialApp(theme: ThemeData(colorScheme:scheme), home: FamInboxPage(
        viewer:'me',isCurrent:()=>true,initialPeer: const FamInboxPeer('peer',name),
        readThreads: (_) async => [],
        readMessages: (_,__) async { reads++; return rows; },
        readAvatarUrls: (ids) async { photoRequests.add(ids); return {'peer':'https://example.invalid/avatar', 'other':'https://example.invalid/other'}; },
        send: (_,__) async => true, markRead: (_,__) async {},
        report: (_,__) async {}, block: (_) async { blocks++; },
        startConversation: () {}, onUnreadChanged: () {},
        managePreferences: () async { preferences++; },
      )));
      await tester.pumpAndSettle();
      expect(find.text(name), findsNWidgets(2));
      expect(photoRequests, [['peer']]);
      expect(find.byKey(const ValueKey('inbox-avatar-peer-19')), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox-avatar-peer-15')), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox-avatar-other-15')), findsNothing);
      expect(find.text('Pesan pribadi'), findsOneWidget);
      expect(find.text('2 Jan 2020'), findsOneWidget);
      expect(find.text('1 Jan 2020'), findsOneWidget);
      expect(find.text('09:05'), findsOneWidget);
      expect(find.text('09:04'), findsNothing);
      expect(tester.widget<Text>(find.text('Pesan keluar terakhir')).style!.color, Colors.white);
      expect(tester.widget<Text>(find.text('Pesan masuk satu')).style!.color, scheme.onSurface);
      expect(find.byKey(const ValueKey('inbox-message-editor')), findsOneWidget);
      expect(find.byIcon(Icons.attach_file), findsNothing);
      expect(find.byIcon(Icons.video_call), findsNothing);
      expect(find.byIcon(Icons.outlined_flag), findsNothing);
      await tester.longPress(find.text('Pesan masuk satu'));
      await tester.pumpAndSettle();
      expect(find.text('Laporkan pesan'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Opsi percakapan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Muat ulang pesan'));
      await tester.pumpAndSettle();
      expect(reads,2);
      await tester.tap(find.byTooltip('Opsi percakapan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kelola blokir dan mute'));
      await tester.pumpAndSettle();
      expect(preferences,1);
      await tester.tap(find.byTooltip('Opsi percakapan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blokir alumni'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(blocks,0);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('standalone emoji is bubble-free, mixed text retains bubble at 320px ($brightness)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scheme = ColorScheme.fromSeed(seedColor: Colors.green, brightness: brightness);
      const rows = <Map<String,dynamic>>[
        {'id':4,'sender_id':'me','body':'👍🏽','created_at':'2020-01-02T09:08:00'},
        {'id':3,'sender_id':'peer','body':'🇮🇩 ❤️','created_at':'2020-01-02T09:07:00'},
        {'id':2,'sender_id':'me','body':'Halo 😊','created_at':'2020-01-02T09:06:00'},
        {'id':1,'sender_id':'peer','body':'123','created_at':'2020-01-02T09:05:00'},
      ];
      await tester.pumpWidget(MaterialApp(theme: ThemeData(colorScheme: scheme), home: FamInboxPage(
        viewer:'me', isCurrent:()=>true, initialPeer: const FamInboxPeer('peer','Alumni'),
        readThreads: (_) async => [], readMessages: (_,__) async => rows,
        send: (_,__) async => true, markRead: (_,__) async {}, report: (_,__) async {},
        block: (_) async {}, startConversation: () {}, onUnreadChanged: () {},
      )));
      await tester.pumpAndSettle();
      Container bubble(int id) => tester.widget<Container>(find.byKey(ValueKey('inbox-bubble-$id')));
      expect(bubble(4).decoration, isNull);
      expect(bubble(3).decoration, isNull);
      expect((bubble(2).decoration as BoxDecoration).color, const Color(0xFF087A66));
      expect((bubble(1).decoration as BoxDecoration).color, isNotNull);
      expect(tester.widget<Text>(find.text('👍🏽')).style!.fontSize, 44);
      expect(tester.widget<Text>(find.text('🇮🇩 ❤️')).style!.fontSize, 36);
      expect(tester.widget<Text>(find.text('Halo 😊')).style!.fontSize, 14);
      expect(tester.widget<Text>(find.text('👍🏽')).style!.color, scheme.onSurface);
      expect(find.text('09:08'), findsOneWidget);
      expect(find.text('09:07'), findsOneWidget);
      expect(tester.getCenter(find.byKey(const ValueKey('inbox-bubble-4'))).dx,
        greaterThan(tester.getCenter(find.byKey(const ValueKey('inbox-bubble-3'))).dx));
      await tester.longPress(find.text('🇮🇩 ❤️'));
      await tester.pumpAndSettle();
      expect(find.text('Laporkan pesan'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('narrow room remains accessible with 200 percent text scaling', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
      child: child!,
    ), home: FamInboxPage(
      viewer:'me',isCurrent:()=>true,initialPeer: const FamInboxPeer('peer','Nama Alumni Sangat Panjang'),
      readThreads: (_) async => [], readMessages: (_,__) async => [],
      send: (_,__) async => true, markRead: (_,__) async {}, report: (_,__) async {},
      block: (_) async {}, startConversation: () {}, onUnreadChanged: () {},
    )));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Nama Alumni Sangat Panjang'), findsOneWidget);
    expect(find.byTooltip('Opsi percakapan'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox-message-editor')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
