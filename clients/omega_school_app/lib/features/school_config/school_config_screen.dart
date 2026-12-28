import 'access_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../core/workflow_form.dart';

class SchoolConfigScreen extends ConsumerStatefulWidget {
  const SchoolConfigScreen({super.key});

  @override
  ConsumerState<SchoolConfigScreen> createState() => _SchoolConfigScreenState();
}

class _SchoolConfigScreenState extends ConsumerState<SchoolConfigScreen> {
  final _nameCtrl = TextEditingController(text: 'Kangla Valley Public School');
  final _boardCtrl = TextEditingController(text: 'BSEM');
  final _cityCtrl = TextEditingController(text: 'Imphal');
  final _stateCtrl = TextEditingController(text: 'Manipur');
  final _addressCtrl = TextEditingController(text: 'Lamphelpat, Imphal West');
  final _phoneCtrl = TextEditingController(text: '+91-385-0000000');
  final _emailCtrl = TextEditingController(text: 'office@kvps.test');

  List<Map<String, dynamic>> _years = [
    {'id': 'demo-2627', 'code': '2026-27', 'name': 'Academic Session 2026-27', 'isCurrent': true, 'isArchived': false},
  ];
  List<Map<String, dynamic>> _grades = [
    {'id': 'g-1', 'code': 'NUR', 'name': 'Nursery'},
    {'id': 'g-2', 'code': 'VIII', 'name': 'Class VIII'},
    {'id': 'g-3', 'code': 'X', 'name': 'Class X'},
  ];
  List<Map<String, dynamic>> _sections = [
    {'id': 'sec-1', 'name': 'A', 'gradeLevelId': 'g-2', 'academicYearId': 'demo-2627', 'capacity': 40, 'roomNumber': 'R-101'},
  ];
  List<Map<String, dynamic>> _subjects = [
    {'id': 's-1', 'code': 'ENG', 'name': 'English'},
    {'id': 's-2', 'code': 'MNI', 'name': 'Manipuri (Meiteilon)'},
    {'id': 's-3', 'code': 'MAT', 'name': 'Mathematics'},
  ];
  List<Map<String, dynamic>> _users = [
    {'id': 'u-1', 'fullName': 'Principal Admin (Demo)', 'email': 'admin@kvps.test', 'isActive': true, 'roles': ['SchoolAdmin', 'Principal']},
  ];
  List<RecordMap> _assignments = [];
  String? _message;

