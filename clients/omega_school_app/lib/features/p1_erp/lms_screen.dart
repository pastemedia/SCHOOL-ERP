import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class LmsScreen extends ConsumerStatefulWidget {
  const LmsScreen({super.key});

  @override
  ConsumerState<LmsScreen> createState() => _LmsScreenState();
}

class _LmsScreenState extends ConsumerState<LmsScreen> {
  final List<Map<String, String>> _assignments = [
    {'title': 'Algebra Homework 1', 'subject': 'Mathematics', 'due': '2026-04-20', 'max': '20', 'status': 'Open'},
    {'title': 'Meitei Mayek Reading Exercise', 'subject': 'Manipuri', 'due': '2026-04-22', 'max': '25', 'status': 'Graded (23/25)'},
  ];
  String? _statusMsg;

  @override
  Widget build(BuildContext context) {
    final canCreate = ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Homework & Assignments', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            if (canCreate)
              FilledButton.icon(
                onPressed: () => setState(() {
                  _assignments.insert(0, {'title': 'Science Lab Notes', 'subject': 'Science', 'due': '2026-04-28', 'max': '15', 'status': 'Open'});
                  _statusMsg = 'Published new homework assignment.';
                }),
                icon: const Icon(Icons.add),
                label: const Text('New Assignment'),
              ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 8),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        ..._assignments.map((a) => Card(
              child: ListTile(
                leading: const Icon(Icons.assignment_turned_in_outlined, color: OmegaTheme.primaryNavy),
                title: Text(a['title']!),
                subtitle: Text('${a['subject']} • Due: ${a['due']} • Max Score: ${a['max']}'),
                trailing: StatusIndicatorBadge(
                  level: a['status']!.startsWith('Graded') ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                  label: a['status']!,
                ),
              ),
            )),
      ],
    );
  }
}
