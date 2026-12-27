import 'dart:convert';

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
  List<Map<String, dynamic>> _assessments = [
    {
      'id': 'demo-quiz-1',
      'title': 'Unit 1 Algebra Quiz (Demo)',
      'assessmentType': 'Quiz',
      'dueDate': '2026-04-24',
      'maxScore': 10,
      'weightagePercent': 10,
      'isPublished': true,
      'questionsJson': '[{"number":1,"prompt":"2x = 10 implies x = ?","options":["3","5","10","20"],"marks":10}]',
    },
  ];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _years = [];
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
      List<Map<String, dynamic>> years = const [];
      List<Map<String, dynamic>> assessments = const [];
      try {
        assessments = await client.getAssessments();
      } catch (_) {}
      try {
        years = await client.getAcademicYears();
      } catch (_) {}
      List<StudentSummary> students = const [];
      if (_isParentOrStudent(session)) {
        try {
          students = await client.getStudents(pageSize: 50);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _assignments = list;
        _assessments = assessments;
        _sections = sections;
        _subjects = subjects;
        _years = years;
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

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.menu_book_outlined,
          title: const Text('New Homework Assignment'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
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
                ModuleDateField(controller: dueCtrl, label: 'Due Date'),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: maxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Score')),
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
    await showModuleDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.menu_book_outlined,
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
                          final submit = await showModuleDialog<bool>(
                            context: ctx,
                            builder: (sCtx) => StatefulBuilder(
                              builder: (sCtx, setSubModal) => ModuleDialog(icon: Icons.menu_book_outlined,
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
                          child: ModuleRecord(
                            title: Text('${s['admissionNumber'] ?? ''} • ${s['studentName'] ?? 'Student'}'),
                            subtitle: Text(
                              '${s['responseText'] ?? ''}\n'
                              '${isGraded ? 'Score: ${s['score']} / $maxScore • ${s['feedback'] ?? ''}' : 'Pending review'}',
                            ),
                            trailing: canGrade
                                ? OutlinedButton(
                                    onPressed: () async {
                                      final scoreCtrl = TextEditingController(text: s['score']?.toString() ?? '');
                                      final fbCtrl = TextEditingController(text: s['feedback']?.toString() ?? '');
                                      final gradeKey = GlobalKey<FormState>();
                                      final save = await showModuleDialog<bool>(
                                        context: ctx,
                                        builder: (gCtx) => ModuleDialog(icon: Icons.menu_book_outlined,
                                          title: Text('Grade • ${s['studentName'] ?? ''}'),
                                          content: Form(key: gradeKey, child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              TextFormField(textInputAction: TextInputAction.next,
                                                controller: scoreCtrl,
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                validator: (value) {
                                                  final score = double.tryParse(value?.trim() ?? '');
                                                  return score == null || !score.isFinite || score < 0 || score > maxScore
                                                      ? 'Enter a score from 0 to $maxScore' : null;
                                                },
                                                decoration: InputDecoration(labelText: 'Score (Max $maxScore)'),
                                              ),
                                              const SizedBox(height: 8),
                                              TextField(
                                                controller: fbCtrl,
                                                maxLines: 2,
                                                decoration: const InputDecoration(labelText: 'Feedback'),
                                              ),
                                            ],
                                          )),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.pop(gCtx, false), child: const Text('Cancel')),
                                            FilledButton(onPressed: () {
                                              if (gradeKey.currentState!.validate()) Navigator.pop(gCtx, true);
                                            }, child: const Text('Save Grade')),
                                          ],
                                        ),
                                      );
                                      final parsedScore = double.tryParse(scoreCtrl.text.trim());
                                      final fb = fbCtrl.text.trim();
                                      scoreCtrl.dispose();
                                      fbCtrl.dispose();
                                      if (save != true || parsedScore == null || !ctx.mounted) return;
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

  Future<void> _createAssessmentDialog() async {
    final titleCtrl = TextEditingController();
    final maxCtrl = TextEditingController(text: '10');
    final wtCtrl = TextEditingController(text: '10');
    final dueCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10));
    final qPromptCtrl = TextEditingController(text: 'What is 5 + 7?');
    final optACtrl = TextEditingController(text: '10');
    final optBCtrl = TextEditingController(text: '12');
    final optCCtrl = TextEditingController(text: '14');
    final optDCtrl = TextEditingController(text: '15');
    int correctIdx = 1;
    String type = 'Quiz';
    String? sectionId = _sections.isNotEmpty ? _sections.first['id'].toString() : null;
    String? subjectId = _subjects.isNotEmpty ? _subjects.first['id'].toString() : null;
    String? yearId = _years.isNotEmpty ? _years.first['id'].toString() : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.menu_book_outlined,
          title: const Text('New Assessment / Quiz'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const ['Quiz', 'ClassTest', 'Oral', 'Practical', 'Project', 'CCE']
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (v) => setModal(() => type = v ?? 'Quiz'),
                ),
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
                FieldGroup(fields: [
                    TextField(textInputAction: TextInputAction.next, controller: maxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max Score')),
                    TextField(textInputAction: TextInputAction.next, controller: wtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Weight %')),
                ]),
                const SizedBox(height: 8),
                ModuleDateField(controller: dueCtrl, label: 'Due Date'),
                const SizedBox(height: 10),
                TextField(textInputAction: TextInputAction.next, controller: qPromptCtrl, decoration: const InputDecoration(labelText: 'MCQ Question 1')),
                const SizedBox(height: 6),
                FieldGroup(fields: [
                  TextField(textInputAction: TextInputAction.next, controller: optACtrl, decoration: const InputDecoration(labelText: 'Option A')),
                  TextField(textInputAction: TextInputAction.next, controller: optBCtrl, decoration: const InputDecoration(labelText: 'Option B')),
                ]),
                const SizedBox(height: 10),
                FieldGroup(fields: [
                  TextField(textInputAction: TextInputAction.next, controller: optCCtrl, decoration: const InputDecoration(labelText: 'Option C')),
                  TextField(textInputAction: TextInputAction.next, controller: optDCtrl, decoration: const InputDecoration(labelText: 'Option D')),
                ]),
                const SizedBox(height: 6),
                DropdownButtonFormField<int>(
                  initialValue: correctIdx,
                  decoration: const InputDecoration(labelText: 'Correct Answer'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('Option A')),
                    DropdownMenuItem(value: 1, child: Text('Option B')),
                    DropdownMenuItem(value: 2, child: Text('Option C')),
                    DropdownMenuItem(value: 3, child: Text('Option D')),
                  ],
                  onChanged: (v) => setModal(() => correctIdx = v ?? 0),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Draft')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final maxScore = double.tryParse(maxCtrl.text.trim()) ?? 10;
    final wt = double.tryParse(wtCtrl.text.trim()) ?? 10;
    final due = dueCtrl.text.trim();
    final prompt = qPromptCtrl.text.trim();
    final opts = [optACtrl.text.trim(), optBCtrl.text.trim(), optCCtrl.text.trim(), optDCtrl.text.trim()];
    titleCtrl.dispose();
    maxCtrl.dispose();
    wtCtrl.dispose();
    dueCtrl.dispose();
    qPromptCtrl.dispose();
    optACtrl.dispose();
    optBCtrl.dispose();
    optCCtrl.dispose();
    optDCtrl.dispose();
    if (ok != true || !mounted || title.isEmpty) return;
    if (!_isLive) {
      setState(() {
        _assessments = [
          {
            'id': 'demo-quiz-new',
            'title': title,
            'assessmentType': type,
            'dueDate': due,
            'maxScore': maxScore,
            'weightagePercent': wt,
            'isPublished': false,
            'questionsJson': jsonEncode([{'number': 1, 'prompt': prompt, 'options': opts, 'marks': maxScore}]),
          },
          ..._assessments,
        ];
        _statusMsg = 'Created assessment "$title" (demo).';
      });
      return;
    }
    if (yearId == null || sectionId == null || subjectId == null) {
      setState(() => _statusMsg = 'Configure academic year, section, and subject first.');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createAssessment({
        'academicYearId': yearId,
        'sectionId': sectionId,
        'subjectId': subjectId,
        'title': title,
        'assessmentType': type,
        'maxScore': maxScore,
        'weightagePercent': wt,
        'dueDate': due,
        'questions': [
          {'number': 1, 'prompt': prompt, 'options': opts, 'correctOptionIndex': correctIdx, 'marks': maxScore},
        ],
      });
      await _load();
      if (mounted) setState(() => _statusMsg = 'Created assessment "$title".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create assessment failed: $e');
    }
  }

  Future<void> _takeQuizDialog(Map<String, dynamic> assessment) async {
    List<dynamic> questions = const [];
    try {
      questions = jsonDecode(assessment['questionsJson']?.toString() ?? '[]') as List<dynamic>;
    } catch (_) {}
    final selected = <int, int>{};
    String? studentId = _linkedStudents.isNotEmpty ? _linkedStudents.first.id : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.menu_book_outlined,
          title: Text('${assessment['title']}'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_linkedStudents.length > 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: studentId,
                      decoration: const InputDecoration(labelText: 'Student'),
                      items: _linkedStudents.map((s) => DropdownMenuItem(value: s.id, child: Text(s.fullName))).toList(),
                      onChanged: (v) => setModal(() => studentId = v),
                    ),
                    const SizedBox(height: 8),
                  ],
                  ...questions.map((raw) {
                    final q = (raw as Map).cast<String, dynamic>();
                    final num = (q['number'] as int?) ?? 1;
                    final opts = (q['options'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Q$num. ${q['prompt']} (${q['marks'] ?? 1} marks)', style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: List.generate(opts.length, (i) => ChoiceChip(
                                  label: Text(opts[i]),
                                  selected: selected[num] == i,
                                  onSelected: (_) => setModal(() => selected[num] = i),
                                )),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit Quiz')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted || studentId == null) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Submitted quiz "${assessment['title']}" (demo).');
      return;
    }
    try {
      final answers = selected.entries
          .map((e) => {'number': e.key, 'selectedOptionIndex': e.value, 'textAnswer': null})
          .toList();
      final res = await ref.read(appSessionProvider.notifier).client!.submitAssessment(
            assessment['id'].toString(),
            {'studentId': studentId, 'answers': answers},
          );
      if (mounted) {
        setState(() => _statusMsg = 'Quiz submitted! Auto-score: ${res['autoScore'] ?? 'Pending'} / ${assessment['maxScore']} (${res['status']}).');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Submit quiz failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final canCreate = session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    final isParentOrStudent = _isParentOrStudent(session);

    return ModuleTabs(
      length: 2,
      child: Padding(
        padding: moduleInsets(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('Homework, Assessments & Quizzes', icon: Icons.menu_book_outlined, color: const Color(0xFF315FB1)),
                if (canCreate)
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(onPressed: _createAssessmentDialog, icon: const Icon(Icons.quiz_outlined, size: 16), label: const Text('New Quiz')),
                      FilledButton.icon(onPressed: _createAssignmentDialog, icon: const Icon(Icons.add), label: const Text('New Assignment')),
                    ],
                  ),
              ],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
            ],
            const SizedBox(height: 8),
            const TabBar(
              isScrollable: true, tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Homework'),
                Tab(text: 'Assessments & Quizzes'),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: _assignments.map((a) => Card(
                          child: ModuleRecord(
                            onTap: () => _openSubmissionsDialog(a),
                            leading: const Icon(Icons.assignment_turned_in_outlined, color: OmegaTheme.primaryNavy),
                            title: Text('${a['title']}'),
                            subtitle: Text('Due: ${a['dueDate'] ?? '-'} • Max Score: ${a['maxScore'] ?? '-'} • Tap to view submissions'),
                            trailing: const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Open'),
                          ),
                        )).toList(),
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: _assessments.isEmpty
                        ? const [Padding(padding: EdgeInsets.all(16), child: Text('No assessments or quizzes yet.'))]
                        : _assessments.map((a) {
                            final published = a['isPublished'] == true;
                            return Card(
                              child: ModuleRecord(
                                leading: const Icon(Icons.quiz_outlined, color: OmegaTheme.primaryNavy),
                                title: Text('${a['title']}'),
                                subtitle: Text('${a['assessmentType']} • Max: ${a['maxScore']} • Weight: ${a['weightagePercent']}% • Due: ${a['dueDate']}'),
                                trailing: Wrap(
                                  spacing: 6,
                                  children: [
                                    if (canCreate && !published)
                                      FilledButton(
                                        onPressed: () async {
                                          if (!_isLive) {
                                            setState(() => a['isPublished'] = true);
                                            return;
                                          }
                                          await ref.read(appSessionProvider.notifier).client!.publishAssessment(a['id'].toString());
                                          await _load();
                                        },
                                        child: const Text('Publish'),
                                      ),
                                    if (isParentOrStudent && published)
                                      FilledButton(
                                        onPressed: () => _takeQuizDialog(a),
                                        child: const Text('Take Quiz'),
                                      ),
                                    StatusIndicatorBadge(
                                      level: published ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                                      label: published ? 'Published' : 'Draft',
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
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
