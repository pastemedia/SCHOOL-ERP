import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import 'core/role_navigation.dart';
import 'core/state/app_state.dart';
import 'core/ux/screen_help_guide.dart';
import 'features/admissions/admissions_screen.dart';
import 'features/attendance/attendance_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/documents/documents_screen.dart';
import 'features/exams/exams_screen.dart';
import 'features/fees/fees_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/notices/notices_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/p1_erp/office_screen.dart';
import 'features/p1_erp/campus_ops_screen.dart';
import 'features/p1_erp/hr_payroll_screen.dart';
import 'features/smartboards/smartboards.dart';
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

class _OmegaSchoolAppState extends ConsumerState<OmegaSchoolApp> with WidgetsBindingObserver {
  Timer? _monitor;
  bool _foreground = true;

  void _schedule() {
    _monitor?.cancel();
    if (!_foreground || !mounted) return;
    final session = ref.read(appSessionProvider);
    if (!session.isPaired || session.deviceId.isEmpty ||
        (session.isAuthenticated && session.isDemoMode)) return;
    _monitor = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(ref.read(appSessionProvider.notifier).checkConnection());
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(appSessionProvider.notifier).checkConnection(startup:true));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedule();
    if (_foreground) unawaited(ref.read(appSessionProvider.notifier).checkConnection());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _monitor?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appSessionProvider.select((s) => (s.deviceId,s.isPaired,s.isAuthenticated)), (_, next) => _schedule());
    final session = ref.watch(appSessionProvider);

    final warnings = ref.watch(secureVaultProvider).storageWarning;
    return MaterialApp(
      key: ValueKey(session.isAuthenticated),
      title: 'Omega School ERP',
      debugShowCheckedModeBanner: false,
      theme: session.highContrast ? OmegaTheme.highContrast() : OmegaTheme.light(),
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
      builder: (context, child) => ValueListenableBuilder<String?>(
        valueListenable: warnings,
        child: child,
        builder: (context, warning, page) => Column(children: [
          if (warning != null)
            Material(color: Theme.of(context).colorScheme.errorContainer,
              child: SafeArea(bottom: false, child: Padding(
                padding: const EdgeInsets.all(12),
                child: Semantics(liveRegion: true, child: Text(warning)),
              ))),
          Expanded(child: page!),
        ]),
      ),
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

  void _navigateToRoute(String route, List<OmegaNavItem> navItems) {
    final idx = navItems.indexWhere((n) => n.route == route);
    if (idx >= 0) {
      setState(() => _selectedIndex = idx);
    }
  }

  Future<void> _openQuickJumpDialog(List<OmegaNavItem> navItems) async {
    final chosenIndex = await showDialog<int>(
      context: context,
      builder: (_) => _QuickJumpDialog(navItems: navItems),
    );
    if (chosenIndex != null && mounted) {
      setState(() => _selectedIndex = chosenIndex);
    }
  }

  Future<void> _openHelpDialog(String activeRoute) async {
    final guide = guideForRoute(activeRoute);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final session = ref.watch(appSessionProvider);
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.help_outline, color: OmegaTheme.primaryNavy),
                const SizedBox(width: 8),
                Expanded(child: Text(guide.title, overflow: TextOverflow.ellipsis)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(guide.summary, style: const TextStyle(color: Color(0xFF475569), fontSize: 13)),
                    const SizedBox(height: 12),
                    const Text(
                        'Ctrl / ⌘ K   Find a feature    •    F1   Help\nAlt + Page Up / Down   Switch tabs\nTab / Shift + Tab   Move between controls'),
                    const SizedBox(height: 12),
                    ...guide.steps.asMap().entries.map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 10,
                                  backgroundColor: const Color(0xFFE6F0F8),
                                  child: Text('${e.key + 1}',
                                      style: const TextStyle(
                                          fontSize: 11, fontWeight: FontWeight.w700, color: OmegaTheme.primaryNavy)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(e.value, style: const TextStyle(fontSize: 13))),
                              ],
                            ),
                          ),
                        ),
                    const Divider(height: 20),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('High-Contrast Mode',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                      subtitle: const Text('Stronger borders and text contrast for bright offices.',
                          style: TextStyle(fontSize: 11.5)),
                      value: session.highContrast,
                      onChanged: (v) => ref.read(appSessionProvider.notifier).setHighContrast(v),
                    ),
                    Text(
                      'Signed in as: ${session.userName.isEmpty ? 'User' : session.userName} (${session.roles.join(', ')})',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Got it')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmLogout(AppSessionState session) async {
    final hasPending = session.pendingSyncCount > 0;
    final ok = await confirmDestructiveDialog(
      context,
      title: 'Sign out of Omega School ERP?',
      message: hasPending
          ? 'You have ${session.pendingSyncCount} unsaved offline draft(s). Signing out will permanently delete them from this device. Sync first or cancel!'
          : 'Your session and cached data on this device will be cleared safely.',
      confirmLabel: 'Sign Out',
    );
    if (ok && mounted) {
      await ref.read(appSessionProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final l10n = AppLocalizations.of(context);
    final navItems = buildRoleNavItems(session.roles, l10n);
    final safeIndex = _selectedIndex.clamp(0, navItems.length - 1);
    final activeRoute = navItems[safeIndex].route;

    final Widget body = switch (activeRoute) {
      '/dashboard' => DashboardScreen(onNavigateRoute: (r) => _navigateToRoute(r, navItems)),
      '/school' => const SchoolConfigScreen(),
      '/admissions' => const AdmissionsScreen(),
      '/students' => const StudentsScreen(),
      '/attendance' => const AttendanceScreen(),
      '/fees' => const FeesScreen(),
      '/exams' => const ExamsScreen(),
      '/timetable' => const TimetableEventsScreen(),
      '/hr-payroll' => const HrPayrollScreen(),
      '/staff-self-service' => const StaffSelfServiceScreen(),
      '/office' => const OfficeScreen(),
      '/campus' => const CampusOpsScreen(initialTabIndex: 0),
      '/campus-transport' => const CampusOpsScreen(initialTabIndex: 1),
      '/smartboards' => Smartboards(scope:session.isDemoMode?'':'board.${session.schoolId}.${session.userId}',client: session.isDemoMode ? null : ref.read(appSessionProvider.notifier).client, endpoint: session.serverEndpoint, manager: session.hasAnyRole(['SchoolAdmin','Principal'])),
      '/lms' => const LmsScreen(),
      '/documents' => const DocumentsScreen(),
      '/chat' => ChatScreen(api:ref.read(appSessionProvider.notifier).client,demo:session.isDemoMode,parent:session.hasAnyRole(['Guardian'])),
      '/notices' => const NoticesScreen(),
      '/reports' => const ReportsScreen(),
      '/server' => const ServerManagerScreen(),
      '/parent' => const ParentPortalScreen(),
      _ => DashboardScreen(onNavigateRoute: (r) => _navigateToRoute(r, navItems)),
    };

    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => _openQuickJumpDialog(navItems),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => _openQuickJumpDialog(navItems),
          const SingleActivator(LogicalKeyboardKey.f1): () => _openHelpDialog(activeRoute),
        },
        child: Focus(
            autofocus: true,
            skipTraversal: true,
            child: OmegaShellScaffold(
              schoolName: session.schoolName,
              academicYear: session.academicYear,
              navItems: navItems,
              selectedIndex: safeIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              syncBanner: OfflineSyncBanner(
                isOffline: session.isOffline,
                pendingCommands: session.pendingSyncCount,
                lastSyncLabel: session.lastSyncLabel,
                onSyncPressed: () async {
                  try {
                    final result = await ref.read(appSessionProvider.notifier).runLiveSync();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
                      '${result.accepted} accepted • ${ref.read(appSessionProvider).conflictSyncCount} need review on the dashboard')));
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Sync interrupted. Check your connection and retry.')));
                    }
                  }
                },
              ),
              actions: [
                if (MediaQuery.sizeOf(context).width >= 960)
                  Tooltip(
                      message: 'Find feature',
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.search),
                        label: Text(Theme.of(context).platform == TargetPlatform.macOS
                            ? 'Find feature    ⌘ K'
                            : 'Find feature    Ctrl K'),
                        onPressed: () => _openQuickJumpDialog(navItems),
                      ))
                else
                  IconButton(
                    tooltip: 'Find feature',
                    icon: const Icon(Icons.search),
                    onPressed: () => _openQuickJumpDialog(navItems),
                  ),
                IconButton(
                  tooltip: 'Help & Guide',
                  icon: const Icon(Icons.help_outline),
                  onPressed: () => _openHelpDialog(activeRoute),
                ),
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
                  onPressed: () => _confirmLogout(session),
                ),
              ],
              body: body,
            )));
  }
}

