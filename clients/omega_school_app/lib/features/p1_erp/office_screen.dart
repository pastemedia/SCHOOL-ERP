import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../core/workflow_form.dart';

class OfficeScreen extends ConsumerStatefulWidget {
  const OfficeScreen({super.key});
  @override
  ConsumerState<OfficeScreen> createState() => _OfficeState();
}

class _OfficeState extends ConsumerState<OfficeScreen> {
  static const registers = [
    ('overview', 'Overview', Icons.insights, ''),
    ('campuses', 'Campuses', Icons.domain_outlined, 'Add campus'),
    ('visits', 'Visitors', Icons.badge_outlined, 'Check in'),
    (
      'presence',
      'Staff attendance',
      Icons.fact_check_outlined,
      'Mark attendance'
    ),
    ('assets', 'Assets', Icons.devices_outlined, 'Register asset'),
    (
      'cases',
      'Health & discipline',
      Icons.health_and_safety_outlined,
      'Open case'
    ),
    ('alumni', 'Alumni', Icons.school_outlined, 'Graduate student'),
  ];
  int _selected = 0, _request = 0;
  String? _error;
  bool _busy = false;
  List<RecordMap> _rows = [], _campuses = [], _staff = [], _students = [];
  RecordMap _overview = {};
  DateTime _day = DateTime.now().toUtc();
  String get date => _day.toIso8601String().substring(0, 10);
  String get page => registers[_selected].$1;
  String _search = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  bool _generating = false;
  Future<void> _brief() async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (api == null) return;
    setState(() => _generating = true);
    try {
      final result = await api.schoolBrief();
      if (!mounted) return;
      final facts = result['facts'] as RecordMap;
      await showModuleDialog<void>(
          context: context,
          builder: (ctx) => ModuleDialog(
                  title: const Text('School priorities'),
                  icon: Icons.insights,
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final entry in [
                          ('overdueInvoices', 'Overdue invoices'),
                          ('openCases', 'Unresolved cases'),
                          ('ungradedHomework', 'Homework to review'),
                          ('ungradedQuizzes', 'Quizzes to review')
                        ])
                          ListTile(
                              title: Text(entry.$2),
                              trailing: Text(facts[entry.$1].toString())),
                        if (result['draft'] != null) ...[
                          const Text(
                              'Local AI draft • verify against the counts before use'),
                          SelectableText(result['draft']),
                        ],
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'))
                  ]));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Brief unavailable: $e')));
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _load() async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (api == null || ref.read(appSessionProvider).isDemoMode) return;
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
      _rows = [];
      _overview = {};
    });
    try {
      final selected = page;
      if (selected == 'overview') {
        final result = await api.officeOverview();
        if (mounted && request == _request) setState(() => _overview = result);
      } else {
        final values = await Future.wait([
          api.officeRegister(selected,
              day: selected == 'presence' ? date : null),
          if (['assets', 'visits'].contains(selected))
            api.officeRegister('campuses'),
          if (['assets', 'presence'].contains(selected)) api.getEmployees(),
          if (['cases', 'alumni'].contains(selected)) api.getCampusStudents(),
        ]);
        if (!mounted || request != _request) return;
        setState(() {
          _rows = values.first;
          if (['assets', 'visits'].contains(selected)) _campuses = values[1];
          if (['assets', 'presence'].contains(selected)) {
            _staff = values.last.where((e) => e['isActive'] != false).toList();
          }
          if (['cases', 'alumni'].contains(selected)) _students = values.last;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = 'Unable to load this register. $e');
      }
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  String label(List<RecordMap> source, dynamic id, String key) =>
      source.where((v) => v['id'] == id).firstOrNull?[key]?.toString() ??
      'Unavailable';
  String stamp(dynamic value) =>
      DateTime.tryParse(value.toString())
          ?.toLocal()
          .toString()
          .split('.')
          .first ??
      '';
  Future<void> _save([RecordMap? row]) async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (api == null || _busy) return;
    final fields = <Widget>[];
    final data = <String, dynamic>{};
    var route = page;
    var title = registers[_selected].$4;
    Widget text(String name, String key) =>
        requiredValue(name, (v) => data[key] = v);
    Widget pick(String name, String key, List<String> choices) => recordChoice(
        name,
        [
          for (final c in choices) {'id': c}
        ],
        (v) => v['id'],
        (v) => data[key] = v);
    Widget student() => recordChoice(
        'Student',
        _students,
        (s) => "${s['fullName']} • ${s['admissionNumber']}",
        (v) => data['studentId'] = v);
    Widget campus() => recordChoice(
        'Campus', _campuses, (r) => r['name'], (v) => data['campusId'] = v);
    if (row != null) {
      final action = switch (page) {
        'visits' => 'checkout',
        'cases' => 'resolve',
        _ => 'retire'
      };
      route = "$page/${row['id']}/$action";
      title = switch (page) {
        'visits' => 'Check out',
        'cases' => 'Resolve case',
        _ => 'Retire asset'
      };
      fields.add(Text(_description(row).$1));
      if (page == 'cases') fields.add(text('Resolution', 'resolution'));
    } else {
      switch (page) {
        case 'campuses':
          fields.addAll(
              [text('Campus name', 'name'), text('Address', 'address')]);
        case 'visits':
          fields.addAll([
            campus(),
            text('Visitor', 'visitor'),
            text('Meeting with', 'host'),
            text('Purpose', 'purpose')
          ]);
        case 'presence':
          data['day'] = date;
          fields.addAll([
            Text('Attendance for $date UTC'),
            recordChoice(
                'Employee',
                _staff,
                (e) => "${e['employeeCode']} • ${e['fullName']}",
                (v) => data['employeeId'] = v),
            pick('Status', 'status', ['Present', 'Late', 'Absent', 'On leave'])
          ]);
        case 'assets':
          fields.addAll([
            campus(),
            text('Asset tag', 'assetTag'),
            text('Name', 'name'),
            text('Location', 'location'),
            recordChoice(
                'Custodian',
                _staff,
                (e) => "${e['employeeCode']} • ${e['fullName']}",
                (v) => data['custodianId'] = v.isEmpty ? null : v,
                optional: true)
          ]);
        case 'cases':
          fields.addAll([
            student(),
            pick('Category', 'category', ['Health', 'Discipline']),
            text('Notes', 'notes')
          ]);
        case 'alumni':
          fields.add(student());
      }
    }
    if (!await editWorkflow(context, title, registers[_selected].$3, fields,
            action: page == 'alumni' ? 'Review' : title) ||
        !mounted) {
      return;
    }
    if (page == 'alumni') {
      final id = data.remove('studentId');
      final selected = _students.firstWhere((item) => item['id'] == id);
      if (!await confirmDestructiveDialog(context,
              title: 'Graduate this student?',
              message:
                  "Close the enrolment of ${selected['fullName']} (${selected['admissionNumber']}) and move them to Alumni? Historical results are preserved.",
              confirmLabel: 'Graduate') ||
          !mounted) {
        return;
      }
      route = 'students/$id/graduate';
    }
    setState(() => _busy = true);
    try {
      await api.saveOfficeRecord(route, data);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save. $e';
        });
      }
    }
  }

  (String, String, String?) _description(RecordMap r) {
    final site = label(_campuses, r['campusId'], 'name');
    return switch (page) {
      'campuses' => (r['name'].toString(), r['address'].toString(), null),
      'visits' => (
          "${r['visitor']} • ${r['host']}",
          "$site • ${r['purpose']}\nPass ${r['id'].toString().substring(24)} • In ${stamp(r['createdAtUtc'])} ${r['checkedOutAtUtc'] == null ? '' : '• Out ${stamp(r['checkedOutAtUtc'])}'}",
          r['checkedOutAtUtc'] == null ? 'Check out' : null
        ),
      'presence' => (
          label(_staff, r['employeeId'], 'fullName'),
          "${r['day']} • ${r['status']}",
          null
        ),
      'assets' => (
          "${r['assetTag']} • ${r['name']}",
          "$site • ${r['location']} • ${r['custodianId'] == null ? 'Unassigned' : label(_staff, r['custodianId'], 'fullName')}${r['retiredAtUtc'] == null ? '' : ' • Retired'}",
          r['retiredAtUtc'] == null ? 'Retire' : null
        ),
      'cases' => (
          "${r['category']} • ${label(_students, r['studentId'], 'fullName')}",
          "${stamp(r['createdAtUtc'])} • ${r['notes']}\n${r['resolution'] ?? 'Open'}",
          r['resolution'] == null ? 'Resolve' : null
        ),
      _ => (
          r['fullName'].toString(),
          "${r['admissionNumber']} • ${stamp(r['graduated'])}",
          null
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final current = registers[_selected];
    final metric = <String, String>{
      'students': 'Active students',
      'staffPresent': 'Staff present today',
      'visitors': 'Visitors on site',
      'openCases': 'Unresolved cases',
      'outstanding': 'Fees outstanding',
      'overdue': 'Overdue fees',
      'courses': 'Published courses',
      'completions': 'Lessons completed'
    };
    final rows = _rows.where((r) {
      final d = _description(r);
      return '${d.$1} ${d.$2}'.toLowerCase().contains(_search);
    }).toList();
    return ListView(padding: moduleInsets(context), children: [
      Row(children: [
        Expanded(
            child: ModuleHeading('School office',
                icon: Icons.apartment_outlined, color: OmegaTheme.primaryNavy)),
        IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final (i, r) in registers.indexed)
          ChoiceChip(
              selected: _selected == i,
              avatar: Icon(r.$3, size: 18),
              label: Text(r.$2),
              onSelected: (_) {
                setState(() {
                  _selected = i;
                  _search = '';
                });
                _load();
              })
      ]),
      const SizedBox(height: 14),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null)
        OmegaFeedbackBanner(
            message: _error!, onDismiss: () => setState(() => _error = null)),
      if (session.isDemoMode)
        const Text('Connect to a school server to use office registers.')
      else if (page == 'overview' && _overview.isNotEmpty) ...[
        Text("School totals • ${_overview['today']} UTC",
            style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in metric.entries)
            SizedBox(
                width: 235,
                child: Card(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.value),
                              Text(
                                  ['outstanding', 'overdue'].contains(e.key)
                                      ? formatInr(_overview[e.key])
                                      : _overview[e.key].toString(),
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall),
                            ]))))
        ]),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: _generating ? null : _brief,
            icon: const Icon(Icons.insights),
            label:
                Text(_generating ? 'Preparing…' : 'Review school priorities')),
        const Text('Student attendance marks today'),
        if ((_overview['attendance'] as List).isEmpty)
          const Text('No sessions recorded.'),
        for (final a in _overview['attendance'])
          ListTile(
              title: Text(const {
                    0: 'Present',
                    1: 'Absent',
                    2: 'Late',
                    3: 'Excused'
                  }[a['status']] ??
                  a['status'].toString()),
              trailing: Text(a['count'].toString())),
      ] else if (page != 'overview') ...[
        Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                  onPressed: _busy || _error != null ? null : () => _save(),
                  icon: const Icon(Icons.add),
                  label: Text(current.$4)),
              if (page == 'presence')
                OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_month),
                    label: Text(date),
                    onPressed: () async {
                      final picked = await showDatePicker(
                          context: context,
                          initialDate: _day,
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now().toUtc());
                      if (picked != null && mounted) {
                        setState(() => _day = picked);
                        await _load();
                      }
                    }),
              SizedBox(
                  width: 240,
                  child: TextField(
                      key: ValueKey(page),
                      decoration: const InputDecoration(
                          labelText: 'Find in register',
                          prefixIcon: Icon(Icons.search)),
                      onChanged: (v) =>
                          setState(() => _search = v.toLowerCase().trim()))),
            ]),
        if (!_busy && rows.isEmpty && _error == null)
          const Padding(
              padding: EdgeInsets.all(20), child: Text('No matching records.')),
        for (final r in rows)
          Builder(builder: (context) {
            final d = _description(r);
            return Card(
                child: ModuleRecord(
                    title: Text(d.$1),
                    subtitle: Text(d.$2),
                    trailing: d.$3 == null
                        ? null
                        : OutlinedButton(
                            onPressed: _busy ? null : () => _save(r),
                            child: Text(d.$3!))));
          }),
      ],
    ]);
  }
}
