import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class HrPayrollScreen extends ConsumerStatefulWidget {
  const HrPayrollScreen({super.key});

  @override
  ConsumerState<HrPayrollScreen> createState() => _HrPayrollScreenState();
}

class _HrPayrollScreenState extends ConsumerState<HrPayrollScreen> {
  final List<Map<String, dynamic>> _employees = [
    {'employeeCode': 'EMP-001', 'fullName': 'Meera Devi (Demo)', 'department': 'Mathematics', 'designation': 'Senior Teacher', 'basicMonthlySalary': 30000},
    {'employeeCode': 'EMP-002', 'fullName': 'Sanajaoba Singh (Demo)', 'department': 'Science', 'designation': 'Lab Assistant', 'basicMonthlySalary': 20000},
  ];
  final List<Map<String, dynamic>> _runs = [
    {'payPeriodCode': '2026-04', 'runNumber': 'PAYRUN-2026-0001', 'status': 'Posted', 'totalGross': 55000, 'totalDeductions': 3600, 'totalNet': 51400},
  ];
  String? _statusMsg;

  @override
  Widget build(BuildContext context) {
    final isDemo = ref.watch(appSessionProvider).isDemoMode;
    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Staff HR & Double-Entry Payroll', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: isDemo ? 'Payroll Demo' : 'GL Linked'),
              ],
            ),
            const SizedBox(height: 10),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [Tab(text: 'Staff & Leaves'), Tab(text: 'Payroll Runs & Payslips')],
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
                    children: _employees.map((e) => Card(
                          child: ListTile(
                            leading: const CircleAvatar(child: Icon(Icons.badge_outlined)),
                            title: Text('${e['employeeCode']} • ${e['fullName']}'),
                            subtitle: Text('${e['department']} • ${e['designation']}'),
                            trailing: InrMoneyText(amount: (e['basicMonthlySalary'] as num?) ?? 0),
                          ),
                        )).toList(),
                  ),
                  ListView(
                    children: _runs.map((r) => Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text('${r['runNumber']} (${r['payPeriodCode']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: '${r['status']}'),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 20,
                                  runSpacing: 8,
                                  children: [
                                    Text('Gross: ${formatInr((r['totalGross'] as num?) ?? 0)}'),
                                    Text('Deductions: ${formatInr((r['totalDeductions'] as num?) ?? 0)}'),
                                    Text('Net: ${formatInr((r['totalNet'] as num?) ?? 0)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  onPressed: () => setState(() => _statusMsg = 'A5 Payslip PDF generated via sandboxed Chromium (DR 5000 / CR 2200 + 2210).'),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                  label: const Text('Download Payslip PDF'),
                                ),
                              ],
                            ),
                          ),
                        )).toList(),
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
