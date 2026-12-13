import 'dart:async';
import 'dart:typed_data';
import 'package:alumni_connect/alumni_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes Indonesian local numbers and keeps explicit international numbers', () {
    expect(normalizeWhatsApp('0812-3456 7890'), '+6281234567890');
    expect(normalizeWhatsApp('62 812 3456 7890'), '+6281234567890');
    expect(normalizeWhatsApp('+1 (202) 555-0101'), '+12025550101');
    expect(normalizeWhatsApp('12025550101'), isNull);
    expect(normalizeWhatsApp('https://wa.me/6281234567890'), isNull);
    expect(normalizeWhatsApp('0812'), isNull);
    expect(whatsAppUri('+6281234567890')?.toString(), 'https://wa.me/6281234567890');
    expect(whatsAppUri('081234567890'), isNull);
  });

  testWidgets('profile shows gender and WhatsApp only when shared', (tester) async {
    await tester.pumpWidget(MaterialApp(home: AlumniProfilePage(
      readProfile: () async => {
        'display_name': 'Alumni uji',
        'gender': 'female',
        'whatsapp_number': '+12025550101',
      },
      avatarBuilder: (_) => const Icon(Icons.person),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Perempuan'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.textContaining('+12025550101'), findsNothing);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AlumniProfileDetails(profile: {}))));
    await tester.pumpAndSettle();
    expect(find.text('Perempuan'), findsNothing);
    expect(find.textContaining('WhatsApp'), findsNothing);
  });
  testWidgets('profile activity loads selected tabs on narrow screens', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <ProfileActivityTab>[];
    await tester.pumpWidget(MaterialApp(home: AlumniProfilePage(
      readProfile: () async => {
        'display_name': 'Alumni uji',
        'mention_handle': 'alumni23',
        'city': 'Jepara',
      },
      avatarBuilder: (_) => const CircleAvatar(radius: 48),
      activity: (_) => AlumniProfileActivity(
        tabs: ProfileActivityTab.values,
        readPage: (tab, offset) async {
          opened.add(tab);
          return [{'id': tab.name, 'body': 'Aktivitas ${tab.label}'}];
        },
        buildItem: (tab, row) => Text(row['body'] as String),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('@alumni23'), findsOneWidget);
    expect(find.text('Aktivitas Postingan'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Balasan'));
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas Balasan'), findsOneWidget);
    await tester.drag(find.byType(TabBar), const Offset(-252, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Media'));
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas Media'), findsOneWidget);
    expect(opened, [ProfileActivityTab.posts, ProfileActivityTab.replies, ProfileActivityTab.media]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile banner waits without flashing the old or default artwork', (tester) async {
    final pending = Completer<Uint8List?>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AlumniProfileHeader(
      profile: const {'display_name': 'Alumni uji'},
      avatar: const CircleAvatar(radius: 48),
      banner: AlumniBannerImage(load: () => pending.future),
    ))));
    expect(find.bySemanticsLabel('Banner default profil'), findsNothing);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Banner default profil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
