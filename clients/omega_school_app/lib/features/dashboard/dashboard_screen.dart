import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/role_navigation.dart';
import '../../core/storage/local_cache.dart';
import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  final ValueChanged<String>? onNavigateRoute;
  const DashboardScreen({super.key, this.onNavigateRoute});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _studentCount = 482;
  int _noticeCount = 4;
  int _pendingApps = 2;
  int _assignedSectionsCount = 2;
  int _myTimetableSlotsCount = 18;
  int _openAssignmentsCount = 3;
  num _receivablesTotal = 348500;
  String _dbStatus = 'up';
  String _backupStatus = 'verified';
  bool _loading = false;
  bool _hasSummary = false;
  String? _syncFeedback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshMetrics());
  }

  Future<void> _refreshMetrics() async {
    final notifier = ref.read(appSessionProvider.notifier);
    final session = ref.read(appSessionProvider);
    if (session.isDemoMode || notifier.client == null) return;

    setState(() => _loading = true);
    try {
      final summary = await notifier.client!.getDashboardSummary();
      if (!mounted) return;
      setState(() {
        _hasSummary = true;
        _dbStatus = summary['dbStatus']?.toString() ?? 'up';
        _studentCount = (summary['activeStudents'] as num?)?.toInt() ?? 0;
        _noticeCount = (summary['activeNotices'] as num?)?.toInt() ?? 0;
        _pendingApps = (summary['pendingApplications'] as num?)?.toInt() ?? 0;
        _assignedSectionsCount = (summary['assignedSectionsCount'] as num?)?.toInt() ?? 0;
        _myTimetableSlotsCount = (summary['myTimetableSlotsCount'] as num?)?.toInt() ?? 0;
        _openAssignmentsCount = (summary['openAssignmentsCount'] as num?)?.toInt() ?? 0;
        _receivablesTotal = (summary['totalReceivables'] as num?) ?? 0;
        _backupStatus =
            summary['lastBackupVerified'] == true ? 'verified' : (summary['lastBackupStatus']?.toString() ?? 'none');
      });
    } catch (_) {
      if (mounted) setState(() => _dbStatus = 'unreachable');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _syncNow() async {
    try {
      final res = await ref.read(appSessionProvider.notifier).runLiveSync();
      if (mounted) {
        setState(() => _syncFeedback =
          'Sync complete: ${res.accepted} accepted, ${res.conflicts} conflict(s), ${res.rejected} rejected.');
      }
    } catch (e) {
      if (mounted) setState(() => _syncFeedback = 'Sync interrupted. Review pending drafts and retry.');
    }
  }

  Future<void> _review(PendingSyncCommand draft) async {
    final payload = draft.payload;
    final entries = (payload['items'] as List? ?? []).cast<Map>();
    final id = payload['sectionId'].toString();
    final date = payload['sessionDate'].toString();
    final slot = payload['sessionSlot']?.toString() ?? 'Morning';
    final notifier = ref.read(appSessionProvider.notifier);
    if (notifier.client == null || ref.read(appSessionProvider).isDemoMode) return;
    try {
      final live = await notifier.client!.getSectionAttendance(id, date: date, sessionSlot: slot);
      if (!mounted) return;
      final session = live['session'] as Map?;
      final names = {for (final r in live['roster'] as List? ?? []) r['id']: r['fullName']};
      final records = {for (final r in session?['records'] as List? ?? []) r['enrolmentId']: r['status']};
      const statuses = ['Present','Absent','Late','Excused'];
      String label(dynamic v) => v is int && v >= 0 && v < statuses.length ? statuses[v] : v?.toString() ?? 'Unmarked';
      final discard = await showModuleDialog<bool>(context: context, builder: (ctx) => ModuleDialog(
        icon: Icons.compare_arrows, title: Text('$date • $slot'),
        content: Column(mainAxisSize:MainAxisSize.min, children:[
          const Text('Compare this draft with the server. Keep it until any corrections are saved in Attendance.'),
          for (final e in entries) ListTile(
            title:Text(names[e['enrolmentId']]?.toString() ?? 'No longer enrolled'),
            subtitle:Text("Draft: ${label(e['status'])} • Server: ${label(records[e['enrolmentId']])}")),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Discard draft')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep draft')),
        ],
      ));
      if (discard != true || !mounted) return;
      if (await confirmDestructiveDialog(context, title:'Discard this attendance draft?',
          message:'The server records will stay unchanged. This device copy will be deleted.', confirmLabel:'Discard')) {
        await notifier.removeReviewedDraft(draft.clientCommandId);
      }
    } catch (_) {
      if (mounted) setState(() => _syncFeedback = 'Could not compare this draft. Reconnect and check class access.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final cache = ref.watch(localCacheProvider);
    final l10n = AppLocalizations.of(context);
    final isTeacherOnly = session.hasAnyRole(['Teacher']) &&
        !session.hasAnyRole(['SchoolAdmin', 'Principal', 'Accountant', 'Cashier', 'Auditor']);
    final isFinanceOnly =
        session.hasAnyRole(['Cashier', 'Accountant']) && !session.hasAnyRole(['SchoolAdmin', 'Principal']);

    final quickActions = isTeacherOnly
        ? const [
            (
              Icons.fact_check_outlined,
              'Take Attendance',
              'Mark today’s P / A / L / E or import biometric CSV',
              '/attendance',
              OmegaTheme.secondaryTeal
            ),
            (
              Icons.assignment_outlined,
              'Enter Exam Marks',
              'Record scores (AB / EX kept separate from 0)',
              '/exams',
              Color(0xFF7146B5)
            ),
            (
              Icons.assignment_turned_in_outlined,
              'Homework & Quizzes',
              'Post assignments or auto-graded MCQ quizzes',
              '/lms',
              OmegaTheme.primaryNavy
            ),
            (
              Icons.schedule_outlined,
              'My Timetable',
              'View your assigned classes and periods',
              '/timetable',
              OmegaTheme.secondaryTeal
            ),
            (
              Icons.badge_outlined,
              'My Leave & Payslips',
              'Apply for leave or download A5 payslips',
              '/staff-self-service',
              OmegaTheme.primaryNavy
            ),
          ]
        : isFinanceOnly
            ? const [
                (
                  Icons.payments_outlined,
                  'Collect Fee & Receipt',
                  'Record cash, UPI QR, or bank payment',
                  '/fees',
                  OmegaTheme.secondaryTeal
                ),
                (
                  Icons.account_balance_wallet_outlined,
                  'Staff Payroll',
                  'Review runs, post journals, print payslips',
                  '/hr-payroll',
                  Color(0xFF7146B5)
                ),
                (
                  Icons.account_balance_outlined,
                  'Export Tally XML',
                  'One-click vouchers for Tally Prime / ERP 9',
                  '/reports',
                  OmegaTheme.primaryNavy
                ),
              ]
            : const [
                (
                  Icons.payments_outlined,
                  'Collect Fee & Receipt',
                  'Cash, UPI QR, hostel/bus billing & receipts',
                  '/fees',
                  OmegaTheme.secondaryTeal
                ),
                (
                  Icons.fact_check_outlined,
                  'Take Attendance',
                  'Mark register or import biometric CSV',
                  '/attendance',
                  OmegaTheme.primaryNavy
                ),
                (
                  Icons.how_to_reg_outlined,
                  'Admissions',
                  'Walk-in or bulk CSV student enrolment',
                  '/admissions',
                  Color(0xFF7146B5)
                ),
                (
                  Icons.campaign_outlined,
                  'Send Notice',
                  'Broadcast school or class circulars',
                  '/notices',
                  Color(0xFFAE4929)
                ),
                (
                  Icons.bar_chart_outlined,
                  'Tally & UDISE+ Exports',
                  'Accounting XML, UDISE+, APAAR & Excel',
                  '/reports',
                  Color(0xFF3057B2)
                ),
                (
                  Icons.dns_outlined,
                  'Backups & QR Pairing',
                  'Encrypted .obkp backup, MFA & devices',
                  '/server',
                  OmegaTheme.secondaryTeal
                ),
              ];

    final showMetrics = session.isDemoMode || _hasSummary;
    final available = buildRoleNavItems(session.roles, l10n).map((item) => item.route).toSet();
    final compact = MediaQuery.sizeOf(context).width < 600;
    return ListView(
      padding: EdgeInsets.all(compact ? 12 : 24),
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(colors: [OmegaTheme.primaryNavy, Color(0xFF116962)]),
          ),
          padding: EdgeInsets.all(compact ? 16 : 24),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l10n.t('dashboard'),
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StatusIndicatorBadge(
                  level: session.isOffline
                      ? OmegaHealthLevel.degraded
                      : (!showMetrics && _dbStatus == 'up'
                          ? OmegaHealthLevel.maintenance
                          : _dbStatus == 'up'
                              ? OmegaHealthLevel.normal
                              : OmegaHealthLevel.failed),
                  label: session.isOffline
                      ? 'Offline Cache Active'
                      : (session.isDemoMode
                          ? 'Demo Workspace'
                          : !showMetrics && _dbStatus == 'up'
                              ? 'Awaiting data'
                              : 'DB: $_dbStatus'),
                ),
                if (!isTeacherOnly && showMetrics)
                  StatusIndicatorBadge(
                    level: _backupStatus == 'verified' ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                    label: 'Backup: $_backupStatus',
                  ),
              ]),
            ])),
            if (!session.isDemoMode && ref.read(appSessionProvider.notifier).client != null)
              IconButton.filledTonal(
                tooltip: 'Refresh',
                onPressed: _loading ? null : _refreshMetrics,
                icon: _loading
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        if (!showMetrics)
          const Card(
              child: ListTile(
            leading: Icon(Icons.cloud_outlined),
            title: Text('Waiting for school data'),
            subtitle: Text('Check your connection and refresh if the summary does not load.'),
          ))
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final crossAxis = constraints.maxWidth >= 900 * scale ? 4 : (constraints.maxWidth >= 340 * scale ? 2 : 1);
              final cards = isTeacherOnly
                  ? [
                      _KpiCard(
                          title: 'Assigned Classes',
                          value: '$_assignedSectionsCount',
                          subtitle: 'Session ${session.academicYear}',
                          icon: Icons.class_outlined),
                      _KpiCard(
                          title: 'My Weekly Periods',
                          value: '$_myTimetableSlotsCount',
                          subtitle: 'Active timetable slots',
                          icon: Icons.schedule_outlined),
                      _KpiCard(
                          title: 'Open Homework',
                          value: '$_openAssignmentsCount',
                          subtitle: 'Due today or later',
                          icon: Icons.assignment_turned_in_outlined),
                      _KpiCard(
                          title: 'Active Notices',
                          value: '$_noticeCount',
                          subtitle: '${session.pendingSyncCount} offline draft(s)',
                          icon: Icons.campaign_outlined),
                    ]
                  : [
                      _KpiCard(
                          title: 'Active Students',
                          value: '$_studentCount',
                          subtitle: 'Session ${session.academicYear}',
                          icon: Icons.people),
                      _KpiCard(
                          title: 'Pending Admissions',
                          value: '$_pendingApps',
                          subtitle: '$_noticeCount active notice(s)',
                          icon: Icons.how_to_reg_outlined),
                      _KpiCard(
                          title: 'Open Receivables',
                          value: formatInr(_receivablesTotal),
                          subtitle: 'Double-entry INR',
                          icon: Icons.payments),
                      _KpiCard(
                        title: 'Offline Queue',
                        value: '${session.pendingSyncCount}',
                        subtitle: '${session.conflictSyncCount} conflict(s)',
                        icon: Icons.sync,
                      ),
                    ];
              return GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxis,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 146 * scale.clamp(1.0, double.infinity),
                ),
                children: cards,
              );
            },
          ),
        if (_hasSummary && !session.isDemoMode && available.contains('/school') && _studentCount == 0) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('First-Time School Setup Checklist',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 6),
                  const Text('Follow these 4 simple steps to get your school running smoothly:',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                          label: const Text('1. School Profile & Classes'),
                          onPressed: () => widget.onNavigateRoute?.call('/school')),
                      ActionChip(
                          label: const Text('2. Add / Import Students'),
                          onPressed: () => widget.onNavigateRoute?.call('/students')),
                      ActionChip(
                          label: const Text('3. Configure Fee Heads'),
                          onPressed: () => widget.onNavigateRoute?.call('/fees')),
                      ActionChip(
                          label: const Text('4. Take Attendance'),
                          onPressed: () => widget.onNavigateRoute?.call('/attendance')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text('Quick Tasks', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 960 ? 3 : (constraints.maxWidth >= 560 ? 2 : 1);
            final tileWidth = (constraints.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: quickActions
                  .where((a) => available.contains(a.$4))
                  .map(
                    (a) => SizedBox(
                      width: tileWidth,
                      child: OmegaQuickActionTile(
                        icon: a.$1,
                        title: a.$2,
                        subtitle: a.$3,
                        accentColor: a.$5,
                        onTap: () => widget.onNavigateRoute?.call(a.$4),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 16),
        if (session.isOffline || session.pendingSyncCount > 0 || cache.commands.isNotEmpty || _syncFeedback != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (session.isOffline)
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(Icons.sync_alt, color: OmegaTheme.primaryNavy),
                        Text(l10n.t('offlineDraftNotice'), style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: session.isOffline ? null : _syncNow,
                    icon: const Icon(Icons.cloud_sync_outlined, size: 18),
                    label: const Text('Sync Queue Now'),
                  ),
                  if (_syncFeedback != null) ...[
                    const SizedBox(height: 10),
                    OmegaFeedbackBanner(
                      message: _syncFeedback!,
                      onDismiss: () => setState(() => _syncFeedback = null),
                    ),
                  ],
                  if (cache.commands.isNotEmpty) ...[
                    const Divider(height: 18),
                    const Text('Queued Local Commands:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    ...cache.commands.map((c) => ListTile(
                          dense: true,
                          leading: Icon(
                            c.status.name == 'conflict' ? Icons.warning_amber : Icons.schedule,
                            size: 18,
                            color: c.status.name == 'conflict' ? OmegaTheme.accentAmber : OmegaTheme.primaryNavy,
                          ),
                          title: Text("${c.payload['sessionDate']} • ${c.status.name.toUpperCase()}"),
                          onTap: session.isOffline || session.isDemoMode ? null : () => _review(c),
                          subtitle:
                              Text(c.serverMessage ?? 'Base v${c.baseVersion} • ${c.clientCommandId.substring(0, 8)}'),
                        )),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  const _KpiCard({required this.title, required this.value, required this.subtitle, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF475569), fontWeight: FontWeight.w600)),
                ),
                Icon(icon, size: 21, color: OmegaTheme.secondaryTeal),
              ],
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: OmegaTheme.primaryNavy)),
              ),
            ),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
          ],
        ),
      ),
    );
  }
}
