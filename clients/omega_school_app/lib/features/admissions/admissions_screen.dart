import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class AdmissionsScreen extends ConsumerStatefulWidget {
  const AdmissionsScreen({super.key});

  @override
  ConsumerState<AdmissionsScreen> createState() => _AdmissionsScreenState();
}

class _AdmissionsScreenState extends ConsumerState<AdmissionsScreen> {
  List<Map<String, dynamic>> _apps = [
    {'id': 'a-1', 'applicationNumber': 'APP-2026-00001', 'applicant': {'fullName': 'Tomba Meitei (Demo)', 'guardianName': 'Ibobi Meitei'}, 'status': 'Applied'},
    {'id': 'a-2', 'applicationNumber': 'APP-2026-00002', 'applicant': {'fullName': 'Ananya Das (Demo)', 'guardianName': 'Suman Das'}, 'status': 'Approved'},
  ];
  List<Map<String, dynamic>> _years = [];
  List<Map<String, dynamic>> _grades = [];
  List<Map<String, dynamic>> _sections = [];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) _apps = [];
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
      final list = await client.getApplications();
      final years = await client.getAcademicYears();
      final grades = await client.getGradeLevels();
      final sections = await client.getSections();
      if (!mounted) return;
      setState(() {
        _apps = list;
        _years = years;
        _grades = grades;
        _sections = sections;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _newWalkInDialog() async {
    final fullNameCtrl = TextEditingController();
    final localCtrl = TextEditingController();
    final dobCtrl = TextEditingController(text: '2014-05-10');
    final guardianCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    String gender = 'Female';
    String? yearId = _years.isNotEmpty ? _years.first['id'].toString() : null;
    String? gradeId = _grades.isNotEmpty ? _grades.first['id'].toString() : null;
    String? modalError;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.how_to_reg_outlined,
          title: const Text('New Walk-In Application'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (modalError != null) ...[
                    OmegaFeedbackBanner(message: modalError!, kind: OmegaFeedbackKind.error),
                    const SizedBox(height: 8),
                  ],
                  TextField(textInputAction: TextInputAction.next, controller: fullNameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline), labelText: 'Applicant Full Name *')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: localCtrl, decoration: const InputDecoration(labelText: 'Local Script Name (optional)')),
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
                      onChanged: (v) => setModal(() => yearId = v),
                    ),
                  ],
                  if (_grades.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: gradeId,
                      decoration: const InputDecoration(labelText: 'Target Grade'),
                      items: _grades.map((g) => DropdownMenuItem(value: g['id'].toString(), child: Text('${g['code']} • ${g['name']}'))).toList(),
                      onChanged: (v) => setModal(() => gradeId = v),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: guardianCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.people_outline), labelText: 'Guardian Name *')),
                  const SizedBox(height: 8),
                  TextField(textInputAction: TextInputAction.next, controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(prefixIcon: Icon(Icons.phone_outlined), labelText: 'Guardian Phone')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (fullNameCtrl.text.trim().isEmpty || guardianCtrl.text.trim().isEmpty) {
                  setModal(() => modalError = 'Please enter both Applicant Full Name and Guardian Name.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    final fullName = fullNameCtrl.text.trim();
    final localName = localCtrl.text.trim();
    final dob = dobCtrl.text.trim();
    final guardian = guardianCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    fullNameCtrl.dispose();
    localCtrl.dispose();
    dobCtrl.dispose();
    guardianCtrl.dispose();
    phoneCtrl.dispose();

    if (ok != true || fullName.isEmpty || guardian.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _apps = [
          {
            'id': 'a-${_apps.length + 1}',
            'applicationNumber': 'APP-2026-0000${_apps.length + 1}',
            'applicant': {'fullName': fullName, 'guardianName': guardian},
            'status': 'Applied',
          },
          ..._apps,
        ];
        _statusMsg = 'Walk-in application created for $fullName (demo).';
      });
      return;
    }
    if (yearId == null || gradeId == null) {
      setState(() => _statusMsg = 'Configure an academic year and grade level first.');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createApplication({
        'academicYearId': yearId,
        'targetGradeLevelId': gradeId,
        'fullName': fullName,
        'localScriptName': localName.isEmpty ? null : localName,
        'dateOfBirth': dob,
        'gender': gender,
        'guardianName': guardian,
        'guardianPhone': phone.isEmpty ? null : phone,
      });
      await _load();
      if (mounted) setState(() => _statusMsg = 'Application created for $fullName.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create failed: $e');
    }
  }

  Future<void> _openCsvPreviewSheet() async {
    final csvCtrl = TextEditingController(
      text: 'FullName,LocalScriptName,DateOfBirth,Gender,TargetGradeCode,GuardianName,GuardianPhone\n'
          'Sanathoi Singh (Demo),সনাতোই সিংহ,2014-06-12,Male,VIII,Nanao Singh,+91-90000-11111',
    );
    Map<String, dynamic>? preview;
    await showModuleDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.how_to_reg_outlined,
          title: const Text('CSV Admissions Import (Preview & Commit)'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: csvCtrl,
                    maxLines: 6,
                    decoration: const InputDecoration(labelText: 'Paste CSV rows'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      if (!_isLive) {
                        setModal(() => preview = {
                              'id': 'demo-batch',
                              'totalRows': 1,
                              'validRows': 1,
                              'duplicateRows': 0,
                              'errorRows': 0,
                            });
                        return;
                      }
                      final res = await ref.read(appSessionProvider.notifier).client!.previewCsvImport(csvCtrl.text);
                      setModal(() => preview = res);
                    },
                    icon: const Icon(Icons.preview_outlined),
                    label: const Text('Validate & Preview'),
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: 12),
                    Text('Total: ${preview!['totalRows']} • Valid: ${preview!['validRows']} • Duplicate: ${preview!['duplicateRows']} • Errors: ${preview!['errorRows']}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        if (_isLive) {
                          await ref.read(appSessionProvider.notifier).client!.commitCsvImport(preview!['id'].toString());
                          await _load();
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) setState(() => _statusMsg = 'CSV batch committed atomically.');
                      },
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Commit Valid Rows'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      ),
    );
    csvCtrl.dispose();
  }

  Future<void> _approveAndEnrol(String id, String name) async {
    final application = _apps.firstWhere((a) => a['id'] == id);
    final sections = _sections.where((s) => s['academicYearId'] == application['academicYearId'] &&
        s['gradeLevelId'] == application['targetGradeLevelId']).toList();
    if (_isLive && sections.isEmpty) {
      setState(() => _statusMsg = 'Create a section for this application’s year and grade first.');
      return;
    }
    String? selectedSectionId = sections.isNotEmpty ? sections.first['id'].toString() : null;
    final notesCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.how_to_reg_outlined,
          title: Text('Approve & Enrol — $name'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sections.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedSectionId,
                    decoration: const InputDecoration(labelText: 'Target Section'),
                    items: sections
                        .map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('Section ${s['name']} (Cap ${s['capacity'] ?? 40})')))
                        .toList(),
                    onChanged: (v) => setModal(() => selectedSectionId = v),
                  ),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: notesCtrl, decoration: const InputDecoration(labelText: 'Decision Notes (optional)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Approve & Enrol')),
          ],
        ),
      ),
    );
    final notes = notesCtrl.text.trim();
    notesCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _apps = _apps.map((a) => a['id'] == id ? {...a, 'status': 'Enrolled'} : a).toList();
        _statusMsg = 'Application approved & enrolled (demo mode).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.approveApplication(
            id,
            targetSectionId: selectedSectionId,
            notes: notes.isEmpty ? null : notes,
          );
      await _load();
      if (mounted) setState(() => _statusMsg = 'Application approved on server.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Approve failed: ${friendlyErrorMessage(e)}');
    }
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
            ModuleHeading('Admissions & CSV Staging', icon: Icons.how_to_reg_outlined, color: const Color(0xFF315FB1)),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(onPressed: _newWalkInDialog, icon: const Icon(Icons.person_add_alt_1), label: const Text('New Application')),
                OutlinedButton.icon(onPressed: _openCsvPreviewSheet, icon: const Icon(Icons.upload_file), label: const Text('CSV Import Preview')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        const OmegaStepHint(text: 'Record walk-in applicants or bulk-import a CSV, then tap Approve / Enrol to assign a class section and admission number.'),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
        ],
        const SizedBox(height: 12),
        if (_apps.isEmpty)
          OmegaEmptyState(
            icon: Icons.how_to_reg_outlined,
            title: 'No admission applications yet',
            subtitle: 'Start by adding a walk-in student inquiry or uploading a CSV file.',
            actionLabel: 'New Application',
            onAction: _newWalkInDialog,
          )
        else
          Card(
            child: Column(
              children: _apps.map((a) {
                final applicant = a['applicant'] as Map? ?? {};
                final name = applicant['fullName']?.toString() ?? 'Applicant';
                final status = a['status']?.toString() ?? 'Applied';
                final isPending = status == 'Applied' || status == '1' || status == 'Enquiry' || status == '0';
                return ModuleRecord(
                  leading: const Icon(Icons.how_to_reg_outlined, color: OmegaTheme.primaryNavy),
                  title: Text('${a['applicationNumber']} • $name'),
                  subtitle: Text('Guardian: ${applicant['guardianName'] ?? '-'} • Status: $status'),
                  trailing: isPending && ref.read(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal'])
                      ? OutlinedButton(onPressed: () => _approveAndEnrol(a['id'].toString(), name), child: const Text('Approve / Enrol'))
                      : StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: status),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }
}
