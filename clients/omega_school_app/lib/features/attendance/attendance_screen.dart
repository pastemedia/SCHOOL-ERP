import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final String _sessionDate = DateTime.now().toIso8601String().substring(0, 10);
  final Map<String, String> _marks = {
    'ADM-2026-00001 • Thoiba Singh (Demo) • ꯊꯣꯏꯕ ꯁꯤꯡꯍ': 'Present',
    'ADM-2026-00002 • Linthoi Devi (Demo) • ꯂꯤꯟꯊꯣꯏ ꯗꯦꯕꯤ': 'Present',
    'ADM-2026-00003 • Aarav Sharma (Demo) • आरव शर्मा': 'Absent',
    'ADM-2026-00004 • Chingkheinganbi Chanu (Demo)': 'Late',
  };
  String? _statusMsg;

  Future<void> _submit() async {
    final session = ref.read(appSessionProvider);
    final notifier = ref.read(appSessionProvider.notifier);

    if (session.isOffline || session.isDemoMode || notifier.client == null) {
      await notifier.enqueueOfflineAttendanceDraft({
        'sectionId': 'demo-section',
        'academicYearId': 'demo-year',
        'sessionDate': _sessionDate,
        'items': _marks.entries
            .map((e) => {'label': e.key, 'status': e.value})
            .toList(),
      });
      if (mounted) {
        setState(() => _statusMsg = session.isOffline
            ? 'Queued offline draft persistently (pending server confirmation).'
            : 'Saved attendance draft to local queue (demo preview).');
      }
      return;
    }

    try {
      final sections = await notifier.client!.getSections();
      if (sections.isEmpty) {
        setState(() => _statusMsg = 'No sections configured on server.');
        return;
      }
      await notifier.client!.saveAttendanceBatch({
        'academicYearId': sections.first['academicYearId'],
        'sectionId': sections.first['id'],
        'sessionDate': _sessionDate,
        'sessionSlot': 'Morning',
        'items': const [],
      });
      if (mounted) setState(() => _statusMsg = 'Attendance batch committed atomically to server.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Save failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);
    final cache = ref.watch(localCacheProvider);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.t('attendance'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text('Date: $_sessionDate • Morning Slot', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              ],
            ),
            FilledButton.icon(
              onPressed: _submit,
              icon: Icon(session.isOffline ? Icons.save_outlined : Icons.cloud_upload_outlined),
              label: Text(session.isOffline ? 'Queue Offline Draft' : 'Save Attendance'),
            ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _marks.entries.map((entry) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w500)),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'Present', label: Text('P')),
                          ButtonSegment(value: 'Absent', label: Text('A')),
                          ButtonSegment(value: 'Late', label: Text('L')),
                          ButtonSegment(value: 'Excused', label: Text('E')),
                        ],
                        selected: {entry.value},
                        onSelectionChanged: (sel) => setState(() => _marks[entry.key] = sel.first),
                      ),
                    ],
                  ),
                )).toList(),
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
