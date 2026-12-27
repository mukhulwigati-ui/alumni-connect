import 'dart:convert';
import 'package:alumni_connect/fam_social.dart';
import 'package:alumni_connect/post_photo.dart';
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

  test('promotion card parses structured metadata, legacy and only final safe contact', () {
    const body = '[UMKM FAM]\nKopi alumni\nHarga: Rp25.000\nKategori: Kuliner\nStatus: Tersedia\nKopi segar\nWhatsApp: https://wa.me/628111111111';
    final info = FamPromotionInfo.parse(body)!;
    expect(info.name, 'Kopi alumni');
    expect(info.price, 'Rp25.000');
    expect(info.category, 'Kuliner');
    expect(info.status, 'Tersedia');
    expect(info.description, 'Kopi segar');
    expect(info.contactUri.toString(), 'https://wa.me/628111111111');
    final legacy = FamPromotionInfo.parse('[UMKM FAM]\nJasa\nHarga: Negosiasi\nStatus: Habis\nWhatsApp: https://example.invalid')!;
    expect(legacy.price, 'Negosiasi');
    expect(legacy.category, isNull);
    expect(legacy.status, isNull);
    expect(legacy.contactUri, isNull);
    expect(legacy.description, contains('Status: Habis'));
    expect(FamPromotionInfo.parse('[UMKM FAM] catatan lama'), isNull);
    expect(FamPromotionInfo.parse('Postingan biasa'), isNull);
    final spoof = FamPromotionInfo.parse('[UMKM FAM]\nBuku\nHarga: 20000\nWhatsApp: https://wa.me/628000000000\nDeskripsi\nWhatsApp: https://wa.me/628111111111')!;
    expect(spoof.contactUri.toString(), 'https://wa.me/628111111111');
    expect(spoof.description, contains('Deskripsi'));
  });

  testWidgets('promotion card has compact independent product, price, badges and contact in both themes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final info = FamPromotionInfo.parse('[UMKM FAM]\nKopi alumni\nHarga: Rp25.000\nKategori: Kuliner\nStatus: Habis\nDeskripsi produk\nWhatsApp: https://wa.me/628111111111')!;
    var contacts = 0;
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: Center(
        child: SizedBox(width: 215, child: ListView(children: [
          FamPromotionCard(info: info,
            photo: const SizedBox(height: 120, child: ColoredBox(color: Colors.green)),
            contact: OutlinedButton(onPressed: () => contacts++, child: const Text('Hubungi via WhatsApp'))),
        ])),
      ))));
      await tester.pumpAndSettle();
      expect(find.text('UMKM ALUMNI'), findsOneWidget);
      expect(find.text('Kopi alumni'), findsOneWidget);
      expect(find.byKey(const ValueKey('fam-promotion-price')), findsOneWidget);
      expect(find.text('Rp25.000'), findsOneWidget);
      expect(find.text('Kuliner'), findsOneWidget);
      expect(find.text('Habis'), findsOneWidget);
      expect(find.text('Deskripsi produk'), findsOneWidget);
      expect(find.textContaining('wa.me'), findsNothing);
      await tester.tap(find.text('Hubungi via WhatsApp'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(contacts, 2);
  });

  testWidgets('portrait product photo preserves full image and opens existing viewer', (tester) async {
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAAECAIAAAArjXluAAAAFElEQVR4nGNUj/JhYGBgYmBgwKAAFTkA1c9aBmoAAAAASUVORK5CYII=');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 240, child: PostPhotoPreview(bytes: bytes, catalog: true)),
    ))));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    expect(find.byType(AspectRatio), findsNothing);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup foto'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
