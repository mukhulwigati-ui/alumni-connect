import 'package:alumni_connect/fam_emoji.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('emoji-only messages count complete Unicode graphemes, not ordinary symbols', () {
    for (final value in ['👍', '👍🏽', '❤️', '👩🏾‍💻', '👨‍👩‍👧‍👦', '🇮🇩', '1️⃣', '#️⃣', '*️⃣', '2⃣', '✈️', '☕', '🏳️‍🌈', '\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}']) {
      expect(famEmojiOnlyCount(value), 1, reason: value);
    }
    expect(famEmojiOnlyCount(' 👍🏽  🇮🇩 ❤️ '), 3);
    expect(famEmojiOnlyCount('👍👍👍👍👍👍👍👍👍👍'), 10);
    for (final value in ['', ' ', '123', '#', '*', '©', '™', '♥', '✈︎', '→', '+', '你好',
      'halo 😊', '👍 1', '1️', '🇮', '🏽', '👍\u200D', 'a️', '👍\u200Da']) {
      expect(famEmojiOnlyCount(value), 0, reason: value);
    }
    expect(famEmojiMessageFontSize(0), 14);
    expect(famEmojiMessageFontSize(1), 44);
    expect(famEmojiMessageFontSize(3), 32);
    expect(famEmojiMessageFontSize(100), 18);
  });

  test('emoji insertion preserves cursor, selection and complete graphemes', () {
    const text = 'Halo alumni';
    final value = insertFamEmoji(
      const TextEditingValue(text: text, selection: TextSelection.collapsed(offset: 5)),
      '😊', maxLength: 30,
    )!;
    expect(value.text, 'Halo 😊alumni');
    expect(value.selection.baseOffset, 'Halo 😊'.length);
    expect(value.composing, TextRange.empty);

    final reversed = insertFamEmoji(
      const TextEditingValue(text: text, selection: TextSelection(baseOffset: 11, extentOffset: 5)),
      '❤️', maxLength: 30,
    )!;
    expect(reversed.text, 'Halo ❤️');
    expect(reversed.selection.baseOffset, reversed.text.length);

    const family = '👨‍👩‍👧‍👦';
    final adjacent = insertFamEmoji(
      const TextEditingValue(text: 'a${family}b', selection: TextSelection.collapsed(offset: 2)),
      '👍', maxLength: 30,
    )!;
    expect(adjacent.text, 'a${family}👍b');
    final selected = insertFamEmoji(
      const TextEditingValue(text: 'a${family}b', selection: TextSelection(baseOffset: 2, extentOffset: 3)),
      '👍', maxLength: 30,
    )!;
    expect(selected.text, 'a👍b');

    expect(insertFamEmoji(const TextEditingValue(text: 'Halo'), '😊', maxLength: 10)?.text,
      'Halo😊');
  });

  test('emoji insertion never truncates or exceeds existing limits', () {
    const value = TextEditingValue(text: 'abcd', selection: TextSelection.collapsed(offset: 4));
    expect(insertFamEmoji(value, '👍', maxLength: 4), isNull);
    expect(insertFamEmoji(value, '❤️', maxLength: 5), isNull); // two code points
    expect(insertFamEmoji(value, '👍', maxLength: 5, limitCodeUnits: true), isNull);
    expect(insertFamEmoji(value, '👍', maxLength: 5)?.text, 'abcd👍');
    expect(insertFamEmoji(
      const TextEditingValue(text: 'abcd', selection: TextSelection(baseOffset: 2, extentOffset: 4)),
      '❤️', maxLength: 4, limitCodeUnits: true)?.text, 'ab❤️');
  });

  testWidgets('emoji chooser cancels without changing text; disabled control cannot open', (tester) async {
    final controller = TextEditingController(text: 'Draf');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    var changes = 0;
    Widget page(bool enabled) => MaterialApp(home: Scaffold(body: Column(children: [
      TextField(controller: controller, focusNode: focus),
      FamEmojiButton(controller: controller, focusNode: focus, maxLength: 4,
        enabled: enabled, onChanged: () => changes++),
    ])));
    await tester.pumpWidget(page(true));
    await tester.tap(find.byTooltip('Tambah emoji'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih emoji'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Draf');
    expect(changes, 0);

    await tester.tap(find.byTooltip('Tambah emoji'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('😊'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Draf');
    expect(changes, 0);
    expect(find.text('Maksimal 4 karakter. Kurangi teks terlebih dahulu.'), findsOneWidget);

    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(find.descendant(of: find.byType(FamEmojiButton), matching: find.byType(IconButton))).onPressed, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
