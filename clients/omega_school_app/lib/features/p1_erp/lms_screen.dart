import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class LmsScreen extends ConsumerStatefulWidget {
  const LmsScreen({super.key});

  @override
  ConsumerState<LmsScreen> createState() => _LmsScreenState();
}

class _LmsScreenState extends ConsumerState<LmsScreen> {
  List<Map<String, dynamic>> _assignments = [
    {'id': 'lm-1', 'title': 'Algebra Homework 1', 'dueDate': '2026-04-20', 'maxScore': 20, 'description': 'Solve Ex. 3.1'},
    {'id': 'lm-2', 'title': 'Meitei Mayek Reading Exercise', 'dueDate': '2026-04-22', 'maxScore': 25, 'description': 'Read page 12 aloud'},
  ];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _subjects = [];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final list = await client.getLmsAssignments();
      final sections = await client.getSections();
      final subjects = await client.getSubjects();
      if (!mounted) return;
      setState(() {
        _assignments = list;
        _sections = sections;
        _subjects = subjects;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _createAssignmentDialog() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final dueCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10));
    final maxCtrl = TextEditingController(text: '25');
    String? sectionId = _sections.isNotEmpty ? _sections.first['id'].toString() : null;
    String? subjectId = _subjects.isNotEmpty ? _subjects.first['id'].toString() : null;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('New Homework Assignment'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
                if (_sections.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sectionId,
                    decoration: const InputDecoration(labelText: 'Section'),
                    items: _sections.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}'))).toList(),
                    onChanged: (v) => setModal(() => sectionId = v),
                  ),
                ],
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
                const SizedBox(height: 8),
                TextField(controller: dueCtrl, decoration: const InputDecoration(labelText: 'Due Date (YYYY-MM-DD)')),
                const SizedBox(height: 8),
                TextField(controller: maxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Score')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish')),
          ],
        ),
      ),
    );
    final payload = {
      'sectionId': sectionId,
      'subjectId': subjectId,
      'title': titleCtrl.text.trim(),
      'description': descCtrl.text.trim(),
      'dueDate': dueCtrl.text.trim(),
      'maxScore': double.tryParse(maxCtrl.text.trim()) ?? 25,
    };
    titleCtrl.dispose();
    descCtrl.dispose();
    dueCtrl.dispose();
    maxCtrl.dispose();
    if (ok != true || (payload['title'] as String).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _assignments = [{'id': 'lm-${_assignments.length + 1}', ...payload}, ..._assignments];
        _statusMsg = 'Published assignment "${payload['title']}" (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createLmsAssignment(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Published "${payload['title']}".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Homework & Assignments', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            if (canCreate)
              FilledButton.icon(
                onPressed: _createAssignmentDialog,
                icon: const Icon(Icons.add),
                label: const Text('New Assignment'),
              ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 8),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        ..._assignments.map((a) => Card(
              child: ListTile(
                leading: const Icon(Icons.assignment_turned_in_outlined, color: OmegaTheme.primaryNavy),
                title: Text('${a['title']}'),
                subtitle: Text('Due: ${a['dueDate'] ?? '-'} • Max Score: ${a['maxScore'] ?? '-'}'),
                trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Open'),
              ),
            )),
      ],
    );
  }
}
