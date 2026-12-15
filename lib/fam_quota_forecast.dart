/// Advisory linear projection from the measured portion of one known UTC cycle.
/// Never estimates an unknown billing cycle or alters Zero Bill Guard modes.
class FamQuotaForecast {
  const FamQuotaForecast({required this.projected, required this.limit,
    required this.reset, this.exhaustion});
  final double projected;
  final double limit;
  final DateTime reset;
  final DateTime? exhaustion;
  double get ratio => projected / limit;

  static FamQuotaForecast? fromMetric(Map<String, dynamic> item, DateTime now) {
    final id = item['id'];
    final bool daily = id == 'worker_requests' && item['cadence'] == 'day';
    final bool monthly = (id == 'r2_class_a' || id == 'r2_class_b') &&
        item['cadence'] == 'month';
    if ((!daily && !monthly) || item['stale'] != false) return null;
    final used = item['used'], ceiling = item['limit'];
    if (used is! num || ceiling is! num || !used.isFinite ||
        !ceiling.isFinite || used < 0 || ceiling <= 0) return null;
    final observed = DateTime.tryParse('${item['checked_at']}')?.toUtc();
    final reset = DateTime.tryParse('${item['reset_at']}')?.toUtc();
    if (observed == null || reset == null || !now.toUtc().isBefore(reset) ||
        observed.isAfter(now.toUtc()) || reset.hour != 0 || reset.minute != 0 ||
        reset.second != 0 || reset.millisecond != 0 || reset.microsecond != 0 ||
        (monthly && reset.day != 1)) return null;
    final start = daily ? reset.subtract(const Duration(days: 1))
        : DateTime.utc(reset.year, reset.month - 1);
    final elapsed = observed.difference(start);
    final total = reset.difference(start);
    if (elapsed < (daily ? const Duration(hours: 1) : const Duration(days: 2)) ||
        elapsed >= total) return null;
    final projected = used.toDouble() * total.inSeconds / elapsed.inSeconds;
    if (!projected.isFinite) return null;
    DateTime? exhaustion;
    if (used >= ceiling) {
      exhaustion = observed;
    } else if (projected >= ceiling && used > 0) {
      final seconds = (elapsed.inSeconds * ceiling / used).ceil();
      exhaustion = start.add(Duration(seconds: seconds));
    }
    return FamQuotaForecast(projected: projected, limit: ceiling.toDouble(),
        reset: reset, exhaustion: exhaustion);
  }
}
