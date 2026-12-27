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

  void _showInspectDialog(Map<String, dynamic> template) {
    final versions = (template['versions'] as List<dynamic>?) ?? const [];
    final activeVersion = template['activeVersionNumber'];
    Map<String, dynamic>? matched;
    for (final v in versions) {
      if (v is Map<String, dynamic>) {
        if (v['versionNumber'] == activeVersion || matched == null) {
          matched = v;
        }
      }
    }
    final htmlPreview = matched?['htmlContent']?.toString() ??
        'Template source is available when connected to a live server.';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${template['name']}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Key: ${template['templateKey']}'),
                Text('Page Size: ${template['pageSize']}'),
                Text('Active Version: v${template['activeVersionNumber']}'),
                const SizedBox(height: 12),
                Text(
                  'Sanitized HTML Source Preview',
                  style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: SelectableText(
                    htmlPreview,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Documents & Print Templates', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('Server-owned versioned HTML templates rendered offline by sandboxed Chromium with Indic Noto fonts.'),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _templates.map((t) => ListTile(
                  leading: const Icon(Icons.description_outlined, color: OmegaTheme.primaryNavy),
                  title: Text('${t['name']}'),
                  subtitle: Text('Key: ${t['templateKey']} • Size: ${t['pageSize']} • v${t['activeVersionNumber']}'),
                  trailing: OutlinedButton.icon(
                    onPressed: () => _showInspectDialog(t),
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
