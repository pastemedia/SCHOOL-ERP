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
  String _query = '';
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
    if (!ref.read(appSessionProvider).isDemoMode) {
      _templates = [];
    }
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

    showModuleDialog<void>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.description_outlined,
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
    final matches = _templates.where((t) =>
      [t['name'], t['pageSize'], t['templateKey']].join(' ').toLowerCase().contains(_query));
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        ModuleHeading('Documents & Print Templates', icon: Icons.description_outlined, color: const Color(0xFF74419B)),
        const SizedBox(height: 6),
        const Text('Inspect the source and version of a print template.'),
        const SizedBox(height: 12),
        SearchBar(
          elevation: const WidgetStatePropertyAll(0),
          leading: const Icon(Icons.search),
          hintText: 'Find by name or paper size',
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
        ),
        const SizedBox(height: 12),
        if (matches.isEmpty)
          const Text('No matching templates. Try a paper size such as A4.')
        else Card(
          child: Column(
            children: matches.map((t) => ModuleRecord(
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
