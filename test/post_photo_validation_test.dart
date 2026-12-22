import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('photo reads retry once on a timeout or transient gateway error', () async {
    for (final first in [502, 504, null]) {
      var calls = 0;
      final result = await PostPhotoClient.readWithRetry(() async {
        if (++calls == 1) {
          if (first == null) throw TimeoutException('network');
          return http.Response('', first);
        }
        return http.Response('photo', 200);
      }, pause: () async {});
      expect(result.statusCode, 200);
      expect(calls, 2);
    }
  });

  test('photo reads never auto-retry access, missing-photo or quota errors', () async {
    for (final status in [401, 403, 404, 429, 503]) {
      var calls = 0;
      final result = await PostPhotoClient.readWithRetry(() async {
        calls++;
        return http.Response('', status);
      }, pause: () async {});
      expect(result.statusCode, status);
      expect(calls, 1);
    }
  });

  test('photo transport failure stops after one retry', () async {
    var calls = 0;
    await expectLater(PostPhotoClient.readWithRetry(() async {
      calls++;
      throw http.ClientException('offline');
    }, pause: () async {}), throwsA(isA<http.ClientException>()));
    expect(calls, 2);
  });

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

