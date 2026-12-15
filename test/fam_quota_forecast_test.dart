import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_quota_forecast.dart';

void main() {
  final now = DateTime.utc(2026, 12, 16, 12);
  Map<String, dynamic> metric({String id = 'worker_requests', String cadence = 'day', num used = 45000, num limit = 80000, bool stale = false,
    String checked = '2026-12-16T12:00:00Z', String reset = '2026-12-17T00:00:00Z'}) =>
      {'id': id, 'cadence': cadence, 'used': used, 'limit': limit, 'stale': stale, 'checked_at': checked, 'reset_at': reset};
  test('daily projection estimates threshold date only within cycle', () {
    final f = FamQuotaForecast.fromMetric(metric(), now)!;
    expect(f.projected, 90000);
    expect(f.exhaustion, DateTime.utc(2026, 12, 16, 21, 20));
  });
  test('monthly uses actual month length, not arbitrary 30 days', () {
    final f = FamQuotaForecast.fromMetric(metric(id:'r2_class_a', cadence:'month', used: 1000, limit: 800000,
      checked:'2026-12-16T12:00:00Z', reset:'2027-01-01T00:00:00Z'), now)!;
    expect(f.projected, 2000);
    expect(f.exhaustion, isNull);
  });
  test('unknown, stale, incomplete and capacity metrics fail closed', () {
    expect(FamQuotaForecast.fromMetric(metric(id:'supabase_uncached_egress', cadence:'month'), now), isNull);
    expect(FamQuotaForecast.fromMetric(metric(stale:true), now), isNull);
    expect(FamQuotaForecast.fromMetric(metric(checked:'2026-12-16T00:30:00Z'), now), isNull);
    expect(FamQuotaForecast.fromMetric(metric(reset:'2026-12-16T00:00:00Z'), now), isNull);
    expect(FamQuotaForecast.fromMetric(metric(id:'database_bytes', cadence:'capacity'), now), isNull);
  });
}
