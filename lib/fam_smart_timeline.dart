import 'dart:math' as math;

/// Lightweight ranking of already fetched posts. No network or persistent tracking.
List<Map<String, dynamic>> rankFamTimeline(
  List<Map<String, dynamic>> posts,
  Map<String, Map<String, dynamic>> metrics, {
  required DateTime now,
}) {
  double count(dynamic value) => value is num && value.isFinite && value > 0 ? value.toDouble() : 0;
  double score(Map<String, dynamic> post) {
    final time = DateTime.tryParse(post['created_at'].toString());
    final hours = time == null ? 720.0 : math.max(0, now.difference(time).inMinutes / 60);
    final m = metrics[post['id'].toString()];
    final freshness = 1 / (1 + hours / 24);
    final likes = math.min(1, math.log(1 + count(m?['likes'])) / math.log(51));
    final comments = math.min(1, math.log(1 + count(m?['comments'])) / math.log(21));
    final reposts = math.min(1, math.log(1 + count(m?['reposts'])) / math.log(21));
    return 0.55 * freshness + 0.15 * likes + 0.20 * comments + 0.10 * reposts;
  }

  // Rank each existing page independently: preserve chronological pagination
  // and never move older pages above previously displayed pages.
  final output = <Map<String, dynamic>>[];
  for (var offset = 0; offset < posts.length; offset += 30) {
    final page = posts.skip(offset).take(30).toList();
    final scores = {for (final p in page) p['id']: score(p)};
    final positions = {for (var i = 0; i < page.length; i++) page[i]['id']: i};
    page.sort((a, b) {
      final byScore = scores[b['id']]!.compareTo(scores[a['id']]!);
      return byScore != 0 ? byScore : positions[a['id']]!.compareTo(positions[b['id']]!);
    });
    final recentAuthors = <String>{};
    final recentContent = <String>{};
    final deferred = <Map<String, dynamic>>[];
    for (final p in page) {
      final author = p['author_id']?.toString();
      final body = (p['body'] as String? ?? '').toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
      final original = p['original_post_id'];
      final content = p['is_repost'] == true && original != null
          ? 'repost:$original' : body.length >= 24 ? 'body:$body' : null;
      if ((author != null && recentAuthors.contains(author)) ||
          (content != null && recentContent.contains(content))) {
        deferred.add(p);
      } else {
        output.add(p);
        if (author != null) recentAuthors.add(author);
        if (content != null) recentContent.add(content);
      }
    }
    output.addAll(deferred);
  }
  return output;
}
