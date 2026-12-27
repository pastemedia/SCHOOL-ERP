import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class _DraftMarkRow {
  final String student;
  double? score;
  bool isAbsent;
  bool isExempt;
  _DraftMarkRow({required this.student, this.score, this.isAbsent = false, this.isExempt = false});
}

class ExamsScreen extends ConsumerStatefulWidget {
  const ExamsScreen({super.key});

  @override
  ConsumerState<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends ConsumerState<ExamsScreen> {
  final List<_DraftMarkRow> _rows = [
    _DraftMarkRow(student: 'ADM-2026-00001 • Thoiba Singh', score: 88),
    _DraftMarkRow(student: 'ADM-2026-00002 • Linthoi Devi', isAbsent: true),
    _DraftMarkRow(student: 'ADM-2026-00003 • Aarav Sharma', score: 0),
    _DraftMarkRow(student: 'ADM-2026-00004 • Chingkheinganbi Chanu', isExempt: true),
  ];
  int _revision = 1;
  bool _published = false;
  String? _statusMsg;

  Future<void> _publishResults() async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_published ? 'Publish Corrected Revision (Rev ${_revision + 1})' : 'Publish Official Results'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Published ResultRevisions are immutable. Peer rank is hidden by default.'),
            if (_published) ...[
              const SizedBox(height: 10),
              TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Audit Correction Reason')),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      if (_published) _revision++;
      _published = true;
      _statusMsg = 'Published immutable ResultRevision Rev $_revision.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final canPublish = session.hasAnyRole(['SchoolAdmin', 'Principal']);

    return ListView(
      padding: const EdgeInsets.all(20),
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
                Text('Exams & Report Cards', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const Text('Absent (AB) and Exempt (EX) are strictly distinct from numeric score 0.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                StatusIndicatorBadge(
                  level: _published ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                  label: _published ? 'Published (Rev $_revision)' : 'Draft Marks',
                ),
                if (canPublish)
                  FilledButton.icon(
                    onPressed: _publishResults,
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(_published ? 'Publish Rev ${_revision + 1}' : 'Publish Results'),
                  ),
              ],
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
            children: _rows.map((r) => Padding(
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
                              key: ValueKey('${r.student}-${r.isAbsent}-${r.isExempt}'),
                              enabled: !r.isAbsent && !r.isExempt,
                              initialValue: (r.isAbsent || r.isExempt) ? '' : (r.score?.toStringAsFixed(0) ?? ''),
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: r.isAbsent ? 'AB' : (r.isExempt ? 'EX' : '/ 100'),
                                isDense: true,
                              ),
                              onChanged: (v) => r.score = double.tryParse(v),
                            ),
                          ),
                          FilterChip(
                            label: const Text('AB'),
                            selected: r.isAbsent,
                            onSelected: (v) => setState(() {
                              r.isAbsent = v;
                              if (v) {
                                r.isExempt = false;
                                r.score = null;
                              }
                            }),
                          ),
                          FilterChip(
                            label: const Text('EX'),
                            selected: r.isExempt,
                            onSelected: (v) => setState(() {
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
                )).toList(),
          ),
        ),
      ],
    );
  }
}
