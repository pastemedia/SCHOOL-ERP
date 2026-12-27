import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class _RosterEntry {
  final String enrolmentId;
  final String studentId;
  final String label;
  final String? recordId;
  final bool isLocked;
  String status;
  _RosterEntry({
    required this.enrolmentId,
    required this.studentId,
    required this.label,
    this.recordId,
    this.isLocked = false,
    this.status = 'Present',
  });
}

class AttendanceScreen extends ConsumerStatefulWidget {
  final String? initialSection;
  const AttendanceScreen({super.key,this.initialSection});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  final _rosterFilterCtrl = TextEditingController();
  String _slot = 'Morning';
  List<Map<String, dynamic>> _sections = [
    {'id': 'demo-sec', 'name': 'VIII-A (Demo)', 'academicYearId': 'demo-year'},
  ];
  String? _selectedSectionId = 'demo-sec';
  List<_RosterEntry> _roster = [
    _RosterEntry(enrolmentId: 'e1', studentId: 's1', label: 'ADM-2026-00001 • Thoiba Singh (Demo) • ꯊꯣꯏꯕ ꯁꯤꯡꯍ', status: 'Present'),
    _RosterEntry(enrolmentId: 'e2', studentId: 's2', label: 'ADM-2026-00002 • Linthoi Devi (Demo) • ꯂꯤꯟꯊꯣꯏ ꯗꯦꯕꯤ', status: 'Present'),
    _RosterEntry(enrolmentId: 'e3', studentId: 's3', label: 'ADM-2026-00003 • Aarav Sharma (Demo) • आरव शर्मा', status: 'Absent'),
    _RosterEntry(enrolmentId: 'e4', studentId: 's4', label: 'ADM-2026-00004 • Chingkheinganbi Chanu (Demo)', status: 'Late'),
  ];
  List<StudentSummary> _linkedChildren = const [
    StudentSummary(id: 'demo-c1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)'),
  ];
  String? _selectedChildId = 'demo-c1';
  Map<String, dynamic> _childAttSummary = const {'total': 25, 'present': 23, 'absent': 1, 'late': 1, 'excused': 0, 'attendancePercentage': 96.0};
  List<Map<String, dynamic>> _childAttRecords = const [
    {'sessionDate': '2026-04-12', 'sessionSlot': 'Morning', 'status': 'Present'},
    {'sessionDate': '2026-04-11', 'sessionSlot': 'Morning', 'status': 'Late'},
  ];
  String? _statusMsg;
  bool _loading = false;

  static const _statusToInt = {'Present': 0, 'Absent': 1, 'Late': 2, 'Excused': 3};
  static const _intToStatus = {0: 'Present', 1: 'Absent', 2: 'Late', 3: 'Excused'};

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _sections = [];
      _roster = [];
      _linkedChildren = [];
      _childAttRecords = [];
      _selectedSectionId = null;
      _selectedChildId = null;
      _childAttSummary = const {};
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _rosterFilterCtrl.dispose();
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  bool _isParentOrStudent(AppSessionState session) =>
      session.hasAnyRole(['Guardian', 'Student']) &&
      !session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher', 'Auditor']);

