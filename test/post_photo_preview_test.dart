import 'dart:convert';

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==');

  testWidgets('photo preview fills a 16:9 frame and opens an uncropped viewer', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 320, child: PostPhotoPreview(bytes: bytes)),
    ))));
    final frame = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(AspectRatio));
    expect(tester.getSize(frame), const Size(320, 180));
    final preview = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(Image));
    expect(tester.widget<Image>(preview).fit, BoxFit.cover);
    await tester.tap(find.byType(PostPhotoPreview));
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    expect(viewer, findsOneWidget);
    expect(tester.widget<InteractiveViewer>(viewer).maxScale, 4);
    final fullPhoto = find.descendant(of: viewer, matching: find.byType(Image));
    expect(tester.widget<Image>(fullPhoto).fit, BoxFit.contain);
    await tester.tap(find.byTooltip('Tutup foto'));
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
  });
  testWidgets('photo retries automatically after quota mode recovers', (tester) async {
    var attempts = 0;
    Widget app(bool manual) => MaterialApp(home: Scaffold(body: PostPhoto(
      id: 'post-test', manual: manual, readToken: () { attempts++; return null; },
    )));
    await tester.pumpWidget(app(true));
    expect(find.text('Tampilkan foto'), findsOneWidget);
    expect(attempts, 0);
    await tester.tap(find.text('Tampilkan foto'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('Foto gagal dimuat. Coba lagi'), findsOneWidget);
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

}
