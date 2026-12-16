import 'dart:convert';

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final portrait = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAkAAAAQCAIAAABLKsIUAAAAE0lEQVR4nGOQLo7ChRhG5Qa9HAAU/oKBoh+LrQAAAABJRU5ErkJggg==');
  final landscape = base64Decode('iVBORw0KGgoAAAANSUhEUgAAABAAAAAJCAIAAAC0SDtlAAAAE0lEQVR4nGOQLo4iCTGMahgUGgBMGYKBjaQB8AAAAABJRU5ErkJggg==');

  testWidgets('portrait preview preserves the entire image inside a 16:9 frame', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 320, child: PostPhotoPreview(bytes: portrait)),
    ))));
    final frame = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(AspectRatio));
    expect(tester.getSize(frame), const Size(320, 180));
    final preview = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(Image));
    final image = tester.widget<Image>(preview);
    expect(image.fit, BoxFit.contain);
    expect(image.alignment, Alignment.center);
    final background = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(Material));
    expect(tester.widget<Material>(background).color, Colors.black);
    final fitted = applyBoxFit(image.fit!, const Size(9, 16), const Size(320, 180));
    expect(fitted.source, const Size(9, 16));
    expect(fitted.destination, const Size(101.25, 180));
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
  testWidgets('landscape photo fills the 16:9 frame without cropping', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 320, child: PostPhotoPreview(bytes: landscape)),
    ))));
    final preview = find.descendant(of: find.byType(PostPhotoPreview), matching: find.byType(Image));
    final fitted = applyBoxFit(tester.widget<Image>(preview).fit!, const Size(16, 9), const Size(320, 180));
    expect(fitted.source, const Size(16, 9));
    expect(fitted.destination, const Size(320, 180));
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
