import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/workflow_form.dart';
import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  final _searchCtrl = TextEditingController();
  List<StudentSummary> _students = const [
    StudentSummary(id: 'demo-1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)', localScriptName: 'থোইবা সিংহ', meiteiMayekName: 'ꯊꯣꯏꯕ ꯁꯤꯡꯍ'),
    StudentSummary(id: 'demo-2', admissionNumber: 'ADM-2026-00002', fullName: 'Linthoi Devi (Demo)', localScriptName: 'লিনথোই দেবী', meiteiMayekName: 'ꯂꯤꯟꯊꯣꯏ ꯗꯦꯕꯤ'),
    StudentSummary(id: 'demo-3', admissionNumber: 'ADM-2026-00003', fullName: 'Aarav Sharma (Demo)', localScriptName: 'आरव शर्मा'),
  ];
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _grades = [];
  List<Map<String, dynamic>> _sections = [];
  List<Map<String, dynamic>> _users = [];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) _students = [];
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _initLoad() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    final canManage = ref.read(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'AdmissionClerk']);
    try {
      final years = await client.getAcademicYears();
      final grades = await client.getGradeLevels();
      final sections = await client.getSections();
      List<Map<String, dynamic>> users = [];
      if (canManage) {
        try {
          users = await client.guardianAccounts();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _years = years;
          _grades = grades;
          _sections = sections;
          _users = users;
        });
      }
    } catch (_) {}
    await _search();
  }

  Future<void> _search() async {
    if (!_isLive) {
      setState(() {});
      return;
    }
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.getStudents(search: _searchCtrl.text.trim(), pageSize: 100);
      if (mounted) setState(() => _students = res);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Search failed: $e');
    }
  }

  String _sectionName(RecordMap section) {
    final year = _years.where((y) => y['id'] == section['academicYearId']).firstOrNull;
    final grade = _grades.where((g) => g['id'] == section['gradeLevelId']).firstOrNull;
    return "${year?['code']} • ${grade?['name']} • ${section['name']}";
  }

  Future<void> _promote() async {
    final client = ref.read(appSessionProvider.notifier).client;
    if (!_isLive || client == null) return;
    String from = '';
    if (!await editWorkflow(context, 'Promote students', Icons.school_outlined, [
      recordChoice('Current section', _sections, _sectionName, (v) => from = v),
    ], action: 'Load class') || !mounted) {
      return;
    }
    final source = _sections.firstWhere((s) => s['id'] == from);
    final year = _years.firstWhere((y) => y['id'] == source['academicYearId']);
    final later = _years.where((y) => y['isArchived'] != true &&
      y['startDate'].toString().compareTo(year['endDate'].toString()) > 0).map((y) => y['id']).toSet();
    final targets = _sections.where((s) => later.contains(s['academicYearId'])).toList();
    if (targets.isEmpty) {
      setState(() => _statusMsg = 'Create a section in the next academic year first.');
      return;
    }
    try {
      final roster = await client.getStudents(sectionId: from, pageSize: 100);
      if (!mounted) return;
      if (roster.isEmpty) {
        setState(() => _statusMsg = 'This section has no active students.');
        return;
      }
      final selected = <String>{};
      String to = '';
      final ok = await editWorkflow(context, 'Select students', Icons.groups_outlined, [
        Text(_sectionName(source)),
        recordChoice('Destination section', targets, _sectionName, (v) => to = v),
        FormField<int>(
          validator: (_) => selected.isEmpty ? 'Select at least one student' : null,
          builder: (state) => Column(children: [
            if (state.hasError) Text(state.errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            CheckboxListTile(title: Text('Select all (${selected.length}/${roster.length})'),
              value: selected.length == roster.length,
              onChanged: (all) {
                selected.clear();
                if (all == true) selected.addAll(roster.map((s) => s.id));
                state.didChange(selected.length);
              }),
            for (final student in roster)
              CheckboxListTile(title: Text(student.fullName), subtitle: Text(student.admissionNumber),
                value: selected.contains(student.id), onChanged: (v) {
                  if (v == true) { selected.add(student.id); } else { selected.remove(student.id); }
                  state.didChange(selected.length);
                }),
          ]),
        ),
      ], action: 'Review');
      if (!mounted || !ok) return;
      final target = targets.firstWhere((s) => s['id'] == to);
      if (!await editWorkflow(context, 'Promote ${selected.length} students?', Icons.school_outlined, [
        Text('From ${_sectionName(source)}'),
        Text('To ${_sectionName(target)}'),
        const Text('This closes current enrolments immediately and preserves their history.'),
        for (final student in roster.where((s) => selected.contains(s.id)))
          Text('${student.admissionNumber} • ${student.fullName}'),
      ], action: 'Promote') || !mounted) {
        return;
      }
      final result = await client.promoteEnrolments({
        'fromAcademicYearId': source['academicYearId'], 'fromSectionId': from,
        'toAcademicYearId': target['academicYearId'], 'toGradeLevelId': target['gradeLevelId'],
        'toSectionId': to, 'studentIds': selected.toList(),
      });
      if (mounted) setState(() => _statusMsg = "Promoted ${result['promotedCount']} students to ${_sectionName(target)}.");
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Promotion failed: $e');
    }
  }

  Future<void> _editProfile(RecordMap detail) async {
    final data = <String,dynamic>{'rowVersion':detail['rowVersion']};
    final date = TextEditingController(text:detail['dateOfBirth'].toString());
    try {
      final saved = await editWorkflow(context, 'Correct student record', Icons.edit_outlined, [
        for (final field in [('fullName','Full name'),('localScriptName','Local name'),('meiteiMayekName','Meitei Mayek'),('emergencyPhone','Emergency phone')])
          TextFormField(initialValue:detail[field.$1]?.toString(),decoration:InputDecoration(labelText:field.$2),
            validator:(v)=>field.$1=='fullName' && (v??'').trim().isEmpty?'Enter the student name':null,
            onSaved:(v)=>data[field.$1]=v?.trim()),
        ModuleDateField(controller:date,label:'Date of birth'),
        requiredValue('Reason for correction',(v)=>data['reason']=v),
      ]);
      if (!saved || !mounted) return;
      data['dateOfBirth']=date.text.trim();
      await ref.read(appSessionProvider.notifier).client!.saveOfficeRecord("students/${detail['id']}/edit", data);
      if(mounted) await _search();
    } catch(e) {
      if(mounted) setState(()=>_statusMsg='Could not correct profile: $e');
    } finally {date.dispose();}
  }

  Future<void> _addStudentDialog() async {
    final nameCtrl = TextEditingController();
    final localCtrl = TextEditingController();
    final mayekCtrl = TextEditingController();
    final dobCtrl = TextEditingController(text: '2014-05-10');
    final rollCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final guardianCtrl = TextEditingController();
    String gender = 'Female';
    String? yearId = _years.isNotEmpty ? _years.first['id'].toString() : null;
    String? gradeId = _grades.isNotEmpty ? _grades.first['id'].toString() : null;
    List<RecordMap> matching() => _sections.where((s) => s['academicYearId'] == yearId && s['gradeLevelId'] == gradeId).toList();
    String? sectionId = matching().firstOrNull?['id']?.toString();
    String? modalError;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.people_outlined,
          title: const Text('Add Student Directly'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (modalError != null) ...[
                    OmegaFeedbackBanner(message: modalError!, kind: OmegaFeedbackKind.error),
                    const SizedBox(height: 8),
                  ],
                  TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline), labelText: 'Full Name *')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: localCtrl, decoration: const InputDecoration(labelText: 'Local Script Name (Hindi / Bengali)')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: mayekCtrl, decoration: const InputDecoration(labelText: 'Meitei Mayek Name')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next,
                    controller: dobCtrl,
                    decoration: InputDecoration(
                      labelText: 'Date of Birth (YYYY-MM-DD)',
                      suffixIcon: IconButton(
                        tooltip: 'Pick date',
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                        onPressed: () async {
                          final initial = DateTime.tryParse(dobCtrl.text.trim()) ?? DateTime(2014, 5, 10);
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: initial,
                            firstDate: DateTime(1995),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            dobCtrl.text = picked.toIso8601String().substring(0, 10);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: gender,
                    decoration: const InputDecoration(labelText: 'Gender'),
                    items: ['Female', 'Male', 'Other'].map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                    onChanged: (v) => setModal(() => gender = v ?? 'Female'),
                  ),
                  if (_years.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: yearId,
                      decoration: const InputDecoration(labelText: 'Academic Year'),
                      items: _years.map((y) => DropdownMenuItem(value: y['id'].toString(), child: Text('${y['code']}'))).toList(),
                      onChanged: (v) => setModal(() { yearId = v; sectionId = matching().firstOrNull?['id']?.toString(); }),
                    ),
                  ],
                  if (_grades.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: gradeId,
                      decoration: const InputDecoration(labelText: 'Grade Level'),
                      items: _grades.map((g) => DropdownMenuItem(value: g['id'].toString(), child: Text('${g['code']} • ${g['name']}'))).toList(),
                      onChanged: (v) => setModal(() { gradeId = v; sectionId = matching().firstOrNull?['id']?.toString(); }),
                    ),
                  ],
                  if (_sections.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey('$yearId-$gradeId'),
                      initialValue: sectionId,
                      decoration: const InputDecoration(labelText: 'Section'),
                      items: matching().map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('Section ${s['name']}'))).toList(),
                      onChanged: (v) => setModal(() => sectionId = v),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: rollCtrl, decoration: const InputDecoration(labelText: 'Roll Number')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, keyboardType: TextInputType.phone, controller: phoneCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.phone_outlined), labelText: 'Emergency Phone')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: guardianCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.people_outline), labelText: 'Guardian Name (optional)')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  setModal(() => modalError = 'Please enter the student Full Name.');
                  return;
                }
                if (_isLive && sectionId == null) {
                  setModal(() => modalError = 'Choose a grade and year with an available section.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Enrol Student'),
            ),
          ],
        ),
      ),
    );
    final payload = {
      'fullName': nameCtrl.text.trim(),
      'localScriptName': localCtrl.text.trim().isEmpty ? null : localCtrl.text.trim(),
      'meiteiMayekName': mayekCtrl.text.trim().isEmpty ? null : mayekCtrl.text.trim(),
      'dateOfBirth': dobCtrl.text.trim(),
      'gender': gender,
      'academicYearId': yearId,
      'gradeLevelId': gradeId,
      'sectionId': sectionId,
      'rollNumber': rollCtrl.text.trim().isEmpty ? null : rollCtrl.text.trim(),
      'emergencyPhone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
      'guardianName': guardianCtrl.text.trim().isEmpty ? null : guardianCtrl.text.trim(),
    };
    nameCtrl.dispose();
    localCtrl.dispose();
    mayekCtrl.dispose();
    dobCtrl.dispose();
    rollCtrl.dispose();
    phoneCtrl.dispose();
    guardianCtrl.dispose();

    if (ok != true || (payload['fullName'] as String).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _students = [
          StudentSummary(
            id: 'demo-${_students.length + 1}',
            admissionNumber: 'ADM-2026-0000${_students.length + 1}',
            fullName: payload['fullName'] as String,
            localScriptName: payload['localScriptName'],
            meiteiMayekName: payload['meiteiMayekName'],
          ),
          ..._students,
        ];
        _statusMsg = 'Enrolled ${payload['fullName']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createStudent(payload);
      await _search();
      if (mounted) setState(() => _statusMsg = 'Student ${payload['fullName']} enrolled.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Enrol failed: $e');
    }
  }

  Future<void> _openStudentProfile(StudentSummary s) async {
    Map<String, dynamic> detail = {
      'fullName': s.fullName,
      'admissionNumber': s.admissionNumber,
      'status': s.status,
      'enrolments': const [],
      'guardianLinks': const [],
    };
    if (_isLive) {
      try {
        detail = await ref.read(appSessionProvider.notifier).client!.getStudentDetail(s.id);
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Load profile failed: $e');
        return;
      }
    }
    if (!mounted) return;
    final guardianNameCtrl = TextEditingController();
    final guardianPhoneCtrl = TextEditingController();
    String relationship = 'Parent';
    String? selectedUserId;
    bool canViewFinance = true, canChat = false;
    final active = (detail['enrolments'] as List<dynamic>? ?? []).cast<RecordMap>().where((e) => e['isActive'] == true).firstOrNull;
    final destinations = _sections.where((s) => s['academicYearId'] == active?['academicYearId'] && s['id'] != active?['sectionId']).toList();
    String? transferSectionId = destinations.firstOrNull?['id']?.toString();
    final links = (detail['guardianLinks'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final canManageStudents = ref.read(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'AdmissionClerk']);

    await showModuleDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.people_outlined,
          title: Text('${s.admissionNumber} • ${s.fullName}'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isLive && ref.read(appSessionProvider).hasAnyRole(['Principal','SchoolAdmin']))
                    OutlinedButton.icon(icon:const Icon(Icons.edit_outlined),label:const Text('Correct profile'),
                      onPressed:(){Navigator.pop(ctx); _editProfile(detail);}),
                  Text('Status: ${s.status} • Scripts: ${[s.localScriptName, s.meiteiMayekName].where((x) => x != null && x.isNotEmpty).join(' / ')}'),
                  if (s.emergencyPhone != null && s.emergencyPhone!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('Emergency Phone: ${s.emergencyPhone}', style: const TextStyle(fontWeight: FontWeight.w600, color: OmegaTheme.primaryNavy)),
                  ],
                  const Divider(height: 18),
                  const Text('Guardians & Emergency Contacts', style: TextStyle(fontWeight: FontWeight.w700)),
                  if (links.isEmpty) const Text('No linked guardians yet.', style: TextStyle(fontSize: 12)),
                  ...links.map((l) => ModuleRecord(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(l['guardian']?['fullName']?.toString() ?? 'Guardian'),
                        subtitle: Text('${l['relationship']} • ${l['guardian']?['phone'] ?? ''}'),
                      )),
                  if (canManageStudents) ...[
                    const SizedBox(height: 8),
                    TextField(textInputAction: TextInputAction.next, controller: guardianNameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.people_outline), labelText: 'New Guardian Name')),
                    const SizedBox(height: 6),
                    TextField(textInputAction: TextInputAction.next, keyboardType: TextInputType.phone, controller: guardianPhoneCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.phone_outlined), labelText: 'Guardian Phone')),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: relationship,
                      decoration: const InputDecoration(labelText: 'Relationship'),
                      items: ['Parent', 'Mother', 'Father', 'Guardian'].map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                      onChanged: (v) => setModal(() => relationship = v ?? 'Parent'),
                    ),
                    if (_users.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String?>(
                        isExpanded: true,
                        initialValue: selectedUserId,
                        decoration: const InputDecoration(labelText: 'Portal Login Account (optional)'),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('None (contact only)')),
                          ..._users.map((u) {
                            final roles = (u['roles'] as List<dynamic>? ?? []).map((e) => e.toString()).join(', ');
                            return DropdownMenuItem<String?>(
                              value: u['id'].toString(),
                              child: Text('${u['fullName']} • ${u['email']}${roles.isNotEmpty ? ' [$roles]' : ''}', overflow: TextOverflow.ellipsis),
                            );
                          }),
                        ],
                        onChanged: (v) => setModal(() => selectedUserId = v),
                      ),
                    ],
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Class chat including previous messages'),
                      value: canChat,
                      onChanged: (v) => setModal(() => canChat = v ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Can View Finance (Invoices & Receipts)'),
                      value: canViewFinance,
                      onChanged: (v) => setModal(() => canViewFinance = v ?? true),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final gName = guardianNameCtrl.text.trim();
                          if (gName.isEmpty) return;
                          if (_isLive) {
                            final client = ref.read(appSessionProvider.notifier).client!;
                            final g = await client.createGuardian({
                              'fullName': gName,
                              'phone': guardianPhoneCtrl.text.trim(),
                              if (selectedUserId != null) 'userId': selectedUserId,
                            });
                            await client.linkGuardian(g['id'].toString(), {
                              'studentId': s.id,
                              'relationship': relationship,
                              'isPrimary': links.isEmpty,
                              'isEmergencyContact': true,
                              'canViewAcademic': true,
                              'canViewFinance': canViewFinance, 'canChat':canChat,
                            });
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) setState(() => _statusMsg = 'Linked guardian $gName to ${s.admissionNumber}.');
                        },
                        icon: const Icon(Icons.link, size: 16),
                        label: const Text('Link Guardian'),
                      ),
                    ),
                  ],
                  if (canManageStudents && active != null && destinations.isNotEmpty) ...[
                    const Divider(height: 18),
                    const Text('Transfer Active Section', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: transferSectionId,
                      decoration: const InputDecoration(labelText: 'Target Section'),
                      items: destinations.map((sec) => DropdownMenuItem(value: sec['id'].toString(), child: Text(_sectionName(sec)))).toList(),
                      onChanged: (v) => setModal(() => transferSectionId = v),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final targetSec = destinations.firstWhere((x) => x['id'].toString() == transferSectionId, orElse: () => destinations.first);
                          if (_isLive) {
                            try {
                              await ref.read(appSessionProvider.notifier).client!.transferEnrolment(active['id'].toString(), {
                              'targetGradeLevelId': targetSec['gradeLevelId'],
                              'targetSectionId': targetSec['id'],
                              'effectiveDate': DateTime.now().toIso8601String().substring(0, 10),
                              'reason': 'Office section transfer',
                              });
                            } catch (e) {
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) setState(() => _statusMsg = 'Transfer failed: $e');
                              return;
                            }
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) setState(() => _statusMsg = 'Transferred ${s.admissionNumber} to Section ${targetSec['name']}.');
                        },
                        icon: const Icon(Icons.swap_horiz, size: 16),
                        label: const Text('Transfer Section'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(onPressed: () => _downloadIdCard(s), icon: const Icon(Icons.badge_outlined, size: 16), label: const Text('ID Card PDF')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
    guardianNameCtrl.dispose();
    guardianPhoneCtrl.dispose();
  }

  Future<void> _downloadIdCard(StudentSummary s) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'CR80 ID Card PDF generated for ${s.admissionNumber} (85.60×53.98 mm, demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadIdCardPdf(s.id);
      final saved = await saveExportBytes(fileName: 'IDCard-${s.admissionNumber}.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'ID card failed: $e');
    }
  }

  Future<void> _confirmWithdraw(StudentSummary s) async {
    final dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final reasonCtrl = TextEditingController();
    String? errText;
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.people_outlined,
          title: Text('Withdraw ${s.admissionNumber} & Issue TC'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Historical enrolments for ${s.fullName} are preserved permanently.'),
                const SizedBox(height: 10),
                ModuleDateField(controller: dateCtrl, label: 'Withdrawal Date'),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: reasonCtrl, decoration: InputDecoration(labelText: 'Reason for Withdrawal *', errorText: errText)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: OmegaTheme.dangerRed),
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) {
                  setModal(() => errText = 'Please enter a withdrawal reason.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Withdraw & Issue TC'),
            ),
          ],
        ),
      ),
    );
    final wDate = dateCtrl.text.trim();
    final wReason = reasonCtrl.text.trim();
    dateCtrl.dispose();
    reasonCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Issued Transfer Certificate TC-2026-0001 ($wReason, demo).');
      return;
    }
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.withdrawStudent(
            s.id,
            withdrawalDate: wDate,
            reason: wReason,
          );
      await _search();
      if (mounted) setState(() => _statusMsg = 'Withdrawn. TC Number: ${res['tcNumber']}');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Withdraw failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManageStudents = ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'AdmissionClerk']);
    final query = _searchCtrl.text.trim().toLowerCase();
    final matches = _isLive ? _students : _students.where((student) =>
      [student.fullName, student.admissionNumber, student.localScriptName, student.meiteiMayekName]
        .whereType<String>().join(' ').toLowerCase().contains(query));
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
            ModuleHeading('Student Register & Guardians', icon: Icons.people_outlined, color: const Color(0xFFAF451C)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: TextField(textInputAction: TextInputAction.search,
                    controller: _searchCtrl,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      labelText: 'Find a student', hintText: 'Name or admission number',
                      suffixIcon: IconButton(tooltip: 'Search students', icon: const Icon(Icons.search), onPressed: _search),
                    ),
                  ),
                ),
                if (_isLive && ref.read(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal']))
                  OutlinedButton.icon(onPressed: _promote, icon: const Icon(Icons.school_outlined), label: const Text('Promote')),
                if (canManageStudents)
                  FilledButton.icon(onPressed: _addStudentDialog, icon: const Icon(Icons.person_add), label: const Text('Add Student')),
              ],
            ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
        ],
        const SizedBox(height: 12),
        if (matches.isEmpty)
          OmegaEmptyState(
            icon: Icons.people_outline,
            title: 'No matching students found',
            subtitle: 'Try a different name or admission number, or add a new student.',
            actionLabel: canManageStudents ? 'Add Student' : null,
            onAction: canManageStudents ? _addStudentDialog : null,
          )
        else
          Card(
            child: Column(
              children: matches
                  .map((s) => ModuleRecord(
                        onTap: () => _openStudentProfile(s),
                        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                        title: Text('${s.admissionNumber} • ${s.fullName}'),
                        subtitle: Text([
                          s.localScriptName,
                          s.meiteiMayekName,
                          if (s.emergencyPhone != null && s.emergencyPhone!.isNotEmpty) 'Emergency: ${s.emergencyPhone}',
                        ].where((x) => x != null && x.isNotEmpty).join(' • ')),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'CR80 ID Card PDF',
                              icon: const Icon(Icons.badge_outlined),
                              onPressed: () => _downloadIdCard(s),
                            ),
                            if (ref.read(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal']))
                              IconButton(
                                tooltip: 'Withdraw / TC',
                                icon: const Icon(Icons.exit_to_app, color: OmegaTheme.dangerRed),
                                onPressed: () => _confirmWithdraw(s),
                              ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
      ],
    );
  }
}
