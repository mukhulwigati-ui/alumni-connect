import 'dart:convert';
import 'package:alumni_connect/fam_konsul.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String,dynamic> member(String id, String name, String city, {int? cohort, int? year}) => {
  'user_id': id, 'display_name': name, 'city': city,
  if (cohort != null) 'cohort_number': cohort,
  if (year != null) 'graduation_year': year,
};

const first = '00000000-0000-0000-0000-000000000001';
const second = '00000000-0000-0000-0000-000000000002';
const third = '00000000-0000-0000-0000-000000000003';
const postId = '00000000-0000-0000-0000-000000000004';
const schoolId = '00000000-0000-0000-0000-000000000010';

void main() {
  test('directory handles exact and distinct cohort/year filters safely', () {
    final byHandle = FamDirectoryQuery('@AmIn_1', FamDirectoryFilter.all, legacy: false);
    expect(byHandle.exactHandle, 'amin_1');
    expect(byHandle.orExpression, isNull);
    expect(byHandle.impossible, isFalse);
    expect(FamDirectoryQuery('@amin),status.eq.pending', FamDirectoryFilter.all, legacy: false).impossible, isTrue);
    final byCohort = FamDirectoryQuery('12', FamDirectoryFilter.cohort, legacy: false);
    expect(byCohort.number, 12);
    expect(byCohort.orExpression, isNull);
    expect(byCohort.impossible, isFalse);
    expect(FamDirectoryQuery('12', FamDirectoryFilter.graduation, legacy: false).impossible, isTrue);
    expect(FamDirectoryQuery('2004', FamDirectoryFilter.graduation, legacy: false).number, 2004);
    expect(FamDirectoryQuery('12', FamDirectoryFilter.cohort, legacy: true).impossible, isTrue);
    final all = FamDirectoryQuery('12', FamDirectoryFilter.all, legacy: false);
    expect(all.orExpression, contains('cohort_number.eq.12'));
    expect(all.orExpression, isNot(contains('graduation_year.eq.12')));
    expect(FamDirectoryQuery('2004', FamDirectoryFilter.all, legacy: false).orExpression, contains('graduation_year.eq.2004'));
    expect(FamDirectoryQuery('amin_,school_id.eq.other()', FamDirectoryFilter.all, legacy: false).safeTerm, isNot(contains(',')));
  });

  test('Konsul uses chosen profile domicile, keeps Kota distinct and does not alter rows', () {
    final rows = [
      member(first, 'Amin', '  KAB. Banyumas '),
      member(second, 'Uji', 'banyumas'),
      member(third, 'Kota', ' KOTA Banyumas '),
      member('empty', 'Tanpa kota', '  '),
      member(first, 'Duplikat', 'banyumas'),
    ];
    final groups = groupKonsul(rows, ownKey: konsulKey('kabupaten banyumas'));
    expect(groups.map((g) => g.label), ['Banyumas', 'Kota Banyumas']);
    expect(groups.first.members.map((r) => r['user_id']), [first, second]);
    expect(groups.last.members.single['user_id'], third);
    expect(rows.first['city'], '  KAB. Banyumas ');
    expect(groupKonsul([member(first, 'Amin', 'Jepara')]).single.label, 'Jepara');
  });

  test('reader denies nonmember before requests, uses scoped RLS table queries and author filters', () async {
    var authorized = false;
    final seen = <Uri>[];
    final client = SupabaseClient('https://synthetic.example.invalid', 'fake-test-key',
      httpClient: MockClient((request) async {
        seen.add(request.url);
        final filter = request.url.queryParameters;
        expect(filter['school_id'], 'eq.$schoolId');
        if (request.url.path.endsWith('/memberships')) {
          if (filter['select'] == 'status') {
            expect(filter['user_id'], 'eq.$first');
            return http.Response(jsonEncode([{'status':'approved'}]), 200,
              request: request, headers: {'content-type':'application/json'});
          }
          expect(filter['status'], 'eq.approved');
          expect(filter['select'], isNot(contains('email')));
          expect(filter['select'], isNot(contains('whatsapp')));
          return http.Response(jsonEncode([member(first, 'Amin', 'Banyumas')]), 200,
            request: request, headers: {'content-type': 'application/json'});
        }
        expect(request.url.path, endsWith('/posts'));
        expect(filter['author_id'], contains(first));
        expect(filter['author_id'], isNot(contains(second)));
        expect(filter['body'], 'like.[UMKM FAM]%');
        return http.Response(jsonEncode([{
          'id': postId, 'body':'[UMKM FAM] Produk lokal',
          'created_at':'2026-12-26T12:00:00Z','author_id':first,
        }]), 200, request: request, headers: {'content-type': 'application/json'});
      }));
    addTearDown(client.dispose);
    final reader = FamKonsulReader(client: client, schoolId: schoolId, viewerId: first,
      canRead: () => authorized, legacy: false);
    await expectLater(reader.readMembers(), throwsStateError);
    expect(seen, isEmpty);
    authorized = true;
    final visible = await reader.readMembers();
    expect(visible.single['user_id'], first);
    final group = groupKonsul(visible).single;
    expect((await reader.readPosts(group, FamKonsulTab.umkm)).single['id'], postId);
    authorized = false;
    await expectLater(reader.readPosts(group, FamKonsulTab.discussion), throwsStateError);
    expect(seen.length, 5);
  });

  test('a scope revocation during a read discards returned data', () async {
    var allowed = true;
    final client = SupabaseClient('https://synthetic.example.invalid', 'fake-test-key',
      httpClient: MockClient((request) async {
        allowed = false;
        return http.Response(jsonEncode([member(first, 'Amin', 'Banyumas')]), 200,
          request: request, headers: {'content-type':'application/json'});
      }));
    addTearDown(client.dispose);
    final reader = FamKonsulReader(client: client, schoolId: schoolId, viewerId: first,
      canRead: () => allowed, legacy: false);
    await expectLater(reader.readMembers(), throwsStateError);
  });

  test('revoked membership is rejected even while local session is unchanged', () async {
    final client = SupabaseClient('https://synthetic.example.invalid', 'fake-test-key',
      httpClient: MockClient((request) async {
        expect(request.url.queryParameters['select'], 'status');
        return http.Response(jsonEncode([{'status':'pending'}]), 200,
          request: request, headers: {'content-type':'application/json'});
      }));
    addTearDown(client.dispose);
    final reader = FamKonsulReader(client: client, schoolId: schoolId, viewerId: first,
      canRead: () => true, legacy: false);
    final group = groupKonsul([member(first,'Uji','Banyumas')]).single;
    await expectLater(reader.readPosts(group, FamKonsulTab.discussion), throwsA(isA<FamKonsulAccessDenied>()));
  });

  testWidgets('Konsul list, members and local content work on phone and desktop', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <String>[];
    final kinds = <FamKonsulTab>[];
    for (final size in [const Size(320, 700), const Size(1100, 800)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(MaterialApp(home: FamKonsulPage(
        key: ValueKey(size.width), ownKey: 'banyumas',
        readMembers: () async => [
          member(first, 'Amin', 'Kab. Banyumas', cohort: 12, year: 2004),
          member(second, 'Naufal', 'BANYUMAS', cohort: 13, year: 2004),
          member(third, 'Jepara', 'Jepara'),
        ],
        readPosts: (group, kind, before) async {
          kinds.add(kind);
          expect(group.key, 'banyumas');
          expect(group.members.length, 2);
          return [{
            'id': postId, 'author_id': first, 'created_at':'2026-12-26T12:00:00Z',
            'body': 'Isi ${kind.label}',
          }];
        },
        openMember: (id) async { opened.add(id); },
        openPost: (id) async { opened.add(id); },
        editDomicile: () {},
        canRead: () => true,
        verifyAccess: () async {},
      )));
      await tester.pumpAndSettle();
      expect(find.text('2 Konsul · 3 alumni berdomisili'), findsOneWidget);
      final search = find.byKey(const ValueKey('konsul-search'));
      await tester.enterText(search, 'jepara');
      await tester.pumpAndSettle();
      expect(find.text('Konsul Banyumas'), findsNothing);
      expect(find.text('Konsul Jepara'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Konsul Banyumas'));
      await tester.tap(find.text('Konsul Banyumas'));
      await tester.pumpAndSettle();
      expect(find.text('Konsul Banyumas'), findsOneWidget);
      expect(find.text('Amin'), findsOneWidget);
      expect(find.textContaining('Angkatan 12'), findsOneWidget);
      await tester.tap(find.text('Amin'));
      await tester.pumpAndSettle();
      for (final kind in [FamKonsulTab.discussion,FamKonsulTab.agenda,FamKonsulTab.umkm]) {
        await tester.tap(find.widgetWithText(ChoiceChip,kind.label));
        await tester.pumpAndSettle();
        expect(find.text('Isi ${kind.label}'), findsOneWidget);
        await tester.tap(find.text('Isi ${kind.label}'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }
    expect(opened, [first,postId,postId,postId,first,postId,postId,postId]);
    expect(kinds, [FamKonsulTab.discussion,FamKonsulTab.agenda,FamKonsulTab.umkm,
      FamKonsulTab.discussion,FamKonsulTab.agenda,FamKonsulTab.umkm]);
  });

  testWidgets('a scope revocation clears the current Konsul member list', (tester) async {
    var allowed = true;
    Widget page() => MaterialApp(home: FamKonsulPage(
      ownKey: 'banyumas',
      readMembers: () async => [member(first,'Amin','Banyumas')],
      readPosts: (_, __, ___) async => throw FamKonsulAccessDenied(),
      openMember: (_) async {},
      openPost: (_) async {},
      editDomicile: () {},
      canRead: () => allowed,
      verifyAccess: () async {},
    ));
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konsul Banyumas'));
    await tester.pumpAndSettle();
    expect(find.text('Amin'), findsOneWidget);
    allowed = false;
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Amin'), findsNothing);
    expect(find.text('Konsul hanya untuk anggota terverifikasi.'), findsOneWidget);
  });
}
