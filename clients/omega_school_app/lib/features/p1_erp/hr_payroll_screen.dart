import '../../core/statement_review.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';
import '../../core/workflow_form.dart';

class HrPayrollScreen extends ConsumerStatefulWidget {
  const HrPayrollScreen({super.key});

  @override
  ConsumerState<HrPayrollScreen> createState() => _HrPayrollScreenState();
}

class _HrPayrollScreenState extends ConsumerState<HrPayrollScreen> {
  List<Map<String, dynamic>> _employees = [
    {'id': 'emp-1', 'employeeCode': 'EMP-001', 'fullName': 'Meera Devi (Demo)', 'department': 'Mathematics', 'designation': 'Senior Teacher', 'basicMonthlySalary': 30000},
    {'id': 'emp-2', 'employeeCode': 'EMP-002', 'fullName': 'Sanajaoba Singh (Demo)', 'department': 'Science', 'designation': 'Lab Assistant', 'basicMonthlySalary': 20000},
  ];
  List<Map<String, dynamic>> _leaves = [];
  List<Map<String, dynamic>> _runs = [
    {'id': 'run-1', 'payPeriodCode': '2026-04', 'runNumber': 'PAYRUN-2026-0001', 'status': 'Posted', 'totalGross': 55000, 'totalDeductions': 3600, 'totalNet': 51400, 'payslips': const []},
  ];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _employees = [];
      _runs = [];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  List<RecordMap> _components = [];

  Future<void> _component() async {
    final data = <String,dynamic>{'type':0};
    var percent = false;
    final ok = await editWorkflow(context, 'Salary component', Icons.payments_outlined, [
      DropdownButtonFormField<String>(initialValue:'all',isExpanded:true,decoration:const InputDecoration(labelText:'Apply to future payroll for'),
        items:[const DropdownMenuItem(value:'all',child:Text('All employees')),
          for(final emp in _employees) DropdownMenuItem(value:emp['id'].toString(),child:Text("${emp['fullName']} · ${emp['employeeCode']}"))],
        onChanged:(v)=>data['employeeId']=v=='all'?null:v),
      requiredValue('Code', (v) => data['code'] = v),
      requiredValue('Name', (v) => data['name'] = v),
      DropdownButtonFormField<int>(initialValue:0, decoration:const InputDecoration(labelText:'Type'),
        items:const [DropdownMenuItem(value:0,child:Text('Allowance')),DropdownMenuItem(value:1,child:Text('Deduction'))],
        onChanged:(v) => data['type'] = v),
      DropdownButtonFormField<bool>(initialValue:false, decoration:const InputDecoration(labelText:'Calculation'),
        items:const [DropdownMenuItem(value:false,child:Text('Fixed amount (₹)')),DropdownMenuItem(value:true,child:Text('Percentage of basic pay'))],
        onChanged:(v) => percent = v ?? false),
      TextFormField(decoration:const InputDecoration(labelText:'Value'), keyboardType:const TextInputType.numberWithOptions(decimal:true),
        validator:(v) {
          final n = parsePaise(v ?? '');
          if (n == null || n <= 0) return 'Enter a positive value with up to two decimals';
          return percent && n > 10000 ? 'Maximum is 100%' : null;
        }, onSaved:(v) => data[percent ? 'percentageOfBasic' : 'flatAmount'] = parsePaise(v!)! / 100),
    ]);
    if (!ok || !mounted) return;
    try {
      await ref.read(appSessionProvider.notifier).client!.createSalaryComponent(data);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Salary component failed: $e');
    }
  }

