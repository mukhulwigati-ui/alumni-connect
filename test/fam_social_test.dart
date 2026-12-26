import 'package:alumni_connect/fam_social.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('notifications group current admin registration only, prioritize unread and date', () {
    final registration = {'id': 'reg', 'created_at': '2026-12-25T13:00:00Z'};
    final mention = {'id': 'mention', 'created_at': '2026-12-25T15:00:00Z'};
    final readReply = {'read_at': '2026-12-25T16:00:00Z', 'post_comments': {'created_at': '2026-12-25T15:45:00Z'}};
    final entries = famNotificationEntries(isAdmin: true,
      registrations: [registration], mentions: [mention], replies: [readReply]);
    expect(entries.map((x) => x.kind), [FamNotificationKind.mention, FamNotificationKind.registration, FamNotificationKind.reply]);
    expect(entries.map((x) => x.unread), [true,true,false]);
    expect(famNotificationEntries(isAdmin: false, registrations: [registration], mentions: [], replies: []), isEmpty);
  });

  test('drafts isolate both school and account, serial saves and clear', () async {
    SharedPreferences.setMockInitialValues({});
    final store = FamLocalDraftStore();
    final own = FamLocalDraftStore.keyFor('u1','s1','feed');
    final other = FamLocalDraftStore.keyFor('u2','s1','feed');
    final school = FamLocalDraftStore.keyFor('u1','s2','feed');
    final popup = FamLocalDraftStore.keyFor('u1','s1','popup');
    await store.write(own, 'first');
    await store.write(own, 'latest');
    expect(await store.read(own), 'latest');
    expect(await store.read(other), isEmpty);
    expect(await store.read(school), isEmpty);
    expect(await store.read(popup), isEmpty);
    await Future.wait([store.write(own, 'pending'), store.write(own, '')]);
    expect(await store.read(own), isEmpty);
  });

  test('promotion metadata preserves old format and ignores description spoof', () {
    const modern = '[UMKM FAM]\nKopi\nHarga: 15000\nKategori: Kuliner\nStatus: Tersedia\nKopi baik\nWhatsApp: https://wa.me/628000000000';
    const legacy = '[UMKM FAM]\nKopi\nHarga: 15000\nKeterangan lama\nKategori: Busana\nStatus: Habis';
    expect(famPromotionMetadata(modern,'Kategori',famUmkmCategories),'Kuliner');
    expect(famPromotionMetadata(modern,'Status',famUmkmStatuses),'Tersedia');
    expect(famPromotionMetadata(legacy,'Kategori',famUmkmCategories), isNull);
    expect(famPromotionMetadata(legacy,'Status',famUmkmStatuses), isNull);
  });

  testWidgets('terms is opt-in and link does not imply agreement', (tester) async {
    bool? accepted;
    var links = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async { accepted = await askFamTerms(context, () { links++; }); },
      child: const Text('Mulai'),
    )))));
    await tester.tap(find.text('Mulai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baca Ketentuan Layanan lengkap'));
    expect(links, 1);
    expect(accepted, isNull);
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(accepted, false);
    await tester.tap(find.text('Mulai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saya setuju'));
    await tester.pumpAndSettle();
    expect(accepted, true);
  });

  testWidgets('statistics render only actual values and not guessed counts', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FamProfileActivityCounts(readCounts: () async =>
      {'posts': 12,'replies': 5,'reposts': 0}))));
    await tester.pumpAndSettle();
    expect(find.text('12 Postingan', findRichText: true), findsOneWidget);
    expect(find.text('5 Balasan', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FamProfileActivityCounts(readCounts: () async => null))));
    await tester.pumpAndSettle();
    expect(find.text('0 Postingan', findRichText: true), findsNothing);
  });
}
