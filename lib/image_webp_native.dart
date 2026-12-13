import 'dart:typed_data';
import 'package:flutter/services.dart';

Future<Uint8List?> encodeWebp(Uint8List bytes, int width, int height, int target) async {
  try {
    return await const MethodChannel('fam/image').invokeMethod<Uint8List>('webp', {
      'bytes': bytes, 'width': width, 'height': height, 'target': target,
    });
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
