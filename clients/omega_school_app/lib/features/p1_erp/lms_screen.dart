import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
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
  List<StudentSummary> _linkedStudents = const [
    StudentSummary(id: 'demo-s1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)'),
  ];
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

  bool _isParentOrStudent(AppSessionState session) =>
      session.hasAnyRole(['Guardian', 'Student']) &&
      !session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher', 'Auditor']);

  Future<void> _load() async {
    if (!_isLive) return;
    final session = ref.read(appSessionProvider);
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final list = await client.getLmsAssignments();
      final sections = await client.getSections();
      final subjects = await client.getSubjects();
      List<StudentSummary> students = const [];
      if (_isParentOrStudent(session)) {
        try {
          students = await client.getStudents(pageSize: 50);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _assignments = list;
        _sections = sections;
        _subjects = subjects;
        if (students.isNotEmpty) _linkedStudents = students;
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

  Future<void> _openSubmissionsDialog(Map<String, dynamic> assignment) async {
    final assignId = assignment['id']?.toString() ?? '';
    final maxScore = (assignment['maxScore'] as num?)?.toDouble() ?? 100;
    final session = ref.read(appSessionProvider);
    final canGrade = session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    final isParentOrStudent = _isParentOrStudent(session);

    List<Map<String, dynamic>> submissions;
    if (!_isLive) {
      submissions = [
        {
          'id': 'sub-demo-1',
          'studentName': 'Thoiba Singh (Demo)',
          'admissionNumber': 'ADM-2026-00001',
          'responseText': 'Completed Q1 to Q10 in workbook.',
          'status': 'Submitted',
          'score': null,
          'feedback': '',
        },
      ];
    } else {
      try {
        submissions = await ref.read(appSessionProvider.notifier).client!.getLmsSubmissions(assignId);
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Failed to load submissions: $e');
        return;
      }
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: Text('Submissions • ${assignment['title']}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isParentOrStudent) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: () async {
                          String? studentId = _linkedStudents.isNotEmpty ? _linkedStudents.first.id : null;
                          final respCtrl = TextEditingController();
                          String? err;
                          final submit = await showDialog<bool>(
                            context: ctx,
                            builder: (sCtx) => StatefulBuilder(
                              builder: (sCtx, setSubModal) => AlertDialog(
                                title: Text('Submit Homework • ${assignment['title']}'),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_linkedStudents.length > 1) ...[
                                      DropdownButtonFormField<String>(
                                        isExpanded: true,
                                        initialValue: studentId,
                                        decoration: const InputDecoration(labelText: 'Child'),
                                        items: _linkedStudents
                                            .map((st) => DropdownMenuItem(value: st.id, child: Text('${st.admissionNumber} • ${st.fullName}')))
                                            .toList(),
                                        onChanged: (v) => setSubModal(() => studentId = v),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    TextField(
                                      controller: respCtrl,
                                      maxLines: 4,
                                      decoration: InputDecoration(labelText: 'Answer / Submission Notes *', errorText: err),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(sCtx, false), child: const Text('Cancel')),
                                  FilledButton(
                                    onPressed: () {
                                      if (respCtrl.text.trim().isEmpty) {
                                        setSubModal(() => err = 'Please enter your response.');
                                        return;
                                      }
                                      Navigator.pop(sCtx, true);
                                    },
                                    child: const Text('Submit'),
                                  ),
                                ],
                              ),
                            ),
                          );
                          final responseText = respCtrl.text.trim();
                          respCtrl.dispose();
                          if (submit != true || studentId == null || !ctx.mounted) return;
                          if (!_isLive) {
                            setModal(() {
                              submissions = [
                                {
                                  'id': 'sub-demo-${submissions.length + 1}',
                                  'studentName': _linkedStudents.first.fullName,
                                  'admissionNumber': _linkedStudents.first.admissionNumber,
                                  'responseText': responseText,
                                  'status': 'Submitted',
                                  'score': null,
                                  'feedback': '',
                                },
                                ...submissions,
                              ];
                            });
                            return;
                          }
                          try {
                            await ref.read(appSessionProvider.notifier).client!.submitLmsAssignment(assignId, {
                              'studentId': studentId,
                              'responseText': responseText,
                            });
                            final updated = await ref.read(appSessionProvider.notifier).client!.getLmsSubmissions(assignId);
                            setModal(() => submissions = updated);
                            if (mounted) setState(() => _statusMsg = 'Submitted homework for "${assignment['title']}".');
                          } catch (e) {
                            if (mounted) setState(() => _statusMsg = 'Submission failed: $e');
                          }
                        },
                        icon: const Icon(Icons.upload_outlined, size: 16),
                        label: const Text('Submit Homework'),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (submissions.isEmpty)
                    const Text('No student submissions received yet.')
                  else
                    ...submissions.map((s) {
                        final isGraded = s['status']?.toString() == 'Graded';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text('${s['admissionNumber'] ?? ''} • ${s['studentName'] ?? 'Student'}'),
                            subtitle: Text(
                              '${s['responseText'] ?? ''}\n'
                              '${isGraded ? 'Score: ${s['score']} / $maxScore • ${s['feedback'] ?? ''}' : 'Pending review'}',
                            ),
                            isThreeLine: true,
                            trailing: canGrade
                                ? OutlinedButton(
                                    onPressed: () async {
                                      final scoreCtrl = TextEditingController(text: s['score']?.toString() ?? '');
                                      final fbCtrl = TextEditingController(text: s['feedback']?.toString() ?? '');
                                      final save = await showDialog<bool>(
                                        context: ctx,
                                        builder: (gCtx) => AlertDialog(
                                          title: Text('Grade • ${s['studentName'] ?? ''}'),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              TextField(
                                                controller: scoreCtrl,
                                                keyboardType: TextInputType.number,
                                                decoration: InputDecoration(labelText: 'Score (Max $maxScore)'),
                                              ),
                                              const SizedBox(height: 8),
                                              TextField(
                                                controller: fbCtrl,
                                                maxLines: 2,
                                                decoration: const InputDecoration(labelText: 'Feedback'),
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.pop(gCtx, false), child: const Text('Cancel')),
                                            FilledButton(onPressed: () => Navigator.pop(gCtx, true), child: const Text('Save Grade')),
                                          ],
                                        ),
                                      );
                                      final parsedScore = double.tryParse(scoreCtrl.text.trim()) ?? 0;
                                      final fb = fbCtrl.text.trim();
                                      scoreCtrl.dispose();
                                      fbCtrl.dispose();
                                      if (save != true || !ctx.mounted) return;
                                      if (!_isLive) {
                                        setModal(() {
                                          s['score'] = parsedScore;
                                          s['feedback'] = fb;
                                          s['status'] = 'Graded';
                                        });
                                        return;
                                      }
                                      try {
                                        await ref.read(appSessionProvider.notifier).client!.gradeLmsSubmission(
                                              s['id'].toString(),
                                              {'score': parsedScore, 'feedback': fb},
                                            );
                                        setModal(() {
                                          s['score'] = parsedScore;
                                          s['feedback'] = fb;
                                          s['status'] = 'Graded';
                                        });
                                        if (mounted) setState(() => _statusMsg = 'Graded submission for ${s['studentName']}.');
                                      } catch (e) {
                                        if (mounted) setState(() => _statusMsg = 'Grading failed: $e');
                                      }
                                    },
                                    child: Text(isGraded ? 'Update Grade' : 'Grade'),
                                  )
                                : StatusIndicatorBadge(
                                    level: isGraded ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                                    label: isGraded ? 'Graded' : 'Submitted',
                                  ),
                          ),
                        );
                      }),
                ],
              ),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      ),
    );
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
                onTap: () => _openSubmissionsDialog(a),
                leading: const Icon(Icons.assignment_turned_in_outlined, color: OmegaTheme.primaryNavy),
                title: Text('${a['title']}'),
                subtitle: Text('Due: ${a['dueDate'] ?? '-'} • Max Score: ${a['maxScore'] ?? '-'} • Tap to view submissions'),
                trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Open'),
              ),
            )),
      ],
    );
  }
}
