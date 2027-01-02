// Browser canvas provides the WebP encoder without a server or extra package.
import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'dart:math' as math;
import 'dart:typed_data';

Future<Uint8List?> _readBlob(web.Blob blob) async {
  final result = await blob.arrayBuffer().toDart.timeout(const Duration(seconds: 5));
  return result.toDart.asUint8List();
}

Future<web.Blob?> _encodeBlob(web.HTMLCanvasElement canvas, double quality) async {
  final completed = Completer<web.Blob?>();
  canvas.toBlob(((web.Blob? result) {
    if (!completed.isCompleted) completed.complete(result);
  }).toJS, 'image/webp', quality.toJS);
  return completed.future.timeout(const Duration(seconds: 10));
}

Future<void> _loadImage(web.HTMLImageElement image, String source) async {
  final ready = Completer<void>();
  final JSFunction onLoad = ((web.Event _) {
    if (!ready.isCompleted) ready.complete();
  }).toJS;
  final JSFunction onError = ((web.Event _) {
    if (!ready.isCompleted) ready.completeError(const FormatException('Gambar tidak valid'));
  }).toJS;
  image.addEventListener('load', onLoad);
  image.addEventListener('error', onError);
  try {
    image.src = source;
    await ready.future.timeout(const Duration(seconds: 15));
  } finally {
    image.removeEventListener('load', onLoad);
    image.removeEventListener('error', onError);
  }
}

Future<Uint8List?> encodeWebp(Uint8List bytes, int width, int height, int target) async {
  if (bytes.isEmpty || width < 1 || height < 1 || target < 1) return null;
  final url = web.URL.createObjectURL(web.Blob(<JSAny>[bytes.toJS].toJS));
  try {
    final image = web.HTMLImageElement();
    await _loadImage(image, url);
    if (image.naturalWidth == 0 || image.naturalHeight == 0) return null;
    final initialScale = math.min(1.0, math.min(width / image.naturalWidth, height / image.naturalHeight));
    final initialWidth = math.max(1, (image.naturalWidth * initialScale).round());
    final initialHeight = math.max(1, (image.naturalHeight * initialScale).round());
    final longest = math.max(initialWidth, initialHeight);
    // Aim for both the configured target and a non-increasing upload size.
    // Never enlarge the source, crop it, or downscale an already small image.
    final budget = math.min(target, bytes.length);
    final canvas = web.HTMLCanvasElement();
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (context == null) return null;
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
      context.drawImage(image, 0, 0, w, h);
      // First try the full resolution. For complex photos, retry at a
      // smaller resolution before falling back to the original format.
      final qualities = factor == 1.0 ? [0.82, 0.70, 0.58, 0.46] : [0.70, 0.58, 0.46];
      for (final quality in qualities) {
        final blob = await _encodeBlob(canvas, quality);
        if (blob == null) continue;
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
    web.URL.revokeObjectURL(url);
  }
}
