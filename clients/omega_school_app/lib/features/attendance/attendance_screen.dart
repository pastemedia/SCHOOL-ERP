import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class _RosterEntry {
  final String enrolmentId;
  final String studentId;
  final String label;
  String status;
  _RosterEntry({
    required this.enrolmentId,
    required this.studentId,
    required this.label,
    this.status = 'Present',
  });
}

class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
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
  String? _statusMsg;
  bool _loading = false;

  static const _statusToInt = {'Present': 0, 'Absent': 1, 'Late': 2, 'Excused': 3};
  static const _intToStatus = {0: 'Present', 1: 'Absent', 2: 'Late', 3: 'Excused'};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _initLoad() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final sections = await client.getSections();
      if (!mounted) return;
      setState(() {
        _sections = sections;
        _selectedSectionId = sections.isNotEmpty ? sections.first['id'].toString() : null;
      });
      if (_selectedSectionId != null) {
        await _loadRoster();
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed to load sections: $e');
    }
  }

  Future<void> _loadRoster() async {
    if (!_isLive || _selectedSectionId == null) return;
    setState(() => _loading = true);
    try {
      final data = await ref.read(appSessionProvider.notifier).client!.getSectionAttendance(
            _selectedSectionId!,
            date: _dateCtrl.text.trim(),
            sessionSlot: _slot,
          );
      final rawRoster = (data['roster'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final session = data['session'] as Map<String, dynamic>?;
      final existingRecords = (session?['records'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final statusByEnrol = <String, String>{};
      for (final rec in existingRecords) {
        final eid = rec['enrolmentId']?.toString() ?? '';
        final rawSt = rec['status'];
        if (rawSt is int) {
          statusByEnrol[eid] = _intToStatus[rawSt] ?? 'Present';
        } else if (rawSt != null && _statusToInt.containsKey(rawSt.toString())) {
          statusByEnrol[eid] = rawSt.toString();
        }
      }
      if (!mounted) return;
      setState(() {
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
                status: statusByEnrol[eid] ?? 'Present',
              );
            })
            .toList();
        _statusMsg = _roster.isEmpty ? 'No active students enrolled in this section yet.' : null;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Roster load failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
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

    if (session.isOffline || !_isLive) {
      await notifier.enqueueOfflineAttendanceDraft({
        'sectionId': _selectedSectionId ?? 'demo-section',
        'academicYearId': selectedSec?['academicYearId'] ?? 'demo-year',
        'sessionDate': _dateCtrl.text.trim(),
        'sessionSlot': _slot,
        'items': itemsPayload,
      });
      if (mounted) {
        setState(() => _statusMsg = session.isOffline
            ? 'Queued ${_roster.length} offline attendance mark(s) persistently (pending server confirmation).'
            : 'Saved ${_roster.length} attendance draft mark(s) to local queue (demo preview).');
      }
      return;
    }

    if (selectedSec == null || _roster.isEmpty) {
      setState(() => _statusMsg = 'Select a section with enrolled students before saving.');
      return;
    }

    try {
      final res = await notifier.client!.saveAttendanceBatch({
        'academicYearId': selectedSec['academicYearId'],
        'sectionId': selectedSec['id'],
        'sessionDate': _dateCtrl.text.trim(),
        'sessionSlot': _slot,
        'items': itemsPayload,
      });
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
    final cache = ref.watch(localCacheProvider);
    final safeSectionId = _sections.any((s) => s['id'].toString() == _selectedSectionId)
        ? _selectedSectionId
        : (_sections.isNotEmpty ? _sections.first['id'].toString() : null);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.t('attendance'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            FilledButton.icon(
              onPressed: _loading ? null : _submit,
              icon: Icon(session.isOffline ? Icons.save_outlined : Icons.cloud_upload_outlined),
              label: Text(session.isOffline ? 'Queue Offline Draft' : 'Save Attendance'),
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
                  width: 150,
                  child: TextField(
                    controller: _dateCtrl,
                    decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'),
                    onSubmitted: (_) => _loadRoster(),
                  ),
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
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: _roster.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('No students loaded for this section.'))
              : Column(
                  children: _roster
                      .map((entry) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Text(entry.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                                SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment(value: 'Present', label: Text('P')),
                                    ButtonSegment(value: 'Absent', label: Text('A')),
                                    ButtonSegment(value: 'Late', label: Text('L')),
                                    ButtonSegment(value: 'Excused', label: Text('E')),
                                  ],
                                  selected: {entry.status},
                                  onSelectionChanged: (sel) => setState(() => entry.status = sel.first),
                                ),
                              ],
                            ),
                          ))
                      .toList(),
                ),
        ),
        if (cache.commands.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  title: Text('Pending / Conflict Draft Queue', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Never fabricated as confirmed server state until synced.'),
                ),
                ...cache.commands.map((c) => ListTile(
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
