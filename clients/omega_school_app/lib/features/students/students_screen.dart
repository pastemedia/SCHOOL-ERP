import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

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
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final res = await notifier.client!.getStudents(search: _searchCtrl.text.trim());
      if (mounted) setState(() => _students = res);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Search failed: $e');
    }
  }

  Future<void> _downloadIdCard(StudentSummary s) async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() => _statusMsg = 'CR80 ID Card PDF generated for ${s.admissionNumber} (85.60×53.98 mm, demo).');
      return;
    }
    try {
      final bytes = await notifier.client!.downloadIdCardPdf(s.id);
      final saved = await saveExportBytes(fileName: 'IDCard-${s.admissionNumber}.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'ID card failed: $e');
    }
  }

  Future<void> _confirmWithdraw(StudentSummary s) async {
    final ok = await confirmDestructiveDialog(
      context,
      title: 'Withdraw Student & Issue TC',
      message: 'Withdraw ${s.fullName} (${s.admissionNumber})? Historical enrolments are preserved.',
      confirmLabel: 'Withdraw & Issue TC',
    );
    if (!ok || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() => _statusMsg = 'Issued Transfer Certificate TC-2026-0001 (demo).');
      return;
    }
    try {
      final res = await notifier.client!.withdrawStudent(
        s.id,
        withdrawalDate: DateTime.now().toIso8601String().substring(0, 10),
        reason: 'Parent requested transfer',
      );
      await _search();
      if (mounted) setState(() => _statusMsg = 'Withdrawn. TC Number: ${res['tcNumber']}');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Withdraw failed: $e');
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
            Text('Student Register & Guardians', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            SizedBox(
              width: 280,
              child: TextField(
                controller: _searchCtrl,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Search name / ADM / script...',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
                ),
              ),
            ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _students.map((s) => ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: Text('${s.admissionNumber} • ${s.fullName}'),
                  subtitle: Text([s.localScriptName, s.meiteiMayekName].where((x) => x != null && x.isNotEmpty).join(' • ')),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      IconButton(
                        tooltip: 'CR80 ID Card PDF',
                        icon: const Icon(Icons.badge_outlined),
                        onPressed: () => _downloadIdCard(s),
                      ),
                      IconButton(
                        tooltip: 'Withdraw / TC',
                        icon: const Icon(Icons.exit_to_app, color: OmegaTheme.dangerRed),
                        onPressed: () => _confirmWithdraw(s),
                      ),
                    ],
                  ),
                )).toList(),
          ),
        ),
      ],
    );
  }
}
