import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alumni_connect/image_webp_native.dart'
    if (dart.library.js_interop) 'package:alumni_connect/image_webp_browser.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';

// Deterministic real PNG fixture generated on the Dart side, independent of
// the renderer being benchmarked. Stored DEFLATE blocks avoid an additional
// dependency and prevent Skwasm Picture.toImage/PNG test-fixture overhead from
// obscuring the browser image encoder being measured.
Uint8List texturedPng(int width, int height) {
  final random = Random(293);
  final columns = (width + 7) ~/ 8;
  final rows = (height + 7) ~/ 8;
  final colors = List.generate(columns * rows * 3, (_) => random.nextInt(256));
  final stride = width * 3 + 1;
  final pixels = Uint8List(stride * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final color = ((y ~/ 8) * columns + x ~/ 8) * 3;
      final offset = y * stride + x * 3 + 1; // PNG filter 0 per scanline.
      pixels[offset] = colors[color];
      pixels[offset + 1] = colors[color + 1];
      pixels[offset + 2] = colors[color + 2];
    }
  }
  final zlib = BytesBuilder(copy: false)..add([0x78, 0x01]);
  var a = 1, b = 0;
  for (final pixel in pixels) {
    a = (a + pixel) % 65521;
    b = (b + a) % 65521;
  }
  for (var offset = 0; offset < pixels.length; offset += 65535) {
    final count = min(65535, pixels.length - offset);
    final last = offset + count == pixels.length;
    final inverse = count ^ 0xffff;
    zlib.add([last ? 1 : 0, count & 255, count >>> 8, inverse & 255, inverse >>> 8]);
    zlib.add(Uint8List.sublistView(pixels, offset, offset + count));
  }
  zlib.add((ByteData(4)..setUint32(0, (b << 16) | a)).buffer.asUint8List());
  final table = List.generate(256, (value) {
    var code = value;
    for (var bit = 0; bit < 8; bit++) {
      code = (code & 1) == 1 ? (code >>> 1) ^ 0xedb88320 : code >>> 1;
    }
    return code;
  });
  final png = BytesBuilder(copy: false)..add([137,80,78,71,13,10,26,10]);
  void chunk(String name, Uint8List data) {
    final type = ascii.encode(name);
    var crc = 0xffffffff;
    for (final byte in type) { crc = (crc >>> 8) ^ table[(crc ^ byte) & 255]; }
    for (final byte in data) { crc = (crc >>> 8) ^ table[(crc ^ byte) & 255]; }
    png.add((ByteData(4)..setUint32(0,data.length)).buffer.asUint8List());
    png.add(type);
    png.add(data);
    png.add((ByteData(4)..setUint32(0,crc ^ 0xffffffff)).buffer.asUint8List());
  }
  final header = ByteData(13)..setUint32(0,width)..setUint32(4,height)
    ..setUint8(8,8)..setUint8(9,2);
  chunk('IHDR',header.buffer.asUint8List());
  chunk('IDAT',zlib.takeBytes());
  chunk('IEND',Uint8List(0));
  return png.takeBytes();
}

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
    const width = 1440;
    const height = 1080;
    final source = texturedPng(width, height);
    final watch = Stopwatch()..start();
    const target = 100000;
    final result = await encodeWebp(source, 1440, 1440, target).timeout(const Duration(seconds: 20));
    // ignore: avoid_print
    print("Synthetic textured 1440x1080 encoder wall time: ${watch.elapsedMilliseconds} ms");
    expect(result, isNotNull);
    final encoded = result!;
    expect(PostPhotoClient.mime(encoded), 'image/webp');
    expect(encoded.length, lessThanOrEqualTo(target));
    final chosen = PostPhotoDraft.chooseEncoding('synthetic.png', source, encoded);
    expect(chosen.contentType, 'image/webp');
    final codec = await ui.instantiateImageCodec(encoded).timeout(const Duration(seconds: 5));
    final image = (await codec.getNextFrame().timeout(const Duration(seconds: 5))).image;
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
