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

  testWidgets('unconnected moderation action remains disabled', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: FamManagementCenter(role: FamManagementRole.moderator)));
    expect(find.text('Belum tersedia'), findsOneWidget);
    final tile = tester.widget<ListTile>(find.byType(ListTile));
    expect(tile.enabled, isFalse);
    expect(tile.onTap, isNull);
  });
}
