import 'dart:convert';

import 'package:alumni_connect/fam_bulletin.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==');
  final photo = PostPhotoDraft(name: 'poster.png', bytes: png, contentType: 'image/png');

  for (final agenda in [false, true]) {
    testWidgets('${agenda ? 'Agenda' : 'Pengumuman'} optional poster can be selected and saved', (tester) async {
      FamBulletinEditResult? result;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
        body: TextButton(onPressed: () async {
          result = await showDialog<FamBulletinEditResult>(context: context,
            builder: (_) => FamBulletinEditor(
              row: {'title': 'Judul', 'body': 'Isi', 'location': 'Jepara', 'starts_at': '2027-02-01T08:00:00Z'},
              agenda: agenda, kind: agenda ? 'agenda' : 'announcement', pickPhoto: () async => photo,
            ),
          );
        }, child: const Text('Buka')),
      ))));
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      final add = find.text('Tambah gambar');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byType(PostPhotoPreview), findsOneWidget);
      final change = find.text('Ganti gambar');
      expect(change, findsOneWidget);
      await tester.ensureVisible(find.text('Hapus gambar'));
      await tester.tap(find.text('Hapus gambar'));
      await tester.pumpAndSettle();
      expect(find.byType(PostPhotoPreview), findsNothing);
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(result?.photo, same(photo));
      expect(result?.removePhoto, false);
      expect(result?.values['title'], 'Judul');
      if (agenda) expect(result?.values['location'], 'Jepara');
    }, skip: !PostPhotoClient.enabled);
  }
}
