import '../../core/workflow_form.dart';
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
  List<Map<String, dynamic>> _slots = [
    {'dayOfWeek': 1, 'periodNumber': 1, 'startTime': '09:00', 'endTime': '09:45', 'roomNumber': 'R-101'},
    {'dayOfWeek': 1, 'periodNumber': 2, 'startTime': '09:45', 'endTime': '10:30', 'roomNumber': 'R-101'},
  ];
  List<Map<String, dynamic>> _events = [
    {'title': 'Cheiraoba Holiday', 'startDate': '2026-04-14', 'category': 'Holiday', 'isHoliday': true},
    {'title': 'Annual Sports Meet', 'startDate': '2026-11-12', 'category': 'Activity', 'isHoliday': false},
  ];
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _users = [];
  String? _statusMsg;

  static const _dayNames = {1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat', 7: 'Sun'};

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _slots = [];
      _events = [];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  List<RecordMap> _cover = [];

  Future<void> _assignCover(RecordMap slot) async {
    final teachers = _users.where((u) => u['id'] != slot['teacherUserId']);
    if (teachers.isEmpty) {
      setState(() => _statusMsg = 'Add another active teacher first.');
      return;
    }
    final now = DateTime.now();
    final next = now.add(Duration(days: ((slot['dayOfWeek'] as int) - now.weekday) % 7));
    final date = TextEditingController(text: next.toIso8601String().split('T').first);
    final data = <String,dynamic>{'timetableSlotId':slot['id']};
    try {
      final ok = await editWorkflow(context, 'Assign cover • P${slot['periodNumber']}', Icons.switch_account, [
        ModuleDateField(controller:date,label:'Date (${_dayNames[slot['dayOfWeek']]})'),
        recordChoice('Substitute teacher', teachers, (u) => u['fullName'].toString(), (v) => data['substituteTeacherUserId'] = v),
        requiredValue('Reason', (v) => data['reason'] = v),
      ]);
      if (!ok || !mounted) return;
      data['substitutionDate'] = date.text;
      await ref.read(appSessionProvider.notifier).client!.createSubstitution(data);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Cover assignment failed: $e');
    } finally {
      date.dispose();
    }
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final session = ref.read(appSessionProvider);
    final isAdmin = session.hasAnyRole(['SchoolAdmin', 'Principal']);
    final isTeacherOnly = session.hasAnyRole(['Teacher']) && !isAdmin;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final slots = await client.getTimetableSlots(
        teacherUserId: (isTeacherOnly && session.userId.isNotEmpty) ? session.userId : null,
      );
      final cover = isAdmin || isTeacherOnly ? await client.getSubstitutions() : <RecordMap>[];
      final events = await client.getSchoolEvents();
      final years = await client.getAcademicYears();
      final sections = await client.getSections();
      final subjects = await client.getSubjects();
      List<Map<String, dynamic>> users = [];
      if (isAdmin) {
        try {
          users = (await client.getUsers()).where((u) => u['isActive'] == true && (u['roles'] as List).contains('Teacher')).toList();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _cover = cover;
        _slots = slots;
        _events = events;
        _years = years;
        _sections = sections;
        _subjects = subjects;
        _users = users;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _planWeek() async {
    final api = ref.read(appSessionProvider.notifier).client!;
    final data = <String,dynamic>{};
    final accepted = await editWorkflow(context,'Plan weekly periods',Icons.auto_awesome,[
      const Text('Monday to Friday • consecutive periods • one lesson per subject per day. Existing periods count toward each target.'),
      recordChoice('Section',_sections,(s) => "${s['name']} • ${s['roomNumber'] ?? 'No room'} • ${_years.where((y)=>y['id']==s['academicYearId']).firstOrNull?['code'] ?? ''}",(v)=>data['sectionId']=v),
      requiredValue('Room number',(v)=>data['roomNumber']=v),
      TextFormField(initialValue:'09:00',decoration:const InputDecoration(labelText:'First period (24-hour time)'),
        validator:(v)=>RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(v??'')?null:'Use HH:MM',
        onSaved:(v)=>data['start']='${v!}:00'),
      for(final f in [('periodMinutes','Minutes per period',45,10,120),('periodsPerDay','Periods per day',6,1,12),('weeklyTarget','Weekly periods per subject',3,1,5)])
        TextFormField(initialValue:f.$3.toString(),keyboardType:TextInputType.number,
          decoration:InputDecoration(labelText:f.$2),
          validator:(v){final n=int.tryParse(v??'')??0;return n<f.$4||n>f.$5?'Enter ${f.$4} to ${f.$5}':null;},
          onSaved:(v)=>data[f.$1]=int.parse(v!)),
    ],action:'Preview');
    if(!accepted) return;
    try {
      final result = await api.timetableWeek(data);
      if (!mounted) return;
      final plan = (result['plan'] as List).cast<RecordMap>();
      if(plan.isEmpty) {
        setState(()=>_statusMsg="No periods to add • ${result['missing']} could not fit.");
        return;
      }
      final confirm = await editWorkflow(context,'Review weekly plan',Icons.date_range,[
        Text("${plan.length} new periods • ${result['missing']} could not fit"),
        for(final s in plan)
          ListTile(title:Text("${_dayNames[s['dayOfWeek']]} • P${s['periodNumber']} • ${_subjectName(s['subjectId'])}"),
            subtitle:Text("${s['startTime']}–${s['endTime']} • ${s['roomNumber']} • ${_users.where((u)=>u['id']==s['teacherUserId']).firstOrNull?['fullName'] ?? ''}")),
      ],action:'Add periods');
      if(!confirm) return;
      await api.timetableWeek({...data,'confirm':plan});
      if(mounted) await _load();
    } catch(e) {
      if(mounted) setState(()=>_statusMsg='Weekly timetable failed: $e');
    }
  }

  Future<void> _addSlotDialog() async {
    if (_isLive && (_years.isEmpty || _sections.isEmpty || _subjects.isEmpty || _users.isEmpty)) {
      setState(() => _statusMsg = 'Configure academic year, section, and subject first.');
      return;
    }
    int dayOfWeek = 1;
    final periodCtrl = TextEditingController(text: '1');
    final startCtrl = TextEditingController(text: '09:00:00');
    final endCtrl = TextEditingController(text: '09:45:00');
    final roomCtrl = TextEditingController(text: 'R-101');

    String? sectionId = _sections.isNotEmpty ? _sections.first['id'].toString() : null;
    String? subjectId = _subjects.isNotEmpty ? _subjects.first['id'].toString() : null;
    String? teacherId = _users.isNotEmpty ? _users.first['id'].toString() : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.calendar_month_outlined,
          title: const Text('Add Timetable Slot'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: dayOfWeek,
                  decoration: const InputDecoration(labelText: 'Day of Week'),
                  items: _dayNames.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                  onChanged: (v) => setModal(() => dayOfWeek = v ?? 1),
                ),
                const SizedBox(height: 8),
                if (_sections.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sectionId,
                    decoration: const InputDecoration(labelText: 'Section'),
                    items: _sections.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}'))).toList(),
                    onChanged: (v) => setModal(() => sectionId = v),
                  ),
                if (_subjects.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: subjectId,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    items: _subjects.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}'))).toList(),
                    onChanged: (v) => setModal(() => subjectId = v),
                  ),
                ],
                if (_users.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: teacherId,
                    decoration: const InputDecoration(labelText: 'Teacher'),
                    items: _users.map((u) => DropdownMenuItem(value: u['id'].toString(), child: Text('${u['fullName']}'))).toList(),
                    onChanged: (v) => setModal(() => teacherId = v),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: periodCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Period Number')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: startCtrl, decoration: const InputDecoration(labelText: 'Start (HH:MM:SS)')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: endCtrl, decoration: const InputDecoration(labelText: 'End (HH:MM:SS)')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: roomCtrl, decoration: const InputDecoration(labelText: 'Room Number')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add Slot')),
          ],
        ),
      ),
    );
    final payload = {
      'academicYearId': _sections.where((s) => s['id'] == sectionId).firstOrNull?['academicYearId'],
      'sectionId': sectionId,
      'subjectId': subjectId,
      'teacherUserId': teacherId ?? '00000000-0000-0000-0000-000000000000',
      'dayOfWeek': dayOfWeek,
      'periodNumber': int.tryParse(periodCtrl.text.trim()) ?? 1,
      'startTime': startCtrl.text.trim(),
      'endTime': endCtrl.text.trim(),
      'roomNumber': roomCtrl.text.trim(),
    };
    periodCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    roomCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _slots = [..._slots, payload];
        _statusMsg = 'Added timetable slot (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createTimetableSlot(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Timetable slot added cleanly (no clashes).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Slot rejected (possible clash): $e');
    }
  }

  Future<void> _addEventDialog() async {
    final titleCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    bool isHoliday = false;
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.calendar_month_outlined,
          title: const Text('Add School Event'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
              const SizedBox(height: 8),
              ModuleDateField(controller: dateCtrl, label: 'Date'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mark as Holiday'),
                value: isHoliday,
                onChanged: (v) => setModal(() => isHoliday = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final dt = dateCtrl.text.trim();
    titleCtrl.dispose();
    dateCtrl.dispose();
    if (ok != true || title.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _events = [..._events, {'title': title, 'startDate': dt, 'category': isHoliday ? 'Holiday' : 'Activity', 'isHoliday': isHoliday}];
        _statusMsg = 'Added event "$title" (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createSchoolEvent({
        'title': title,
        'category': isHoliday ? 'Holiday' : 'Activity',
        'startDate': dt,
        'endDate': dt,
        'isHoliday': isHoliday,
      });
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added event "$title".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Add event failed: $e');
    }
  }

  Future<void> _importCsvDialog() async {
    final ctrl = TextEditingController(
      text: 'Title,StartDate,EndDate,Category\nNingol Chakkouba,2026-11-10,2026-11-10,Holiday',
    );
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.calendar_month_outlined,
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
    final csv = ctrl.text;
    ctrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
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
      final res = await ref.read(appSessionProvider.notifier).client!.importEventsCsv(csv);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Imported ${res['importedCount']} event(s).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Import failed: $e');
    }
  }

  String _sectionName(String? sectionId) {
    if (sectionId == null || sectionId.isEmpty) return '-';
    final match = _sections.where((s) => s['id']?.toString() == sectionId).firstOrNull;
    return match?['name']?.toString() ?? '-';
  }

  String _subjectName(String? subjectId) {
    if (subjectId == null || subjectId.isEmpty) return 'Class Period';
    final match = _subjects.where((s) => s['id']?.toString() == subjectId).firstOrNull;
    return match?['name']?.toString() ?? 'Class Period';
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final isAdmin = session.hasAnyRole(['SchoolAdmin', 'Principal']);
    final isTeacherOnly = session.hasAnyRole(['Teacher']) && !isAdmin;
    final isParentOrStudent = session.hasAnyRole(['Guardian', 'Student']) && !isAdmin && !session.hasAnyRole(['Teacher', 'Auditor']);

    return ModuleTabs(
      length: 2,
      child: Padding(
        padding: moduleInsets(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('Timetable & School Calendar', icon: Icons.calendar_month_outlined, color: const Color(0xFF74419B)),
                StatusIndicatorBadge(
                  level: OmegaHealthLevel.normal,
                  label: isParentOrStudent
                      ? 'Child Class Schedule'
                      : (isTeacherOnly ? 'My Teaching Schedule' : 'Clash Detection Active'),
                ),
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
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (isAdmin) ...[
                        if (_isLive) Align(alignment:Alignment.centerLeft,
                          child:OutlinedButton.icon(onPressed:_planWeek,icon:const Icon(Icons.date_range),label:const Text('Plan week'))),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton.icon(onPressed: _addSlotDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Slot')),
                        ),
                        const SizedBox(height: 8),
                      ],
                      for (final c in _cover)
                        ModuleRecord(leading:const Icon(Icons.switch_account_outlined),
                          title:Text("${c['substitutionDate']} • P${c['periodNumber']} • ${_subjectName(c['subjectId'])}"),
                          subtitle:Text("Cover by ${c['fullName']} • ${_sectionName(c['sectionId'])} • Room ${c['roomNumber']}")),
                      ..._slots.map((s) {
                        final day = _dayNames[s['dayOfWeek']] ?? 'Day ${s['dayOfWeek'] ?? s['day']}';
                        final subject = _subjectName(s['subjectId']?.toString());
                        final section = _sectionName(s['sectionId']?.toString());
                        return Card(
                          child: ModuleRecord(
                            trailing: isAdmin && _isLive ? IconButton(tooltip:'Assign substitute', onPressed:() => _assignCover(s), icon:const Icon(Icons.switch_account)) : null,
                            leading: const Icon(Icons.schedule, color: OmegaTheme.primaryNavy),
                            title: Text('$day • P${s['periodNumber'] ?? '-'} • $subject (${s['startTime']}–${s['endTime']})'),
                            subtitle: Text('Section: $section • Room: ${s['roomNumber'] ?? '-'}'),
                          ),
                        );
                      }),
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (isAdmin) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.icon(onPressed: _addEventDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Event')),
                            OutlinedButton.icon(onPressed: _importCsvDialog, icon: const Icon(Icons.upload_file, size: 16), label: const Text('Import Holidays CSV')),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      ..._events.map((e) => Card(
                            child: ModuleRecord(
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
