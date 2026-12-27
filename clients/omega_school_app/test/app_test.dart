import 'package:omega_school_app/features/smartboards/smartboards.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_design_system/omega_design_system.dart';
import 'package:omega_school_app/core/network/lan_discovery.dart';
import 'package:omega_school_app/core/role_navigation.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/features/admissions/admissions_screen.dart';
import 'package:omega_school_app/features/attendance/attendance_screen.dart';
import 'package:omega_school_app/features/dashboard/dashboard_screen.dart';
import 'package:omega_school_app/features/documents/documents_screen.dart';
import 'package:omega_school_app/features/exams/exams_screen.dart';
import 'package:omega_school_app/features/fees/fees_screen.dart';
import 'package:omega_school_app/features/notices/notices_screen.dart';
import 'package:omega_school_app/features/p1_erp/office_screen.dart';
import 'package:omega_school_app/features/p1_erp/campus_ops_screen.dart';
import 'package:omega_school_app/features/p1_erp/hr_payroll_screen.dart';
import 'package:omega_school_app/features/p1_erp/lms_screen.dart';
import 'package:omega_school_app/features/p1_erp/staff_self_service_screen.dart';
import 'package:omega_school_app/features/p1_erp/timetable_events_screen.dart';
import 'package:omega_school_app/features/parent_portal/parent_portal_screen.dart';
import 'package:omega_school_app/features/reports/reports_screen.dart';
import 'package:omega_school_app/features/school_config/school_config_screen.dart';
import 'package:omega_school_app/features/server_manager/server_manager_screen.dart';
import 'package:omega_school_app/features/students/students_screen.dart';
import 'package:omega_school_app/localization/app_localizations.dart';
import 'package:omega_school_app/main.dart';

