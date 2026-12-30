import 'dart:convert';
import 'dart:typed_data';

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final portrait = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAkAAAAQCAIAAABLKsIUAAAAE0lEQVR4nGOQLo7ChRhG5Qa9HAAU/oKBoh+LrQAAAABJRU5ErkJggg==');
  final landscape = base64Decode('iVBORw0KGgoAAAANSUhEUgAAABAAAAAJCAIAAAC0SDtlAAAAE0lEQVR4nGOQLo4iCTGMahgUGgBMGYKBjaQB8AAAAABJRU5ErkJggg==');

  final square = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAIAAADZF8uwAAAAFklEQVR4nGMUTvRlIASYCKoYVTQAigBjmwDZTqpZFgAAAABJRU5ErkJggg==');
  final tall = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAQAAABACAIAAACyWkFTAAAAGUlEQVR4nGMUTvRlgAEmBiQwyhnljHIIcQBE8QFBvvfKtgAAAABJRU5ErkJggg==');

  Future<void> showPreview(WidgetTester tester, Uint8List bytes) async {
    // The real image decoder completes asynchronously on both native and
    // Chrome. Prime the same MemoryImage cache before measuring the frame.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: SizedBox(key: ValueKey('precache')),
    )));
    await tester.runAsync(() async {
      await precacheImage(MemoryImage(bytes), tester.element(find.byKey(const ValueKey('precache'))));
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: Center(child: SizedBox(width: 320, child: PostPhotoPreview(bytes: bytes))),
    ))));
    await tester.pumpAndSettle();
  }

  Finder photoFrame() => find.descendant(
    of: find.byType(PostPhotoPreview), matching: find.byType(ClipRRect),
  );

  Finder photoImage() => find.descendant(
    of: find.byType(PostPhotoPreview), matching: find.byType(Image),
  );

  void expectNaturalFrame(WidgetTester tester, Size intrinsic, Size displayed) {
    final frame = tester.getSize(photoFrame());
    expect(frame.width, closeTo(displayed.width, 0.01));
    expect(frame.height, closeTo(displayed.height, 0.01));
    final image = tester.widget<Image>(photoImage());
    expect(image.fit, BoxFit.contain);
    expect(image.alignment, Alignment.center);
    final fitted = applyBoxFit(image.fit!, intrinsic, frame);
    expect(fitted.source, intrinsic);
    expect(fitted.destination.width, closeTo(frame.width, 0.01));
    expect(fitted.destination.height, closeTo(frame.height, 0.01));
    expect(tester.takeException(), isNull);
  }

  testWidgets('portrait photo keeps its own tall frame, no horizontal letterbox', (tester) async {
    await showPreview(tester, portrait);
    expectNaturalFrame(tester, const Size(9, 16), const Size(320, 320 * 16 / 9));
    await tester.tap(photoFrame());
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

  testWidgets('square post photo stays square', (tester) async {
    await showPreview(tester, square);
    expectNaturalFrame(tester, const Size(12, 12), const Size(320, 320));
  });

  testWidgets('landscape photo stays landscape', (tester) async {
    await showPreview(tester, landscape);
    expectNaturalFrame(tester, const Size(16, 9), const Size(320, 180));
  });

  testWidgets('very tall photo scales its entire frame down without crop', (tester) async {
    await showPreview(tester, tall);
    expectNaturalFrame(tester, const Size(4, 64), const Size(42.5, 680));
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