class _QuickJumpDialog extends StatefulWidget {
  final List<OmegaNavItem> navItems;
  const _QuickJumpDialog({required this.navItems});

  @override
  State<_QuickJumpDialog> createState() => _QuickJumpDialogState();
}

class _QuickJumpDialogState extends State<_QuickJumpDialog> {
  int _highlight = 0;
  final _selectedKey = GlobalKey();

  void _select(int index) {
    setState(() => _highlight = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedKey.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: .5);
    });
  }

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<int> _matchingModules() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final matches = <int>[];
    for (var i = 0; i < widget.navItems.length; i++) {
      final item = widget.navItems[i];
      final haystack = '${item.label} ${item.route} ${keywordsForRoute(item.route).join(' ')}'.toLowerCase();
      if (q.isEmpty || haystack.contains(q)) {
        matches.add(i);
      }
    }

    return matches;
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matchingModules();
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      title: const Text('Find Feature'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () {
                    if (_highlight + 1 < matches.length) _select(_highlight + 1);
                  },
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () {
                    if (_highlight > 0) _select(_highlight - 1);
                  },
                },
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Try "tally", "bus", "quiz", "backup", "fee"...',
                  ),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) {
                    // Submitting can precede the rebuild after a search edit.
                    final current = _matchingModules();
                    if (_highlight < current.length) Navigator.of(context).pop(current[_highlight]);
                  },
                  onChanged: (_) => _select(0),
                )),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: matches.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No matching module for your account role.'),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: matches.map((navIdx) {
                          final item = widget.navItems[navIdx];
                          final highlighted = matches[_highlight] == navIdx;
                          return ListTile(
                            key: highlighted ? _selectedKey : ValueKey(navIdx),
                            selected: highlighted,
                            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
                            leading: ModuleThumbnail(icon: item.icon),
                            title: Text(item.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              guideForRoute(item.route).summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.of(context).pop(navIdx),
                          );
                        }).toList(),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}