  static const _allRoles = [
    'Principal',
    'AdmissionClerk',
    'Accountant',
    'Cashier',
    'Teacher',
    'Librarian',
    'TransportClerk',
    'Guardian',
    'Student',
    'Auditor',
  ];

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _users = []; _years = []; _grades = []; _sections = []; _subjects = [];
      for (final field in [_nameCtrl, _boardCtrl, _cityCtrl, _stateCtrl, _addressCtrl, _phoneCtrl, _emailCtrl]) {
        field.clear();
      }
    } else {
      _users.add({'id':'demo-teacher','fullName':'Meera Devi (Demo)','email':'teacher@kvps.test','roles':['Teacher'],'isActive':true});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _boardCtrl, _cityCtrl, _stateCtrl, _addressCtrl, _phoneCtrl, _emailCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final s = await client.getSchool();
      final years = await client.getAcademicYears();
      final grades = await client.getGradeLevels();
      final sections = await client.getSections();
      final subjects = await client.getSubjects();
      List<RecordMap> users = [];
      List<RecordMap> assignments = [];
      try {
        users = await client.getUsers();
        assignments = await client.getTeacherAssignments();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _nameCtrl.text = s['name']?.toString() ?? _nameCtrl.text;
        _boardCtrl.text = s['board']?.toString() ?? _boardCtrl.text;
        _cityCtrl.text = s['city']?.toString() ?? _cityCtrl.text;
        _stateCtrl.text = s['state']?.toString() ?? _stateCtrl.text;
        _addressCtrl.text = s['address']?.toString() ?? _addressCtrl.text;
        _phoneCtrl.text = s['phone']?.toString() ?? _phoneCtrl.text;
        _emailCtrl.text = s['email']?.toString() ?? _emailCtrl.text;
        _years = years;
        _grades = grades;
        _sections = sections;
        _subjects = subjects;
        _users = users;
        _assignments = assignments;
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Load failed: $e');
    }
  }

  Future<void> _saveSchool() async {
    final session = ref.read(appSessionProvider);
    if (!_isLive) {
      setState(() => _message = 'School profile saved locally (demo preview).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.updateSchool({
        'name': _nameCtrl.text.trim(),
        'board': _boardCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'state': _stateCtrl.text.trim(),
        'defaultLanguage': session.locale.languageCode,
        'phone': _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
      });
      if (mounted) setState(() => _message = 'School configuration updated on server.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Save failed: $e');
    }
  }

  Future<void> _addYearDialog() async {
    final codeCtrl = TextEditingController(text: '2027-28');
    final nameCtrl = TextEditingController(text: 'Academic Session 2027-28');
    final startCtrl = TextEditingController(text: '2027-04-01');
    final endCtrl = TextEditingController(text: '2028-03-31');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.settings_outlined,
        title: const Text('Add Academic Year'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code (e.g. 2027-28)')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 8),
              ModuleDateField(controller: startCtrl, label: 'Start Date'),
              const SizedBox(height: 8),
              ModuleDateField(controller: endCtrl, label: 'End Date'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );
    final payload = {
      'code': codeCtrl.text.trim(),
      'name': nameCtrl.text.trim(),
      'startDate': startCtrl.text.trim(),
      'endDate': endCtrl.text.trim(),
      'isCurrent': false,
    };
    codeCtrl.dispose();
    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _years = [..._years, {'id': 'demo-${_years.length + 1}', ...payload, 'isArchived': false}];
        _message = 'Created academic year ${payload['code']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createAcademicYear(payload);
      await _load();
      if (mounted) setState(() => _message = 'Created academic year ${payload['code']}.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Failed to create academic year: $e');
    }
  }

  Future<void> _archiveYear(Map<String, dynamic> year) async {
    final ok = await confirmDestructiveDialog(
      context,
      title: 'Archive Academic Year',
      message: 'Archive ${year['code']}? Historical enrolments and marks remain intact and read-only.',
      confirmLabel: 'Archive',
    );
    if (!ok || !mounted) return;
    if (!_isLive) {
      setState(() {
        _years = _years.map((y) => y['id'] == year['id'] ? {...y, 'isArchived': true, 'isCurrent': false} : y).toList();
        _message = 'Archived ${year['code']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.archiveAcademicYear(year['id'].toString());
      await _load();
      if (mounted) setState(() => _message = 'Archived ${year['code']}.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Archive failed: $e');
    }
  }

  Future<void> _addGradeDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final orderCtrl = TextEditingController(text: '${_grades.length + 1}');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.settings_outlined,
        title: const Text('Add Grade Level'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code (e.g. IX)')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name (e.g. Class IX)')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: orderCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sort Order')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final code = codeCtrl.text.trim();
    final name = nameCtrl.text.trim();
    final sortOrder = int.tryParse(orderCtrl.text.trim()) ?? (_grades.length + 1);
    codeCtrl.dispose();
    nameCtrl.dispose();
    orderCtrl.dispose();
    if (ok != true || code.isEmpty || name.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _grades = [..._grades, {'id': 'g-${_grades.length + 1}', 'code': code, 'name': name}];
        _message = 'Added grade $code (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createGradeLevel(code: code, name: name, sortOrder: sortOrder);
      await _load();
      if (mounted) setState(() => _message = 'Added grade $code.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Add grade failed: $e');
    }
  }

  Future<void> _addSectionDialog() async {
    if (_years.isEmpty || _grades.isEmpty) {
      setState(() => _message = 'Create an academic year and grade level first.');
      return;
    }
    String yearId = _years.first['id'].toString();
    String gradeId = _grades.first['id'].toString();
    final nameCtrl = TextEditingController(text: 'A');
    final capCtrl = TextEditingController(text: '40');
    final roomCtrl = TextEditingController(text: 'R-102');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.settings_outlined,
          title: const Text('Add Section'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: yearId,
                  decoration: const InputDecoration(labelText: 'Academic Year'),
                  items: _years.map((y) => DropdownMenuItem(value: y['id'].toString(), child: Text('${y['code']}'))).toList(),
                  onChanged: (v) => setModal(() => yearId = v ?? yearId),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: gradeId,
                  decoration: const InputDecoration(labelText: 'Grade Level'),
                  items: _grades.map((g) => DropdownMenuItem(value: g['id'].toString(), child: Text('${g['code']} • ${g['name']}'))).toList(),
                  onChanged: (v) => setModal(() => gradeId = v ?? gradeId),
                ),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Section Name (e.g. A, B)')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: capCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Capacity')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: roomCtrl, decoration: const InputDecoration(labelText: 'Room Number')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    final payload = {
      'academicYearId': yearId,
      'gradeLevelId': gradeId,
      'name': nameCtrl.text.trim(),
      'capacity': int.tryParse(capCtrl.text.trim()) ?? 40,
      'roomNumber': roomCtrl.text.trim(),
    };
    nameCtrl.dispose();
    capCtrl.dispose();
    roomCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _sections = [..._sections, {'id': 'sec-${_sections.length + 1}', ...payload}];
        _message = 'Created section ${payload['name']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createSection(payload);
      await _load();
      if (mounted) setState(() => _message = 'Created section ${payload['name']}.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Create section failed: $e');
    }
  }

  Future<void> _addSubjectDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    bool isOptional = false;
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.settings_outlined,
          title: const Text('Add Subject'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code (e.g. SCI)')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name (e.g. General Science)')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Optional / Elective'),
                  value: isOptional,
                  onChanged: (v) => setModal(() => isOptional = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final code = codeCtrl.text.trim();
    final name = nameCtrl.text.trim();
    codeCtrl.dispose();
    nameCtrl.dispose();
    if (ok != true || code.isEmpty || name.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _subjects = [..._subjects, {'id': 's-${_subjects.length + 1}', 'code': code, 'name': name}];
        _message = 'Added subject $code (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createSubject(code: code, name: name, isOptional: isOptional);
      await _load();
      if (mounted) setState(() => _message = 'Added subject $code.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Add subject failed: $e');
    }
  }

  Future<void> _addUserDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String role = 'Teacher';

    final created = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.settings_outlined,
          title: const Text('Provision Staff / Portal User'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline), labelText: 'Full Name')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, keyboardType: TextInputType.emailAddress, controller: emailCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.alternate_email), labelText: 'Email')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: passCtrl, obscureText: true, decoration: const InputDecoration(prefixIcon: Icon(Icons.lock_outline), labelText: 'Initial Password')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: _allRoles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                  onChanged: (v) => setModal(() => role = v ?? 'Teacher'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    final fullName = nameCtrl.text.trim();
    final email = emailCtrl.text.trim();
    final password = passCtrl.text;
    nameCtrl.dispose();
    emailCtrl.dispose();
    passCtrl.dispose();
    if (created != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _users = [..._users, {'id': 'u-${_users.length + 1}', 'fullName': fullName, 'email': email, 'isActive': true, 'roles': [role]}];
        _message = 'Provisioned $fullName ($role) in demo mode.';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createUser(
        fullName: fullName,
        email: email,
        password: password,
        roles: [role],
      );
      await _load();
      if (mounted) setState(() => _message = 'Created user $email ($role).');
    } catch (e) {
      if (mounted) setState(() => _message = 'User create failed: $e');
    }
  }

  String _sectionName(RecordMap section) {
    final year = _years.where((y) => y['id'] == section['academicYearId']).firstOrNull;
    return "${year?['code'] ?? ''} · ${_gradeCode(section['gradeLevelId'].toString())} – ${section['name']}";
  }

  Future<void> _assignTeacher() async {
    final teachers = _users.where((u) => u['isActive'] == true && (u['roles'] as List).contains('Teacher'));
    final sections = _sections.where((s) => _years.any((y) => y['id'] == s['academicYearId'] && y['isArchived'] != true));
    if (teachers.isEmpty || sections.isEmpty || _subjects.isEmpty) {
      setState(() => _message = 'Create an active teacher, section and subject before assigning a teacher.');
      return;
    }
    final data = <String,dynamic>{'isClassTeacher':false};
    final ok = await editWorkflow(context, 'Assign teacher', Icons.school_outlined, [
      recordChoice('Teacher', teachers, (u) => "${u['fullName']} · ${u['email']}", (id) => data['teacherUserId'] = id),
      recordChoice('Year and section', sections, _sectionName, (id) {
        data['sectionId'] = id;
        data['academicYearId'] = sections.firstWhere((s) => s['id'] == id)['academicYearId'];
      }),
      recordChoice('Subject', _subjects, (s) => "${s['code']} · ${s['name']}", (id) => data['subjectId'] = id),
      StatefulBuilder(builder:(ctx, update) => CheckboxListTile(
        title: const Text('Class teacher'), value: data['isClassTeacher'],
        onChanged:(v) => update(() => data['isClassTeacher'] = v == true))),
    ], action: 'Assign');
    if (!ok || !mounted) return;
    if (_assignments.any((a) => a['sectionId'] == data['sectionId'] &&
        ((a['teacherUserId'] == data['teacherUserId'] && a['subjectId'] == data['subjectId']) ||
         (a['isClassTeacher'] == true && data['isClassTeacher'] == true)))) {
      setState(() => _message = 'This assignment or class teacher already exists.');
      return;
    }
    try {
      final saved = _isLive ? await ref.read(appSessionProvider.notifier).client!.createTeacherAssignment(data) : data;
      if (mounted) {
        setState(() {
        _assignments = [..._assignments,saved];
        _message = 'Teacher assigned.';
      });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Assignment failed: $e');
    }
  }

  Widget _assignment(RecordMap a) {
    final user = _users.where((u) => u['id'] == a['teacherUserId']).firstOrNull;
    final section = _sections.where((s) => s['id'] == a['sectionId']).firstOrNull;
    final subject = _subjects.where((s) => s['id'] == a['subjectId']).firstOrNull;
    return ModuleRecord(title: Text("${user?['fullName'] ?? 'Unavailable'} · ${subject?['name'] ?? 'Class'}"),
      subtitle: Text("${section == null ? 'Unavailable section' : _sectionName(section)}${a['isClassTeacher'] == true ? ' · Class teacher' : ''}"));
  }

  String _gradeCode(String gradeId) {
    final g = _grades.where((x) => x['id'].toString() == gradeId).firstOrNull;
    return g?['code']?.toString() ?? '';
  }

  @override
  Widget build(BuildContext context) {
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
            ModuleHeading('School Configuration', icon: Icons.settings_outlined, color: const Color(0xFF006F65)),
            FilledButton.icon(onPressed: _addUserDialog, icon: const Icon(Icons.person_add_outlined), label: const Text('Add User')),
          ],
        ),
        if (!ref.watch(appSessionProvider).isDemoMode && ref.read(appSessionProvider.notifier).client != null)
          AccessControls(api:ref.read(appSessionProvider.notifier).client!,admin:ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin']),self:ref.watch(appSessionProvider).userId,reload:_load),
        if (_message != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_message!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('School Identity & Board', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                TextField(textInputAction: TextInputAction.next, controller: _nameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.school_outlined), labelText: 'School Name')),
                const SizedBox(height: 8),
                FieldGroup(fields: [
                  TextField(textInputAction: TextInputAction.next, controller: _boardCtrl, decoration: const InputDecoration(labelText: 'Board', hintText: 'BSEM, COHSEM or CBSE')),
                  TextField(textInputAction: TextInputAction.next, controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City')),
                  TextField(textInputAction: TextInputAction.next, controller: _stateCtrl, decoration: const InputDecoration(labelText: 'State')),
                ]),
                const SizedBox(height: 12),
                FieldGroup(minFieldWidth: 240, fields: [
                  TextField(textInputAction: TextInputAction.next, keyboardType: TextInputType.phone, controller: _phoneCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.phone_outlined), labelText: 'Phone')),
                  TextField(textInputAction: TextInputAction.next, keyboardType: TextInputType.emailAddress, controller: _emailCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.alternate_email), labelText: 'Office Email')),
                ]),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: _addressCtrl, decoration: const InputDecoration(labelText: 'Address')),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(onPressed: _saveSchool, icon: const Icon(Icons.save_outlined), label: const Text('Save School Profile')),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ModuleRecord(
                title: const Text('Academic Years', style: TextStyle(fontWeight: FontWeight.w700)),
                trailing: OutlinedButton.icon(onPressed: _addYearDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Year')),
              ),
              ..._years.map((y) => ModuleRecord(
                    leading: const Icon(Icons.calendar_today_outlined, size: 18),
                    title: Text('${y['name']} (${y['code']})'),
                    trailing: Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusIndicatorBadge(
                          level: y['isArchived'] == true ? OmegaHealthLevel.maintenance : OmegaHealthLevel.normal,
                          label: y['isArchived'] == true ? 'Archived' : (y['isCurrent'] == true ? 'Current' : 'Open'),
                        ),
                        if (y['isArchived'] != true)
                          TextButton(
                            onPressed: () => _archiveYear(y),
                            child: const Text('Archive', style: TextStyle(color: OmegaTheme.dangerRed)),
                          ),
                      ],
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Grades & Sections', style: TextStyle(fontWeight: FontWeight.w700)),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(onPressed: _addGradeDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Grade')),
                        OutlinedButton.icon(onPressed: _addSectionDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Section')),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _grades.map((g) => Chip(label: Text('${g['code']} • ${g['name']}'))).toList(),
                ),
                const Divider(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _sections
                      .map((s) => Chip(
                            avatar: const Icon(Icons.meeting_room_outlined, size: 16),
                            label: Text('${_gradeCode(s['gradeLevelId']?.toString() ?? '')}-${s['name']} (Cap ${s['capacity'] ?? 40})'),
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Subjects', style: TextStyle(fontWeight: FontWeight.w700)),
                    OutlinedButton.icon(onPressed: _addSubjectDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Subject')),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _subjects.map((s) => Chip(label: Text('${s['code']} • ${s['name']}'))).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin','Principal'])) ...[
                ModuleRecord(title: const Text('Teacher assignments'),
                  trailing: OutlinedButton.icon(onPressed:_assignTeacher, icon:const Icon(Icons.school_outlined),label:const Text('Assign teacher'))),
                ..._assignments.map(_assignment),
              ],
              const ModuleRecord(title: Text('Users & Roles', style: TextStyle(fontWeight: FontWeight.w700))),
              ..._users.map((u) => ModuleRecord(
                    leading: const Icon(Icons.manage_accounts_outlined),
                    title: Text('${u['fullName']} • ${u['email']}'),
                    subtitle: Text('Roles: ${(u['roles'] as List<dynamic>? ?? []).join(', ')}'),
                    trailing: StatusIndicatorBadge(
                      level: u['isActive'] == false ? OmegaHealthLevel.failed : OmegaHealthLevel.normal,
                      label: u['isActive'] == false ? 'Disabled' : 'Active',
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }
}
