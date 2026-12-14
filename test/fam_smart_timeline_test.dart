import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_smart_timeline.dart';

void main() {
  final now = DateTime.utc(2026, 12, 14, 8);
  Map<String, dynamic> post(String id, String author, int hours) => {
    'id': id, 'author_id': author,
    'created_at': now.subtract(Duration(hours: hours)).toIso8601String(),
  };
  test('engagement can promote a recent relevant post without changing source order', () {
    final posts = [post('a', 'one', 1), post('b', 'two', 2)];
    final result = rankFamTimeline(posts, {'b': {'likes': 50, 'comments': 20}}, now: now);
    expect(result.map((p) => p['id']).toList(), ['b', 'a']);
    expect(posts.map((p) => p['id']).toList(), ['a', 'b']);
  });
  test('authors receive fair exposure within a page', () {
    final posts = [post('a', 'one', 1), post('b', 'one', 2), post('c', 'two', 3)];
    expect(rankFamTimeline(posts, {}, now: now).map((p) => p['id']).toList(), ['a', 'c', 'b']);
  });
  test('repeated bodies and reposts are deferred without dropping posts', () {
    final posts = [
      {...post('a', 'one', 1), 'body': 'Undangan silaturahmi alumni bulan ini'},
      {...post('b', 'two', 2), 'body': 'undangan  silaturahmi alumni bulan ini'},
      {...post('c', 'three', 3), 'is_repost': true, 'original_post_id': 'original'},
      {...post('d', 'four', 4), 'is_repost': true, 'original_post_id': 'original'},
      post('e', 'five', 5),
    ];
    expect(rankFamTimeline(posts, {}, now: now).map((p) => p['id']).toList(), ['a', 'c', 'e', 'b', 'd']);
  });
  test('older pages never move ahead of first page', () {
    final posts = List.generate(31, (i) => post('$i', 'author$i', i));
    final ranked = rankFamTimeline(posts, {'30': {'likes': 9999, 'comments': 9999}}, now: now);
    expect(ranked.length, 31);
    expect(ranked.last['id'], '30');
    expect(ranked.map((p) => p['id']).toSet(), posts.map((p) => p['id']).toSet());
  });
  test('invalid metrics and empty timeline are safe', () {
    final posts = [post('a', 'one', 0)];
    expect(rankFamTimeline(posts, {'a': {'likes': double.nan, 'comments': -1}}, now: now), posts);
    expect(rankFamTimeline([], {}, now: now), isEmpty);
  });
}
