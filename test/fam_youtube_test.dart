import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_youtube.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  test('accepts supported YouTube URLs in post text', () {
    const id = 'dQw4w9WgXcQ';
    for (final url in [
      'https://www.youtube.com/watch?v=$id',
      'https://youtu.be/$id',
      'https://youtube.com/shorts/$id',
      'https://m.youtube.com/live/$id',
      'https://youtube.com/embed/$id',
    ]) {
      expect(youtubeVideoId('Kajian $url.'), id);
    }
  });
  test('rejects arbitrary hosts, credentials and invalid video ids', () {
    for (final url in [
      'https://youtube.com.example.invalid/watch?v=dQw4w9WgXcQ',
      'https://youtube.com@evil.invalid/watch?v=dQw4w9WgXcQ',
      'https://evil@youtube.com/watch?v=dQw4w9WgXcQ',
      'https://youtu.be/invalid',
      'https://youtube.com/playlist?list=dQw4w9WgXcQ',
      'http://youtu.be/dQw4w9WgXcQ',
    ]) {
      expect(youtubeVideoId(url), isNull);
    }
  });
  testWidgets('thumbnail is requested from the YouTube CDN unless the personal data saver is on', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FamYoutubeAttachment(videoId: 'dQw4w9WgXcQ'))));
    expect(find.byType(FamYoutubeThumbnail), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.text('Putar YouTube'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FamYoutubeAttachment(videoId: 'dQw4w9WgXcQ', manual: true))));
    expect(find.byType(FamYoutubeThumbnail), findsNothing);
    expect(find.text('Putar YouTube'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
