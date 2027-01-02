import 'image_webp_native.dart' if (dart.library.js_interop) 'image_webp_browser.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel, PlatformException, MissingPluginException;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class PostPhotoClient {
  static const maxBytes = 2 * 1024 * 1024;
  static final base = Uri.tryParse(const String.fromEnvironment('MEDIA_API_URL'));
  static bool get enabled {
    final uri = base;
    return uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' ||
            (uri.scheme == 'http' && ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host)));
  }

  static Uri _photoUri(String id) => id.startsWith('comment:')
      ? base!.resolve('/media/comment-photos/${id.substring(8)}')
      : id.startsWith('bulletin:')
          ? base!.resolve('/media/bulletin-photos/${id.substring(9).replaceAll(':', '/')}')
          : base!.resolve('/media/photos/$id');

  static String? mime(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) return 'image/jpeg';
    if (bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71) return 'image/png';
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') return 'image/webp';
    return null;
  }

  static bool isSupportedPhoto(Uint8List bytes) =>
      bytes.isNotEmpty && bytes.length <= maxBytes && mime(bytes) != null;

  static Future<int> put(String id, String token, Uint8List bytes, String type) async {
    final response = await http.put(
      _photoUri(id),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': type},
      body: bytes,
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      _cacheBytes -= _cache.remove(id)?.length ?? 0;
      _cacheExpiry.remove(id);
      _inflight.remove(id);
      await _diskCall('remove', {'id': id, 'token': token});
    }
    return response.statusCode;
  }

  static Future<int> putBulletin({
    required String kind, required String id, required String? previousKey,
    required String token, required PostPhotoDraft photo,
  }) async {
    final uri = base!.resolve('/media/bulletin-photos/$kind/$id')
        .replace(queryParameters: {'previous': previousKey ?? ''});
    final response = await http.put(uri, headers: {
      'Authorization': 'Bearer $token', 'Content-Type': photo.contentType,
    }, body: photo.bytes).timeout(const Duration(seconds: 25));
    return response.statusCode;
  }

  static const _disk = MethodChannel('fam/photo-cache');
  @visibleForTesting
  static bool diskCacheEnabled = true;
  static Future<Uint8List?> _diskCall(String method, [Map<String, Object>? args]) async {
    if (!diskCacheEnabled || kIsWeb || defaultTargetPlatform != TargetPlatform.android ||
        (args?['id'] as String?)?.startsWith('comment:') == true ||
        (args?['id'] as String?)?.startsWith('bulletin:') == true) return null;
    try { return await _disk.invokeMethod<Uint8List>(method, args); }
    on MissingPluginException { return null; }
    on PlatformException { return null; }
  }
  static const cacheLimit = 8 * 1024 * 1024;
  static final Map<String, Uint8List> _cache = {};
  static final Map<String, DateTime> _cacheExpiry = {};
  static const cacheTtl = Duration(minutes: 10);
  static final Map<String, Future<Uint8List>> _inflight = {};
  static String? _cacheToken;
  static int _cacheBytes = 0;
  static void clearCache() { _clearMemory(); _diskCall('clear'); }
  static void _clearMemory() { _cache.clear(); _cacheExpiry.clear(); _inflight.clear(); _cacheBytes = 0; _cacheToken = null; }

  // A share preview must never initiate a disk read, download or extend the TTL.
  static Uint8List? peek(String id, String? token) {
    if (token == null || token.isEmpty || token != _cacheToken) return null;
    final expiry = _cacheExpiry[id];
    if (expiry == null || !DateTime.now().isBefore(expiry)) return null;
    return _cache[id];
  }

  static Future<Uint8List> get(String id, String token) async {
    if (_cacheToken != token) { _clearMemory(); _cacheToken = token; }
    final cached = _cache.remove(id);
    if (cached != null) {
      final expiry = _cacheExpiry[id];
      if (expiry != null && DateTime.now().isBefore(expiry)) { _cache[id] = cached; return cached; }
      _cacheBytes -= cached.length;
      _cacheExpiry.remove(id);
    }
    final pending = _inflight[id];
    if (pending != null) return pending;
    final request = _readOrDownload(id, token);
    _inflight[id] = request;
    try {
      final bytes = await request;
      if (_cacheToken == token && identical(_inflight[id], request)) {
        _cache[id] = bytes;
        _cacheExpiry[id] = DateTime.now().add(cacheTtl);
        _cacheBytes += bytes.length;
        while (_cacheBytes > cacheLimit && _cache.isNotEmpty) {
          final oldest = _cache.keys.first;
          _cacheBytes -= _cache.remove(oldest)!.length;
          _cacheExpiry.remove(oldest);
        }
      }
      return bytes;
    } finally {
      if (identical(_inflight[id], request)) _inflight.remove(id);
    }
  }

  static Future<Uint8List> _readOrDownload(String id, String token) async {
    final stored = await _diskCall('read', {'id': id, 'token': token});
    if (stored != null && isSupportedPhoto(stored) && _cacheToken == token) return stored;
    final bytes = await _download(id, token);
    if (_cacheToken == token) await _diskCall('write', {'id': id, 'token': token, 'bytes': bytes});
    return bytes;
  }

  // Retry one transient network/gateway failure. In particular, never
  // automatically retry 401/403/404/429 or 503 (quota fail-closed).
  @visibleForTesting
  static Future<http.Response> readWithRetry(
    Future<http.Response> Function() request, {
    Future<void> Function()? pause,
  }) async {
    final wait = pause ?? () => Future<void>.delayed(const Duration(milliseconds: 750));
    try {
      final response = await request();
      if (response.statusCode != 502 && response.statusCode != 504) return response;
    } on TimeoutException {
      // A slow or interrupted connection gets exactly one more attempt.
    } on http.ClientException {
      // Browser and native HTTP clients expose transport failures this way.
    }
    await wait();
    return request();
  }

  static Future<Uint8List> _download(String id, String token) async {
    final response = await readWithRetry(() {
      // Do not retry an old session after sign out or an account change.
      if (_cacheToken != token) throw const PostPhotoReadException(401);
      return http.get(
        _photoUri(id),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
    });
    if (response.statusCode != 200) {
      throw PostPhotoReadException(response.statusCode);
    }
    if (!isSupportedPhoto(response.bodyBytes)) {
      throw const FormatException('Format atau ukuran foto tidak didukung');
    }
    return response.bodyBytes;
  }
}