void main() {
  testWidgets('Roster shortcuts change only the focused student', (tester) async {
    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);
    container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Teacher']);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: OmegaTheme.light(),
        localizationsDelegates: const [AppLocalizations.delegate],
        home: const Scaffold(body: AttendanceScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    final marks = find.byType(SegmentedButton<String>);
    await tester.ensureVisible(marks.first);
    await tester.pumpAndSettle();
    final present = find.descendant(of: marks.first, matching: find.text('P'));
    Focus.of(tester.element(present)).requestFocus();
    await tester.pumpAndSettle();
    for (final (key, status) in [
      (LogicalKeyboardKey.keyA, 'Absent'),
      (LogicalKeyboardKey.keyL, 'Late'),
      (LogicalKeyboardKey.keyE, 'Excused'),
      (LogicalKeyboardKey.keyP, 'Present'),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(tester.widget<SegmentedButton<String>>(marks.first).selected, {status});
      expect(tester.widget<SegmentedButton<String>>(marks.at(1)).selected, {'Present'});
    }
  });
  for (final mobile in [false, true]) {
    testWidgets('Open and dismiss enrolment via ${mobile ? "touch" : "keyboard"}', (tester) async {
      tester.view.physicalSize = mobile ? const Size(390, 844) : const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(overrides: [
        secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const OmegaSchoolApp()));
      await tester.pumpAndSettle();
      final demo = find.text('Principal Demo');
      await tester.ensureVisible(demo);
      await tester.tap(demo);
      await tester.pumpAndSettle();
      if (mobile) {
        await tester.tap(find.byIcon(Icons.apps_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Students')));
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '/students');
        await tester.testTextInput.receiveAction(TextInputAction.search);
      }
      await tester.pumpAndSettle();
      expect(find.byType(StudentsScreen), findsOneWidget);
      if (mobile) {
        await tester.tap(find.text('Add Student'));
      } else {
        for (int i = 0; i < 40; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          final focused = FocusManager.instance.primaryFocus?.context;
          bool onAdd = false;
          focused?.visitAncestorElements((element) {
            onAdd = element.widget is FilledButton;
            return !onAdd;
          });
          if (onAdd) break;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      }
      await tester.pumpAndSettle();
      expect(find.byType(ModuleDialog), findsOneWidget);
      if (mobile) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        await tester.drag(find.descendant(of: find.byType(ModuleDialog), matching: find.byType(TextField)).first, const Offset(0, -300));
        await tester.pumpAndSettle();
        final field = find.descendant(of: find.byType(ModuleDialog), matching: find.byType(TextField)).last;
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await tester.pumpAndSettle();
      expect(find.byType(ModuleDialog), findsNothing);
      expect(find.byType(StudentsScreen), findsOneWidget);
    });
  }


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

  test('LocalOfflineCache persists, reloads, tracks conflicts, and wipes on logout', () async {
    final vault = SecureVault(useMemoryOnly: true);
    final persistence = VaultBackedCachePersistence(vault);
    final cache1 = LocalOfflineCache(persistence: persistence);
    final cmd = PendingSyncCommand(commandType: 'AttendanceBatch', baseVersion: 2, payload: {'sectionId': 's1'});
    cache1.enqueue(cmd);
    cache1.lastCursor = 42;
    cache1.scopeHash = 'abc-hash';
    cache1.markStatus(cmd.clientCommandId, SyncCommandStatus.conflict, message: 'Server changed');
    await cache1.saveToPersistence();

    final cache2 = LocalOfflineCache(persistence: persistence);
    await cache2.loadFromPersistence();
    expect(cache2.lastCursor, 42);
    expect(cache2.scopeHash, 'abc-hash');
    expect(cache2.pendingCount, 1);
    expect(cache2.conflictCount, 1);
    expect(cache2.commands.first.serverMessage, 'Server changed');

    await cache2.clearAllAndPersist();
    final cache3 = LocalOfflineCache(persistence: persistence);
    await cache3.loadFromPersistence();
    expect(cache3.pendingCount, 0);
    expect(cache3.lastCursor, 0);
  });

  test('Role navigation enforces least-privilege UI scopes', () {
    const l10n = AppLocalizations(Locale('en'));
    final guardianRoutes = buildRoleNavItems(['Guardian'], l10n).map((e) => e.route).toList();
    expect(guardianRoutes, contains('/parent'));
    expect(guardianRoutes, isNot(contains('/server')));
    expect(guardianRoutes, isNot(contains('/admissions')));

    final teacherRoutes = buildRoleNavItems(['Teacher'], l10n).map((e) => e.route).toList();
    expect(teacherRoutes, contains('/students'));
    expect(teacherRoutes, contains('/attendance'));
    expect(teacherRoutes, contains('/exams'));
    expect(teacherRoutes, contains('/staff-self-service'));
    expect(teacherRoutes, isNot(contains('/fees')));
    expect(teacherRoutes, isNot(contains('/server')));

    final librarianRoutes = buildRoleNavItems(['Librarian'], l10n).map((e) => e.route).toList();
    expect(librarianRoutes, contains('/campus'));
    expect(librarianRoutes, isNot(contains('/fees')));

    final transportRoutes = buildRoleNavItems(['TransportClerk'], l10n).map((e) => e.route).toList();
    expect(transportRoutes, contains('/campus-transport'));
    expect(transportRoutes, isNot(contains('/hr-payroll')));

    final clerk = buildRoleNavItems(['AdmissionClerk'], l10n).map((e) => e.route);
    expect(clerk, contains('/admissions'));
    expect(clerk, isNot(contains('/server')));
    expect(clerk, isNot(contains('/fees')));
    expect(buildRoleNavItems(['Auditor'], l10n).map((e) => e.route), isNot(contains('/school')));
    expect(buildRoleNavItems(['Unknown'], l10n).map((e) => e.route), ['/notices']);
    expect(buildRoleNavItems(['Cashier'], l10n).map((e) => e.route), isNot(contains('/hr-payroll')));
    final adminRoutes = buildRoleNavItems(['SchoolAdmin'], l10n).map((e) => e.route).toList();
    expect(adminRoutes, contains('/school'));
    expect(adminRoutes, contains('/timetable'));
    expect(adminRoutes, contains('/hr-payroll'));
    expect(adminRoutes, contains('/campus'));
    expect(adminRoutes, contains('/lms'));
    for (final role in ['Teacher','Principal','SchoolAdmin','Guardian','Student','Auditor']) {
      expect(buildRoleNavItems([role], l10n).any((e)=>e.route=='/smartboards'), ['Teacher','Principal','SchoolAdmin'].contains(role));
    }
    expect(adminRoutes, contains('/server'));
    expect(adminRoutes, contains('/fees'));
  });

  testWidgets('Onboarding renders all 3 tabs and switches en/hi/mni/mni_Mtei without crash', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const OmegaSchoolApp()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign In'), findsWidgets);
    expect(find.text('Pair QR'), findsOneWidget);
    expect(find.text('Bootstrap'), findsOneWidget);
    for (final size in [const Size(390,844),const Size(1280,800)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final signIn = find.widgetWithText(FilledButton, "Sign In");
      expect(signIn.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(signIn).dy, lessThanOrEqualTo(tester.getBottomLeft(find.byType(TabBarView).first).dy));
    }
    await tester.tap(find.text("Paired schools"));
    await tester.pumpAndSettle();
    expect(find.textContaining("Pair a school using"),findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining("Pair a school using"),findsNothing);

    for (final locale in AppLocalizations.supportedLocales) {
      container.read(appSessionProvider.notifier).setLocale(locale);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Locale $locale should not crash MaterialApp');
    }
  });

  testWidgets('All 18 interactive P0+P1 workspace screens render cleanly on desktop and mobile sizes', (tester) async {
    final screens = <String, Widget>{
      'Dashboard': const DashboardScreen(),
      'SchoolConfig': const SchoolConfigScreen(),
      'Admissions': const AdmissionsScreen(),
      'Students': const StudentsScreen(),
      'Attendance': const AttendanceScreen(),
      'Fees': const FeesScreen(),
      'Exams': const ExamsScreen(),
      'TimetableEvents': const TimetableEventsScreen(),
      'HrPayroll': const HrPayrollScreen(),
      'StaffSelfService': const StaffSelfServiceScreen(),
      'Office': const OfficeScreen(),
      'CampusOps': const CampusOpsScreen(),
      'Lms': const LmsScreen(),
      'Smartboards': const Smartboards(),
      'Documents': const DocumentsScreen(),
      'Notices': const NoticesScreen(),
      'Reports': const ReportsScreen(),
      'ServerManager': const ServerManagerScreen(),
      'ParentPortal': const ParentPortalScreen(),
    };

    for (final size in [const Size(1280, 800), const Size(420, 840), const Size(360, 740)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      for (final entry in screens.entries) {
        final container = ProviderContainer(overrides: [
          secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
        ]);
        container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['SchoolAdmin', 'Principal']);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: OmegaTheme.light(),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                FallbackMaterialLocalizationsDelegate(),
                FallbackCupertinoLocalizationsDelegate(),
              ],
              home: Scaffold(body: entry.value),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${entry.key} failed or overflowed at $size');
        container.dispose();
      }
    }
    tester.view.resetPhysicalSize();
  });

  testWidgets('Mobile student search and enrolment validation preserve the register', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);
    container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Principal']);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: OmegaTheme.light(), home: const Scaffold(body: StudentsScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Linthoi');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('Linthoi Devi'), findsOneWidget);
    expect(find.textContaining('Thoiba Singh'), findsNothing);
    await tester.tap(find.text('Add Student'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enrol Student'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter the student Full Name.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(ModuleDialog), findsNothing);
    expect(find.textContaining('Linthoi Devi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ServerManagerScreen supports Health, Security & Audit, and Encrypted Backups tabs', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);
    container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['SchoolAdmin', 'Principal']);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: OmegaTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            FallbackMaterialLocalizationsDelegate(),
            FallbackCupertinoLocalizationsDelegate(),
          ],
          home: const Scaffold(body: ServerManagerScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Health & Pairing'), findsOneWidget);
    expect(find.text('Security & Audit'), findsOneWidget);
    expect(find.text('Encrypted Backups'), findsOneWidget);

    await tester.tap(find.text('Security & Audit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enroll TOTP MFA'));
    await tester.pumpAndSettle();
    expect(find.textContaining('JBSWY3DPEHPK3PXP'), findsWidgets);

    await tester.tap(find.text('Verify Hash Chain'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chain Intact'), findsOneWidget);

    await tester.tap(find.text('Encrypted Backups'));
    await tester.pumpAndSettle();
    expect(find.text('Create Encrypted Portable Backup (.obkp)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Guardian role renders read-only child views without staff-only actions', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final guardianScreens = <String, Widget>{
      'ParentPortal': const ParentPortalScreen(),
      'Attendance': const AttendanceScreen(),
      'Fees': const FeesScreen(),
      'Exams': const ExamsScreen(),
      'Lms': const LmsScreen(),
    };

    for (final entry in guardianScreens.entries) {
      final container = ProviderContainer(overrides: [
        secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
      ]);
      container.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Guardian'], userName: 'Parent Demo');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: OmegaTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              FallbackMaterialLocalizationsDelegate(),
              FallbackCupertinoLocalizationsDelegate(),
            ],
            home: Scaffold(body: entry.value),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Guardian ${entry.key} failed or overflowed');
      expect(find.text('Collect & Issue Receipt'), findsNothing);
      expect(find.text('Save Attendance'), findsNothing);
      expect(find.text('Save Draft'), findsNothing);
      container.dispose();
    }
  });

  testWidgets('Milestone 13 UX: Quick Tasks, Quick Jump search, Contextual Help, High-Contrast toggle, and Safe Logout', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const OmegaSchoolApp()),
    );
    await tester.pumpAndSettle();

    // Enter Principal Demo
    final principalChip = find.text('Principal Demo');
    await tester.ensureVisible(principalChip);
    await tester.tap(principalChip);
    await tester.pumpAndSettle();
    expect(find.text('Quick Tasks'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Find Feature'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final selected = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byWidgetPredicate((w) => w is ListTile && w.selected),
    );
    expect(find.descendant(of: selected, matching: find.byIcon(Icons.settings_outlined)), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(DashboardScreen), findsOneWidget);

    // Quick Jump search -> type "tally" -> navigate to ReportsScreen
    await tester.tap(find.byTooltip('Find feature'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'tally');
    await tester.pumpAndSettle();
    final reportsTile = find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('Reports'));
    expect(reportsTile, findsWidgets);
    await tester.tap(reportsTile.first);
    await tester.pumpAndSettle();
    expect(find.text('Reports & Exports'), findsOneWidget);

    // Contextual Help & High-Contrast Mode toggle
    await tester.tap(find.byTooltip('Help & Guide'));
    await tester.pumpAndSettle();
    expect(find.text('High-Contrast Mode'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(container.read(appSessionProvider).highContrast, isTrue);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // Safe Logout warning when offline drafts exist, Cancel stays signed in
    await container.read(appSessionProvider.notifier).enqueueOfflineAttendanceDraft({'sectionId': 'sec-1'});
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of Omega School ERP?'), findsOneWidget);
    expect(find.textContaining('1 unsaved offline draft(s)'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(appSessionProvider).isAuthenticated, isTrue);
    expect(find.text('Reports & Exports'), findsOneWidget);

    // Confirm Sign Out returns to Onboarding
    await tester.tap(find.byIcon(Icons.logout));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(container.read(appSessionProvider).isAuthenticated, isFalse);
    expect(find.text('Pair QR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
