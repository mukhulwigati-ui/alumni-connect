import 'package:alumni_connect/fam_egress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final origin = Uri.parse('https://example.supabase.co');
  test('counts only SDK response body and classifies cache when visible', () async {
    final meter = FamEgressMeter()..activate('user', 'school');
    final client = FamEgressHttpClient(MockClient((request) async {
      final headers = <String,String>{};
      if (request.url.path.endsWith('/hit')) headers['cf-cache-status'] = 'HIT';
      if (request.url.path.endsWith('/miss')) headers['cf-cache-status'] = 'MISS';
      return http.Response.bytes([1,2,3,4], 200, headers: headers);
    }), origin, meter);
    try {
      expect((await client.get(origin.resolve('/rest/v1/posts'))).bodyBytes.length, 4);
      await client.get(origin.resolve('/storage/v1/object/hit'));
      await client.get(origin.resolve('/storage/v1/object/miss'));
      await client.get(origin.resolve('/storage/v1/object/unknown'));
      await client.get(origin.resolve('/rest/v1/rpc/fam_report_app_egress'));
      await client.get(Uri.parse('https://other.example/rest/v1/posts'));
      expect(meter.pending.uncached, 8);
      expect(meter.pending.cached, 4);
      expect(meter.pending.unclassified, 4);
      expect(meter.pending.total, 16);
    } finally {
      client.close();
    }
  });

  test('measurement is bounded and isolated from previous sessions', () {
    final meter = FamEgressMeter()..activate('a', 'school');
    final previous = meter.generation!;
    meter.record(previous, FamEgressKind.uncached, FamEgressMeter.maxBatchBytes + 1);
    expect(meter.pending.total, FamEgressMeter.maxBatchBytes);
    meter.record(previous, FamEgressKind.cached, 5);
    expect(meter.pending.cached, 0);
    meter.activate('b', 'school');
    expect(meter.pending.total, 0);
    meter.record(previous, FamEgressKind.uncached, 10);
    expect(meter.pending.total, 0);
    meter.record(meter.generation!, FamEgressKind.unclassified, 7);
    expect(meter.pending.total, 7);
    meter.deactivate();
    expect(meter.generation, isNull);
    expect(meter.pending.total, 0);
  });

  test('non-HIT ambiguous storage cache remains unknown', () {
    expect(FamEgressHttpClient.classify(origin.resolve('/storage/v1/obj'),
        {'cf-cache-status':'UPDATING'}), FamEgressKind.unclassified);
    expect(FamEgressHttpClient.classify(origin.resolve('/auth/v1/user'),
        {}), FamEgressKind.uncached);
  });
}
