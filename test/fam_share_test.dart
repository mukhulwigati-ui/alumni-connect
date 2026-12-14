import 'package:alumni_connect/fam_share.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '30000000-0000-0000-0000-000000000001';

  testWidgets('share menu copies only the private member link and offers relevant services', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final link = Uri.parse('https://famedia.web.id/?post=$id');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: FamShareButton(link: link, isPublic: false),
    ))));
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin tautan'));
    await tester.pumpAndSettle();
    expect(copied, [link.toString()]);
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bagikan lewat…'));
    await tester.pumpAndSettle();
    for (final name in ['WhatsApp', 'Telegram', 'Facebook', 'X', 'Aplikasi lain']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('Isi dan foto hanya dapat dibuka oleh anggota FAM yang disetujui.'), findsOneWidget);
  });
}
