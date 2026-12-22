import 'package:alumni_connect/fam_password.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('requires matching passwords before the authenticated change', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<bool>(context: context, builder: (_) => FamPasswordDialog(
        changePassword: (value) async { changed = value; },
      )),
      child: const Text('Buka dialog'),
    )))));
    await tester.tap(find.text('Buka dialog'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Long-enough-password!');
    await tester.enterText(fields.at(1), 'Different-password!');
    await tester.tap(find.text('Simpan password'));
    await tester.pump();
    expect(find.text('Password tidak sama.'), findsOneWidget);
    expect(changed, isNull);
    await tester.enterText(fields.at(1), 'Long-enough-password!');
    await tester.tap(find.text('Simpan password'));
    await tester.pumpAndSettle();
    expect(changed, 'Long-enough-password!');
  });

  testWidgets('rejects short password and does not submit', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FamPasswordDialog(
      changePassword: (_) async { calls++; },
    ))));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'short');
    await tester.enterText(fields.at(1), 'short');
    await tester.tap(find.text('Simpan password'));
    await tester.pump();
    expect(find.text('Minimal 10 karakter.'), findsOneWidget);
    expect(calls, 0);
  });
}
