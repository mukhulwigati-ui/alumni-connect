import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_connect/fam_management_center.dart';

void main() {
  test('role parsing rejects unknown and absent values', () {
    expect(FamManagementRole.fromServer('super_admin'), FamManagementRole.superAdmin);
    expect(FamManagementRole.fromServer('admin'), FamManagementRole.admin);
    expect(FamManagementRole.fromServer('moderator'), FamManagementRole.moderator);
    expect(FamManagementRole.fromServer('member'), isNull);
    expect(FamManagementRole.fromServer(null), isNull);
  });

  const immediateRetries = [Duration.zero, Duration.zero, Duration.zero];

  test('temporary role failure recovers the authoritative super admin role', () async {
    var attempts = 0;
    final result = await verifyFamManagementRole(() async {
      if (++attempts == 1) throw StateError('temporary failure');
      return 'super_admin';
    }, retryDelays: immediateRetries);
    expect(result.verified, isTrue);
    expect(result.role, FamManagementRole.superAdmin);
    expect(attempts, 2);
  });

  test('persistent errors are unverified, not ordinary membership', () async {
    var attempts = 0;
    final result = await verifyFamManagementRole(() async {
      attempts++;
      throw StateError('unavailable');
    }, retryDelays: immediateRetries);
    expect(result.verified, isFalse);
    expect(result.role, isNull);
    expect(attempts, 3);
  });

  test('explicit member response is authoritative', () async {
    for (final value in [null, 'member']) {
      final result = await verifyFamManagementRole(() async => value,
          retryDelays: immediateRetries);
      expect(result.verified, isTrue);
      expect(result.role, isNull);
    }
  });

  test('unexpected roles never confer privileges', () async {
    final result = await verifyFamManagementRole(() async => 'unexpected',
        retryDelays: immediateRetries);
    expect(result.verified, isFalse);
    expect(result.role, isNull);
  });

  test('role response from an expired session is rejected', () async {
    var current = true;
    final result = await verifyFamManagementRole(() async {
      current = false;
      return 'super_admin';
    }, retryDelays: immediateRetries, isCurrent: () => current);
    expect(result.verified, isFalse);
    expect(result.role, isNull);
  });

  for (final role in FamManagementRole.values) {
    for (final width in [360.0, 1100.0]) {
      testWidgets('${role.name} exposes only permitted menu at $width', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var visits = 0;
        await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
          role: role,
          openAdministration: () async { visits++; },
          openReports: () async { visits++; },
          openRoles: () async { visits++; },
          openAudit: () async { visits++; },
        )));
        await tester.pumpAndSettle();
        expect(find.text(role.title), findsOneWidget);
        expect(find.text('Moderasi dan laporan'), findsOneWidget);
        final moderator = role == FamManagementRole.moderator;
        expect(find.text('Administrasi komunitas'), moderator ? findsNothing : findsOneWidget);
        expect(find.text('Kelola jabatan'), moderator ? findsNothing : findsOneWidget);
        expect(find.text('Audit aktivitas'), role == FamManagementRole.superAdmin ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Moderasi dan laporan'));
        await tester.pumpAndSettle();
        expect(visits, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('prioritizes pending registrations and refreshes after review', (tester) async {
    var pending = 3;
    var visits = 0;
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.admin,
      loadSummary: () async => {'approved': 25, 'pending': pending,
        'posts_7d': 4, 'open_reports': 2, 'my_resolved_7d': 1},
      openAdministration: () async { visits++; pending = 0; },
      openReports: () async {},
    )));
    await tester.pumpAndSettle();
    expect(find.text('3 pendaftaran perlu ditinjau'), findsOneWidget);
    expect(find.text('2 laporan postingan terbuka'), findsOneWidget);
    await tester.ensureVisible(find.text('3 pendaftaran perlu ditinjau'));
    await tester.tap(find.text('3 pendaftaran perlu ditinjau'));
    await tester.pumpAndSettle();
    expect(visits, 1);
    expect(find.text('Tidak ada pendaftaran tertunda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('moderator dashboard does not expose registration counts', (tester) async {
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.moderator,
      loadSummary: () async => {'pending': 99, 'open_reports': 2, 'my_resolved_7d': 1},
      openAdministration: () async {},
      openReports: () async {},
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('pendaftaran perlu ditinjau'), findsNothing);
    expect(find.text('2 laporan postingan terbuka'), findsOneWidget);
  });

  testWidgets('profile report count is separately labeled and actionable for moderator', (tester) async {
    var profileVisits = 0;
    var postVisits = 0;
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.moderator,
      loadSummary: () async => {'open_reports': 2, 'open_profile_reports': 7, 'my_resolved_7d': 1},
      openReports: () async { postVisits++; },
      openProfileReports: () async { profileVisits++; },
    )));
    await tester.pumpAndSettle();
    final profile = find.text('7 laporan profil terbuka');
    expect(profile, findsOneWidget);
    expect(find.text('2 laporan postingan terbuka'), findsOneWidget);
    await tester.ensureVisible(profile);
    await tester.tap(profile);
    await tester.pumpAndSettle();
    expect(profileVisits, 1);
    expect(postVisits, 0);
  });

  testWidgets('message reports show separate actionable count without message content', (tester) async {
    var visits = 0;
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.moderator,
      loadSummary: () async => {'open_reports': 2, 'open_profile_reports': 7,
        'open_message_reports': visits == 0 ? 3 : 0, 'my_resolved_7d': 1},
      openMessageReports: () async { visits++; },
    )));
    await tester.pumpAndSettle();
    final task = find.text('3 laporan pesan terbuka');
    await tester.ensureVisible(task);
    expect(task, findsOneWidget);
    await tester.tap(task);
    await tester.pumpAndSettle();
    expect(visits, 1);
    expect(find.text('Tidak ada laporan pesan terbuka'), findsOneWidget);
  });

  testWidgets('activity cards route to matching detail and refresh their metrics', (tester) async {
    final chosen = <String>[];
    var loads = 0;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.superAdmin,
      loadSummary: () async { loads++; return {'approved': 14, 'pending': 0,
        'posts_7d': 11, 'open_reports': 0, 'my_resolved_7d': 0}; },
      openDirectory: () async { chosen.add('directory'); },
      openPosts: () async { chosen.add('posts'); },
      openResolvedReports: () async { chosen.add('resolved'); },
    )));
    await tester.pumpAndSettle();
    for (final field in ['approved', 'posts_7d', 'my_resolved_7d']) {
      final card = find.byKey(ValueKey('center-$field'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
    }
    expect(chosen, ['directory', 'posts', 'resolved']);
    expect(loads, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('moderator cannot see member/post cards even with supplied callbacks', (tester) async {
    var adminVisits = 0;
    var resolvedVisits = 0;
    await tester.pumpWidget(MaterialApp(home: FamManagementCenter(
      role: FamManagementRole.moderator,
      loadSummary: () async => {'approved': 99, 'posts_7d': 99, 'my_resolved_7d': 0},
      openDirectory: () async { adminVisits++; },
      openPosts: () async { adminVisits++; },
      openResolvedReports: () async { resolvedVisits++; },
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('center-approved')), findsNothing);
    expect(find.byKey(const ValueKey('center-posts_7d')), findsNothing);
    final resolution = find.byKey(const ValueKey('center-my_resolved_7d'));
    await tester.ensureVisible(resolution);
    await tester.tap(resolution);
    await tester.pumpAndSettle();
    expect(adminVisits, 0);
    expect(resolvedVisits, 1);
  });

  testWidgets('unconnected moderation action remains disabled', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: FamManagementCenter(role: FamManagementRole.moderator)));
    expect(find.text('Belum tersedia'), findsOneWidget);
    final tile = tester.widget<ListTile>(find.byType(ListTile));
    expect(tile.enabled, isFalse);
    expect(tile.onTap, isNull);
  });
}
