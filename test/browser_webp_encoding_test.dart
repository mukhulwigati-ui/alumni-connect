import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alumni_connect/image_webp_native.dart'
    if (dart.library.js_interop) 'package:alumni_connect/image_webp_browser.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Chrome actually encodes and decodes a WebP rather than merely checking a signature', () async {
    final source = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAkAAAAQCAIAAABLKsIUAAAAE0lEQVR4nGOQLo7ChRhG5Qa9HAAU/oKBoh+LrQAAAABJRU5ErkJggg==');
    final result = await encodeWebp(source, 1440, 1440, 200000);
    expect(result, isNotNull);
    final encoded = result!;
    expect(PostPhotoClient.mime(encoded), 'image/webp');
    final codec = await ui.instantiateImageCodec(encoded);
    final image = (await codec.getNextFrame()).image;
    expect(image.width, 9);
    expect(image.height, 16);
    image.dispose();
    codec.dispose();
  }, skip: !kIsWeb);

  test('a synthetic textured photo is compressed within the target without cropping', () async {
    // Entirely synthetic pixels: no member photo or production upload.
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final random = Random(293);
    final paint = ui.Paint();
    const width = 1440;
    const height = 1080;
    for (var y = 0; y < height; y += 8) {
      for (var x = 0; x < width; x += 8) {
        paint.color = ui.Color.fromARGB(255, random.nextInt(256), random.nextInt(256), random.nextInt(256));
        canvas.drawRect(ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 8, 8), paint);
      }
    }
    final picture = recorder.endRecording();
    final sourceImage = await picture.toImage(width, height);
    final data = await sourceImage.toByteData(format: ui.ImageByteFormat.png);
    sourceImage.dispose();
    picture.dispose();
    final Uint8List source = data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    const target = 100000;
    final result = await encodeWebp(source, 1440, 1440, target);
    expect(result, isNotNull);
    final encoded = result!;
    expect(PostPhotoClient.mime(encoded), 'image/webp');
    expect(encoded.length, lessThanOrEqualTo(target));
    final chosen = PostPhotoDraft.chooseEncoding('synthetic.png', source, encoded);
    expect(chosen.contentType, 'image/webp');
    final codec = await ui.instantiateImageCodec(encoded);
    final image = (await codec.getNextFrame()).image;
    expect(image.width, lessThanOrEqualTo(width));
    expect(image.height, lessThanOrEqualTo(height));
    expect(image.width / image.height, closeTo(width / height, 0.01));
    expect(image.width, greaterThanOrEqualTo(720));
    image.dispose();
    codec.dispose();
  }, skip: !kIsWeb);

  test('invalid input fails safely without uploading', () async {
    expect(await encodeWebp(Uint8List.fromList([0, 1, 2]), 1440, 1440, 200000), isNull);
  }, skip: !kIsWeb);
}
