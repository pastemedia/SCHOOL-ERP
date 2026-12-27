import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import 'core/role_navigation.dart';
import 'core/state/app_state.dart';
import 'features/admissions/admissions_screen.dart';
import 'features/attendance/attendance_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/documents/documents_screen.dart';
import 'features/exams/exams_screen.dart';
import 'features/fees/fees_screen.dart';
import 'features/notices/notices_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/p1_erp/campus_ops_screen.dart';
import 'features/p1_erp/hr_payroll_screen.dart';
import 'features/p1_erp/lms_screen.dart';
import 'features/p1_erp/staff_self_service_screen.dart';
import 'features/p1_erp/timetable_events_screen.dart';
import 'features/parent_portal/parent_portal_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/school_config/school_config_screen.dart';
import 'features/server_manager/server_manager_screen.dart';
import 'features/students/students_screen.dart';
import 'localization/app_localizations.dart';

void main() {
  runApp(const ProviderScope(child: OmegaSchoolApp()));
}

class OmegaSchoolApp extends ConsumerStatefulWidget {
  const OmegaSchoolApp({super.key});

  @override
  ConsumerState<OmegaSchoolApp> createState() => _OmegaSchoolAppState();
}

class _OmegaSchoolAppState extends ConsumerState<OmegaSchoolApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appSessionProvider.notifier).tryRestoreSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);

    return MaterialApp(
      title: 'Omega School ERP',
      debugShowCheckedModeBanner: false,
      theme: OmegaTheme.light(),
      highContrastTheme: OmegaTheme.highContrast(),
      locale: session.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        FallbackMaterialLocalizationsDelegate(),
        FallbackCupertinoLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: session.isAuthenticated ? const _WorkspaceHost() : const OnboardingScreen(),
    );
  }
}

class _WorkspaceHost extends ConsumerStatefulWidget {
  const _WorkspaceHost();

  @override
  ConsumerState<_WorkspaceHost> createState() => _WorkspaceHostState();
}

class _WorkspaceHostState extends ConsumerState<_WorkspaceHost> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final l10n = AppLocalizations.of(context);
    final navItems = buildRoleNavItems(session.roles, l10n);
    final safeIndex = _selectedIndex.clamp(0, navItems.length - 1);
    final activeRoute = navItems[safeIndex].route;

    final Widget body = switch (activeRoute) {
      '/dashboard' => const DashboardScreen(),
      '/school' => const SchoolConfigScreen(),
      '/admissions' => const AdmissionsScreen(),
      '/students' => const StudentsScreen(),
      '/attendance' => const AttendanceScreen(),
      '/fees' => const FeesScreen(),
      '/exams' => const ExamsScreen(),
      '/timetable' => const TimetableEventsScreen(),
      '/hr-payroll' => const HrPayrollScreen(),
      '/staff-self-service' => const StaffSelfServiceScreen(),
      '/campus' => const CampusOpsScreen(initialTabIndex: 0),
      '/campus-transport' => const CampusOpsScreen(initialTabIndex: 1),
      '/lms' => const LmsScreen(),
      '/documents' => const DocumentsScreen(),
      '/notices' => const NoticesScreen(),
      '/reports' => const ReportsScreen(),
      '/server' => const ServerManagerScreen(),
      '/parent' => const ParentPortalScreen(),
      _ => const DashboardScreen(),
    };

    return OmegaShellScaffold(
      schoolName: session.schoolName,
      academicYear: session.academicYear,
      navItems: navItems,
      selectedIndex: safeIndex,
      onDestinationSelected: (i) => setState(() => _selectedIndex = i),
      syncBanner: OfflineSyncBanner(
        isOffline: session.isOffline,
        pendingCommands: session.pendingSyncCount,
        lastSyncLabel: session.lastSyncLabel,
        onSyncPressed: () => ref.read(appSessionProvider.notifier).runLiveSync(),
      ),
      actions: [
        PopupMenuButton<Locale>(
          tooltip: l10n.t('language'),
          icon: const Icon(Icons.translate),
          onSelected: (loc) => ref.read(appSessionProvider.notifier).setLocale(loc),
          itemBuilder: (_) => AppLocalizations.supportedLocales
              .map((loc) => PopupMenuItem(value: loc, child: Text(AppLocalizations.localeDisplayName(loc))))
              .toList(),
        ),
        IconButton(
          tooltip: l10n.t('logout'),
          icon: const Icon(Icons.logout),
          onPressed: () => ref.read(appSessionProvider.notifier).logout(),
        ),
      ],
      body: body,
    );
  }
}
