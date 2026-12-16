// Browser canvas provides the WebP encoder without a server or extra package.
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';

Future<Uint8List?> _readBlob(html.Blob blob) async {
  final reader = html.FileReader();
  final completed = reader.onLoadEnd.first;
  reader.readAsArrayBuffer(blob);
  await completed.timeout(const Duration(seconds: 5));
  if (reader.error != null) return null;
  final result = reader.result;
  if (result is Uint8List) return result;
  if (result is ByteBuffer) return result.asUint8List();
  return null;
}

Future<Uint8List?> encodeWebp(Uint8List bytes, int width, int height, int target) async {
  if (bytes.isEmpty || width < 1 || height < 1 || target < 1) return null;
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes]));
  try {
    final image = html.ImageElement();
    final ready = image.onLoad.first;
    final failed = image.onError.first.then<void>((_) { throw const FormatException('Gambar tidak valid'); });
    image.src = url;
    await Future.any<void>([ready.then<void>((_) {}), failed]).timeout(const Duration(seconds: 15));
    if (image.naturalWidth == 0 || image.naturalHeight == 0) return null;
    final initialScale = math.min(1.0, math.min(width / image.naturalWidth, height / image.naturalHeight));
    final initialWidth = math.max(1, (image.naturalWidth * initialScale).round());
    final initialHeight = math.max(1, (image.naturalHeight * initialScale).round());
    final longest = math.max(initialWidth, initialHeight);
    // Aim for both the configured target and a non-increasing upload size.
    // Never enlarge the source, crop it, or downscale an already small image.
    final budget = math.min(target, bytes.length);
    final canvas = html.CanvasElement();
    Uint8List? best;
    final visited = <String>{};
    // The post-photo picker uses 1440 x 1440 limits. Keep avatar and banner
    // resolution behavior unchanged; only resize post photos adaptively.
    final factors = width == 1440 && height == 1440 ? [1.0, 0.85, 0.70, 0.60] : [1.0];
    for (final factor in factors) {
      final reduction = longest <= 720 ? 1.0 : math.max(factor, 720 / longest);
      final w = math.max(1, (initialWidth * reduction).round());
      final h = math.max(1, (initialHeight * reduction).round());
      if (!visited.add('$w x $h')) continue;
      canvas.width = w;
      canvas.height = h;
      canvas.context2D.drawImageScaled(image, 0, 0, w, h);
      // First try the full resolution. For complex photos, retry at a
      // smaller resolution before falling back to the original format.
      final qualities = factor == 1.0 ? [0.82, 0.70, 0.58, 0.46] : [0.70, 0.58, 0.46];
      for (final quality in qualities) {
        final blob = await canvas.toBlob('image/webp', quality);
        if (blob.type != 'image/webp') return best;
        if (blob.size < 12) continue;
        final output = await _readBlob(blob);
        if (output == null || output.length < 12) continue;
        if (best == null || output.length < best.length) best = output;
        if (output.length <= budget) return output;
      }
    }
    // Caller validates the MIME signature and rejects a larger candidate.
    return best;
  } catch (_) {
    return null;
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
