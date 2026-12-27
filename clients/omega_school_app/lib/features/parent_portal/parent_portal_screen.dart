import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

class ParentPortalScreen extends ConsumerStatefulWidget {
  const ParentPortalScreen({super.key});

  @override
  ConsumerState<ParentPortalScreen> createState() => _ParentPortalScreenState();
}

class _ParentPortalScreenState extends ConsumerState<ParentPortalScreen> {
  final List<Map<String, String>> _linkedChildren = const [
    {'id': 'c1', 'name': 'Thoiba Singh (Demo)', 'adm': 'ADM-2026-00001', 'class': 'Class VIII-A', 'attendance': '96%', 'due': '1000', 'grade': 'A2'},
  ];
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final child = _linkedChildren[_selected];
    final due = num.tryParse(child['due'] ?? '0') ?? 0;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Parent / Student Portal', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Linked Children Only'),
          ],
        ),
        const SizedBox(height: 6),
        const Text('Strictly scoped server-side to verified guardian links — zero sibling or class roster leakage.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: List.generate(
            _linkedChildren.length,
            (i) => ChoiceChip(
              label: Text(_linkedChildren[i]['name']!),
              selected: _selected == i,
              onSelected: (_) => setState(() => _selected = i),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${child['name']} • ${child['adm']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                Text('Class: ${child['class']}'),
                const Divider(height: 20),
                Wrap(
                  spacing: 24,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Attendance', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        Text(child['attendance']!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Fee Balance Due', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        InrMoneyText(amount: due, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Latest Published Grade', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        Text(child['grade']!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
