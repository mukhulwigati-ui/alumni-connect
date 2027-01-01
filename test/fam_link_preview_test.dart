import 'dart:convert';

import 'package:alumni_connect/fam_link_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  const postId = '30000000-0000-0000-0000-000000000001';
  final target = Uri.parse('https://radio-public.example.org/');
  test('preview eligibility excludes sensitive, private infrastructure and YouTube links', () {
    expect(famPreviewLink('Radio https://radio-public.example.org'), target);
    for (final value in [
      'http://radio-public.example.org',
      'https://127.0.0.1/',
      'https://user:password@radio-public.example.org/',
      'https://radio-public.example.org:8443/',
      'https://radio-public.example.org/reset',
      'https://radio-public.example.org/?token=secret',
      'https://radio-public.example.org/#invite',
      'https://db.supabase.co/',
      'https://famedia.web.id/',
      'https://www.youtube.com/watch?v=HMfj3Zba-2A',
    ]) {
      expect(famPreviewLink(value), isNull, reason:value);
    }
  });

  testWidgets('public card loads manually with data saver and renders title + image', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final interval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(()=>VisibilityDetectorController.instance.updateInterval=interval);
    var requests = 0;
    final image = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==');
    Future<FamLinkCard?> loader(String id,Uri url) async {
      expect(id,postId); expect(url,target); requests++;
      return FamLinkCard(title:'Radio & kajian',image:image);
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FamLinkPreview(
      postId:postId,target:target,isPublic:true,manual:true,loadCard:loader))));
    await tester.pumpAndSettle();
    expect(requests,0);
    await tester.tap(find.text('Tampilkan pratinjau tautan'));
    await tester.pumpAndSettle();
    expect(requests,1);
    expect(find.text('Radio & kajian'),findsOneWidget);
    expect(find.text('radio-public.example.org'),findsOneWidget);
    expect(find.byType(Image),findsOneWidget);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FamLinkPreview(
      postId:postId,target:target,isPublic:false,loadCard:loader))));
    await tester.pumpAndSettle();
    expect(find.text('Radio & kajian'),findsNothing);
    expect(requests,1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });

  testWidgets('visible public link auto-loads and missing metadata leaves no broken card', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final interval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(()=>VisibilityDetectorController.instance.updateInterval=interval);
    var requests=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:FamLinkPreview(
      postId:postId,target:target,isPublic:true,loadCard:(_,__) async {requests++;return null;}))));
    VisibilityDetectorController.instance.notifyNow();
    await tester.pumpAndSettle();
    expect(requests,1);
    expect(find.byType(Image),findsNothing);
    expect(find.text('Tampilkan pratinjau tautan'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('changing public URL refreshes card and changing to private clears it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final interval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(()=>VisibilityDetectorController.instance.updateInterval=interval);
    final requests = <Uri>[];
    Future<FamLinkCard?> loader(String id,Uri url) async {
      requests.add(url);
      return FamLinkCard(title:url.host);
    }
    Future<void> show(Uri url,bool public) async {
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:FamLinkPreview(
        postId:postId,target:url,isPublic:public,loadCard:loader))));
      VisibilityDetectorController.instance.notifyNow();
      await tester.pumpAndSettle();
    }
    await show(target,true);
    expect(find.text('radio-public.example.org'),findsNWidgets(2));
    final other = Uri.parse('https://news-public.example.org/');
    await show(other,true);
    expect(find.text('radio-public.example.org'),findsNothing);
    expect(find.text('news-public.example.org'),findsNWidgets(2));
    await show(other,false);
    expect(find.text('news-public.example.org'),findsNothing);
    expect(requests,[target,other]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

}
