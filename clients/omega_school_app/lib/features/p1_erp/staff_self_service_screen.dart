import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class StaffSelfServiceScreen extends ConsumerStatefulWidget {
  const StaffSelfServiceScreen({super.key});

  @override
  ConsumerState<StaffSelfServiceScreen> createState() => _StaffSelfServiceScreenState();
}

class _StaffSelfServiceScreenState extends ConsumerState<StaffSelfServiceScreen> {
  static const _zeroGuid = '00000000-0000-0000-0000-000000000000';

  List<Map<String, dynamic>> _leaves = [
    {
      'id': 'lv-demo-1',
      'leaveType': 'Casual',
      'startDate': '2026-04-10',
      'endDate': '2026-04-11',
      'reason': 'Family event (demo)',
      'status': 'Approved',
    },
  ];
  List<Map<String, dynamic>> _payslips = [
    {
      'id': 'ps-demo-1',
      'runNumber': 'PAY-2026-04',
      'payPeriodCode': '2026-04',
      'employeeCodeSnapshot': 'EMP-T01',
      'basicPay': 25000,
      'totalAllowances': 2500,
      'totalDeductions': 1800,
      'netPay': 25700,
      'runStatus': 'Posted',
    },
  ];
  bool _loading = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _leaves = [];
      _payslips = [];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    setState(() => _loading = true);
    try {
      final leaves = await client.getStaffLeaves();
      final slips = await client.getMyPayslips();
      if (!mounted) return;
      setState(() {
        _leaves = leaves;
        _payslips = slips;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _leaveStatusLabel(dynamic status) {
    if (status == 0 || status == 'Pending') return 'Pending';
    if (status == 1 || status == 'Approved') return 'Approved';
    if (status == 2 || status == 'Rejected') return 'Rejected';
    return status?.toString() ?? 'Pending';
  }

  OmegaHealthLevel _leaveBadgeLevel(String status) => switch (status) {
        'Approved' => OmegaHealthLevel.normal,
        'Rejected' => OmegaHealthLevel.failed,
        _ => OmegaHealthLevel.degraded,
      };

  Future<void> _applyLeaveDialog() async {
    String leaveType = 'Casual';
    final startCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final endCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final reasonCtrl = TextEditingController();
    String? err;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.badge_outlined,
          title: const Text('Apply for Leave'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: leaveType,
                  decoration: const InputDecoration(labelText: 'Leave Type'),
                  items: ['Casual', 'Sick', 'Earned', 'Emergency']
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (v) => setModal(() => leaveType = v ?? 'Casual'),
                ),
                const SizedBox(height: 8),
                ModuleDateField(controller: startCtrl, label: 'Start Date'),
                const SizedBox(height: 8),
                ModuleDateField(controller: endCtrl, label: 'End Date'),
                const SizedBox(height: 8),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: 'Reason *', errorText: err),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (reasonCtrl.text.trim().isEmpty) {
                  setModal(() => err = 'Please provide a reason.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Submit Request'),
            ),
          ],
        ),
      ),
    );

    final start = startCtrl.text.trim();
    final end = endCtrl.text.trim();
    final reason = reasonCtrl.text.trim();
    startCtrl.dispose();
    endCtrl.dispose();
    reasonCtrl.dispose();

    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() {
        _leaves = [
          {
            'id': 'lv-demo-${_leaves.length + 1}',
            'leaveType': leaveType,
            'startDate': start,
            'endDate': end,
            'reason': reason,
            'status': 'Pending',
          },
          ..._leaves,
        ];
        _statusMsg = 'Leave request submitted (demo).';
      });
      return;
    }

    try {
      await ref.read(appSessionProvider.notifier).client!.createStaffLeave({
        'employeeId': _zeroGuid,
        'leaveType': leaveType,
        'startDate': start,
        'endDate': end,
        'reason': reason,
      });
      await _load();
      if (mounted) setState(() => _statusMsg = 'Leave request submitted for Principal approval.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Leave submission failed: $e');
    }
  }

  Future<void> _downloadPayslip(Map<String, dynamic> slip) async {
    final id = slip['id']?.toString() ?? '';
    final period = slip['payPeriodCode']?.toString() ?? 'period';
    if (!_isLive) {
      setState(() => _statusMsg = 'Payslip A5 PDF generated for $period (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadPayslipPdf(id);
      final saved = await saveExportBytes(fileName: 'Payslip-$period.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Download failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModuleTabs(
      length: 2,
      child: Padding(
        padding: moduleInsets(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('My Leave & Payslips', icon: Icons.badge_outlined, color: const Color(0xFF006F65)),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'My Leave Requests'),
                Tab(text: 'My Payslips'),
              ],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _applyLeaveDialog,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Apply Leave'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_leaves.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No leave requests yet. Link your employee record in HR if submissions fail.'),
                          ),
                        )
                      else
                        ..._leaves.map((l) {
                          final st = _leaveStatusLabel(l['status']);
                          return Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.event_note_outlined, color: OmegaTheme.primaryNavy),
                              title: Text('${l['leaveType']} • ${l['startDate']} to ${l['endDate']}'),
                              subtitle: Text('${l['reason'] ?? ''}'),
                              trailing: StatusIndicatorBadge(level: _leaveBadgeLevel(st), label: st),
                            ),
                          );
                        }),
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (_payslips.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No payslips available for your account yet.'),
                          ),
                        )
                      else
                        ..._payslips.map((p) {
                          final net = (p['netPay'] as num?) ?? 0;
                          final gross = ((p['basicPay'] as num?) ?? 0) + ((p['totalAllowances'] as num?) ?? 0);
                          final ded = (p['totalDeductions'] as num?) ?? 0;
                          return Card(
                            child: ModuleRecord(
                              leading: const Icon(Icons.receipt_long_outlined, color: OmegaTheme.secondaryTeal),
                              title: Text('Period ${p['payPeriodCode']} • Net ${formatInr(net)}'),
                              subtitle: Text('Gross ${formatInr(gross)} • Deductions ${formatInr(ded)} • ${p['runNumber'] ?? ''}'),
                              trailing: OutlinedButton.icon(
                                onPressed: () => _downloadPayslip(p),
                                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                label: const Text('A5 PDF'),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
