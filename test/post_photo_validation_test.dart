import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('browser encodes a real PNG and selects WebP for upload', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var i = 0; i < 256; i++) {
      canvas.drawRect(ui.Rect.fromLTWH(i.toDouble(), 0, 1, 256),
          ui.Paint()..color = ui.Color.fromARGB(255, i, 100, 200));
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(256, 256);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final source = data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    expect(PostPhotoClient.mime(source), 'image/png');
    final encoded = await PostPhotoDraft.encoder(source, 64, 64, 200000);
    expect(encoded, isNotNull);
    final draft = PostPhotoDraft.chooseEncoding('gradient.png', source, encoded);
    expect(draft.contentType, 'image/webp');
    expect(draft.bytes.length, lessThanOrEqualTo(source.length));
    final codec = await ui.instantiateImageCodec(draft.bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 64);
    expect(frame.image.height, 64);
    frame.image.dispose();
    codec.dispose();
  }, skip: !kIsWeb);

  test('accepts supported photo signatures', () {
    for (final bytes in [
      Uint8List.fromList([255, 216, 255, 0]),
      Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      Uint8List.fromList(ascii.encode('RIFF0000WEBP')),
    ]) {
      expect(PostPhotoClient.isSupportedPhoto(bytes), isTrue);
    }
  });

  test('rejects empty, truncated and non-image responses', () {
    for (final bytes in [
      Uint8List(0),
      Uint8List.fromList([255, 216]),
      Uint8List.fromList(ascii.encode('{"error":"unavailable"}')),
      Uint8List.fromList(ascii.encode('<html>error</html>')),
    ]) {
      expect(PostPhotoClient.isSupportedPhoto(bytes), isFalse);
    }
  });

  test('enforces the size limit even for a recognized image signature', () {
    final bytes = Uint8List(PostPhotoClient.maxBytes + 1)
      ..setRange(0, 3, [255, 216, 255]);
    expect(PostPhotoClient.isSupportedPhoto(bytes), isFalse);
    expect(PostPhotoClient.isSupportedPhoto(
      Uint8List.sublistView(bytes, 0, PostPhotoClient.maxBytes),
    ), isTrue);
  });
  group('choose photo encoding without a storage regression', () {
    Uint8List jpeg(int length) => Uint8List(length)..setRange(0, 3, [255, 216, 255]);
    Uint8List webp(int length) => Uint8List(length)
      ..setRange(0, 12, ascii.encode('RIFF0000WEBP'));

    test('uses a smaller WebP candidate', () {
      final original = jpeg(100);
      final candidate = webp(60);
      final result = PostPhotoDraft.chooseEncoding('post.jpg', original, candidate);
      expect(result.bytes, same(candidate));
      expect(result.contentType, 'image/webp');
    });

    test('keeps the original when WebP would be larger', () {
      final original = jpeg(60);
      final result = PostPhotoDraft.chooseEncoding('post.jpg', original, webp(100));
      expect(result.bytes, same(original));
      expect(result.contentType, 'image/jpeg');
    });

    test('keeps an original when the conversion is missing or invalid', () {
      final original = jpeg(60);
      for (final candidate in [null, Uint8List(50), webp(PostPhotoClient.maxBytes + 1)]) {
        final result = PostPhotoDraft.chooseEncoding('post.jpg', original, candidate);
        expect(result.bytes, same(original));
        expect(result.contentType, 'image/jpeg');
      }
    });

    test('accepts a valid WebP that rescues an oversized or unsupported original', () {
      final candidate = webp(60);
      for (final original in [jpeg(PostPhotoClient.maxBytes + 1), Uint8List(50)]) {
        final result = PostPhotoDraft.chooseEncoding('post.jpg', original, candidate);
        expect(result.bytes, same(candidate));
        expect(result.contentType, 'image/webp');
      }
    });

    test('rejects an oversized original if conversion cannot rescue it', () {
      expect(() => PostPhotoDraft.chooseEncoding('post.jpg', jpeg(PostPhotoClient.maxBytes + 1), null),
        throwsFormatException);
    });
  });

}
