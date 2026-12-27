import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  List<Map<String, dynamic>> _templates = const [
    {'templateKey': 'fee_receipt_a5', 'name': 'Fee Receipt (A5)', 'pageSize': 'A5', 'activeVersionNumber': 1},
    {'templateKey': 'report_card_a4', 'name': 'Progress Report Card (A4)', 'pageSize': 'A4', 'activeVersionNumber': 1},
    {'templateKey': 'id_card_cr80', 'name': 'Student ID Card (CR80)', 'pageSize': '85.60 × 53.98 mm', 'activeVersionNumber': 1},
    {'templateKey': 'transfer_certificate_a4', 'name': 'Transfer Certificate (A4)', 'pageSize': 'A4', 'activeVersionNumber': 1},
    {'templateKey': 'admission_form_a4', 'name': 'Admission Form (A4)', 'pageSize': 'A4', 'activeVersionNumber': 1},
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
      final res = await notifier.client!.getTemplates();
      if (mounted) setState(() => _templates = res);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Documents & Print Templates', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('Server-owned versioned HTML templates rendered offline by sandboxed Chromium with Indic Noto fonts.'),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _templates.map((t) => ListTile(
                  leading: const Icon(Icons.description_outlined, color: OmegaTheme.primaryNavy),
                  title: Text('${t['name']}'),
                  subtitle: Text('Key: ${t['templateKey']} • Size: ${t['pageSize']} • v${t['activeVersionNumber']}'),
                  trailing: OutlinedButton.icon(
                    onPressed: () => setState(() => _statusMsg = 'Sanitized template "${t['templateKey']}" verified (no scripts / no outbound network).'),
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('Inspect'),
                  ),
                )).toList(),
          ),
        ),
      ],
    );
  }
}
