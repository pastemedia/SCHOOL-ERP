import 'package:url_launcher/url_launcher.dart';
import '../smartboards/smartboards.dart';
import 'transcript.dart';
import 'package:file_picker/file_picker.dart';
import '../../core/files/file_saver.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import '../../core/workflow_form.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import 'quiz_editor.dart';

class LmsScreen extends ConsumerStatefulWidget {
  final PlatformFile? boardPdf;
  final String? boardTitle;
  const LmsScreen({super.key,this.boardPdf,this.boardTitle});

  @override
  ConsumerState<LmsScreen> createState() => _LmsScreenState();
}

class _LmsScreenState extends ConsumerState<LmsScreen> {
  bool _boardOpened=false;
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
  List<StudentSummary> _linkedStudents = const [
    StudentSummary(id: 'demo-s1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)'),
  ];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _assignments = [];
      _assessments = [];
      _linkedStudents = [];
    }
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
      final assessments = await client.getAssessments();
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
        _linkedStudents = students;
      });
      if(mounted && widget.boardPdf!=null && !_boardOpened){
        _boardOpened=true;
        await _createAssignmentDialog(fromBoard:true);
        if(!mounted)return;
      }
      await _loadCourses();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<PlatformFile?> _pickPdf(BuildContext ctx) async {
    try {
      final result = await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf'],withData:true);
      final pdf = result?.files.single;
      if (pdf == null) return null;
      if (pdf.bytes == null || pdf.size > 10 * 1024 * 1024) throw const FormatException('Choose a PDF up to 10 MB');
      return pdf;
    } catch (e) {
      if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content:Text('File unavailable: $e')));
      return null;
    }
  }

  Future<void> _savePdf(String id) async {
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadAttachment(id);
      final result = await saveExportBytes(fileName:'homework-$id.pdf',bytes:bytes);
      if (mounted) setState(() => _statusMsg = result);
    } catch(e) {
      if (mounted) setState(() => _statusMsg = 'Download failed: $e');
    }
  }

  Future<void> _createAssignmentDialog({bool fromBoard=false}) async {
    PlatformFile? pdf=fromBoard?widget.boardPdf:null;
    final titleCtrl = TextEditingController(text:fromBoard?widget.boardTitle:null);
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
                if (_isLive) TextButton.icon(icon:const Icon(Icons.attach_file),label:Text(pdf?.name ?? 'Attach PDF • up to 10 MB'),
                  onPressed:() async {
                    final picked = await _pickPdf(ctx);
                    if (ctx.mounted && picked != null) setModal(() => pdf = picked);
                  }),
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
      'maxScore': double.tryParse(maxCtrl.text.trim()),
    };
    titleCtrl.dispose();
    descCtrl.dispose();
    dueCtrl.dispose();
    maxCtrl.dispose();
    if (ok != true || (payload['title'] as String).isEmpty || !mounted) return;
    final maximum = payload['maxScore'] as double?;
    if (maximum == null || !maximum.isFinite || maximum <= 0) {
      setState(() => _statusMsg = 'Enter a positive maximum score.');
      return;
    }
    if (!_isLive) {
      setState(() {
        _assignments = [{'id': 'lm-${_assignments.length + 1}', ...payload}, ..._assignments];
        _statusMsg = 'Published assignment "${payload['title']}" (demo).';
      });
      return;
    }
    try {
      final api = ref.read(appSessionProvider.notifier).client!;
      if (pdf != null) payload['attachmentId'] = await api.uploadHomeworkPdf(pdf!.bytes!);
      await api.createLmsAssignment(payload);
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
                  Text(assignment['description']?.toString() ?? ''),
                  if (assignment['attachmentId'] != null)
                    TextButton.icon(onPressed:()=>_savePdf(assignment['attachmentId']),icon:const Icon(Icons.download),label:const Text('Save worksheet PDF')),
                  if (isParentOrStudent) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: () async {
                          String? studentId = _linkedStudents.isNotEmpty ? _linkedStudents.first.id : null;
                          PlatformFile? responsePdf;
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
                                    if (_isLive) TextButton.icon(icon:const Icon(Icons.attach_file),
                                      label:Text(responsePdf?.name ?? 'Attach PDF • up to 10 MB'),onPressed:() async {
                                        final picked = await _pickPdf(sCtx);
                                        if (sCtx.mounted && picked != null) setSubModal(() => responsePdf = picked);
                                      }),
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
                            final api = ref.read(appSessionProvider.notifier).client!;
                            await api.submitLmsAssignment(assignId, {
                              if (responsePdf != null) 'attachmentId':await api.uploadHomeworkPdf(responsePdf!.bytes!,response:true),
                              'studentId': studentId,
                              'responseText': responseText,
                            });
                            final updated = await ref.read(appSessionProvider.notifier).client!.getLmsSubmissions(assignId);
                            if (ctx.mounted) setModal(() => submissions = updated);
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
                            leading:s['attachmentId'] == null ? null : IconButton(tooltip:'Save submission PDF',icon:const Icon(Icons.download),onPressed:()=>_savePdf(s['attachmentId'])),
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
    final form = GlobalKey<FormState>();
    final bank = <(String,QuizQuestion)>[];
    for (final assessment in _assessments) {
      try {
        final raw = jsonDecode(assessment['questionsJson']?.toString() ?? '[]');
        if (raw is! List) continue;
        for (final record in raw.whereType<RecordMap>()) {
          final q = QuizQuestion.fromBank(record);
          if (q != null) bank.add((assessment['title'].toString(),q));
        }
      } on FormatException { continue; }
    }
    final questions = [QuizQuestion()];
    final wtCtrl = TextEditingController(text: '10');
    final dueCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10));
    String type = 'Quiz';
    String? sectionId = _sections.isNotEmpty ? _sections.first['id'].toString() : null;
    String? subjectId = _subjects.isNotEmpty ? _subjects.first['id'].toString() : null;


    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.menu_book_outlined,
          title: const Text('New Assessment / Quiz'),
          content: Form(key: form, child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a title' : null,
                  textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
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
                TextFormField(controller: wtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Weight %'),
                  validator: (v) {
                    final n = double.tryParse(v ?? '');
                    return n == null || !n.isFinite || n < 0 || n > 100 ? 'Enter 0 to 100' : null;
                  }),
                const SizedBox(height: 8),
                ModuleDateField(controller: dueCtrl, label: 'Due Date'),
                const SizedBox(height: 10),
                if (bank.isNotEmpty) DropdownMenu<(String,QuizQuestion)>(
                  expandedInsets:EdgeInsets.zero,enableFilter:true,menuHeight:240,
                  label:const Text('Reuse a question'),leadingIcon:const Icon(Icons.search),
                  dropdownMenuEntries:[for (final item in bank)
                    DropdownMenuEntry(value:item,label:'${item.$1} • ${item.$2.prompt}')],
                  onSelected:(item) {
                    if (item == null) return;
                    setModal(() {
                      final first = questions.first;
                      if (questions.length == 1 && first.prompt.isEmpty && first.options.every((v)=>v.isEmpty) && first.correct == null) {
                        questions.clear();
                      }
                      questions.add(QuizQuestion.fromBank(item.$2.toJson(1))!);
                    });
                  }),
                QuizEditor(items: questions, refresh: () => setModal(() {})),
              ],
            ),
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, true);
            }, child: const Text('Save Draft')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final maxScore = questions.fold<int>(0, (sum, q) => sum + q.marks);
    final yearId = _sections.where((s) => s['id'].toString() == sectionId).firstOrNull?['academicYearId'];
    final wt = double.tryParse(wtCtrl.text.trim()) ?? 10;
    final due = dueCtrl.text.trim();
    titleCtrl.dispose();
    wtCtrl.dispose();
    dueCtrl.dispose();
    if (ok != true || !mounted || title.isEmpty) return;
    if (!_isLive) {
      setState(() {
        _assessments = [
          {
            'id': 'demo-quiz-${_assessments.length + 1}',
            'title': title,
            'assessmentType': type,
            'dueDate': due,
            'maxScore': maxScore,
            'weightagePercent': wt,
            'isPublished': false,
            'questionsJson': jsonEncode([for (final (i, q) in questions.indexed) q.toJson(i + 1, includeKey: false)]),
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
        'questions': [for (final (i, q) in questions.indexed) q.toJson(i + 1)],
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
            FilledButton(onPressed: studentId != null && questions.isNotEmpty && selected.length == questions.length
                ? () => Navigator.pop(ctx, true) : null, child: Text('Submit Quiz (${selected.length}/${questions.length})')),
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

  List<RecordMap> _courses = [];
  String? _courseStudent;
  int _courseRequest = 0;

  Future<void> _loadCourses([String? child]) async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (!_isLive || api == null) return;
    final family = _isParentOrStudent(ref.read(appSessionProvider));
    final sid = family ? (child ?? _courseStudent ?? _linkedStudents.firstOrNull?.id) : null;
    final ticket = ++_courseRequest;
    setState(() { _courses = []; _courseStudent = sid; });
    if (family && sid == null) return;
    try {
      final data = await api.getCourses(studentId:sid);
      if (mounted && ticket == _courseRequest) setState(() => _courses = data);
    } catch(e) {
      if (mounted && ticket == _courseRequest) setState(() => _statusMsg = 'Courses unavailable: $e');
    }
  }

  Future<void> _courseAction(String action,[RecordMap? row]) async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (!_isLive || api == null) return;
    final data = <String,dynamic>{};
    final fields = <Widget>[];
    final id = row?['id'].toString() ?? '';
    late Future<RecordMap> Function() send;
    final student = _courseStudent;
    TextEditingController? planned;
    switch(action) {
      case 'New course':
        fields.addAll([
          requiredValue('Course title',(v) => data['title']=v),
          recordChoice('Section',_sections,(r)=>r['name'].toString(),(v)=>data['sectionId']=v),
          recordChoice('Subject',_subjects,(r)=>r['name'].toString(),(v)=>data['subjectId']=v),
        ]);
        send = () => api.createCourse(data);
      case 'Import SCORM':
        try {
          final file = (await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['xml'],withData:true))?.files.single;
          if(file==null || !mounted)return;
          if(file.size>524288 || file.bytes==null)throw const FormatException();
          data['manifest']=utf8.decode(file.bytes!);
        } catch(_) {
          if(mounted)setState(()=>_statusMsg='Select a UTF-8 imsmanifest.xml file up to 512 KB.');
          return;
        }
        fields.add(const Text('Host the unpacked course on a trusted HTTPS site. Import its default lesson order and links. Learners record completion manually.'));
        fields.add(requiredValue('Hosted folder URL ending in /',(v)=>data['folder']=v));
        send=()=>api.importScorm(id,data);
      case 'Schedule live class':
        planned=TextEditingController(text:DateTime.now().toIso8601String().substring(0,10));
        data.addAll({'competency':'Live class','requiresPrevious':false});
        fields.addAll([
          requiredValue('Class title',(v)=>data['title']=v),
          ModuleDateField(controller:planned,label:'Class date'),
          requiredValue('Start time, time zone and instructions',(v)=>data['content']=v),
          requiredValue('HTTPS meeting link',(v)=>data['resourceUrl']=v),
        ]);
        send=()=>api.addLesson(id,data);
      case 'Add lesson':
        planned = TextEditingController(text:DateTime.now().toIso8601String().substring(0,10));
        data['requiresPrevious'] = true;
        fields.addAll([
          requiredValue('Lesson title',(v)=>data['title']=v),
          requiredValue('Competency',(v)=>data['competency']=v),
          ModuleDateField(controller:planned,label:'Planned date'),
          TextFormField(minLines:3,maxLines:10,decoration:const InputDecoration(labelText:'Lesson and activities'),
            validator:(v)=>(v??'').trim().isEmpty?'Enter the lesson':null,onSaved:(v)=>data['content']=v!.trim()),
          TextFormField(keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'HTTPS resource (optional)'),
            validator:(v){
              if((v??'').trim().isEmpty) return null;
              final uri = Uri.tryParse(v!.trim());
              return uri != null && uri.scheme=='https' && uri.host.isNotEmpty && uri.userInfo.isEmpty ? null : 'Enter an HTTPS URL';
            },onSaved:(v)=>data['resourceUrl']=v?.trim()),
          if ((row!['lessons'] as List).isNotEmpty)
            StatefulBuilder(builder:(ctx,update)=>SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Require previous lesson'),
              value:data['requiresPrevious'] as bool,onChanged:(v)=>update(()=>data['requiresPrevious']=v))),
        ]);
        send = () => api.addLesson(id,data);
      case 'Publish course':
        fields.add(Text("Make ${row!['title']} available to the class and linked families?"));
        send = () => api.publishCourse(id);
      case 'Mark complete':
        if (student == null) return;
        fields.add(Text("Confirm completion of ${row!['title']} for ${_linkedStudents.firstWhere((s)=>s.id==student).fullName}?"));
        send = () => api.completeLesson(id,student);
      default: return;
    }
    try {
      if(!await editWorkflow(context,action,Icons.menu_book_outlined,fields,action:action) || !mounted) return;
      if(planned!=null) data['plannedDate']=planned.text.trim();
      await send();
      if(mounted) await _loadCourses();
    } catch(e) {
      if(mounted) setState(()=>_statusMsg='Could not save: $e');
    } finally {planned?.dispose();}
  }

  Widget _courseList(bool author) => ListView(children:[
    if(author && _isLive) Align(alignment:Alignment.centerLeft,child:FilledButton.icon(
      icon:const Icon(Icons.add), label:const Text('New course'),onPressed:()=>_courseAction('New course'))),
    if(!author && _linkedStudents.isNotEmpty)
      DropdownButtonFormField<String>(isExpanded:true,initialValue:_courseStudent,
        decoration:const InputDecoration(labelText:'Student'),
        items:[for(final s in _linkedStudents) DropdownMenuItem(value:s.id,child:Text(s.fullName))],
        onChanged:(id)=>_loadCourses(id)),
    if(_courses.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('No courses available.')),
    for(final course in _courses) _courseCard(course,author),
  ]);

  Widget _courseCard(RecordMap course,bool author) {
    final lessons = (course['lessons'] as List).cast<RecordMap>();
    final completed = lessons.where((l)=>l['completions']>0).length;
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(course['title'].toString(),style:Theme.of(context).textTheme.titleMedium),
      Text(author ? "${lessons.length} lessons • ${course['published']==true?'Published':'Draft'}" : '$completed of ${lessons.length} lessons complete'),
      if(!author && lessons.isNotEmpty) LinearProgressIndicator(value:completed/lessons.length),
      for(final l in lessons) ExpansionTile(
        tilePadding:EdgeInsets.zero,enabled:l['locked']!=true,
        leading:Icon(l['locked']==true ? Icons.lock_outline : !author && l['completions']>0 ? Icons.check_circle_outline: Icons.auto_stories_outlined),
        title:Text("${l['position']}. ${l['title']}"),
        subtitle:Text("${l['competency']} • ${l['plannedDate']??'Self-paced'}${author?' • ${l['completions']} completed':''}"),
        expandedCrossAxisAlignment:CrossAxisAlignment.start,
        children:[
          if(author && l['locked']!=true && ref.read(appSessionProvider).hasAnyRole(['Teacher','Principal','SchoolAdmin']))
            OutlinedButton.icon(icon:const Icon(Icons.co_present_outlined),label:const Text('Present on smartboard'),
              onPressed:()=>openBoard(context,scope:_isLive?'board.${ref.read(appSessionProvider).schoolId}.${ref.read(appSessionProvider).userId}':'',client:_isLive ? ref.read(appSessionProvider.notifier).client : null,title:l['title'].toString(),lesson:l['content']?.toString()??'')),
          SelectableText(l['content']?.toString()??''),
          if((l['resourceUrl']??'').toString().isNotEmpty)
            FilledButton.tonalIcon(icon:const Icon(Icons.open_in_new), label:Text(l['competency']=='Live class'?'Join live class':'Open resource'),
              onPressed:()async{
                try {
                  final link=Uri.parse(l['resourceUrl']);
                  if(link.scheme=='https' && link.host.isNotEmpty && link.userInfo.isEmpty && await launchUrl(link,mode:LaunchMode.externalApplication))return;
                } catch(_) {}
                if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open link. Copy it to your browser.')));
              }),
          if((l['resourceUrl']??'').toString().isNotEmpty)
            OutlinedButton.icon(onPressed:()async{
              await Clipboard.setData(ClipboardData(text:l['resourceUrl'].toString()));
              if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Resource link copied')));
            },icon:const Icon(Icons.copy),label:Text(l['resourceUrl'].toString())),
          if(!author && l['completions']==0)
            FilledButton(onPressed:()=>_courseAction('Mark complete',l),child:const Text('Mark complete')),
        ]),
      if(author) Wrap(spacing:8,children:[
        if(lessons.isEmpty && course['published']!=true)
          OutlinedButton(onPressed:()=>_courseAction('Import SCORM',course),child:const Text('Import SCORM')),
        OutlinedButton(onPressed:()=>_courseAction('Schedule live class',course),child:const Text('Schedule live class')),
        OutlinedButton(onPressed:()=>_courseAction('Add lesson',course),child:const Text('Add lesson')),
        if(course['published']!=true && lessons.isNotEmpty)
          FilledButton(onPressed:()=>_courseAction('Publish course',course),child:const Text('Publish course')),
      ]),
    ])));
  }

  Future<void> _attempts(RecordMap assessment,bool teacher) async {
    final api = ref.read(appSessionProvider.notifier).client!;
    try {
      final attempts = await api.getAssessmentAttempts(assessment['id'].toString());
      if(!mounted) return;
      final scores = attempts.map((a)=>a['finalScore']).whereType<num>().toList();
      final average = scores.isEmpty ? 'Pending' : (scores.reduce((a,b)=>a+b)/scores.length).toStringAsFixed(2);
      final chosen = await showModuleDialog<RecordMap>(context:context,builder:(ctx)=>ModuleDialog(
        title:Text(assessment['title'].toString()),icon:Icons.analytics_outlined,
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          Text('${attempts.length} submitted • ${scores.length} graded • Mean $average'),
          for(final a in attempts) ModuleRecord(
            title:Text("${a['studentName']} • ${a['finalScore']??'Pending'} / ${assessment['maxScore']}"),
            subtitle:Text("${a['admissionNumber']} • ${a['feedback']??'No feedback'}"),
            trailing:teacher ? OutlinedButton(onPressed:()=>Navigator.pop(ctx,a),child:const Text('Review')):null),
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
      if(chosen==null || !mounted) return;
      final data=<String,dynamic>{};
      final answers=(jsonDecode(chosen['answersJson']) as List).cast<RecordMap>();
      final questions=(jsonDecode(assessment['questionsJson']) as List).cast<RecordMap>();
      if(!await editWorkflow(context,'Review ${chosen['studentName']}',Icons.grading,[
        for(final q in questions) Builder(builder:(_){
          final ans=answers.where((a)=>(a['Number']??a['number'])==(q['Number']??q['number'])).firstOrNull;
          final idx=ans?['SelectedOptionIndex']??ans?['selectedOptionIndex'];
          final choices=(q['Options']??q['options']??[]) as List;
          return Text("${q['Prompt']??q['prompt']}\nAnswer: ${idx is int && idx>=0 && idx<choices.length?choices[idx]:'Unanswered'}");
        }),
        TextFormField(initialValue:chosen['finalScore']?.toString(),decoration:const InputDecoration(labelText:'Final score'),
          keyboardType:const TextInputType.numberWithOptions(decimal:true),
          validator:(v){final n=num.tryParse(v??'');return n==null||!n.isFinite||n<0||n>assessment['maxScore']?'Enter a score within the maximum':null;},
          onSaved:(v)=>data['finalScore']=num.parse(v!)),
        TextFormField(initialValue:chosen['feedback']?.toString(),decoration:const InputDecoration(labelText:'Feedback'),onSaved:(v)=>data['feedback']=v?.trim()),
      ],action:'Save grade')) { return; }
      await api.gradeAssessmentAttempt(chosen['id'].toString(),data);
      if(mounted) setState(()=>_statusMsg='Grade saved.');
    } catch(e) { if(mounted) setState(()=>_statusMsg='Review failed: $e'); }
  }
  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final canCreate = session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    final isParentOrStudent = _isParentOrStudent(session);

    return ModuleTabs(
      length: 4,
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
                if (_isLive && (canCreate || session.hasAnyRole(['Student']))) OutlinedButton.icon(onPressed:()=>showClassPolls(context,ref.read(appSessionProvider.notifier).client!,instructor:canCreate),icon:const Icon(Icons.poll),label:const Text('Live classroom')),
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
                Tab(text:'Courses'),
                Tab(text:'Gradebook'),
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
                                    if (_isLive && published)
                                      OutlinedButton(onPressed:()=>_attempts(a,canCreate),child:Text(canCreate?'Attempts':'Feedback')),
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
                  _courseList(canCreate),
                  if (_isLive) _Gradebook(canExport:session.hasAnyRole(['SchoolAdmin','Principal','Guardian','Student','Auditor']),client:ref.read(appSessionProvider.notifier).client!,subjects:_subjects,
                    family:isParentOrStudent ? _linkedStudents : null)
                  else const Center(child:Text('Connect to a school to review grades.')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _Gradebook extends StatefulWidget {
  final bool canExport;
  const _Gradebook({required this.canExport,
    required this.client,
    required this.subjects,
    required this.family,
  });
  final OmegaApiClient client;
  final List<RecordMap> subjects;
  final List<StudentSummary>? family;

  @override
  State<_Gradebook> createState() => _GradebookState();
}

class _GradebookState extends State<_Gradebook> {
  StudentSummary? selected;
  Future<List<RecordMap>>? grades;
  String? error;
  void load(StudentSummary student) {
    setState(() {
      selected = student;
      grades = widget.client.gradebook(student.id);
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        if (widget.family != null)
          DropdownButtonFormField<String>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Choose child'),
            items: [
              for (final child in widget.family!)
                DropdownMenuItem(value: child.id, child: Text(child.fullName)),
            ],
            onChanged: (id) =>
                load(widget.family!.firstWhere((s) => s.id == id)),
          )
        else
          Autocomplete<StudentSummary>(
            displayStringForOption: (s) =>
                '${s.fullName} • ${s.admissionNumber}',
            optionsBuilder: (value) async {
              final query = value.text.trim();
              if (query.length < 2) return const <StudentSummary>[];
              try {
                return await widget.client.getStudents(search: query);
              } catch (_) {
                if (mounted) {
                  setState(() => error = 'Search unavailable. Try again.');
                }
                return const <StudentSummary>[];
              }
            },
            onSelected: load,
            fieldViewBuilder: (context, ctrl, focus, submit) => TextField(
              controller: ctrl,
              focusNode: focus,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                labelText: 'Search student or admission number',
                helperText: 'Enter at least two characters',
                errorText: error,
              ),
              onChanged: (_) => setState(() {
                selected = null;
                grades = null;
                error = null;
              }),
            ),
          ),
        if (selected != null) ...[
          if(widget.canExport) OutlinedButton.icon(onPressed:()=>showTranscript(context,widget.client,selected!),icon:const Icon(Icons.school_outlined),label:const Text('Academic transcript')),
          ListTile(
            title: Text(selected!.fullName),
            subtitle: Text(selected!.admissionNumber),
            trailing: IconButton(
              tooltip: 'Refresh grades',
              icon: const Icon(Icons.refresh),
              onPressed: () => load(selected!),
            ),
          ),
          FutureBuilder<List<RecordMap>>(
            future: grades,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text(
                  'Grades unavailable. Check access or refresh.',
                );
              }
              if (snapshot.data!.isEmpty) {
                return const Text('No current homework or published quizzes.');
              }
              return Column(
                children: [
                  for (final row in snapshot.data!)
                    Card(
                      child: ListTile(
                        title: Text("${row['title']} • ${row['kind']}"),
                        subtitle: Text(
                          "${widget.subjects.where((s) => s['id'] == row['subjectId']).firstOrNull?['name'] ?? 'Subject'} • Due ${row['dueDate']}\n${row['score'] == null ? row['status'] : '${row['score']} / ${row['maxScore']}'}${row['feedback'] == null ? '' : ' • ${row['feedback']}'}",
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
