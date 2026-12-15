import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Advisory HTTP body telemetry only, never a provider billing counter.
/// Realtime, native image loaders, direct SQL, old clients, and protocol
/// overhead are not measured. A missing cache header remains unclassified.
enum FamEgressKind { uncached, cached, unclassified }

class FamEgressBytes {
  const FamEgressBytes({this.uncached = 0, this.cached = 0, this.unclassified = 0});
  final int uncached, cached, unclassified;
  int get total => uncached + cached + unclassified;
}

class FamEgressMeter {
  static const maxBatchBytes = 256000000;
  static const reportInterval = Duration(minutes: 15);
  final _clock = Stopwatch()..start();
  String? _user, _school;
  int _generation = 0;
  int? _lastAttemptMs;
  bool _sending = false, _unsupported = false;
  FamEgressBytes _pending = const FamEgressBytes();

  FamEgressBytes get pending => _pending;
  int? get generation => _user == null ? null : _generation;

  void activate(String user, String school) {
    if (_user == user && _school == school) return;
    deactivate();
    _user = user;
    _school = school;
  }

  void deactivate() {
    _generation++;
    _user = null;
    _school = null;
    _pending = const FamEgressBytes();
    _lastAttemptMs = null;
    _sending = false;
    _unsupported = false;
  }

  void record(int generation, FamEgressKind kind, int length) {
    if (_user == null || generation != _generation || length <= 0) return;
    final room = maxBatchBytes - _pending.total;
    if (room <= 0) return;
    final n = math.min(room, length);
    _pending = FamEgressBytes(
      uncached: _pending.uncached + (kind == FamEgressKind.uncached ? n : 0),
      cached: _pending.cached + (kind == FamEgressKind.cached ? n : 0),
      unclassified: _pending.unclassified + (kind == FamEgressKind.unclassified ? n : 0),
    );
  }

  /// Piggyback on the existing active-session timer. No request when empty,
  /// once per 15 minutes at most, no new background service or device ID.
  Future<void> flush(SupabaseClient db) async {
    final user = _user;
    final school = _school;
    if (user == null || school == null || db.auth.currentUser?.id != user ||
        _sending || _unsupported || _pending.total == 0) return;
    final tick = _clock.elapsedMilliseconds;
    final last = _lastAttemptMs;
    if (last != null && tick - last < reportInterval.inMilliseconds) return;
    _lastAttemptMs = tick;
    _sending = true;
    final gen = _generation;
    final batch = _pending;
    _pending = const FamEgressBytes();
    try {
      final accepted = await db.rpc('fam_report_app_egress', params: {
        'sid': school,
        'uncached': batch.uncached,
        'cached': batch.cached,
        'unclassified': batch.unclassified,
      });
      // A known rate-limit rejection may be retried in a future batch.
      // Ambiguous network errors are not retried, avoiding double counting.
      if (accepted == false && generation == gen) {
        record(gen, FamEgressKind.uncached, batch.uncached);
        record(gen, FamEgressKind.cached, batch.cached);
        record(gen, FamEgressKind.unclassified, batch.unclassified);
      }
    } on PostgrestException catch (e) {
      if (generation == gen && (e.code == 'PGRST202' || e.code == '42501')) {
        _unsupported = true;
      }
    } catch (_) {
      // Telemetry must never interrupt the member's normal interaction.
    } finally {
      if (generation == gen) _sending = false;
    }
  }
}

final famEgressMeter = FamEgressMeter();

class FamEgressHttpClient extends http.BaseClient {
  FamEgressHttpClient(this._inner, this.origin, this.meter);
  final http.Client _inner;
  final Uri origin;
  final FamEgressMeter meter;

  static FamEgressKind classify(Uri uri, Map<String, String> headers) {
    if (!uri.path.startsWith('/storage/v1/')) return FamEgressKind.uncached;
    final cache = headers['cf-cache-status']?.trim().toUpperCase();
    return switch (cache) {
      'HIT' => FamEgressKind.cached,
      'MISS' || 'BYPASS' || 'DYNAMIC' || 'EXPIRED' => FamEgressKind.uncached,
      _ => FamEgressKind.unclassified,
    };
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final gen = meter.generation;
    final response = await _inner.send(request);
    if (gen == null || request.url.origin != origin.origin ||
        request.url.path == '/rest/v1/rpc/fam_report_app_egress' ||
        (response.request != null && response.request!.url.origin != origin.origin)) {
      return response;
    }
    final kind = classify(request.url, response.headers);
    // Count chunks as they are consumed; no new buffering, no body inspection.
    return http.StreamedResponse(response.stream.map((chunk) {
      meter.record(gen, kind, chunk.length);
      return chunk;
    }), response.statusCode, contentLength: response.contentLength,
      request: response.request, headers: response.headers,
      isRedirect: response.isRedirect, persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase);
  }

  @override
  void close() { _inner.close(); super.close(); }
}
