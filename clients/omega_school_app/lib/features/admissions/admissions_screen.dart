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
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final list = await notifier.client!.getApplications();
      if (mounted) setState(() => _apps = list);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _openCsvPreviewSheet() async {
    final csvCtrl = TextEditingController(
      text: 'FullName,LocalScriptName,DateOfBirth,Gender,TargetGradeCode,GuardianName,GuardianPhone\n'
          'Sanathoi Singh (Demo),সনাতোই সিংহ,2014-06-12,Male,VIII,Nanao Singh,+91-90000-11111',
    );
    Map<String, dynamic>? preview;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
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
                      final notifier = ref.read(appSessionProvider.notifier);
                      if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
                        setModal(() => preview = {
                              'id': 'demo-batch',
                              'totalRows': 1,
                              'validRows': 1,
                              'duplicateRows': 0,
                              'errorRows': 0,
                            });
                        return;
                      }
                      final res = await notifier.client!.previewCsvImport(csvCtrl.text);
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
                        final notifier = ref.read(appSessionProvider.notifier);
                        if (!ref.read(appSessionProvider).isDemoMode && notifier.client != null) {
                          await notifier.client!.commitCsvImport(preview!['id'].toString());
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
  }

  Future<void> _approve(String id) async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _apps = _apps.map((a) => a['id'] == id ? {...a, 'status': 'Admitted'} : a).toList();
        _statusMsg = 'Application approved (demo mode).';
      });
      return;
    }
    try {
      await notifier.client!.approveApplication(id);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Application approved on server.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Approve failed: $e');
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
            Text('Admissions & CSV Staging', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            FilledButton.icon(onPressed: _openCsvPreviewSheet, icon: const Icon(Icons.upload_file), label: const Text('CSV Import Preview')),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _apps.map((a) {
              final applicant = a['applicant'] as Map? ?? {};
              final status = a['status']?.toString() ?? 'Applied';
              return ListTile(
                leading: const Icon(Icons.how_to_reg_outlined, color: OmegaTheme.primaryNavy),
                title: Text('${a['applicationNumber']} • ${applicant['fullName'] ?? 'Applicant'}'),
                subtitle: Text('Guardian: ${applicant['guardianName'] ?? '-'} • Status: $status'),
                trailing: status == 'Applied' || status == '1'
                    ? OutlinedButton(onPressed: () => _approve(a['id'].toString()), child: const Text('Approve'))
                    : StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: status),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
