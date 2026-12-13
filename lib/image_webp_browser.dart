// Browser canvas provides the WebP encoder without a server or extra package.
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';

Future<Uint8List?> encodeWebp(Uint8List bytes, int width, int height, int target) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes]));
  try {
    final image = html.ImageElement();
    final ready = image.onLoad.first;
    final failed = image.onError.first.then<void>((_) { throw const FormatException('Gambar tidak valid'); });
    image.src = url;
    await Future.any<void>([ready.then<void>((_) {}), failed]).timeout(const Duration(seconds: 15));
    if (image.naturalWidth == 0 || image.naturalHeight == 0) return null;
    final scale = math.min(1.0, math.min(width / image.naturalWidth, height / image.naturalHeight));
    final canvas = html.CanvasElement(width: math.max(1, (image.naturalWidth * scale).round()), height: math.max(1, (image.naturalHeight * scale).round()));
    canvas.context2D.drawImageScaled(image, 0, 0, canvas.width!, canvas.height!);
    for (final quality in [0.82, 0.70, 0.58, 0.46]) {
      final blob = await canvas.toBlob('image/webp', quality);
      if (blob.type != 'image/webp') return null;
      final reader = html.FileReader();
      final loaded = reader.onLoadEnd.first;
      reader.readAsArrayBuffer(blob);
      await loaded;
      final result = reader.result;
      if (result is! ByteBuffer) return null;
      final output = result.asUint8List();
      if (output.length <= target || quality == 0.46) return output;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