class PostPhotoReadException implements Exception {
  const PostPhotoReadException(this.status);
  final int status;
  String get message => switch (status) {
    401 => 'Sesi tidak valid. Masuk kembali.',
    403 => 'Akses foto ditolak.',
    404 => 'Foto tidak tersedia.',
    429 => 'Permintaan foto terlalu banyak. Coba nanti.',
    503 => 'Layanan foto dibatasi atau tidak tersedia. Coba nanti.',
    _ => 'Foto gagal dimuat (HTTP $status). Coba lagi.',
  };
}

class PostPhotoDraft {
  const PostPhotoDraft({required this.name, required this.bytes, required this.contentType});

  final String name;
  final Uint8List bytes;
  final String contentType;

  @visibleForTesting
  static Future<Uint8List?> Function(Uint8List, int, int, int) encoder = encodeWebp;

  static Future<PostPhotoDraft?> pick({int width = 1440, int height = 1440, int targetBytes = 200000}) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: width.toDouble(),
      maxHeight: height.toDouble(),
      imageQuality: 76,
    );
    if (file == null) return null;
    if (await file.length() > 8 * 1024 * 1024) {
      throw const FormatException('Foto maksimal 2 MB.');
    }
    final bytes = await file.readAsBytes();
    final converted = await encoder(bytes, width, height, targetBytes);
    return chooseEncoding(file.name, bytes, converted);
  }

  // A valid WebP is preferred, but never increase the upload size solely to
  // change its format. Retain a supported, smaller original when appropriate.
  @visibleForTesting
  static PostPhotoDraft chooseEncoding(String name, Uint8List original, Uint8List? converted) {
    final originalType = PostPhotoClient.mime(original);
    final originalUsable = PostPhotoClient.isSupportedPhoto(original);
    if (converted != null &&
        PostPhotoClient.mime(converted) == 'image/webp' &&
        converted.length <= PostPhotoClient.maxBytes &&
        (!originalUsable || converted.length <= original.length)) {
      return PostPhotoDraft(name: name, bytes: converted, contentType: 'image/webp');
    }
    if (original.length > PostPhotoClient.maxBytes) throw const FormatException('Foto maksimal 2 MB.');
    if (originalType == null) throw const FormatException('Gunakan foto JPG, PNG, atau WebP.');
    return PostPhotoDraft(name: name, bytes: original, contentType: originalType);
  }
}

