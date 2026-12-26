import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_pinned_profile.dart';

void main() {
  testWidgets('visible pin is shown once and excluded from profile pages', (tester) async {
    var reads = 0;
    Widget page(String id) => MaterialApp(home: Scaffold(body: FamPinnedProfile(
      pinId: id, readPin: (id) async { reads++; return {'id': id, 'body': 'Pin $id'}; },
      buildPinned: (row) => Text(row['body'] as String),
      buildActivity: (id) => Text('Exclude $id'),
    )));
    await tester.pumpWidget(page('one')); await tester.pumpAndSettle();
    expect(find.text('Disematkan'), findsOneWidget);
    expect(find.text('Pin one'), findsOneWidget);
    expect(find.text('Exclude one'), findsOneWidget);
    await tester.pumpWidget(page('one')); await tester.pumpAndSettle();
    expect(reads, 1);
    await tester.pumpWidget(page('two')); await tester.pumpAndSettle();
    expect(find.text('Pin one'), findsNothing);
    expect(find.text('Pin two'), findsOneWidget);
    expect(find.text('Exclude two'), findsOneWidget);
  });

  testWidgets('hidden pin displays neither contents nor excludes a row', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FamPinnedProfile(
      pinId: 'hidden', readPin: (_) async => null,
      buildPinned: (_) => const Text('Hidden'),
      buildActivity: (id) => Text('Exclude $id'),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Disematkan'), findsNothing);
    expect(find.text('Hidden'), findsNothing);
    expect(find.text('Exclude null'), findsOneWidget);
  });
}
