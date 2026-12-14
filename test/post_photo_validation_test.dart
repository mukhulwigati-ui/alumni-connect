import 'dart:convert';
import 'dart:typed_data';

import 'package:alumni_connect/post_photo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
}
