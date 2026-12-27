import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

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
  List<Map<String, dynamic>> _subjects = [
    {'id': 's-1', 'code': 'ENG', 'name': 'English'},
    {'id': 's-2', 'code': 'MNI', 'name': 'Manipuri (Meiteilon)'},
    {'id': 's-3', 'code': 'MAT', 'name': 'Mathematics'},
  ];
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _boardCtrl, _cityCtrl, _stateCtrl, _addressCtrl, _phoneCtrl, _emailCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final s = await notifier.client!.getSchool();
      final years = await notifier.client!.getAcademicYears();
      final grades = await notifier.client!.getGradeLevels();
      final subjects = await notifier.client!.getSubjects();
      if (!mounted) return;
      setState(() {
        _nameCtrl.text = s['name']?.toString() ?? _nameCtrl.text;
        _boardCtrl.text = s['board']?.toString() ?? _boardCtrl.text;
        _cityCtrl.text = s['city']?.toString() ?? _cityCtrl.text;
        _stateCtrl.text = s['state']?.toString() ?? _stateCtrl.text;
        _addressCtrl.text = s['address']?.toString() ?? _addressCtrl.text;
        _years = years;
        _grades = grades;
        _subjects = subjects;
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Load failed: $e');
    }
  }

  Future<void> _saveSchool() async {
    final notifier = ref.read(appSessionProvider.notifier);
    final session = ref.read(appSessionProvider);
    if (session.isDemoMode || notifier.client == null) {
      setState(() => _message = 'School profile saved locally (demo preview).');
      return;
    }
    try {
      await notifier.client!.updateSchool({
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

  Future<void> _addUserDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String role = 'Teacher';

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('Provision Staff / Portal User'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Full Name')),
                const SizedBox(height: 8),
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email')),
                const SizedBox(height: 8),
                TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Initial Password')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: ['Principal', 'AdmissionClerk', 'Accountant', 'Cashier', 'Teacher', 'Guardian', 'Auditor']
                      .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                      .toList(),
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
    if (created != true || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() => _message = 'Provisioned ${nameCtrl.text} ($role) in demo mode.');
      return;
    }
    try {
      await notifier.client!.createUser(
        fullName: nameCtrl.text.trim(),
        email: emailCtrl.text.trim(),
        password: passCtrl.text,
        roles: [role],
      );
      if (mounted) setState(() => _message = 'Created user ${emailCtrl.text} ($role).');
    } catch (e) {
      if (mounted) setState(() => _message = 'User create failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('School Configuration', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            FilledButton.icon(onPressed: _addUserDialog, icon: const Icon(Icons.person_add_outlined), label: const Text('Add User')),
          ],
        ),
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
                TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'School Name')),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    SizedBox(width: 180, child: TextField(controller: _boardCtrl, decoration: const InputDecoration(labelText: 'Board (BSEM/COHSEM/CBSE)'))),
                    SizedBox(width: 180, child: TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City'))),
                    SizedBox(width: 180, child: TextField(controller: _stateCtrl, decoration: const InputDecoration(labelText: 'State'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: _addressCtrl, decoration: const InputDecoration(labelText: 'Address')),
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
              const ListTile(title: Text('Academic Years', style: TextStyle(fontWeight: FontWeight.w700))),
              ..._years.map((y) => ListTile(
                    leading: const Icon(Icons.calendar_today_outlined, size: 18),
                    title: Text('${y['name']} (${y['code']})'),
                    trailing: StatusIndicatorBadge(
                      level: y['isArchived'] == true ? OmegaHealthLevel.maintenance : OmegaHealthLevel.normal,
                      label: y['isArchived'] == true ? 'Archived' : (y['isCurrent'] == true ? 'Current' : 'Open'),
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const Text('Grades: ', style: TextStyle(fontWeight: FontWeight.w700)),
                ..._grades.map((g) => Chip(label: Text('${g['code']} • ${g['name']}'))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const Text('Subjects: ', style: TextStyle(fontWeight: FontWeight.w700)),
                ..._subjects.map((s) => Chip(label: Text('${s['code']} • ${s['name']}'))),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
