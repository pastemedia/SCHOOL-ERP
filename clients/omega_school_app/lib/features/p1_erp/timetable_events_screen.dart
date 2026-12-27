import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class TimetableEventsScreen extends ConsumerStatefulWidget {
  const TimetableEventsScreen({super.key});

  @override
  ConsumerState<TimetableEventsScreen> createState() => _TimetableEventsScreenState();
}

class _TimetableEventsScreenState extends ConsumerState<TimetableEventsScreen> {
  final List<Map<String, String>> _slots = const [
    {'day': 'Monday', 'period': 'Period 1 (09:00–09:45)', 'subject': 'Mathematics', 'section': 'VIII-A', 'room': 'R-101'},
    {'day': 'Monday', 'period': 'Period 2 (09:45–10:30)', 'subject': 'Manipuri (Meiteilon)', 'section': 'VIII-A', 'room': 'R-101'},
    {'day': 'Tuesday', 'period': 'Period 1 (09:00–09:45)', 'subject': 'General Science', 'section': 'X-A', 'room': 'Lab-1'},
  ];

  List<Map<String, dynamic>> _events = const [
    {'title': 'Cheiraoba Holiday', 'startDate': '2026-04-14', 'category': 'Holiday', 'isHoliday': true},
    {'title': 'Annual Sports Meet', 'startDate': '2026-11-12', 'category': 'Activity', 'isHoliday': false},
  ];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEvents());
  }

  Future<void> _loadEvents() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final list = await notifier.client!.getSchoolEvents();
      if (mounted && list.isNotEmpty) setState(() => _events = list);
    } catch (_) {}
  }

  Future<void> _importCsvDialog() async {
    final ctrl = TextEditingController(
      text: 'Title,StartDate,EndDate,Category\nNingol Chakkouba,2026-11-10,2026-11-10,Holiday',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Holidays / Events CSV'),
        content: SizedBox(
          width: 480,
          child: TextField(controller: ctrl, maxLines: 5, decoration: const InputDecoration(labelText: 'CSV Rows')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _events = [
          ..._events,
          {'title': 'Ningol Chakkouba', 'startDate': '2026-11-10', 'category': 'Holiday', 'isHoliday': true},
        ];
        _statusMsg = 'Imported 1 holiday row (demo).';
      });
      return;
    }
    try {
      final res = await notifier.client!.importEventsCsv(ctrl.text);
      await _loadEvents();
      if (mounted) setState(() => _statusMsg = 'Imported ${res['importedCount']} event(s).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Import failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Timetable & School Calendar', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Clash Detection Active'),
              ],
            ),
            const SizedBox(height: 10),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [Tab(text: 'Timetable Slots'), Tab(text: 'Calendar & Holidays')],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    children: _slots.map((s) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.schedule, color: OmegaTheme.primaryNavy),
                            title: Text('${s['day']} • ${s['period']} — ${s['subject']}'),
                            subtitle: Text('Section: ${s['section']} • Room: ${s['room']}'),
                          ),
                        )).toList(),
                  ),
                  ListView(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(onPressed: _importCsvDialog, icon: const Icon(Icons.upload_file), label: const Text('Import Holidays CSV')),
                      ),
                      const SizedBox(height: 10),
                      ..._events.map((e) => Card(
                            child: ListTile(
                              leading: Icon(e['isHoliday'] == true ? Icons.beach_access : Icons.event, color: OmegaTheme.secondaryTeal),
                              title: Text('${e['title']}'),
                              subtitle: Text('${e['startDate']} • ${e['category']}'),
                            ),
                          )),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