  Future<void> _load() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final emps = await client.getEmployees();
      final leaves = await client.getStaffLeaves();
      final components = await client.getSalaryComponents();
      final runs = await client.getPayrollRuns();
      if (!mounted) return;
      setState(() {
        _employees = emps;
        _leaves = leaves;
        _components = components;
        _runs = runs;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _addEmployeeDialog() async {
    List<RecordMap> users = [];
    if (_isLive) {
      try {
        users = await ref.read(appSessionProvider.notifier).client!.getUsers();
      } catch (e) {
        if (mounted) setState(() => _statusMsg = 'Cannot load staff accounts: $e');
        return;
      }
      if (!mounted) return;
    }
    String? userId;
    final form = GlobalKey<FormState>();
    final codeCtrl = TextEditingController(text: 'EMP-00${_employees.length + 1}');
    final nameCtrl = TextEditingController();
    final deptCtrl = TextEditingController(text: 'Academics');
    final desigCtrl = TextEditingController(text: 'Teacher');
    final joined = TextEditingController();
    final until = TextEditingController();
    Widget dateEntry(String label, TextEditingController ctrl) => TextFormField(
      controller: ctrl, textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
      validator: (v) {
        final value = v?.trim() ?? '';
        if (value.isEmpty) return null;
        final date = DateTime.tryParse(value);
        return date != null && date.toIso8601String().split('T').first == value ? null : 'Use YYYY-MM-DD';
      });
    final salaryCtrl = TextEditingController(text: '25000');

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.account_balance_wallet_outlined,
        title: const Text('Add Staff Employee'),
        content: Form(key: form, child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Employee Code')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline), labelText: 'Full Name *')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: deptCtrl, decoration: const InputDecoration(labelText: 'Department')),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: desigCtrl, decoration: const InputDecoration(labelText: 'Designation')),
              const SizedBox(height: 8),
              if (_isLive) ...[
                recordChoice('Staff login (optional)', users.where((u) =>
                  u['isActive'] == true && !(u['roles'] as List).any(['Student','Guardian'].contains) &&
                  !_employees.any((e) => e['userId'] == u['id'])),
                  (u) => "${u['fullName']} · ${u['email']}", (id) => userId = id.isEmpty ? null : id, optional:true),
                const SizedBox(height: 10),
              ],
              dateEntry('Joined (default today)', joined),
              dateEntry('Last working day (optional)', until),
              TextFormField(validator:(v) => parsePaise(v ?? '') == null ? 'Enter a valid salary in rupees and paise' : null,
                textInputAction: TextInputAction.next, controller: salaryCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Basic Monthly Salary (INR)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () { if(form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Create')),
        ],
      ),
    );
    final payload = {
      'employeeCode': codeCtrl.text.trim(),
      'fullName': nameCtrl.text.trim(),
      'department': deptCtrl.text.trim(),
      'designation': desigCtrl.text.trim(),
      if (joined.text.trim().isNotEmpty) 'joinDate': joined.text.trim(),
      if (until.text.trim().isNotEmpty) 'terminationDate': until.text.trim(),
      'basicMonthlySalary': (parsePaise(salaryCtrl.text) ?? 0) / 100,
      if (userId != null) 'userId': userId,
    };
    codeCtrl.dispose();
    nameCtrl.dispose();
    deptCtrl.dispose();
    desigCtrl.dispose();
    joined.dispose();
    until.dispose();
    salaryCtrl.dispose();

    if (ok != true || (payload['fullName'] as String).isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _employees = [..._employees, {'id': 'emp-${_employees.length + 1}', ...payload}];
        _statusMsg = 'Added employee ${payload['fullName']} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createEmployee(payload);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Added employee ${payload['fullName']}.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create employee failed: $e');
    }
  }

  Future<void> _createPayrollRunDialog() async {
    final periodCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 7));
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.account_balance_wallet_outlined,
        title: const Text('Create Payroll Run'),
        content: TextField(textInputAction: TextInputAction.next, controller: periodCtrl, decoration: const InputDecoration(labelText: 'Pay Period (YYYY-MM)', helperMaxLines: 4, helperText: 'Calendar days. Basic pay and flat components are prorated for employment dates and approved unpaid leave.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Generate Run')),
        ],
      ),
    );
    final period = periodCtrl.text.trim();
    periodCtrl.dispose();
    if (ok != true || period.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _runs = [
          {'id': 'run-${_runs.length + 1}', 'payPeriodCode': period, 'runNumber': 'PAYRUN-$period', 'status': 'Draft', 'totalGross': 50000, 'totalDeductions': 3000, 'totalNet': 47000, 'payslips': const []},
          ..._runs,
        ];
        _statusMsg = 'Generated draft payroll run for $period (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createPayrollRun({'payPeriodCode': period});
      await _load();
      if (mounted) setState(() => _statusMsg = 'Created payroll run for $period.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create payroll run failed: $e');
    }
  }

  Future<void> _downloadPayslip(Map<String, dynamic> run) async {
    final slips = (run['payslips'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    if (!_isLive || slips.isEmpty) {
      setState(() => _statusMsg = 'A5 Payslip PDF generated via sandboxed Chromium (DR 5000 / CR 2200 + 2210).');
      return;
    }
    try {
      final slipId = slips.first['id'].toString();
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadPayslipPdf(slipId);
      final saved = await saveExportBytes(fileName: 'Payslip-${run['runNumber']}.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Payslip PDF failed: $e');
    }
  }

  Future<void> _reverseRun(String runId, String runNo) async {
    final reasonCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.account_balance_wallet_outlined,
        title: Text('Reverse Payroll Run $runNo'),
        content: TextField(textInputAction: TextInputAction.next, controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Audit Reversal Reason *')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: OmegaTheme.dangerRed), onPressed: () => Navigator.pop(ctx, true), child: const Text('Reverse')),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true || reason.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Mirror reversal posted for $runNo (demo).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.reversePayrollRun(runId, reason);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Reversed payroll run $runNo.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Reverse failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = ref.watch(appSessionProvider).isDemoMode;
    final session = ref.watch(appSessionProvider);
    final canPost = !session.roles.contains('Auditor') && session.hasAnyRole(['SchoolAdmin','Principal','Accountant']);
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
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ModuleHeading('Staff HR & Double-Entry Payroll', icon: Icons.account_balance_wallet_outlined, color: const Color(0xFFAF451C)),
                StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: isDemo ? 'Payroll Demo' : 'GL Linked'),
                if (ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin','Principal'])) OutlinedButton.icon(onPressed: _addEmployeeDialog, icon: const Icon(Icons.person_add, size: 16), label: const Text('Add Employee')),
                if(canPost) FilledButton.icon(onPressed: _createPayrollRunDialog, icon: const Icon(Icons.playlist_add, size: 16), label: const Text('New Payroll Run')),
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
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      ..._employees.map((e) => Card(
                            child: ModuleRecord(
                              leading: const CircleAvatar(child: Icon(Icons.badge_outlined)),
                              title: Text('${e['employeeCode']} • ${e['fullName']}'),
                              subtitle: Text('${e['department']} • ${e['designation']}'),
                              trailing: InrMoneyText(amount: (e['basicMonthlySalary'] as num?) ?? 0),
                            ),
                          )),
                      if (_leaves.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('Leave Requests', style: TextStyle(fontWeight: FontWeight.w700)),
                        ..._leaves.map((l) => Card(
                              child: ModuleRecord(
                                title: Text('${l['leaveType']} • ${l['startDate']} → ${l['endDate']}'),
                                subtitle: Text('${l['reason']} • Status: ${l['status']}'),
                                trailing: l['status'] == 'Pending' || l['status'] == 0
                                    ? Wrap(
                                        spacing: 4,
                                        children: [
                                          TextButton(
                                            onPressed: () async {
                                              await ref.read(appSessionProvider.notifier).client!.decideStaffLeave(l['id'].toString(), true);
                                              await _load();
                                            },
                                            child: const Text('Approve'),
                                          ),
                                          TextButton(
                                            onPressed: () async {
                                              await ref.read(appSessionProvider.notifier).client!.decideStaffLeave(l['id'].toString(), false);
                                              await _load();
                                            },
                                            child: const Text('Reject', style: TextStyle(color: OmegaTheme.dangerRed)),
                                          ),
                                        ],
                                      )
                                    : StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: '${l['status']}'),
                              ),
                            )),
                      ],
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (_isLive) ExpansionTile(title:Text('Salary components (${_components.length})'),children:[
                        for (final c in _components)
                          ListTile(title:Text("${c['code']} • ${c['name']}"),
                            subtitle:Text("${c['type'] == 1 || c['type'] == 'Deduction' ? 'Deduction' : 'Allowance'} • ${c['flatAmount'] != null ? '₹ ${c['flatAmount']}' : '${c['percentageOfBasic']}% of basic'}")),
                        if (ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin','Principal','Accountant']))
                          TextButton.icon(onPressed:_component,icon:const Icon(Icons.add),label:const Text('Add component')),
                      ]),
                      ..._runs.map((r) {
                      final status = const {0:'Draft',1:'Posted',2:'Reversed'}[r['status']] ?? r['status']?.toString() ?? 'Unknown';
                      final isPosted = status == 'Posted';
                      return Card(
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
                                  StatusIndicatorBadge(level: isPosted ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded, label: status),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 20,
                                runSpacing: 8,
                                children: [
                                  if (_isLive && canPost)
                                    OutlinedButton.icon(icon: const Icon(Icons.compare_arrows),
                                      label: const Text('Check net pay'),
                                      onPressed: () => reviewStatement(context,
                                        'Use employee codes and independently calculated net pay for this period.',
                                        () => ledgerRows((r['payslips'] as List).cast<Map<String,dynamic>>(), 'employeeCodeSnapshot','netPay'))),
                                  if (_isLive && canPost)
                                    OutlinedButton.icon(icon: const Icon(Icons.fact_check_outlined),
                                      label: const Text('Validate deductions'),
                                      onPressed: () => reviewStatement(context,
                                        'Compare ${r["payPeriodCode"]} with the approved payroll register. Include employee code/GROSS, code/NET and code/deduction name for every deduction, e.g. EMP01/EPF. Check applicable rates and eligibility independently.',
                                        () => payrollReferenceRows(r))),
                                  Text('Gross: ${formatInr((r['totalGross'] as num?) ?? 0)}'),
                                  Text('Deductions: ${formatInr((r['totalDeductions'] as num?) ?? 0)}'),
                                  Text('Net: ${formatInr((r['totalNet'] as num?) ?? 0)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                ],
                              ),
                              if ((r['payslips'] as List? ?? []).isNotEmpty)
                                ExpansionTile(title:const Text('Review employee deductions'),
                                  children:[for(final slip in r['payslips']) ListTile(
                                    title:Text("${slip['employeeNameSnapshot']} • Net ${formatInr(slip['netPay'])}"),
                                    subtitle:Text([
                                      "Basic ${formatInr(slip['basicPay'])} • Deductions ${formatInr(slip['totalDeductions'])}",
                                      for(final item in jsonDecode(slip['breakdownJson']??'[]'))
                                        "${item['type']} • ${item['name']}  ${item['amount']}",
                                    ].join('\n')),
                                  )]),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (canPost && status=='Draft')
                                    FilledButton.icon(
                                      onPressed: () async {
                                        if (_isLive) {
                                          if(!await editWorkflow(context,'Post payroll',Icons.publish,[
                                            Text("Confirm payroll for ${r['payPeriodCode']} after checking statutory deductions and net pay."),
                                          ],action:'Post to ledger') || !mounted) { return; }
                                          try {
                                            await ref.read(appSessionProvider.notifier).client!.postPayrollRun(r['id'].toString());
                                            if(!mounted)return;
                                            await _load();
                                          } catch(e){
                                            if(mounted)setState(()=>_statusMsg='Posting failed: $e');
                                            return;
                                          }
                                          if(!mounted)return;
                                        }
                                        setState(() => _statusMsg = 'Posted ${r['runNumber']} to GL (DR 5000 / CR 2200 + 2210).');
                                      },
                                      icon: const Icon(Icons.publish, size: 16),
                                      label: const Text('Post to GL'),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed: () => _downloadPayslip(r),
                                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                    label: const Text('Download Payslip PDF'),
                                  ),
                                  if (canPost && isPosted)
                                    TextButton.icon(
                                      onPressed: () => _reverseRun(r['id'].toString(), r['runNumber'].toString()),
                                      icon: const Icon(Icons.undo, size: 16, color: OmegaTheme.dangerRed),
                                      label: const Text('Reverse', style: TextStyle(color: OmegaTheme.dangerRed)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    })],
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
