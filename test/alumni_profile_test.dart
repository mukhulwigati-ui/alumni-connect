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
    expect(find.widgetWithText(ListTile, 'WhatsApp'), findsOneWidget);
    expect(find.text('+12025550101'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AlumniProfileDetails(profile: {}))));
    await tester.pumpAndSettle();
    expect(find.text('Jenis kelamin'), findsNothing);
    expect(find.text('WhatsApp'), findsNothing);
  });
}
