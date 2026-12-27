import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/network/lan_discovery.dart';
import 'package:omega_school_app/core/role_navigation.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/localization/app_localizations.dart';
import 'package:omega_school_app/main.dart';

void main() {
  test('QrPairingPayload parses valid payload and rejects expired token', () {
    final validRaw = jsonEncode({
      'v': 1,
      'instanceId': 'school-123',
      'endpoint': 'https://192.168.1.10:54800',
      'certPinSha256': 'abc123pin',
      'token': 'one-time-token',
      'expiresAtUtc': DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String(),
    });
    final parsed = QrPairingPayload.parse(validRaw);
    expect(parsed.instanceId, 'school-123');
    expect(parsed.isExpired, isFalse);

    final expiredRaw = jsonEncode({
      'v': 1,
      'instanceId': 'school-123',
      'endpoint': 'https://192.168.1.10:54800',
      'certPinSha256': 'abc123pin',
      'token': 'one-time-token',
      'expiresAtUtc': DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String(),
    });
    expect(() => QrPairingPayload.parse(expiredRaw), throwsFormatException);
    expect(() => QrPairingPayload.parse('{"bad":true}'), throwsFormatException);
  });

  test('LocalOfflineCache queues drafts, tracks conflicts, and clears on logout', () {
    final cache = LocalOfflineCache();
    final cmd = PendingSyncCommand(commandType: 'AttendanceBatch', baseVersion: 1, payload: {'sectionId': 's1'});
    cache.enqueue(cmd);
    expect(cache.pendingCount, 1);

    cache.markStatus(cmd.clientCommandId, SyncCommandStatus.conflict, message: 'Server changed');
    expect(cache.commands.first.status, SyncCommandStatus.conflict);

    cache.clearAll();
    expect(cache.pendingCount, 0);
    expect(cache.lastCursor, 0);
  });

  test('Role navigation enforces least-privilege UI scopes', () {
    const l10n = AppLocalizations(Locale('en'));
    final guardianRoutes = buildRoleNavItems(['Guardian'], l10n).map((e) => e.route).toList();
    expect(guardianRoutes, contains('/parent'));
    expect(guardianRoutes, isNot(contains('/server')));
    expect(guardianRoutes, isNot(contains('/admissions')));

    final teacherRoutes = buildRoleNavItems(['Teacher'], l10n).map((e) => e.route).toList();
    expect(teacherRoutes, contains('/attendance'));
    expect(teacherRoutes, contains('/exams'));
    expect(teacherRoutes, isNot(contains('/fees')));

    final adminRoutes = buildRoleNavItems(['SchoolAdmin'], l10n).map((e) => e.route).toList();
    expect(adminRoutes, contains('/server'));
    expect(adminRoutes, contains('/fees'));
  });

  testWidgets('Switching locales en -> hi -> mni -> mni_Mtei renders without MaterialLocalizations crash', (tester) async {
    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const OmegaSchoolApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Omega School ERP'), findsOneWidget);

    for (final locale in AppLocalizations.supportedLocales) {
      container.read(appSessionProvider.notifier).setLocale(locale);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Locale $locale should not crash MaterialApp');
    }

    container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['SchoolAdmin']);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Kangla Valley'), findsOneWidget);
  });
}
