import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class ParentPortalScreen extends ConsumerStatefulWidget {
  const ParentPortalScreen({super.key});

  @override
  ConsumerState<ParentPortalScreen> createState() => _ParentPortalScreenState();
}

class _ParentPortalScreenState extends ConsumerState<ParentPortalScreen> {
  List<Map<String, dynamic>> _children = const [
    {
      'studentId': 'demo-c1',
      'admissionNumber': 'ADM-2026-00001',
      'fullName': 'Thoiba Singh (Demo)',
      'localScriptName': 'থোইবা সিংহ',
      'meiteiMayekName': 'ꯊꯣꯏꯕ ꯁꯤꯡꯍ',
      'className': 'Grade VIII - A',
      'attendancePercentage': 96.0,
      'attendancePresent': 24,
      'attendanceTotal': 25,
      'canViewFinance': true,
      'feeBalanceDue': 1000,
      'latestGrade': 'A2',
      'latestPercentage': 84.5,
      'latestRevisionId': 'demo-rev-1',
      'activeLibraryLoans': [
        {'title': 'Manipuri Grammar', 'dueDate': '2026-05-01'},
      ],
      'transport': {'routeName': 'Lamphel Route', 'vehicleRegistration': 'MN-01-DEMO-1'},
      'hostel': null,
    },
  ];
  int _selected = 0;
  bool _loading = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) _children = [];
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _load() async {
    if (!_isLive) return;
    setState(() => _loading = true);
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.getParentOverview();
      final list = (res['children'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _children = list;
        _selected = list.isEmpty ? 0 : _selected.clamp(0, list.length - 1);
        _statusMsg = null;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed to load portal overview: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _downloadIdCard(Map<String, dynamic> child) async {
    final sid = child['studentId']?.toString() ?? '';
    final adm = child['admissionNumber']?.toString() ?? sid;
    if (!_isLive) {
      setState(() => _statusMsg = 'CR80 ID Card PDF prepared for $adm (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadIdCardPdf(sid);
      final saved = await saveExportBytes(fileName: 'IDCard-$adm.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'ID Card download failed: $e');
    }
  }

  Future<void> _downloadReportCard(Map<String, dynamic> child) async {
    final revId = child['latestRevisionId']?.toString();
    final adm = child['admissionNumber']?.toString() ?? 'student';
    if (revId == null || revId.isEmpty) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Report Card A4 PDF prepared for $adm (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadReportCardPdf(revId);
      final saved = await saveExportBytes(fileName: 'ReportCard-$adm.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Report Card download failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _children.isNotEmpty ? _children[_selected.clamp(0, _children.length - 1)] : null;
    final canViewFinance = child?['canViewFinance'] == true;
    final feeDue = (child?['feeBalanceDue'] as num?) ?? 0;
    final loans = (child?['activeLibraryLoans'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final transport = child?['transport'] as Map<String, dynamic>?;
    final hostel = child?['hostel'] as Map<String, dynamic>?;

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
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('Parent / Student Portal', icon: Icons.family_restroom, color: const Color(0xFFAF451C)),
                const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Linked Children Only'),
              ],
            ),
            OutlinedButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text('Select a linked student to view their attendance, results and school services.'),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        if (_children.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('No verified children are linked to your portal account yet. Please ask the school office to link your account.'),
            ),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: List.generate(
              _children.length,
              (i) => ChoiceChip(
                label: Text('${_children[i]['fullName']}'),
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
                  Text(
                    '${child!['fullName']} • ${child['admissionNumber']}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  if ((child['localScriptName']?.toString().isNotEmpty ?? false) ||
                      (child['meiteiMayekName']?.toString().isNotEmpty ?? false)) ...[
                    const SizedBox(height: 2),
                    Text(
                      [child['localScriptName'], child['meiteiMayekName']]
                          .where((x) => x != null && x.toString().isNotEmpty)
                          .join(' • '),
                      style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text('Class: ${child['className'] ?? '-'}'),
                  const Divider(height: 20),
                  Wrap(
                    spacing: 24,
                    runSpacing: 12,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Attendance', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                          Text(
                            '${child['attendancePercentage'] ?? 0}%',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${child['attendancePresent'] ?? 0} / ${child['attendanceTotal'] ?? 0} sessions',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Fee Balance Due', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                          if (canViewFinance)
                            InrMoneyText(amount: feeDue, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))
                          else
                            const Text('Hidden by school policy', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Latest Published Grade', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                          Text(
                            child['latestGrade']?.toString() ?? 'Pending',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                          if (child['latestPercentage'] != null)
                            Text('${child['latestPercentage']}%', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _downloadIdCard(child),
                        icon: const Icon(Icons.badge_outlined, size: 16),
                        label: const Text('Download ID Card PDF'),
                      ),
                      if (child['latestRevisionId'] != null)
                        FilledButton.icon(
                          onPressed: () => _downloadReportCard(child),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                          label: const Text('Download Report Card PDF'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Campus Services', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ModuleRecord(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.directions_bus_outlined, color: OmegaTheme.primaryNavy),
                    title: const Text('Transport'),
                    subtitle: Text(
                      transport == null
                          ? 'No active school transport assigned.'
                          : '${transport['routeName']} • Vehicle ${transport['vehicleRegistration']}',
                    ),
                  ),
                  ModuleRecord(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.hotel_outlined, color: OmegaTheme.primaryNavy),
                    title: const Text('Hostel'),
                    subtitle: Text(
                      hostel == null
                          ? 'Day scholar (no hostel allocation).'
                          : '${hostel['buildingName']} • Room ${hostel['roomNumber']} (Bed ${hostel['bedNumber']})',
                    ),
                  ),
                  ModuleRecord(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.menu_book_outlined, color: OmegaTheme.primaryNavy),
                    title: const Text('Active Library Books'),
                    subtitle: Text(
                      loans.isEmpty
                          ? 'No books currently borrowed.'
                          : loans.map((l) => '${l['title']} (due ${l['dueDate']})').join(' • '),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
