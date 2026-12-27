import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/workflow_form.dart';
import '../../core/state/app_state.dart';

class _DraftMarkRow {
  final String enrolmentId;
  final String studentId;
  final String student;
  bool dirty = false;
  bool invalid = false;
  int version;
  double? score;
  bool isAbsent;
  bool isExempt;
  _DraftMarkRow({
    required this.enrolmentId,
    required this.studentId,
    required this.student,
    this.version = 0,
    this.score,
    this.isAbsent = false,
    this.isExempt = false,
  });
}

class ExamsScreen extends ConsumerStatefulWidget {
  const ExamsScreen({super.key});

  @override
  ConsumerState<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends ConsumerState<ExamsScreen> {
  List<Map<String, dynamic>> _exams = [
    {'id': 'demo-exam', 'name': 'Mid-Term Exam (Demo)', 'examType': 'MidTerm', 'status': 'Draft', 'subjects': const []},
  ];
  List<Map<String, dynamic>> _sections = [
    {'id': 'demo-sec', 'name': 'VIII-A (Demo)'},
  ];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _schemes = [];
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _grades = [];
  List<StudentSummary> _linkedChildren = const [
    StudentSummary(id: 'demo-c1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)'),
  ];
  String? _selectedChildId = 'demo-c1';
  List<Map<String, dynamic>> _childResults = const [
    {
      'id': 'demo-rev-1',
      'revisionNumber': 1,
      'totalObtained': 170,
      'totalMaxMarks': 200,
      'percentage': 85.0,
      'grade': 'A2',
      'passed': true,
      'publishedAtUtc': '2026-05-10',
    },
  ];

  String? _selectedExamId = 'demo-exam';
  String? _selectedSectionId = 'demo-sec';
  String? _selectedExamSubjectId;

  List<_DraftMarkRow> _rows = [
    _DraftMarkRow(enrolmentId: 'e1', studentId: 's1', student: 'ADM-2026-00001 • Thoiba Singh', score: 88),
    _DraftMarkRow(enrolmentId: 'e2', studentId: 's2', student: 'ADM-2026-00002 • Linthoi Devi', isAbsent: true),
    _DraftMarkRow(enrolmentId: 'e3', studentId: 's3', student: 'ADM-2026-00003 • Aarav Sharma', score: 0),
    _DraftMarkRow(enrolmentId: 'e4', studentId: 's4', student: 'ADM-2026-00004 • Chingkheinganbi Chanu', isExempt: true),
  ];
  int _revision = 1;
  int _marksReloadNonce = 0;
  bool _published = false;
  List<String> _publishedRevisionIds = [];
  List<Map<String, dynamic>> _questionPapers = const [];
  String _reportFormat = 'standard';
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _exams = [];
      _sections = [];
      _rows = [];
      _linkedChildren = [];
      _childResults = [];
      _selectedChildId = null;
      _selectedExamId = null;
      _selectedSectionId = null;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  bool _isParentOrStudent(AppSessionState session) =>
      session.hasAnyRole(['Guardian', 'Student']) &&
      !session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher', 'Auditor']);

  Future<void> _loadChildResults(String studentId) async {
    if (!_isLive) {
      setState(() => _selectedChildId = studentId);
      return;
    }
    try {
      final results = await ref.read(appSessionProvider.notifier).client!.getStudentResults(studentId);
      if (!mounted) return;
      setState(() {
        _selectedChildId = studentId;
        _childResults = results;
        _statusMsg = null;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed to load published results: $e');
    }
  }

  Future<void> _loadAll() async {
    if (!_isLive) return;
    final session = ref.read(appSessionProvider);
    final client = ref.read(appSessionProvider.notifier).client!;
    if (_isParentOrStudent(session)) {
      try {
        final children = await client.getStudents(pageSize: 50);
        final cid = children.any((c) => c.id == _selectedChildId)
            ? _selectedChildId
            : (children.isNotEmpty ? children.first.id : null);
        List<Map<String, dynamic>> results = [];
        if (cid != null) {
          results = await client.getStudentResults(cid);
        }
        List<Map<String, dynamic>> papers = const [];
        try {
          papers = await client.getQuestionPapers();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _linkedChildren = children;
          _selectedChildId = cid;
          _childResults = results;
          _questionPapers = papers;
          _statusMsg = null;
        });
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Load failed: $e');
      }
      return;
    }
    try {
      // These lookups are independent. Keep optional paper access out of the marks workflow.
      final (exams, sections, subjects, schemes, years, grades, papers) = await (
        client.getExams(), client.getSections(), client.getSubjects(), client.getGradingSchemes(),
        client.getAcademicYears(), client.getGradeLevels(),
        client.getQuestionPapers().catchError((Object _) => <RecordMap>[]),
      ).wait;
      if (!mounted || _dirty || _saving || _reviewing) return;
      final examId = exams.any((e) => e['id'].toString() == _selectedExamId)
          ? _selectedExamId
          : (exams.isNotEmpty ? exams.first['id'].toString() : null);
      final examObj = exams.where((e) => e['id'].toString() == examId).firstOrNull;
      final examSubs = (examObj?['subjects'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final eligible = _matchingSections(sections,examObj);
      final secId = eligible.any((s) => s['id'] == _selectedSectionId)
          ? _selectedSectionId : eligible.firstOrNull?['id']?.toString();
      setState(() {
        _exams = exams;
        _sections = sections;
        _subjects = subjects;
        _schemes = schemes;
        _years = years;
        _grades = grades;
        _questionPapers = papers;
        _selectedExamId = examId;
        _selectedSectionId = secId;
        _rows = [];
        _markRequest++;
        _selectedExamSubjectId = examSubs.isNotEmpty ? examSubs.first['id'].toString() : null;
        _published = examObj?['status']?.toString() == 'Published';
      });
      if (secId != null) await _loadSectionRoster(secId);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _createQuestionPaperDialog() async {
    final titleCtrl = TextEditingController();
    final setCtrl = TextEditingController(text: 'Set A');
    final durationCtrl = TextEditingController(text: '180');
    final marksCtrl = TextEditingController(text: '100');
    final instrCtrl = TextEditingController(text: 'Answer all questions clearly.');
    final q1Ctrl = TextEditingController(text: 'Define photosynthesis and write its chemical equation.');
    String? yearId = _years.isNotEmpty ? _years.first['id'].toString() : null;
    String? gradeId = _grades.isNotEmpty ? _grades.first['id'].toString() : null;
    String? subjectId = _subjects.isNotEmpty ? _subjects.first['id'].toString() : null;
    String? examId = _exams.any((e) => e['id'].toString() == _selectedExamId) ? _selectedExamId : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.assignment_outlined,
          title: const Text('New Question Paper'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title *')),
                const SizedBox(height: 8),
                if (_grades.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: gradeId,
                    decoration: const InputDecoration(labelText: 'Class / Grade'),
                    items: _grades.map((g) => DropdownMenuItem(value: g['id'].toString(), child: Text('${g['name']}'))).toList(),
                    onChanged: (v) => setModal(() => gradeId = v),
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
                const SizedBox(height: 8),
                FieldGroup(fields: [
                    TextField(textInputAction: TextInputAction.next, controller: setCtrl, decoration: const InputDecoration(labelText: 'Set')),
                    TextField(textInputAction: TextInputAction.next, controller: durationCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mins')),
                    TextField(textInputAction: TextInputAction.next, controller: marksCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Marks')),
                ]),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: instrCtrl, decoration: const InputDecoration(labelText: 'Instructions')),
                const SizedBox(height: 8),
                TextField(controller: q1Ctrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Question 1 Prompt')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create Draft')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final setLabel = setCtrl.text.trim();
    final duration = int.tryParse(durationCtrl.text.trim()) ?? 180;
    final maxMarks = double.tryParse(marksCtrl.text.trim()) ?? 100;
    final instr = instrCtrl.text.trim();
    final q1 = q1Ctrl.text.trim();
    titleCtrl.dispose();
    setCtrl.dispose();
    durationCtrl.dispose();
    marksCtrl.dispose();
    instrCtrl.dispose();
    q1Ctrl.dispose();
    if (ok != true || !mounted || title.isEmpty) return;
    if (!_isLive) {
      setState(() {
        _questionPapers = [
          {'id': 'demo-qp', 'paperCode': 'QP-DEMO-01', 'title': title, 'setLabel': setLabel, 'durationMinutes': duration, 'maxMarks': maxMarks, 'status': 'Draft', 'isReleasedToStudents': false},
          ..._questionPapers,
        ];
        _statusMsg = 'Created draft question paper "$title" (demo).';
      });
      return;
    }
    if (yearId == null || gradeId == null || subjectId == null) {
      setState(() => _statusMsg = 'Configure academic year, grade, and subject first.');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createQuestionPaper({
        'academicYearId': yearId,
        'gradeLevelId': gradeId,
        'subjectId': subjectId,
        if (examId != null) 'examId': examId,
        'title': title,
        'setLabel': setLabel.isEmpty ? 'Set A' : setLabel,
        'durationMinutes': duration,
        'maxMarks': maxMarks,
        'instructions': instr,
        'questionsJson': jsonEncode([
          {'number': 1, 'prompt': q1, 'marks': maxMarks},
        ]),
      });
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Created draft question paper "$title".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create question paper failed: $e');
    }
  }

  Future<void> _downloadQuestionPaperPdf(String paperId, String code) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'Downloaded $code.pdf (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadQuestionPaperPdf(paperId);
      final savedPath = await saveExportBytes(fileName: '$code.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = 'Saved $code.pdf (${bytes.length} bytes) → $savedPath.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Question paper PDF failed: $e');
    }
  }

  List<RecordMap> _matchingSections(List<RecordMap> sections,RecordMap? exam) =>
      !_isLive || exam == null ? sections : sections.where((s) =>
        s['academicYearId'] == exam['academicYearId'] && s['gradeLevelId'] == exam['gradeLevelId']).toList();

  int _markRequest = 0;

  Future<void> _loadSectionRoster(String sectionId) async {
    if (!_isLive) return;
    final request = ++_markRequest;
    setState(() => _rows = []);
    try {
      final client = ref.read(appSessionProvider.notifier).client!;
      final data = await client.getSectionAttendance(sectionId);
      final roster = (data['roster'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      final marksByEnrol = <String, Map<String, dynamic>>{};
      if (_selectedExamId != null && _selectedExamSubjectId != null) {
        final saved = await client.getExamMarks(
          _selectedExamId!,
          sectionId: sectionId,
          examSubjectId: _selectedExamSubjectId,
        );
        for (final m in saved) {
          final eid = m['enrolmentId']?.toString() ?? '';
          if (eid.isNotEmpty) marksByEnrol[eid] = m;
        }
      }
      if (!mounted || request != _markRequest) return;
      setState(() {
        _rows = roster.map((r) {
          final eid = r['id'].toString();
          final existing = marksByEnrol[eid];
          final isAb = existing?['isAbsent'] == true;
          final isEx = existing?['isExempt'] == true;
          final rawScore = existing?['marksObtained'];
          return _DraftMarkRow(
            enrolmentId: eid,
            studentId: r['studentId'].toString(),
            student: '${r['admissionNumber']} • ${r['fullName']}',
            score: (isAb || isEx) ? null : (rawScore as num?)?.toDouble(),
            version: existing?['rowVersion'] ?? 0,
            isAbsent: isAb,
            isExempt: isEx,
          );
        }).toList();
        _marksReloadNonce++;
      });
    } catch (e) {
      if (mounted && request == _markRequest) setState(() => _statusMsg = 'Roster load failed: $e');
    }
  }

  Future<void> _reloadMarksOnly() async {
    if (_selectedSectionId != null) await _loadSectionRoster(_selectedSectionId!);
  }

  Future<void> _scheme() async {
    final data = <String,dynamic>{};
    final bands = <RecordMap>[];
    final ok = await editWorkflow(context,'Grading scheme',Icons.rule,[
      requiredValue('Scheme code',(v)=>data['code']=v),
      requiredValue('Name',(v)=>data['name']=v),
      requiredValue('Board',(v)=>data['board']=v),
      TextFormField(initialValue:'A 80\nB 60\nC 40\nD 0',minLines:4,maxLines:12,
        decoration:const InputDecoration(labelText:'Grade and minimum percentage',helperText:'One grade per line. Include a threshold of zero.'),
        validator:(value){
          bands.clear();
          for(final line in (value??'').trim().split('\n')) {
            final fields = line.trim().split(RegExp(r'\s+'));
            final minimum = num.tryParse(fields.last);
            if(fields.length!=2 || minimum==null || !minimum.isFinite || minimum<0 || minimum>100) return 'Use a grade followed by a percentage';
            if(bands.any((b)=>b['grade']==fields.first || b['minPercentage']==minimum)) return 'Grades and thresholds must be unique';
            bands.add({'grade':fields.first,'minPercentage':minimum});
          }
          return bands.length<2 || !bands.any((b)=>b['minPercentage']==0) ? 'Include zero and at least one higher grade' : null;
        }),
    ]);
    if(!ok || !mounted) return;
    try {
      await ref.read(appSessionProvider.notifier).client!.createGradingScheme({...data,'bands':bands});
      if(mounted) await _loadAll();
    } catch(e) {
      if(mounted) setState(()=>_statusMsg='Scheme failed: $e');
    }
  }

  Future<void> _certificates() async {
    String? id;
    if(!await editWorkflow(context,'Enrolment certificates',Icons.print_outlined,[
      const Text('One page per active student for signature and seal.'),
      recordChoice('Section',_sections,(s)=>"${_grades.where((g)=>g['id']==s['gradeLevelId']).firstOrNull?['name'] ?? ''} • ${s['name']} • ${_years.where((y)=>y['id']==s['academicYearId']).firstOrNull?['code'] ?? ''}",(v)=>id=v),
    ],action:'Save PDF') || !mounted) {
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.enrolmentCertificates(id!);
      final result = await saveExportBytes(fileName:'Enrolment-certificates.pdf',bytes:bytes);
      if(mounted) setState(()=>_statusMsg=result);
    } catch(e) {
      if(mounted) setState(()=>_statusMsg='Certificates failed: $e');
    }
  }

  Future<void> _createExamDialog() async {
    if (_isLive && (_years.isEmpty || _grades.isEmpty || _schemes.isEmpty || _subjects.isEmpty)) {
      setState(() => _statusMsg = 'Ensure academic year, grade, grading scheme, and subject exist first.');
      return;
    }
    final nameCtrl = TextEditingController(text: 'Term I Examination 2026');
    final startCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final endCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10));
    String? yearId = _years.isNotEmpty ? _years.first['id'].toString() : null;
    String? gradeId = _grades.isNotEmpty ? _grades.first['id'].toString() : null;
    String? schemeId = _schemes.isNotEmpty ? _schemes.first['id'].toString() : null;
    final chosen = <String,RecordMap>{};
    String? error;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.assignment_outlined,
          title: const Text('Create Exam'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Exam Name')),
                  const SizedBox(height: 8),
                  if (_years.isNotEmpty)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: yearId,
                      decoration: const InputDecoration(labelText: 'Academic Year'),
                      items: _years.map((y) => DropdownMenuItem(value: y['id'].toString(), child: Text('${y['code']}'))).toList(),
                      onChanged: (v) => setModal(() => yearId = v),
                    ),
                  if (_grades.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: gradeId,
                      decoration: const InputDecoration(labelText: 'Grade Level'),
                      items: _grades.map((g) => DropdownMenuItem(value: g['id'].toString(), child: Text('${g['code']} • ${g['name']}'))).toList(),
                      onChanged: (v) => setModal(() => gradeId = v),
                    ),
                  ],
                  if (_schemes.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: schemeId,
                      decoration: const InputDecoration(labelText: 'Grading Scheme'),
                      items: _schemes.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}'))).toList(),
                      onChanged: (v) => setModal(() => schemeId = v),
                    ),
                  ],
                  const Text('Select subjects and enter marks'),
                  for(final subject in _subjects.where((s)=>s['isActive']!=false)) ...[
                    CheckboxListTile(title:Text("${subject['code']} • ${subject['name']}"),
                      value:chosen.containsKey(subject['id']),onChanged:(selected)=>setModal((){
                        if(selected==true) {
                          chosen[subject['id']]={'subjectId':subject['id'],'maxMarks':100,'passMarks':33};
                        } else {
                          chosen.remove(subject['id']);
                        }
                      })),
                    if(chosen.containsKey(subject['id'])) Row(key:ValueKey(subject['id']),children:[
                      for(final field in [('maxMarks','Maximum'),('passMarks','Pass')])
                        Expanded(child:TextFormField(initialValue:chosen[subject['id']]![field.$1].toString(),
                          keyboardType:const TextInputType.numberWithOptions(decimal:true),
                          decoration:InputDecoration(labelText:field.$2),
                          onChanged:(v)=>chosen[subject['id']]![field.$1]=num.tryParse(v))),
                    ]),
                  ],
                  if(error!=null) Text(error!,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
                  ModuleDateField(controller: startCtrl, label: 'Start Date'),
                  const SizedBox(height: 8),
                  ModuleDateField(controller: endCtrl, label: 'End Date'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if(_isLive && (chosen.isEmpty || chosen.values.any((r){
                final max = r['maxMarks'] as num?;
                final pass = r['passMarks'] as num?;
                return max==null || !max.isFinite || max<=0 || pass==null || !pass.isFinite || pass<0 || pass>max;
              }))) {
                setModal(()=>error='Select a subject and enter valid maximum and pass marks.');
                return;
              }
              Navigator.pop(ctx,true);
            }, child: const Text('Create')),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final start = startCtrl.text.trim();
    final end = endCtrl.text.trim();
    nameCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    if (ok != true || name.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _exams = [..._exams, {'id': 'demo-${_exams.length + 1}', 'name': name, 'status': 'Draft', 'subjects': const []}];
        _statusMsg = 'Created exam "$name" (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createExam({
        'academicYearId': yearId,
        'gradeLevelId': gradeId,
        'gradingSchemeId': schemeId,
        'name': name,
        'examType': 'Term',
        'startDate': start,
        'endDate': end,
        'subjects': chosen.values.toList(),
      });
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Created exam "$name".');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create exam failed: $e');
    }
  }

  bool _saving = false;
  bool _reviewing = false;
  bool get _dirty => _isLive && _rows.any((row) => row.dirty);

  Future<void> _saveDraftMarks() async {
    if (_saving || _reviewing) return;
    final activeExam = _exams.where((e) => e['id'].toString() == _selectedExamId).firstOrNull;
    final examSubs = (activeExam?['subjects'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final activeSub = examSubs.where((s) => s['id'].toString() == _selectedExamSubjectId).firstOrNull;
    final maxMarks = ((activeSub?['maxMarks'] as num?) ?? 100).toDouble();

    for (final r in _rows) {
      if (r.invalid || (r.dirty && r.version > 0 && !r.isAbsent && !r.isExempt && r.score == null)) {
        setState(() => _statusMsg = 'Enter a mark or choose absent or exempt for ${r.student}.');
        return;
      }
      if (r.isAbsent || r.isExempt || r.score == null) continue;
      if (!r.score!.isFinite || r.score! < 0 || r.score! > maxMarks) {
        setState(() => _statusMsg = 'Invalid mark for ${r.student}: score must be between 0 and ${maxMarks.toStringAsFixed(0)} (or tap AB / EX).');
        return;
      }
    }

    if (!_isLive) {
      setState(() => _statusMsg = 'Saved ${_rows.length} draft mark entries (demo).');
      return;
    }
    if (_rows.isEmpty || _selectedExamId == null || _selectedSectionId == null || _selectedExamSubjectId == null) {
      setState(() => _statusMsg = 'Select an exam, subject, and section first.');
      return;
    }
    try {
      final entries = _rows.where((r) => r.dirty && (r.isAbsent || r.isExempt || r.score != null))
          .map((r) => {
                'examSubjectId': _selectedExamSubjectId,
                'enrolmentId': r.enrolmentId,
                'studentId': r.studentId,
                'expectedVersion': r.version,
                'marksObtained': (r.isAbsent || r.isExempt) ? null : r.score,
                'isAbsent': r.isAbsent,
                'isExempt': r.isExempt,
              })
          .toList();
      if (entries.isEmpty) {
        setState(() => _statusMsg = 'Enter marks or select absent or exempt.');
        return;
      }
      setState(() => _saving = true);
      final ticket = _markRequest;
      final saved = await ref.read(appSessionProvider.notifier).client!.saveMarks(_selectedExamId!, {
        'sectionId': _selectedSectionId,
        'entries': entries,
      });
      if (!mounted || ticket != _markRequest) return;
      final versions = {
        for (final mark in saved['versions'] as List)
          if (mark['examSubjectId'] == _selectedExamSubjectId) mark['enrolmentId']:mark['rowVersion'],
      };
      for (final row in _rows) {
        if (versions.containsKey(row.enrolmentId)) row.version = versions[row.enrolmentId];
        row.dirty = false;
      }
      setState(() => _statusMsg = 'Saved ${entries.length} draft marks to server.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Save marks failed: ${friendlyErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _publishResults() async {
    if (_saving || _reviewing) return;
    if (_dirty) {
      setState(() => _statusMsg = 'Save your draft before reviewing results.');
      return;
    }
    final examId = _selectedExamId;
    if (_isLive && examId == null) return;
    setState(() => _reviewing = true);
    try {
      final review = _isLive ? await ref.read(appSessionProvider.notifier).client!.reviewResults(examId!) : null;
      if (!mounted || _selectedExamId != examId || _dirty) return;
      if (review != null) {
        setState(() {
          _revision = review['revision'];
          _published = _revision > 0;
        });
      }
      await _confirmResults(review);
    } catch(e) {
      if (mounted) setState(() => _statusMsg = 'Review failed: ${friendlyErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Future<void> _confirmResults(Map<String,dynamic>? review) async {
    final blocked = review != null && (review['marked'] == 0 || review['incomplete'] != 0 ||
        (!_published && review['missing'] != 0));
    final reasonCtrl = TextEditingController();
    final confirm = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.assignment_outlined,
        title: Text(_published ? 'Publish Corrected Revision (Rev ${_revision + 1})' : 'Publish Official Results'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (review != null) ...[
              Text("${review['name']} • ${review['subjects']} subjects", style:Theme.of(ctx).textTheme.titleMedium),
              Text("${review['marked']} students with marks • ${review['incomplete']} incomplete • ${review['missing']} active students without marks"),
              const SizedBox(height:12),
            ],
            if (blocked) const Text('Complete missing subjects and review exemptions in every section before publishing.')
            else const Text('Published results become official and visible to parents. Any future changes will create a new audited revision.'),
            if (_published && !blocked) ...[
              const SizedBox(height: 10),
              TextField(textInputAction: TextInputAction.next, controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Audit Correction Reason')),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          if (!blocked) ValueListenableBuilder<TextEditingValue>(
            valueListenable: reasonCtrl,
            builder: (_, value, child) => FilledButton(
              onPressed: _published && value.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Publish Results'),
            ),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirm != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        if (_published) _revision++;
        _published = true;
        _publishedRevisionIds = ['demo-rev-$_revision'];
        _statusMsg = 'Published immutable ResultRevision Rev $_revision (demo).';
      });
      return;
    }
    if (_selectedExamId == null) return;
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.publishResults(
            _selectedExamId!,
            expectedRevision: review?['revision'],
            expectedMarksVersion: review?['marksVersion'],
            correctionReason: reason.isEmpty ? null : reason,
          );
      if (!mounted) return;
      final ids = (res['publishedRevisionIds'] as List<dynamic>? ?? []).map((e) => e.toString()).toList();
      setState(() {
        _revision = res['revisionNumber'] ?? _revision + 1;
        _published = true;
        for (final exam in _exams) {
          if (exam['id'] == _selectedExamId) exam['status'] = 'Published';
        }
        _publishedRevisionIds = ids;
        _statusMsg = 'Published ${ids.length} immutable ResultRevision(s).';
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Publish failed: ${friendlyErrorMessage(e)}');
    }
  }

  Future<void> _downloadReportCard() async {
    if (_publishedRevisionIds.isEmpty) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Report Card A4 PDF generated for ${_publishedRevisionIds.first} (demo).');
      return;
    }
    try {
      final revId = _publishedRevisionIds.first;
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadReportCardPdf(revId, format: _reportFormat);
      final saved = await saveExportBytes(fileName: 'ReportCard-$revId-$_reportFormat.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Report card PDF failed: ${friendlyErrorMessage(e)}');
    }
  }

  String _subjectLabel(Map<String, dynamic> es) {
    final sid = es['subjectId']?.toString() ?? '';
    final sub = _subjects.where((s) => s['id'].toString() == sid).firstOrNull;
    return sub != null ? '${sub['code']} • ${sub['name']}' : 'Subject';
  }

  Future<void> _downloadRevisionPdf(String revId) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'Report Card PDF ($_reportFormat) generated for $revId (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadReportCardPdf(revId, format: _reportFormat);
      final saved = await saveExportBytes(fileName: 'ReportCard-$revId-$_reportFormat.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Report card PDF failed: $e');
    }
  }

  Widget _reportFormatDropdown() {
    return SizedBox(
      width: 190,
      child: DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: _reportFormat,
        decoration: const InputDecoration(labelText: 'Report Card Format', isDense: true),
        items: const [
          DropdownMenuItem(value: 'standard', child: Text('Standard A4')),
          DropdownMenuItem(value: 'cbse', child: Text('CBSE 8-Point')),
          DropdownMenuItem(value: 'nep2020', child: Text('NEP-2020 HPC')),
        ],
        onChanged: (v) => setState(() => _reportFormat = v ?? 'standard'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    if (_isParentOrStudent(session)) {
      final safeChildId = _linkedChildren.any((c) => c.id == _selectedChildId)
          ? _selectedChildId
          : (_linkedChildren.isNotEmpty ? _linkedChildren.first.id : null);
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
              ModuleHeading('Published Exam Results', icon: Icons.assignment_outlined, color: const Color(0xFFAF451C)),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _reportFormatDropdown(),
                  OutlinedButton.icon(onPressed: _loadAll, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
                ],
              ),
            ],
          ),
          if (_linkedChildren.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: 340,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: safeChildId,
                decoration: const InputDecoration(labelText: 'Child'),
                items: _linkedChildren
                    .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.admissionNumber} • ${c.fullName}', overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) _loadChildResults(v);
                },
              ),
            ),
          ],
          if (_statusMsg != null) ...[
            const SizedBox(height: 10),
            Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
          ],
          const SizedBox(height: 12),
          if (_childResults.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No published exam results available yet.')))
          else
            ..._childResults.map((r) {
              final passed = r['passed'] == true;
              final revId = r['id']?.toString() ?? '';
              return Card(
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
                          Text(
                            'Grade ${r['grade'] ?? '-'} • ${r['percentage'] ?? 0}% (Rev ${r['revisionNumber'] ?? 1})',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                          ),
                          StatusIndicatorBadge(
                            level: passed ? OmegaHealthLevel.normal : OmegaHealthLevel.failed,
                            label: passed ? 'Passed' : 'Needs Support',
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('Score: ${r['totalObtained'] ?? 0} / ${r['totalMaxMarks'] ?? 0} • Published ${r['publishedAtUtc']?.toString().substring(0, (r['publishedAtUtc'].toString().length).clamp(0, 10)) ?? ''}'),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: revId.isEmpty ? null : () => _downloadRevisionPdf(revId),
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                        label: const Text('Download Report Card PDF'),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
          Text('Released Question Papers', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (_questionPapers.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('No released question papers available yet.')))
          else
            ..._questionPapers.map((qp) => Card(
                  child: ModuleRecord(
                    leading: const Icon(Icons.description_outlined, color: OmegaTheme.primaryNavy),
                    title: Text('${qp['title']} (${qp['setLabel'] ?? 'Set A'})'),
                    subtitle: Text('${qp['paperCode']} • ${qp['durationMinutes']} mins • ${qp['maxMarks']} marks'),
                    trailing: OutlinedButton.icon(
                      onPressed: () => _downloadQuestionPaperPdf(qp['id'].toString(), qp['paperCode']?.toString() ?? 'paper'),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('PDF'),
                    ),
                  ),
                )),
        ],
      );
    }

    final canEdit = !session.roles.contains('Auditor') && session.hasAnyRole(['SchoolAdmin','Principal','Teacher']);
    final canPublish = canEdit && session.hasAnyRole(['SchoolAdmin', 'Principal']);
    final activeExam = _exams.where((e) => e['id'].toString() == _selectedExamId).firstOrNull;
    final examSubs = (activeExam?['subjects'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final safeExamId = _exams.any((e) => e['id'].toString() == _selectedExamId)
        ? _selectedExamId
        : (_exams.isNotEmpty ? _exams.first['id'].toString() : null);
    final eligible = _matchingSections(_sections,activeExam);
    final safeSecId = eligible.any((s) => s['id'] == _selectedSectionId)
        ? _selectedSectionId : eligible.firstOrNull?['id']?.toString();
    final safeExamSubId = examSubs.any((s) => s['id'].toString() == _selectedExamSubjectId)
        ? _selectedExamSubjectId
        : (examSubs.isNotEmpty ? examSubs.first['id'].toString() : null);

    final maximum = examSubs.where((s) => s['id'].toString() == safeExamSubId).firstOrNull?['maxMarks'] ?? 100;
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ModuleHeading('Exams & Report Cards', icon: Icons.assignment_outlined, color: const Color(0xFFAF451C)),
                const Text('Absent (AB) and Exempt (EX) are strictly distinct from numeric score 0.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusIndicatorBadge(
                  level: _published ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                  label: _dirty ? 'Unsaved marks' : _published ? 'Published' : 'Draft Marks',
                ),
                _reportFormatDropdown(),
                if (_isLive && canPublish) ...[
                  OutlinedButton.icon(onPressed:_scheme,icon:const Icon(Icons.rule),label:const Text('Grading scheme')),
                  OutlinedButton.icon(onPressed:_certificates,icon:const Icon(Icons.print_outlined),label:const Text('Enrolment certificates')),
                ],
                if (_dirty && !_saving)
                  TextButton(onPressed: () async {
                    final ok = await confirmDestructiveDialog(context,title:'Discard edits?',message:'Reload this section from saved marks?',confirmLabel:'Discard');
                    if (ok && mounted) await _reloadMarksOnly();
                  },child:const Text('Discard edits')),
                if (canPublish)
                  OutlinedButton.icon(onPressed: _dirty || _saving || _reviewing ? null : _createExamDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Create Exam')),
                if (canEdit) OutlinedButton.icon(onPressed: _saving || _reviewing ? null : _saveDraftMarks, icon: const Icon(Icons.save_outlined, size: 16), label: const Text('Save Draft')),
                if (canPublish)
                  FilledButton.icon(
                    onPressed: _saving || _reviewing ? null : _publishResults,
                    icon: const Icon(Icons.verified_outlined, size: 16),
                    label: Text(_reviewing ? 'Checking…' : 'Review results'),
                  ),
                if (_publishedRevisionIds.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _downloadReportCard,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                    label: const Text('Report Card PDF'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (_exams.isNotEmpty)
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: safeExamId,
                      decoration: const InputDecoration(labelText: 'Exam'),
                      items: _exams.map((e) => DropdownMenuItem(value: e['id'].toString(), child: Text('${e['name']}', overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: _dirty || _saving || _reviewing ? null : (v) {
                        final ex = _exams.where((x) => x['id'].toString() == v).firstOrNull;
                        final subs = (ex?['subjects'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
                        setState(() {
                          _selectedExamId = v;
                          _selectedSectionId = _matchingSections(_sections,ex).firstOrNull?['id']?.toString();
                          _publishedRevisionIds = [];
                          _markRequest++;
                          if (_isLive) _rows = [];
                          _selectedExamSubjectId = subs.isNotEmpty ? subs.first['id'].toString() : null;
                          _published = ex?['status']?.toString() == 'Published';
                        });
                        _reloadMarksOnly();
                      },
                    ),
                  ),
                if (examSubs.isNotEmpty)
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey(safeExamId),
                      initialValue: safeExamSubId,
                      decoration: const InputDecoration(labelText: 'Subject'),
                      items: examSubs.map((es) => DropdownMenuItem(value: es['id'].toString(), child: Text(_subjectLabel(es), overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: _dirty || _saving || _reviewing ? null : (v) {
                        setState(() => _selectedExamSubjectId = v);
                        _reloadMarksOnly();
                      },
                    ),
                  ),
                if (eligible.isNotEmpty)
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey('section-$safeExamId'),
                      initialValue: safeSecId,
                      decoration: const InputDecoration(labelText: 'Section'),
                      items: eligible.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('${s['name']}', overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: _dirty || _saving || _reviewing ? null : (v) {
                        setState(() => _selectedSectionId = v);
                        if (v != null) _loadSectionRoster(v);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
        ],
        if (_rows.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusIndicatorBadge(
                level: OmegaHealthLevel.normal,
                label: 'Entered: ${_rows.where((r) => !r.isAbsent && !r.isExempt && r.score != null).length}',
              ),
              StatusIndicatorBadge(
                level: _rows.any((r) => r.isAbsent) ? OmegaHealthLevel.failed : OmegaHealthLevel.normal,
                label: 'AB: ${_rows.where((r) => r.isAbsent).length}',
              ),
              StatusIndicatorBadge(
                level: OmegaHealthLevel.maintenance,
                label: 'EX: ${_rows.where((r) => r.isExempt).length}',
              ),
              StatusIndicatorBadge(
                level: _rows.any((r) => !r.isAbsent && !r.isExempt && r.score == null) ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal,
                label: 'Pending: ${_rows.where((r) => !r.isAbsent && !r.isExempt && r.score == null).length}',
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Card(
          child: _rows.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('No students loaded for this section.'))
              : Column(
                  children: _rows
                      .map((r) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              runSpacing: 6,
                              children: [
                                Text(r.student, style: const TextStyle(fontWeight: FontWeight.w600)),
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 90,
                                      child: TextFormField(
                                        textInputAction: TextInputAction.next,
                                        key: ValueKey('${r.enrolmentId}-$_marksReloadNonce-${r.isAbsent}-${r.isExempt}'),
                                        enabled: canEdit && !_saving && !_reviewing && !r.isAbsent && !r.isExempt,
                                        initialValue: (r.isAbsent || r.isExempt) ? '' : (r.score?.toString().replaceFirst(RegExp(r'\.0$'), '') ?? ''),
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText: r.isAbsent ? 'AB' : (r.isExempt ? 'EX' : '/ $maximum'),
                                          hintText: 'Mark',
                                          isDense: true,
                                          errorText: r.invalid ? 'Invalid' : null,
                                        ),
                                        onChanged: (v) => setState(() {
                                          r.score = double.tryParse(v);
                                          r.invalid = v.trim().isNotEmpty && r.score == null;
                                          r.dirty = r.version > 0 || v.trim().isNotEmpty;
                                        }),
                                      ),
                                    ),
                                    FilterChip(
                                      tooltip: 'Absent', label: const Text('AB'),
                                      selected: r.isAbsent,
                                      onSelected: !canEdit || _saving || _reviewing ? null : (v) => setState(() {
                                        r.dirty = v || r.version > 0;
                                        r.invalid = false;
                                        r.isAbsent = v;
                                        if (v) {
                                          r.isExempt = false;
                                          r.score = null;
                                        }
                                      }),
                                    ),
                                    FilterChip(
                                      tooltip: 'Exempt', label: const Text('EX'),
                                      selected: r.isExempt,
                                      onSelected: !canEdit || _saving || _reviewing ? null : (v) => setState(() {
                                        r.dirty = v || r.version > 0;
                                        r.invalid = false;
                                        r.isExempt = v;
                                        if (v) {
                                          r.isAbsent = false;
                                          r.score = null;
                                        }
                                      }),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ))
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ModuleRecord(
                title: const Text('Question Papers', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Confidential until approved and explicitly released to students/guardians.'),
                trailing: OutlinedButton.icon(
                  onPressed: _createQuestionPaperDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New Paper'),
                ),
              ),
              if (_questionPapers.isEmpty)
                const Padding(padding: EdgeInsets.all(14), child: Text('No question papers created yet.'))
              else
                ..._questionPapers.map((qp) {
                  final approved = qp['status'] == 'Approved';
                  final released = qp['isReleasedToStudents'] == true;
                  return ModuleRecord(
                    dense: true,
                    leading: const Icon(Icons.description_outlined, color: OmegaTheme.primaryNavy),
                    title: Text('${qp['title']} (${qp['setLabel'] ?? 'Set A'})'),
                    subtitle: Text('${qp['paperCode']} • ${qp['durationMinutes']}m • ${qp['maxMarks']} marks • ${released ? 'Released' : (approved ? 'Approved (Internal)' : 'Draft')}'),
                    trailing: Wrap(
                      spacing: 6,
                      children: [
                        if (canPublish && !released)
                          OutlinedButton(
                            onPressed: () async {
                              if (!_isLive) {
                                setState(() {
                                  qp['status'] = 'Approved';
                                  qp['isReleasedToStudents'] = true;
                                });
                                return;
                              }
                              await ref.read(appSessionProvider.notifier).client!.approveQuestionPaper(
                                    qp['id'].toString(),
                                    releaseToStudents: true,
                                  );
                              await _loadAll();
                            },
                            child: Text(approved ? 'Release' : 'Approve & Release'),
                          ),
                        IconButton(
                          tooltip: 'Download Question Paper PDF',
                          onPressed: () => _downloadQuestionPaperPdf(qp['id'].toString(), qp['paperCode']?.toString() ?? 'paper'),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}
