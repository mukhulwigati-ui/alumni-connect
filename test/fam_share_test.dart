import 'dart:convert';

import 'package:alumni_connect/fam_share.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '30000000-0000-0000-0000-000000000001';

  test('member links bypass public lookups while public links keep canonical URLs', () {
    Uri build(bool visible, {String status = '1000000034', String handle = 'ilham'}) =>
        famPostShareUri(id: id, handle: handle, status: status, isPublic: visible);
    expect(famPostShareUri(id: id, handle: 'ilham', status: '1000000034',
      isPublic: false, hasPhoto: true).toString(), 'https://famedia.web.id/foto/1000000034?v=2');
    expect(build(false).toString(), 'https://famedia.web.id/?status=1000000034');
    expect(build(false, status: '').toString(), 'https://famedia.web.id/?post=$id');
    expect(build(true).toString(), 'https://famedia.web.id/ilham/status/1000000034');
    expect(build(true, handle: '').toString(), 'https://fam-media-api.mukhulwigati.workers.dev/post/$id');
  });

  test('guest reader avoids Android verified links without trusting arbitrary input', () {
    expect(famGuestReaderUri(status: '1000000034').toString(),
      'https://fam-media-api.mukhulwigati.workers.dev/baca?status=1000000034');
    expect(famGuestReaderUri(id: id).toString(),
      'https://fam-media-api.mukhulwigati.workers.dev/baca?post=$id');
    expect(famGuestReaderUri(status: '../private'), isNull);
    expect(famGuestReaderUri(id: 'https://evil.example'), isNull);
  });

  testWidgets('share menu copies only the private member link and offers relevant services', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final link = Uri.parse('https://famedia.web.id/?post=$id');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: FamShareButton(link: link, isPublic: false,
          publicText: 'Isi internal',
          cachedPhoto: () => throw StateError('No private preview allowed')),

    ))));
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text('Salin tautan')).height, lessThan(24));
    expect(tester.getSize(find.text('Bagikan lewat…')).height, lessThan(24));
    expect(find.byIcon(Icons.link_rounded), findsOneWidget);
    expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
    await tester.tap(find.text('Salin tautan'));
    await tester.pumpAndSettle();
    expect(copied, [link.toString()]);
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bagikan lewat…'));
    await tester.pumpAndSettle();
    expect(find.text('Isi internal'), findsNothing);
    expect(find.text('FAMEDIA · Publik'), findsNothing);
    for (final name in ['WhatsApp', 'Telegram', 'Facebook', 'X', 'Aplikasi lain']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.textContaining('Pratinjau tautan memakai logo FAMEDIA'), findsOneWidget);
  });

  testWidgets('public preview uses cached bytes on demand and copies only the URL', (tester) async {
    final link = Uri.parse('https://famedia.web.id/anggota/status/1234567890');
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var reads = 0;
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAkAAAAQCAIAAABLKsIUAAAAE0lEQVR4nGOQLo7ChRhG5Qa9HAAU/oKBoh+LrQAAAABJRU5ErkJggg==');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: FamShareButton(link: link, isPublic: true, publicText: 'Temu\n alumni',
        cachedPhoto: () { reads++; return bytes; }),
    ))));
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.text('Bagikan lewat…'));
    await tester.pumpAndSettle();
    expect(reads, greaterThan(0));
    expect(find.text('FAMEDIA · Publik'), findsOneWidget);
    expect(find.text('Temu alumni'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Salin tautan'));
    await tester.pumpAndSettle();
    expect(copied, [link.toString()]);
  });

  testWidgets('uncached photo has a local placeholder on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: FamShareButton(link: Uri.parse('https://famedia.web.id/anggota/status/1234567890'),
        isPublic: true, cachedPhoto: () => null),
    ))));
    await tester.tap(find.byTooltip('Bagikan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bagikan lewat…'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