class PostPhoto extends StatefulWidget {
  const PostPhoto({super.key, required this.id, required this.readToken, this.manual = false, this.catalog = false});
  final String id;
  final String? Function() readToken;
  final bool manual;
  final bool catalog;

  @override
  State<PostPhoto> createState() => _PostPhotoState();
}

class _PostPhotoState extends State<PostPhoto> {
  Future<Uint8List>? photo;
  @override
  void initState() { super.initState(); if (!widget.manual) photo = load(); }

  Future<Uint8List> load() {
    final pending = Future<Uint8List>.sync(() {
      final token = widget.readToken();
      if (token == null) throw const FormatException('Sesi berakhir');
      return PostPhotoClient.get(widget.id, token);
    });
    // A tap may complete before FutureBuilder subscribes on the next frame.
    // Observe early errors here while keeping the original future for the UI.
    unawaited(pending.then<void>((_) {}, onError: (Object error, StackTrace stack) {}));
    return pending;
  }

  @override
  void didUpdateWidget(covariant PostPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) photo = widget.manual ? null : load();
    // Retry even if a manual attempt failed while the media service was blocked.
    // The scoped client cache avoids another download for an already loaded photo.
    else if (oldWidget.manual && !widget.manual) photo = load();
  }

  @override
  Widget build(BuildContext context) => photo == null ? OutlinedButton.icon(
    onPressed: () { final next = load(); setState(() { photo = next; }); }, icon: const Icon(Icons.image_outlined), label: const Text('Tampilkan foto')) : FutureBuilder<Uint8List>(
    future: photo,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton.icon(
          onPressed: () { final next = load(); setState(() { photo = next; }); },
          icon: const Icon(Icons.refresh),
          label: Text(snapshot.error is PostPhotoReadException
              ? (snapshot.error as PostPhotoReadException).message
              : 'Foto gagal dimuat. Coba lagi'),
        );
      }
      if (!snapshot.hasData) {
        return AspectRatio(aspectRatio: widget.catalog ? 1 : 16 / 9, child: ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow));
      }
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: PostPhotoPreview(bytes: snapshot.data!, catalog: widget.catalog),
      );
    },
  );
}

class PostPhotoPreview extends StatelessWidget {
  const PostPhotoPreview({super.key, required this.bytes, this.catalog = false});
  final Uint8List bytes;
  final bool catalog;

  Future<void> openPhoto(BuildContext context) => showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (context) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(child: Stack(children: [
        Positioned.fill(child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: Center(child: Image.memory(bytes, fit: BoxFit.contain,
            semanticLabel: 'Foto postingan utuh',
            errorBuilder: (_, error, stack) => const Text('Foto tidak dapat ditampilkan', style: TextStyle(color: Colors.white)),
          )),
        )),
        Positioned(top: 8, right: 8, child: IconButton(
          tooltip: 'Tutup foto',
          color: Colors.white,
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        )),
      ])),
    ),
  );

  @override
  Widget build(BuildContext context) => catalog ? ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: () => openPhoto(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 180, maxHeight: 380),
          child: Image.memory(bytes, width: double.infinity, fit: BoxFit.contain,
            semanticLabel: 'Foto produk. Ketuk untuk melihat utuh.',
            errorBuilder: (_, error, stack) => const Padding(
              padding: EdgeInsets.all(20), child: Text('Foto tidak dapat ditampilkan.'))),
        ),
      ),
    ),
  ) : LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.hasBoundedWidth
          ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
      // Let the decoded photo determine the layout: landscape, square and
      // portrait each keep their own proportions. Only scale down very tall
      // photos so one image cannot occupy an unbounded feed. The frame is
      // scaled along with the image, rather than adding letterboxing.
      return Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 680),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: InkWell(
                onTap: () => openPhoto(context),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: width,
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      semanticLabel: 'Foto postingan. Ketuk untuk melihat utuh.',
                      frameBuilder: (context, child, frame, synchronous) =>
                          frame == null && !synchronous
                              ? SizedBox(height: width * 9 / 16)
                              : child,
                      errorBuilder: (_, error, stack) => const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Foto tidak dapat ditampilkan'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