  Future<void> _loadChildAttendance(String studentId) async {
    if (!_isLive) {
      setState(() => _selectedChildId = studentId);
      return;
    }
    setState(() => _loading = true);
    try {
      final data = await ref.read(appSessionProvider.notifier).client!.getStudentAttendance(studentId);
      if (!mounted) return;
      setState(() {
        _selectedChildId = studentId;
        _childAttSummary = (data['summary'] as Map<String, dynamic>?) ?? const {};
        _childAttRecords = (data['records'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
        _statusMsg = null;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed to load child attendance: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _initLoad() async {
    if (!_isLive) return;
    final session = ref.read(appSessionProvider);
    final client = ref.read(appSessionProvider.notifier).client!;
    if (_isParentOrStudent(session)) {
      try {
        final children = await client.getStudents(pageSize: 50);
        final cid = children.any((c) => c.id == _selectedChildId)
            ? _selectedChildId
            : (children.isNotEmpty ? children.first.id : null);
        if (!mounted) return;
        setState(() {
          _linkedChildren = children;
          _selectedChildId = cid;
        });
        if (cid != null) await _loadChildAttendance(cid);
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Failed to load linked children: $e');
      }
      return;
    }
    try {
      final sections = await client.getSections();
      if (!mounted) return;
      setState(() {
        _sections = sections;
        _selectedSectionId = sections.any((s)=>s['id']==widget.initialSection) ? widget.initialSection : sections.isNotEmpty ? sections.first['id'].toString() : null;
      });
      if (_selectedSectionId != null) {
        await _loadRoster();
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed to load sections: $e');
    }
  }

  int _rosterRequest = 0;
  int _sessionVersion = 0;

  Future<void> _loadRoster() async {
    if (!_isLive || _selectedSectionId == null) return;
    final request = ++_rosterRequest;
    setState(() {
      _loading = true;
      _roster = [];
    });
    try {
      final data = await ref.read(appSessionProvider.notifier).client!.getSectionAttendance(
            _selectedSectionId!,
            date: _dateCtrl.text.trim(),
            sessionSlot: _slot,
          );
      final rawRoster = (data['roster'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final session = data['session'] as Map<String, dynamic>?;
      final sessionLocked = session?['isLocked'] == true || session?['status']?.toString() == 'Locked';
      final existingRecords = (session?['records'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final statusByEnrol = <String, String>{};
      final recordIdByEnrol = <String, String>{};
      final lockedByEnrol = <String, bool>{};
      for (final rec in existingRecords) {
        final eid = rec['enrolmentId']?.toString() ?? '';
        final rawSt = rec['status'];
        if (rawSt is int) {
          statusByEnrol[eid] = _intToStatus[rawSt] ?? 'Present';
        } else if (rawSt != null && _statusToInt.containsKey(rawSt.toString())) {
          statusByEnrol[eid] = rawSt.toString();
        }
        final rid = rec['id']?.toString();
        if (rid != null && rid.isNotEmpty) {
          recordIdByEnrol[eid] = rid;
        }
        lockedByEnrol[eid] = sessionLocked || rec['isLocked'] == true;
      }
      if (!mounted || request != _rosterRequest) return;
      setState(() {
        _sessionVersion = (session?['rowVersion'] as num?)?.toInt() ?? 0;
        _roster = rawRoster
            .map((r) {
              final eid = r['id']?.toString() ?? '';
              final sid = r['studentId']?.toString() ?? '';
              final adm = r['admissionNumber']?.toString() ?? '';
              final name = r['fullName']?.toString() ?? '';
              return _RosterEntry(
                enrolmentId: eid,
                studentId: sid,
                label: '$adm • $name',
                recordId: recordIdByEnrol[eid],
                isLocked: lockedByEnrol[eid] ?? false,
                status: statusByEnrol[eid] ?? 'Present',
              );
            })
            .toList();
        _statusMsg = _roster.isEmpty ? 'No active students enrolled in this section yet.' : null;
      });
    } catch (e) {
      if (mounted && request == _rosterRequest) setState(() => _statusMsg = 'Roster load failed: $e');
    } finally {
      if (mounted && request == _rosterRequest) setState(() => _loading = false);
    }
  }

  void _markAllPresent() {
    setState(() {
      for (final r in _roster) {
        if (!r.isLocked) r.status = 'Present';
      }
      _statusMsg = 'Marked all unlocked students Present (save to persist).';
    });
  }

  Future<void> _showMonthlySummaryDialog() async {
    final parts = _dateCtrl.text.trim().split('-');
    final year = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? DateTime.now().year) : DateTime.now().year;
    final month = parts.length > 1 ? (int.tryParse(parts[1]) ?? DateTime.now().month) : DateTime.now().month;

    Map<String, dynamic> summary;
    if (!_isLive || _selectedSectionId == null) {
      summary = {
        'year': year,
        'month': month,
        'totalRecords': _roster.length * 20,
        'presentCount': _roster.where((r) => r.status == 'Present').length * 19,
        'absentCount': _roster.where((r) => r.status == 'Absent').length * 10,
        'lateCount': _roster.where((r) => r.status == 'Late').length * 5,
        'excusedCount': _roster.where((r) => r.status == 'Excused').length * 3,
      };
    } else {
      try {
        summary = await ref.read(appSessionProvider.notifier).client!.getAttendanceMonthlySummary(
              sectionId: _selectedSectionId!,
              year: year,
              month: month,
            );
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Monthly summary failed: $e');
        return;
      }
    }

    if (!mounted) return;
    const labels = {
      'totalRecords': 'Total records',
      'presentCount': 'Present',
      'absentCount': 'Absent',
      'lateCount': 'Late',
      'excusedCount': 'Excused',
    };
    await showModuleDialog<void>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.fact_check_outlined,
        title: Text('Monthly Summary ($year-${month.toString().padLeft(2, '0')})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: summary.entries.where((e) => e.key != 'year' && e.key != 'month')
                .map((e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text(labels[e.key] ?? e.key, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Flexible(child: Text('${e.value}')),
                        ],
                      ),
                    ))
                .toList(),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _biometricImportDialog() async {
    final csvCtrl = TextEditingController(
      text: 'admission_number,date,in_time\nADM-2026-00001,${_dateCtrl.text.trim()},08:15\nADM-2026-00002,${_dateCtrl.text.trim()},08:45',
    );
    final cutoffCtrl = TextEditingController(text: '08:30');
    String previewSummary = '';
    bool busy = false;

    await showModuleDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.fact_check_outlined,
          title: const Text('Biometric Attendance CSV Import'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Supports eSSL / ZKTeco / generic CSV exports (columns: admission_number, date, in_time, optional status/session_slot).',
                      style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next,
                    controller: cutoffCtrl,
                    decoration: const InputDecoration(labelText: 'Late Cutoff (HH:mm)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: csvCtrl,
                    maxLines: 6,
                    decoration: const InputDecoration(labelText: 'Biometric CSV Data', border: OutlineInputBorder()),
                  ),
                  if (previewSummary.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Card(child: Padding(padding: const EdgeInsets.all(8), child: Text(previewSummary, style: const TextStyle(fontSize: 12)))),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (!_isLive) {
                        setModal(() => previewSummary = 'Dry-run preview (demo): 2 rows parsed against cutoff ${cutoffCtrl.text.trim()}.');
                        return;
                      }
                      setModal(() => busy = true);
                      try {
                        final res = await ref.read(appSessionProvider.notifier).client!.importBiometricAttendanceCsv(
                              csvCtrl.text,
                              lateCutoff: cutoffCtrl.text.trim(),
                              sessionSlot: _slot,
                              dryRun: true,
                            );
                        setModal(() => previewSummary =
                            'Preview: ${res['totalPunches']} punches • ${res['matchedStudents']} matched • ${res['unmatchedIdentifiers']} unmatched.');
                      } catch (e) {
                        setModal(() => previewSummary = 'Preview failed: $e');
                      } finally {
                        setModal(() => busy = false);
                      }
                    },
              child: const Text('Preview (Dry Run)'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (!_isLive) {
                        Navigator.pop(ctx);
                        if (mounted) setState(() => _statusMsg = 'Imported biometric CSV punches (demo).');
                        return;
                      }
                      setModal(() => busy = true);
                      try {
                        final res = await ref.read(appSessionProvider.notifier).client!.importBiometricAttendanceCsv(
                              csvCtrl.text,
                              lateCutoff: cutoffCtrl.text.trim(),
                              sessionSlot: _slot,
                              dryRun: false,
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadRoster();
                        if (mounted) {
                          setState(() => _statusMsg =
                              'Biometric import complete: ${res['matchedStudents']} matched, ${res['sessionsUpdated']} session(s) updated, ${res['skippedLockedSessions']} locked skipped.');
                        }
                      } catch (e) {
                        setModal(() {
                          busy = false;
                          previewSummary = 'Import failed: $e';
                        });
                      }
                    },
              child: const Text('Commit Import'),
            ),
          ],
        ),
      ),
    );
    csvCtrl.dispose();
    cutoffCtrl.dispose();
  }

  Future<void> _correctRecordDialog(_RosterEntry entry) async {
    if (entry.recordId == null) return;
    String newStatus = entry.status;
    final reasonCtrl = TextEditingController();
    String? err;
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.fact_check_outlined,
          title: Text('Correct Attendance • ${entry.label}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: newStatus,
                decoration: const InputDecoration(labelText: 'Corrected Status'),
                items: _statusToInt.keys.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) => setModal(() => newStatus = v ?? entry.status),
              ),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next,
                controller: reasonCtrl,
                decoration: InputDecoration(labelText: 'Audit Reason *', errorText: err),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) {
                  setModal(() => err = 'Audit reason is required.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Apply Correction'),
            ),
          ],
        ),
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true || !mounted) return;
    try {
      await ref.read(appSessionProvider.notifier).client!.correctAttendance(
            entry.recordId!,
            newStatus: _statusToInt[newStatus] ?? 0,
            reason: reason,
          );
      await _loadRoster();
      if (mounted) setState(() => _statusMsg = 'Corrected attendance for ${entry.label} to $newStatus.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Correction failed: $e');
    }
  }

  Future<void> _submit() async {
    final session = ref.read(appSessionProvider);
    final notifier = ref.read(appSessionProvider.notifier);
    final selectedSec = _sections.where((s) => s['id'].toString() == _selectedSectionId).firstOrNull;
    final itemsPayload = _roster
        .map((r) => {
              'enrolmentId': r.enrolmentId,
              'studentId': r.studentId,
              'status': _statusToInt[r.status] ?? 0,
            })
        .toList();

    if (selectedSec == null || _roster.isEmpty) {
      setState(() => _statusMsg = 'Select a section with enrolled students before saving.');
      return;
    }

    final batch = {
      'academicYearId': selectedSec['academicYearId'],
      'sectionId': selectedSec['id'],
      'sessionDate': _dateCtrl.text.trim(),
      'sessionSlot': _slot,
      'items': itemsPayload,
    };
    if (session.isOffline || !_isLive) {
      try {
        await notifier.enqueueOfflineAttendanceDraft(batch, baseVersion: _sessionVersion);
      } catch (_) {
        if (mounted) setState(() => _statusMsg = 'Draft held in memory only. Keep the app open and sync before leaving.');
        return;
      }
      if (mounted) {
        setState(() => _statusMsg = session.isDemoMode
          ? 'Attendance draft saved for this demo session.'
          : 'Attendance queued. Sync to confirm it on the server.');
      }
      return;
    }

    try {
      final res = await notifier.client!.saveAttendanceBatch({...batch, 'baseVersion': _sessionVersion});
      await _loadRoster();
      if (mounted) {
        setState(() => _statusMsg = 'Saved ${res['recordCount'] ?? itemsPayload.length} attendance record(s) atomically to server.');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Save failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);
    if (_isParentOrStudent(session)) {
      final safeChildId = _linkedChildren.any((c) => c.id == _selectedChildId)
          ? _selectedChildId
          : (_linkedChildren.isNotEmpty ? _linkedChildren.first.id : null);
      final pct = _childAttSummary['attendancePercentage'] ?? 0;
      final present = _childAttSummary['present'] ?? 0;
      final absent = _childAttSummary['absent'] ?? 0;
      final late = _childAttSummary['late'] ?? 0;
      final excused = _childAttSummary['excused'] ?? 0;

      return ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: moduleInsets(context),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ModuleHeading('Child Attendance History', icon: Icons.fact_check_outlined, color: const Color(0xFF006F65)),
              OutlinedButton.icon(
                onPressed: (_loading || safeChildId == null) ? null : () => _loadChildAttendance(safeChildId),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh'),
              ),
            ],
          ),
          if (_linkedChildren.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: 340,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: safeChildId,
                decoration: const InputDecoration(labelText: 'Child'),
                items: _linkedChildren
                    .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.admissionNumber} • ${c.fullName}', overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) _loadChildAttendance(v);
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Attendance: $pct%'),
              StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Present: $present'),
              StatusIndicatorBadge(level: (absent as num) > 0 ? OmegaHealthLevel.failed : OmegaHealthLevel.normal, label: 'Absent: $absent'),
              StatusIndicatorBadge(level: (late as num) > 0 ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal, label: 'Late: $late'),
              StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Excused: $excused'),
            ],
          ),
          if (_statusMsg != null) ...[
            const SizedBox(height: 10),
            Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
          ],
          const SizedBox(height: 12),
          Card(
            child: _childAttRecords.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('No attendance records posted yet.'))
                : Column(
                    children: _childAttRecords.map((rec) {
                      final st = rec['status']?.toString() ?? 'Present';
                      final level = st == 'Absent'
                          ? OmegaHealthLevel.failed
                          : (st == 'Late' ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal);
                      return ModuleRecord(
                        dense: true,
                        leading: const Icon(Icons.event_available_outlined, color: OmegaTheme.primaryNavy),
                        title: Text('${rec['sessionDate']} • ${rec['sessionSlot'] ?? 'Morning'}'),
                        subtitle: rec['remarks'] != null && rec['remarks'].toString().isNotEmpty ? Text('${rec['remarks']}') : null,
                        trailing: StatusIndicatorBadge(level: level, label: st),
                      );
                    }).toList(),
                  ),
          ),
        ],
      );
    }

    final cache = ref.watch(localCacheProvider);
    final canCorrectLocked = session.hasAnyRole(['SchoolAdmin', 'Principal']);
    final safeSectionId = _sections.any((s) => s['id'].toString() == _selectedSectionId)
        ? _selectedSectionId
        : (_sections.isNotEmpty ? _sections.first['id'].toString() : null);

    final presentCount = _roster.where((r) => r.status == 'Present').length;
    final absentCount = _roster.where((r) => r.status == 'Absent').length;
    final lateCount = _roster.where((r) => r.status == 'Late').length;
    final excusedCount = _roster.where((r) => r.status == 'Excused').length;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ModuleHeading(l10n.t('attendance'), icon: Icons.fact_check_outlined, color: const Color(0xFF006F65)),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _loading ? null : _biometricImportDialog,
                  icon: const Icon(Icons.fingerprint, size: 16),
                  label: const Text('Biometric CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _showMonthlySummaryDialog,
                  icon: const Icon(Icons.calendar_month_outlined, size: 16),
                  label: const Text('Monthly Summary'),
                ),
                OutlinedButton.icon(
                  onPressed: (_loading || _roster.isEmpty) ? null : _markAllPresent,
                  icon: const Icon(Icons.done_all, size: 16),
                  label: const Text('Mark All Present'),
                ),
                FilledButton.icon(
                  onPressed: _loading || _roster.isEmpty ? null : _submit,
                  icon: Icon(session.isOffline ? Icons.save_outlined : Icons.cloud_upload_outlined),
                  label: Text(session.isOffline ? 'Queue Offline Draft' : 'Save Attendance'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_sections.isNotEmpty)
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: safeSectionId,
                      decoration: const InputDecoration(labelText: 'Section'),
                      items: _sections
                          .map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}', overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        setState(() => _selectedSectionId = v);
                        _loadRoster();
                      },
                    ),
                  ),
                SizedBox(
                  width: 185,
                  child: TextField(textInputAction: TextInputAction.search,
                    controller: _dateCtrl,
                    decoration: InputDecoration(
                      labelText: 'Date (YYYY-MM-DD)',
                      suffixIcon: IconButton(
                        tooltip: 'Pick date',
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                        onPressed: () async {
                          final initial = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: initial,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now().add(const Duration(days: 30)),
                          );
                          if (picked != null && mounted) {
                            setState(() => _dateCtrl.text = picked.toIso8601String().substring(0, 10));
                            await _loadRoster();
                          }
                        },
                      ),
                    ),
                    onChanged: (_) {
                      if (_isLive) {
                        setState(() {
                        _rosterRequest++;
                        _roster = [];
                        _loading = false;
                      });
                      }
                    },
                    onSubmitted: (_) => _loadRoster(),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.today, size: 16),
                  label: const Text('Today'),
                  onPressed: () {
                    setState(() => _dateCtrl.text = DateTime.now().toIso8601String().substring(0, 10));
                    _loadRoster();
                  },
                ),
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _slot,
                    decoration: const InputDecoration(labelText: 'Slot'),
                    items: ['Morning', 'Afternoon'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                    onChanged: (v) {
                      setState(() => _slot = v ?? 'Morning');
                      _loadRoster();
                    },
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _loadRoster,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Load Roster'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const OmegaStepHint(
          text: 'Select a status or focus a student’s status buttons and press P (present), A (absent), L (late) or E (excused). Offline drafts sync automatically.',
        ),
        if (_roster.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Present: $presentCount'),
              StatusIndicatorBadge(level: absentCount > 0 ? OmegaHealthLevel.failed : OmegaHealthLevel.normal, label: 'Absent: $absentCount'),
              StatusIndicatorBadge(level: lateCount > 0 ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal, label: 'Late: $lateCount'),
              StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Excused: $excusedCount'),
              SizedBox(
                width: 240,
                child: TextField(textInputAction: TextInputAction.search,
                  controller: _rosterFilterCtrl,
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Name or ID',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
        ],
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
        ],
        const SizedBox(height: 12),
        Card(
          child: _roster.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('No students loaded for this section.'))
              : Builder(
                  builder: (_) {
                    final fq = _rosterFilterCtrl.text.trim().toLowerCase();
                    final visible = fq.isEmpty
                        ? _roster
                        : _roster.where((e) => e.label.toLowerCase().contains(fq)).toList();
                    if (visible.isEmpty) {
                      return const Padding(padding: EdgeInsets.all(16), child: Text('No students match your filter.'));
                    }
                    return Column(
                      children: visible
                          .map((entry) => Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Text(entry.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                                    Wrap(
                                      spacing: 8,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        CallbackShortcuts(
                                          bindings: {
                                            if (!entry.isLocked)
                                              for (final shortcut in {
                                                LogicalKeyboardKey.keyP: 'Present',
                                                LogicalKeyboardKey.keyA: 'Absent',
                                                LogicalKeyboardKey.keyL: 'Late',
                                                LogicalKeyboardKey.keyE: 'Excused',
                                              }.entries)
                                                SingleActivator(shortcut.key, includeRepeats: false):
                                                  () => setState(() => entry.status = shortcut.value),
                                          },
                                          child: SegmentedButton<String>(
                                            style: SegmentedButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 8)),
                                            segments: const [
                                              ButtonSegment(value: 'Present', tooltip: 'Present', label: Text('P')),
                                              ButtonSegment(value: 'Absent', tooltip: 'Absent', label: Text('A')),
                                              ButtonSegment(value: 'Late', tooltip: 'Late', label: Text('L')),
                                              ButtonSegment(value: 'Excused', tooltip: 'Excused', label: Text('E')),
                                            ],
                                            selected: {entry.status},
                                            onSelectionChanged: entry.isLocked
                                                ? null
                                                : (sel) => setState(() => entry.status = sel.first),
                                        )),
                                        if (entry.isLocked && canCorrectLocked && entry.recordId != null)
                                          TextButton.icon(
                                            onPressed: () => _correctRecordDialog(entry),
                                            icon: const Icon(Icons.edit_note, size: 16),
                                            label: const Text('Correct'),
                                          )
                                        else if (entry.isLocked)
                                          const StatusIndicatorBadge(level: OmegaHealthLevel.degraded, label: 'Locked'),
                                      ],
                                    ),
                                  ],
                                ),
                              ))
                          .toList(),
                    );
                  },
                ),
        ),
        if (cache.commands.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ModuleRecord(
                  title: Text('Pending / Conflict Draft Queue', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Never fabricated as confirmed server state until synced.'),
                ),
                ...cache.commands.map((c) => ModuleRecord(
                      dense: true,
                      leading: StatusIndicatorBadge(
                        level: c.status.name == 'conflict' ? OmegaHealthLevel.failed : OmegaHealthLevel.degraded,
                        label: c.status.name.toUpperCase(),
                      ),
                      title: Text(c.commandType),
                      subtitle: Text(c.serverMessage ?? 'Created ${c.createdAtLocal.toIso8601String().substring(11, 19)}'),
                    )),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
