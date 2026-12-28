import '../../core/statement_review.dart';
import 'dart:convert';
import 'package:uuid/uuid.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/workflow_form.dart';
import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key});

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> {
  final _amountCtrl = TextEditingController(text: '3000');
  final _refCtrl = TextEditingController();

  List<StudentSummary> _students = const [
    StudentSummary(id: 'demo-1', admissionNumber: 'ADM-2026-00001', fullName: 'Thoiba Singh (Demo)'),
  ];
  String? _selectedStudentId = 'demo-1';

  List<InvoiceSummary> _invoices = const [
    InvoiceSummary(
      id: 'inv-demo-1',
      studentId: 'demo-1',
      invoiceNumber: 'INV-2026-00001',
      billingPeriod: '2026-04',
      totalAmount: 3300,
      concessionAmount: 300,
      paidAmount: 0,
      balanceAmount: 3000,
      status: 'Issued',
    ),
  ];
  String? _selectedInvoiceId = 'inv-demo-1';

  String _method = 'Cash';
  String? _lastPaymentId;
  String? _lastReceiptId;
  String? _lastReceiptNo;
  String? _statusMsg;

  List<Map<String, dynamic>> _trialBalanceRows = const [
    {'code': '1000', 'name': 'Cash on Hand', 'type': 'Asset', 'debit': 1500.0, 'credit': 0.0},
    {'code': '1100', 'name': 'Fee Receivables', 'type': 'Asset', 'debit': 10000.0, 'credit': 1500.0},
    {'code': '4000', 'name': 'Tuition & Fee Income', 'type': 'Income', 'debit': 0.0, 'credit': 10000.0},
  ];
  RecordMap? _statements;
  bool? _isBalanced = true;

  List<Map<String, dynamic>> _feeHeads = const [
    {'id': 'fh-1', 'code': 'TUI', 'name': 'Tuition Fee'},
    {'id': 'fh-2', 'code': 'TRN', 'name': 'Transport Fee'},
  ];
  List<Map<String, dynamic>> _feePlans = [];
  List<Map<String, dynamic>> _academicYears = [];
  List<Map<String, dynamic>> _concessions = [];
  List<Map<String, dynamic>> _cashSessions = [];
  List<Map<String, dynamic>> _fiscalPeriods = [];
  List<Map<String, dynamic>> _onlineOrders = [];
  List<Map<String, dynamic>> _receipts = const [
    {'id': 'rcp-demo-1', 'receiptNumber': 'RCP-2026-00001', 'amount': 1500, 'method': 'UPI', 'issuedAtUtc': '2026-04-05', 'isVoided': false},
  ];

  static const _methodToInt = {'Cash': 0, 'UPI': 1, 'BankTransfer': 2};

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _isBalanced = null;
      _students = [];
      _invoices = [];
      _trialBalanceRows = [];
      _feeHeads = [];
      _receipts = [];
      _selectedStudentId = null;
      _selectedInvoiceId = null;
      _amountCtrl.clear();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  bool _isParentOrStudent(AppSessionState session) =>
      session.hasAnyRole(['Guardian', 'Student']) &&
      !session.hasAnyRole(['SchoolAdmin', 'Principal', 'Accountant', 'Cashier', 'Auditor']);

  List<RecordMap> _refunds = [];

  final _checking = <String>{};
  Future<void> _checkPayment(String id) async {
    if (_checking.contains(id)) return;
    setState(() => _checking.add(id));
    String message;
    try {
      final result = await ref.read(appSessionProvider.notifier).client!.verifyProviderPayment(id);
      message = "${result['mode']} • ${result['matches'] == true ? 'Payment and refunds match' : 'Mismatch. Review Razorpay and the ledger.'} • ${result['checkedAtUtc']}";
    } catch (_) {
      message = 'Verification unavailable. Check school payment settings and connectivity.';
    }
    if (!mounted) return;
    setState(() => _checking.remove(id));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
  }

  Future<void> _refund(RecordMap order, {bool confirm = false}) async {
    var reason = '';
    final available = parsePaise((order['refundableAmount'] ?? order['amount']).toString()) ?? 0;
    var amount = available;
    final ok = await editWorkflow(context, confirm ? 'Confirm refund' : 'Request refund', Icons.undo, [
      Text("${order['orderNumber']} • ₹${order['amount']} • ${order['providerPaymentId']}"),
      if (!confirm) TextFormField(
        initialValue: (available/100).toStringAsFixed(2),
        decoration: const InputDecoration(labelText:'Refund amount (INR)'),
        keyboardType: const TextInputType.numberWithOptions(decimal:true),
        validator:(v) {
          final n = parsePaise(v ?? '') ?? 0;
          return n <= 0 || n > available ? 'Enter up to ₹${(available/100).toStringAsFixed(2)}' : null;
        },
        onSaved:(v) => amount = parsePaise(v!)!),
      if (confirm) Text("Request reason: ${order['reason']}"),
      Text(confirm ? 'Verify the provider has returned the money. Posting restores the invoice balance by this amount. Only a full reversal voids the receipt. No funds are sent.' :
          'Submit this exact amount through the provider after this request. Razorpay requires a signed processed event before independent review.'),
      requiredValue(confirm ? 'Provider refund reference' : 'Reason', (v) => reason = v),
    ], action: confirm ? 'Post refund' : 'Request');
    if (!ok || !mounted) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      if (confirm) {
        await client.confirmRefund(order['id'], reason);
      } else {
        await client.requestRefund({'paymentId':order['paymentId'],'amount':amount/100,'reason':reason});
      }
      if (mounted) await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Refund failed: $e');
    }
  }

  Future<void> _requestConcession() async {
    final student = _students.where((s) => s.id == _selectedStudentId).firstOrNull;
    if (student == null) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final detail = await client.getStudentDetail(student.id);
      final active = (detail['enrolments'] as List? ?? []).cast<RecordMap>().where((e) => e['isActive'] == true).singleOrNull;
      if (!mounted) return;
      if (active == null) {
        setState(() => _statusMsg = 'Check the active enrolment before requesting a concession.');
        return;
      }
      final data = <String,dynamic>{'studentId':student.id, 'enrolmentId':active['id']};
      var percent = false;
      final ok = await editWorkflow(context, 'Request concession', Icons.discount_outlined, [
        Text('${student.fullName} • ${student.admissionNumber}'),
        recordChoice('Fee head', _feeHeads.where((h) => h['isActive'] != false), (h) => h['name'].toString(), (v) => data['feeHeadId'] = v),
        DropdownButtonFormField<bool>(initialValue:false, decoration:const InputDecoration(labelText:'Calculation'),
          items:const [DropdownMenuItem(value:false,child:Text('Fixed amount (₹)')),DropdownMenuItem(value:true,child:Text('Percentage (%)'))],
          onChanged:(v) => percent = v ?? false),
        TextFormField(decoration:const InputDecoration(labelText:'Value'), keyboardType:const TextInputType.numberWithOptions(decimal:true),
          validator:(v) {
            final n = parsePaise(v ?? '');
            if (n == null || n <= 0) return 'Enter a positive value with up to two decimals';
            return percent && n > 10000 ? 'Maximum is 100%' : null;
          }, onSaved:(v) => data[percent ? 'percentage' : 'flatAmount'] = parsePaise(v!)! / 100),
        requiredValue('Reason', (v) => data['reason'] = v),
        const Text('Another authorised user must approve this request.'),
      ]);
      if (!ok) return;
      await client.requestConcession(data);
      if (mounted) await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Concession request failed: $e');
    }
  }

  int _invoiceRequest = 0;
  bool _collecting = false;
  final _paymentKeys = <String,String>{};

  Future<void> _loadAll() async {
    final request = ++_invoiceRequest;
    if (!_isLive) return;
    setState(() {
      _isBalanced = null;
      _trialBalanceRows = [];
    });
    final session = ref.read(appSessionProvider);
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final students = await client.getStudents(pageSize: 100);
      final selectedSt = students.any((s) => s.id == _selectedStudentId)
          ? _selectedStudentId
          : (students.isNotEmpty ? students.first.id : null);

      if (_isParentOrStudent(session)) {
        List<InvoiceSummary> invs = [];
        List<Map<String, dynamic>> receipts = [];
        String? policyMsg;
        if (selectedSt != null) {
          try {
            invs = await client.getInvoices(studentId: selectedSt);
            receipts = await client.getStudentReceipts(selectedSt);
          } catch (_) {
            policyMsg = 'Fee details are restricted for this linked child by school policy.';
          }
        }
        if (!mounted || request != _invoiceRequest) return;
        setState(() {
          _students = students;
          _selectedStudentId = selectedSt;
          _invoices = invs;
          _receipts = receipts;
          _selectedInvoiceId = invs.isNotEmpty ? invs.first.id : null;
          _statusMsg = policyMsg;
        });
        return;
      }

      final (heads, plans, years, concessions, refunds, cashSessions, periods) = await (
        client.getFeeHeads(), client.getFeePlans(), client.getAcademicYears(), client.getConcessions(),
        client.getRefunds(), client.getCashSessions(), client.getFiscalPeriods(),
      ).wait;
      List<Map<String, dynamic>> orders = [];
      try {
        orders = await client.getOnlinePaymentOrders();
      } catch (_) {}
      Map<String, dynamic> tb = const {};
      try {
        if (session.hasAnyRole(['Principal', 'SchoolAdmin', 'Accountant', 'Auditor'])) {
          tb = await client.getTrialBalance();
        }
      } catch (_) {
        // Only a successful server response can verify the ledger.
        tb = const {};
      }
      List<InvoiceSummary> invs = [];
      if (selectedSt != null) {
        invs = await client.getInvoices(studentId: selectedSt);
      }
      final openInv = invs.where((i) => i.balanceAmount > 0).firstOrNull ?? (invs.isNotEmpty ? invs.first : null);
      if (!mounted || request != _invoiceRequest) return;
      setState(() {
        _students = students;
        _selectedStudentId = selectedSt;
        _invoices = invs;
        _selectedInvoiceId = openInv?.id;
        _amountCtrl.text = openInv?.balanceAmount.toStringAsFixed(2) ?? '';
        _feeHeads = heads;
        _feePlans = plans;
        _academicYears = years;
        _refunds = refunds;
        _concessions = concessions;
        _cashSessions = cashSessions;
        _fiscalPeriods = periods;
        _onlineOrders = orders;
        _trialBalanceRows = (tb['accounts'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
        _statements = tb['statements'] as RecordMap?;
        _isBalanced = tb['isBalanced'] as bool?;
      });
    } catch (e) {
      if (mounted && request == _invoiceRequest) setState(() => _statusMsg = 'Load failed: $e');
    }
  }

  Future<void> _loadStudentInvoices(String studentId) async {
    if (!_isLive) {
      setState(() => _selectedStudentId = studentId);
      return;
    }
    if (_collecting) return;
    final request = ++_invoiceRequest;
    setState(() {
      _selectedStudentId = studentId;
      _selectedInvoiceId = null;
      _invoices = const [];
      _receipts = const [];
      _lastPaymentId = _lastReceiptId = _lastReceiptNo = null;
      _amountCtrl.clear();
      _refCtrl.clear();
      _statusMsg = null;
    });
    final isParent = _isParentOrStudent(ref.read(appSessionProvider));
    try {
      final client = ref.read(appSessionProvider.notifier).client!;
      final invs = await client.getInvoices(studentId: studentId);
      final receipts = isParent ? await client.getStudentReceipts(studentId) : _receipts;
      final openInv = invs.where((i) => i.balanceAmount > 0).firstOrNull ?? (invs.isNotEmpty ? invs.first : null);
      if (!mounted || request != _invoiceRequest) return;
      setState(() {
        _selectedStudentId = studentId;
        _invoices = invs;
        if (isParent) _receipts = receipts;
        _selectedInvoiceId = openInv?.id;
        _amountCtrl.text = openInv != null ? openInv.balanceAmount.toStringAsFixed(2) : '0';
        _statusMsg = null;
      });
    } catch (e) {
      if (mounted && request == _invoiceRequest) {
        setState(() {
          _selectedStudentId = studentId;
          _invoices = const [];
          if (isParent) _receipts = const [];
          _statusMsg = isParent ? 'Fee details are restricted for this linked child.' : 'Failed to load invoices: $e';
        });
      }
    }
  }

  Future<void> _downloadReceiptById(String receiptId, String receiptNo) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'Receipt $receiptNo PDF prepared (demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadReceiptPdf(receiptId);
      final saved = await saveExportBytes(fileName: '$receiptNo.pdf', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Receipt download failed: $e');
    }
  }

  Future<void> _collectPayment() async {
    if (_collecting) return;
    setState(() => _collecting = true);
    try {
      await _confirmPayment();
    } finally {
      if (mounted) setState(() => _collecting = false);
    }
  }

  Future<void> _confirmPayment() async {
    final request = _invoiceRequest;
    final session = ref.read(appSessionProvider);
    if (session.isOffline) {
      setState(() => _statusMsg = 'Blocked: Official fee receipts require a live server connection.');
      return;
    }
    final paise = parsePaise(_amountCtrl.text);
    if (paise == null || paise < 1) {
      setState(() => _statusMsg = 'Enter positive rupees with up to two decimal places.');
      return;
    }
    final amount = paise / 100;
    final activeInv = _invoices.where((i) => i.id == _selectedInvoiceId).firstOrNull;
    if (activeInv != null && amount > activeInv.balanceAmount) {
      setState(() => _statusMsg =
          'Amount (${formatInr(amount)}) is more than the open balance (${formatInr(activeInv.balanceAmount)}). Tap "Exact Balance" to fix.');
      return;
    }
    if (_isLive && (_selectedStudentId == null || activeInv == null || activeInv.balanceAmount <= 0 || (activeInv.studentId != null && activeInv.studentId != _selectedStudentId))) {
      setState(() => _statusMsg = 'Select a student with an open invoice first.');
      return;
    }
    final activeStudent = _students.where((s) => s.id == _selectedStudentId).firstOrNull;
    final confirmed = await confirmActionDialog(
      context,
      title: 'Confirm Fee Payment',
      message: 'Please double-check these details before issuing an official numbered receipt:',
      details: [
        'Student: ${activeStudent?.fullName ?? '-'}',
        'Invoice: ${activeInv?.invoiceNumber ?? '-'}',
        'Amount: ${formatInr(amount)}',
        'Mode: ${_method == 'BankTransfer' ? 'Bank Transfer' : _method}',
      ],
      confirmLabel: 'Confirm & Issue Receipt',
    );
    if (!confirmed || !mounted) return;

    if (!_isLive) {
      setState(() {
        _lastPaymentId = 'demo-pay';
        _lastReceiptId = 'demo-rcp';
        _lastReceiptNo = 'RCP-2026-00001';
        _statusMsg = 'Collected ${formatInr(amount)} via $_method. Receipt: $_lastReceiptNo (demo).';
      });
      return;
    }
    if (request != _invoiceRequest || activeInv?.id != _selectedInvoiceId || activeStudent?.id != _selectedStudentId) {
      setState(() => _statusMsg = 'The selected invoice changed. Check the amount and confirm again.');
      return;
    }
    final openSessionId = _cashSessions.where((c) => c['closedAtUtc'] == null &&
      c['status'] == 'Open' && c['cashierUserId'] == session.userId).firstOrNull?['id']?.toString();
    final method = _method;
    try {
      final body = <String,dynamic>{
        'studentId': _selectedStudentId,
        'method': _methodToInt[_method] ?? 0,
        'amount': amount,
        'externalReference': _refCtrl.text.trim().isEmpty ? null : _refCtrl.text.trim(),
        'cashSessionId': openSessionId,
        'allocations': [
          {'invoiceId': _selectedInvoiceId, 'amount': amount},
        ],
      };
      final fingerprint = jsonEncode(body);
      final key = _paymentKeys.putIfAbsent(fingerprint, () => const Uuid().v4());
      final res = await ref.read(appSessionProvider.notifier).client!.recordPayment(body,idempotencyKey:key);
      _paymentKeys.remove(fingerprint);
      if (!mounted) return;
      _selectedInvoiceId = null;
      _invoices = const [];
      _amountCtrl.clear();
      _refCtrl.clear();
      setState(() {
        _lastPaymentId = res['paymentId']?.toString();
        _lastReceiptId = res['receiptId']?.toString();
        _lastReceiptNo = res['receiptNumber']?.toString();
        _statusMsg = 'Posted ${formatInr(amount)} via $method. Receipt: $_lastReceiptNo';
      });
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Payment unconfirmed. Check the receipt register before retrying. ${friendlyErrorMessage(e)}');
    }
  }

  Future<void> _downloadReceiptPdf({bool copy = false}) async {
    if (!_isLive || _lastReceiptId == null) {
      setState(() => _statusMsg = 'Receipt $_lastReceiptNo PDF prepared (${copy ? 'COPY watermark' : 'Original'}, demo).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadReceiptPdf(_lastReceiptId!);
      final saved = await saveExportBytes(
        fileName: '${_lastReceiptNo ?? 'receipt'}${copy ? '-COPY' : ''}.pdf',
        bytes: bytes,
      );
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Receipt download failed: $e');
    }
  }

  Future<void> _reverseLastPayment() async {
    if (_lastPaymentId == null) return;
    final reasonCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
        title: Text('Reverse Receipt $_lastReceiptNo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Posts an immutable mirror reversal journal. Original entry is never deleted.'),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Audit Reversal Reason *')),
          ],
        ),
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
      setState(() => _statusMsg = 'Posted mirror reversal for $_lastReceiptNo ($reason, demo).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.reversePayment(_lastPaymentId!, reason);
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Mirror reversal posted for $_lastReceiptNo.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Reversal failed: $e');
    }
  }

  Future<void> _addFeeHeadDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
        title: const Text('Add Fee Head'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.next, controller: codeCtrl, decoration: const InputDecoration(labelText: 'Code (e.g. LAB)')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name (e.g. Science Lab Fee)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );
    final code = codeCtrl.text.trim();
    final name = nameCtrl.text.trim();
    codeCtrl.dispose();
    nameCtrl.dispose();
    if (ok != true || code.isEmpty || name.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() {
        _feeHeads = [..._feeHeads, {'id': 'fh-${_feeHeads.length + 1}', 'code': code, 'name': name}];
        _statusMsg = 'Created fee head $code (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.createFeeHead(code: code, name: name);
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Created fee head $code.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Failed: $e');
    }
  }

  Future<void> _createPlan() async {
    final years = _isLive
        ? _academicYears.where((y) => y['isArchived'] != true).toList()
        : <RecordMap>[{'id': 'demo-year', 'code': 'Demo year'}];
    final heads = _feeHeads.where((h) => h['isActive'] != false).toList();
    if (years.isEmpty || heads.isEmpty) {
      setState(() => _statusMsg = 'Add an open academic year and active fee head first.');
      return;
    }
    try {
      final grades = _isLive
          ? await ref.read(appSessionProvider.notifier).client!.getGradeLevels()
          : <RecordMap>[{'id': 'demo-grade', 'name': 'Grade 1'}];
      if (!mounted) return;
      final data = <String, dynamic>{'billingFrequency': 'Monthly'};
      final amounts = <String, int>{};
      final ok = await editWorkflow(context, 'Monthly fee plan', Icons.receipt_long_outlined, [
        requiredValue('Plan name', (v) => data['name'] = v),
        recordChoice('Academic year', years, (y) => y['code'].toString(), (v) => data['academicYearId'] = v),
        recordChoice('Grade (blank for all grades)', grades, (g) => g['name'].toString(),
            (v) => data['gradeLevelId'] = v.isEmpty ? null : v, optional: true),
        const Text('Enter at least one amount. Leave unused fees blank.'),
        for (final head in heads)
          TextFormField(
            decoration: InputDecoration(labelText: "${head['name']}", prefixText: '₹ '),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            onChanged: (v) => amounts[head['id'].toString()] = parsePaise(v) ?? 0,
            validator: (v) {
              if ((v ?? '').trim().isNotEmpty && (parsePaise(v!) ?? 0) <= 0) {
                return 'Enter a positive amount with up to two decimal places';
              }
              if (head == heads.last && !amounts.values.any((v) => v > 0)) return 'Enter at least one fee';
              return null;
            },
          ),
      ], action: 'Create plan');
      if (!ok || !mounted) return;
      data['rules'] = [
        for (final e in amounts.entries)
          if (e.value > 0) {'feeHeadId': e.key, 'amount': e.value / 100},
      ];
      final plan = _isLive
          ? await ref.read(appSessionProvider.notifier).client!.createFeePlan(data)
          : {...data, 'id': 'demo-plan-${_feePlans.length}'};
      if (mounted) {
        setState(() {
        _feePlans = [..._feePlans, plan];
        _statusMsg = 'Fee plan created.';
      });
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Could not create fee plan: $e');
    }
  }

  Future<void> _runInvoicesDialog() async {
    if (_isLive && (_feePlans.isEmpty || _academicYears.isEmpty)) {
      setState(() => _statusMsg = 'Create a fee plan and academic year first.');
      return;
    }
    final periodCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 7));
    final dueCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 15)).toIso8601String().substring(0, 10));
    String? planId = _feePlans.isNotEmpty ? _feePlans.first['id'].toString() : null;
    bool previewOnly = true;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.payments_outlined,
          title: const Text('Run Monthly Invoice Batch'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_feePlans.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: planId,
                    decoration: const InputDecoration(labelText: 'Fee Plan'),
                    items: _feePlans.map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text("${p['name']} • ${_academicYears.where((y) => y['id'] == p['academicYearId']).firstOrNull?['code'] ?? (_isLive ? 'Unknown year' : 'Demo')}"))).toList(),
                    onChanged: (v) => setModal(() => planId = v),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: periodCtrl, decoration: const InputDecoration(labelText: 'Billing Period (YYYY-MM)')),
                const SizedBox(height: 8),
                ModuleDateField(controller: dueCtrl, label: 'Due Date'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Preview Only (dry run)'),
                  value: previewOnly,
                  onChanged: (v) => setModal(() => previewOnly = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(previewOnly ? 'Preview Run' : 'Post Invoices')),
          ],
        ),
      ),
    );
    final period = periodCtrl.text.trim();
    final due = dueCtrl.text.trim();
    periodCtrl.dispose();
    dueCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Invoice run for $period (${previewOnly ? 'preview' : 'posted'}, demo).');
      return;
    }
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.runInvoiceBatch({
        'academicYearId': _feePlans.firstWhere((p) => p['id'].toString() == planId)['academicYearId'],
        'feePlanId': planId,
        'billingPeriod': period,
        'dueDate': due,
        'previewOnly': previewOnly,
      });
      if (!previewOnly) await _loadAll();
      if (mounted) {
        setState(() => _statusMsg = previewOnly
          ? "Preview • ${res['eligibleEnrolments']} invoices • ₹${res['estimatedTotal']}"
          : "Posted ${res['createdInvoices']} invoices • ₹${res['totalPosted']}");
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Invoice run failed: $e');
    }
  }

  Future<void> _openCashSessionDialog() async {
    final openCtrl = TextEditingController(text: '2000');
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
        title: const Text('Open Cashier Cash Session'),
        content: TextField(textInputAction: TextInputAction.next, controller: openCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Opening Cash (INR)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open')),
        ],
      ),
    );
    final paise = parsePaise(openCtrl.text);
    openCtrl.dispose();
    if (ok != true || !mounted) return;
    if (paise == null || paise < 0) {
      setState(() => _statusMsg = 'Enter non-negative rupees with up to two decimal places.');
      return;
    }
    final val = paise / 100;
    if (!_isLive) {
      setState(() {
        _cashSessions = [{'id': 'cs-demo', 'openingCash': val, 'status': 'Open'}, ..._cashSessions];
        _statusMsg = 'Opened cash session with ${formatInr(val)} (demo).';
      });
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.openCashSession(val);
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Opened cash session (${formatInr(val)}).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Open session failed: $e');
    }
  }

  Future<void> _runServiceInvoicesDialog({required bool isHostel}) async {
    final label = isHostel ? 'Hostel Boarders' : 'Bus / Van Riders';
    final periodCtrl = TextEditingController(
      text: '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${isHostel ? 'HST' : 'TRN'}',
    );
    final dueCtrl = TextEditingController(
      text: DateTime.now().add(const Duration(days: 15)).toIso8601String().substring(0, 10),
    );
    String? yearId = _academicYears.isNotEmpty ? _academicYears.first['id'].toString() : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.payments_outlined,
          title: Text('Bill Active $label'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_academicYears.isNotEmpty)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: yearId,
                  decoration: const InputDecoration(labelText: 'Academic Year'),
                  items: _academicYears.map((y) => DropdownMenuItem(value: y['id'].toString(), child: Text('${y['code']}'))).toList(),
                  onChanged: (v) => setModal(() => yearId = v),
                ),
              const SizedBox(height: 8),
              TextField(textInputAction: TextInputAction.next, controller: periodCtrl, decoration: const InputDecoration(labelText: 'Billing Period (e.g. 2026-04-HST)')),
              const SizedBox(height: 8),
              ModuleDateField(controller: dueCtrl, label: 'Due Date'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Generate Invoices')),
          ],
        ),
      ),
    );
    final period = periodCtrl.text.trim();
    final due = dueCtrl.text.trim();
    periodCtrl.dispose();
    dueCtrl.dispose();
    if (ok != true || !mounted || period.isEmpty) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Generated $label invoices for $period (demo).');
      return;
    }
    if (yearId == null) {
      setState(() => _statusMsg = 'No academic year configured.');
      return;
    }
    try {
      final client = ref.read(appSessionProvider.notifier).client!;
      final payload = {'academicYearId': yearId, 'billingPeriod': period, 'dueDate': due, 'previewOnly': false};
      final res = isHostel ? await client.runHostelInvoiceRun(payload) : await client.runTransportInvoiceRun(payload);
      await _loadAll();
      if (mounted) {
        setState(() => _statusMsg = '$label run: ${res['createdInvoices']} invoice(s), posted ${formatInr((res['totalPosted'] as num?) ?? 0)}.');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = '$label invoice run failed: $e');
    }
  }

  Future<void> _createAdHocInvoiceDialog() async {
    final periodCtrl = TextEditingController(
      text: '${DateTime.now().year}-ADHOC-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final amountCtrl = TextEditingController(text: '500');
    final dueCtrl = TextEditingController(
      text: DateTime.now().add(const Duration(days: 15)).toIso8601String().substring(0, 10),
    );
    final descCtrl = TextEditingController();
    String? studentId = _selectedStudentId ?? (_students.isNotEmpty ? _students.first.id : null);
    String? headId = _feeHeads.isNotEmpty ? _feeHeads.first['id'].toString() : null;
    String? yearId = _academicYears.isNotEmpty ? _academicYears.first['id'].toString() : null;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.payments_outlined,
          title: const Text('New Ad-Hoc Student Invoice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_students.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: studentId,
                    decoration: const InputDecoration(labelText: 'Student'),
                    items: _students.map((s) => DropdownMenuItem(value: s.id, child: Text('${s.admissionNumber} • ${s.fullName}', overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: (v) => setModal(() => studentId = v),
                  ),
                if (_feeHeads.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: headId,
                    decoration: const InputDecoration(labelText: 'Fee Head'),
                    items: _feeHeads.map((h) => DropdownMenuItem(value: h['id'].toString(), child: Text('${h['code']} • ${h['name']}'))).toList(),
                    onChanged: (v) => setModal(() => headId = v),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: periodCtrl, decoration: const InputDecoration(labelText: 'Billing Period')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: amountCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Amount (INR)')),
                const SizedBox(height: 8),
                ModuleDateField(controller: dueCtrl, label: 'Due Date'),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: descCtrl, decoration: const InputDecoration(labelText: 'Description (optional)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Issue Invoice')),
          ],
        ),
      ),
    );
    final period = periodCtrl.text.trim();
    final paise = parsePaise(amountCtrl.text);
    final due = dueCtrl.text.trim();
    final desc = descCtrl.text.trim();
    periodCtrl.dispose();
    amountCtrl.dispose();
    dueCtrl.dispose();
    descCtrl.dispose();
    if (ok != true || !mounted || studentId == null || headId == null) return;
    if (paise == null || paise < 1) {
      setState(() => _statusMsg = 'Enter positive rupees with up to two decimal places.');
      return;
    }
    final amount = paise / 100;
    if (!_isLive) {
      setState(() => _statusMsg = 'Issued ad-hoc invoice ${formatInr(amount)} (demo).');
      return;
    }
    if (yearId == null) {
      setState(() => _statusMsg = 'No academic year configured.');
      return;
    }
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.createAdHocInvoice({
        'studentId': studentId,
        'academicYearId': yearId,
        'feeHeadId': headId,
        'billingPeriod': period,
        'amount': amount,
        'dueDate': due,
        if (desc.isNotEmpty) 'description': desc,
      });
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Issued ad-hoc invoice ${res['invoiceNumber']} for ${formatInr(amount)}.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Ad-hoc invoice failed: $e');
    }
  }

  Future<void> _closeCashSessionDialog(String sessionId) async {
    final countedCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
        title: const Text('Close & Reconcile Cash Session'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.next, controller: countedCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Physical Counted Cash (INR)')),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: notesCtrl, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close Session')),
        ],
      ),
    );
    final paise = parsePaise(countedCtrl.text);
    final notes = notesCtrl.text.trim();
    countedCtrl.dispose();
    notesCtrl.dispose();
    if (ok != true || !mounted) return;
    if (paise == null || paise < 0) {
      setState(() => _statusMsg = 'Enter non-negative rupees with up to two decimal places.');
      return;
    }
    final counted = paise / 100;
    if (!_isLive) {
      setState(() => _statusMsg = 'Closed cash session with ${formatInr(counted)} (demo).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.closeCashSession(sessionId, counted, notes: notes.isEmpty ? null : notes);
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Cash session reconciled and closed.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Close failed: $e');
    }
  }

  Future<void> _configureGatewayDialog() async {
    String provider = 'Razorpay';
    bool livePayments = false;
    final merchantCtrl = TextEditingController();
    final vpaCtrl = TextEditingController(text: 'school@upi');
    final payeeCtrl = TextEditingController();
    final apiKeyCtrl = TextEditingController();
    final secretCtrl = TextEditingController();
    bool enabled = true;

    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.payments_outlined,
          title: const Text('Configure Payment Gateway'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: provider,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: const [
                    DropdownMenuItem(value: 'Razorpay', child: Text('Razorpay (Signed Webhook)')),
                    DropdownMenuItem(value: 'UpiIntent', child: Text('Direct UPI Intent / QR')),
                  ],
                  onChanged: (v) => setModal(() => provider = v ?? 'Razorpay'),
                ),
                const SizedBox(height: 8),
                if(provider=='Razorpay') ...[
                  SwitchListTile(title:const Text('Live payments'),subtitle:const Text('Requires a dedicated live server. Never mix test and real payments.'), value:livePayments,onChanged:(v)=>setModal(()=>livePayments=v)),
                  TextField(textInputAction: TextInputAction.next, controller: merchantCtrl, decoration: InputDecoration(labelText: livePayments?'Razorpay live key ID':'Razorpay test key ID')),
                ],
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: vpaCtrl, decoration: const InputDecoration(labelText: 'School UPI VPA (e.g. school@okaxis)')),
                const SizedBox(height: 8),
                TextField(textInputAction: TextInputAction.next, controller: payeeCtrl, decoration: const InputDecoration(labelText: 'Payee Display Name')),
                const SizedBox(height: 8),
                if (provider == 'Razorpay') TextField(controller:apiKeyCtrl, obscureText:true,
                  decoration:const InputDecoration(labelText:'API secret')),
                if (provider == 'Razorpay') TextField(textInputAction: TextInputAction.next,
                  controller: secretCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Webhook Secret (encrypted at rest)'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: enabled,
                  onChanged: (v) => setModal(() => enabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Config')),
          ],
        ),
      ),
    );
    final merchant = merchantCtrl.text.trim();
    final vpa = vpaCtrl.text.trim();
    final payee = payeeCtrl.text.trim();
    final apiSecret = apiKeyCtrl.text.trim();
    apiKeyCtrl.dispose();
    final secret = secretCtrl.text.trim();
    merchantCtrl.dispose();
    vpaCtrl.dispose();
    payeeCtrl.dispose();
    secretCtrl.dispose();
    if (ok != true || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Saved $provider payment gateway config (demo).');
      return;
    }
    try {
      await ref.read(appSessionProvider.notifier).client!.savePaymentGatewayConfig({
        'provider': provider,
        if (merchant.isNotEmpty) 'merchantId': merchant,
        if (vpa.isNotEmpty) 'upiVpa': vpa,
        if (payee.isNotEmpty) 'payeeName': payee,
        if (provider == 'Razorpay' && apiSecret.isNotEmpty) 'apiSecret': apiSecret,
        if (provider == 'Razorpay' && secret.isNotEmpty) 'webhookSecret': secret,
        'isEnabled': enabled,
        'isLiveMode': provider=='Razorpay' && livePayments,
      });
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Saved $provider gateway configuration (secrets encrypted).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Gateway save failed: $e');
    }
  }

  Future<void> _createOnlineOrderDialog({String? studentId, InvoiceSummary? invoice, String provider = 'UpiIntent'}) async {
    final targetStudent = studentId ?? _selectedStudentId;
    final targetInv = invoice ?? _invoices.where((i) => i.id == _selectedInvoiceId).firstOrNull;
    if (targetStudent == null || targetInv == null) {
      setState(() => _statusMsg = 'Select a student and an open invoice first.');
      return;
    }
    if (targetInv.balanceAmount <= 0) {
      setState(() => _statusMsg = 'Selected invoice has no open balance.');
      return;
    }
    if (!_isLive) {
      setState(() => _statusMsg = 'Generated online UPI QR order for ${targetInv.invoiceNumber} (${formatInr(targetInv.balanceAmount)}, demo).');
      return;
    }
    try {
      final order = await ref.read(appSessionProvider.notifier).client!.createOnlinePaymentOrder({
        'studentId': targetStudent,
        'invoiceId': targetInv.id,
        'provider': provider,
        'amount': targetInv.balanceAmount,
      });
      await _loadAll();
      if (!mounted) return;
      final qrDataUri = order['qrCodeDataUri']?.toString();
      final upiUri = order['upiIntentUri']?.toString();
      await showModuleDialog<void>(
        context: context,
        builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
          title: Text('Online Payment Order ${order['orderNumber']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('Invoice: ${order['invoiceNumber'] ?? targetInv.invoiceNumber} • ${formatInr((order['amount'] as num?) ?? targetInv.balanceAmount)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (provider == 'Razorpay')
                  SelectableText("${order['isLiveMode']==true?'Live':'Test'} order • ${order['providerOrderId']}\nAwaiting a signed capture from Razorpay.")
                else if (qrDataUri != null && qrDataUri.contains(','))
                  Image.memory(
                    base64Decode(qrDataUri.split(',').last),
                    width: 180,
                    height: 180,
                    fit: BoxFit.contain,
                  )
                else
                  const Text('Configure a School UPI VPA to render an inline QR code.', textAlign: TextAlign.center),
                if (upiUri != null && upiUri.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(upiUri, style: const TextStyle(fontSize: 11, color: Color(0xFF334155))),
                ],
                const SizedBox(height: 8),
                Text('Provider Order: ${order['providerOrderId'] ?? '-'}', style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Create online order failed: $e');
    }
  }

  Future<void> _reconcileOrderDialog(Map<String, dynamic> order) async {
    final utrCtrl = TextEditingController();
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => ModuleDialog(icon: Icons.payments_outlined,
        title: Text('Reconcile ${order['orderNumber']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Amount: ${formatInr((order['amount'] as num?) ?? 0)}'),
            const SizedBox(height: 8),
            TextField(textInputAction: TextInputAction.next, controller: utrCtrl, decoration: const InputDecoration(labelText: 'UTR / Bank / Gateway Payment ID *')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reconcile & Issue Receipt')),
        ],
      ),
    );
    final utr = utrCtrl.text.trim();
    utrCtrl.dispose();
    if (ok != true || utr.isEmpty || !mounted) return;
    if (!_isLive) {
      setState(() => _statusMsg = 'Reconciled ${order['orderNumber']} with UTR $utr (demo).');
      return;
    }
    try {
      final res = await ref.read(appSessionProvider.notifier).client!.reconcileOnlinePaymentOrder(
            order['id'].toString(),
            externalReference: utr,
          );
      await _loadAll();
      if (mounted) setState(() => _statusMsg = 'Reconciled ${order['orderNumber']} → Receipt ${res['receiptNumber']}.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Reconciliation failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final safeStudentId = _students.any((s) => s.id == _selectedStudentId)
        ? _selectedStudentId
        : (_students.isNotEmpty ? _students.first.id : null);

    if (_isParentOrStudent(session)) {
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
                  ModuleHeading('Child Fees & Receipts', icon: Icons.payments_outlined, color: const Color(0xFF315FB1)),
                  OutlinedButton.icon(onPressed: _loadAll, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
                ],
              ),
              if (_students.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: 340,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: safeStudentId,
                    decoration: const InputDecoration(labelText: 'Child'),
                    items: _students
                        .map((s) => DropdownMenuItem(value: s.id, child: Text('${s.admissionNumber} • ${s.fullName}', overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _loadStudentInvoices(v);
                    },
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [Tab(text: 'Invoices'), Tab(text: 'Receipts')],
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
                      children: _invoices.isEmpty
                          ? [const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No invoices found for this child.')))]
                          : _invoices
                              .map((inv) => Card(
                                    child: ModuleRecord(
                                      leading: const Icon(Icons.description_outlined, color: OmegaTheme.primaryNavy),
                                      title: Text('${inv.invoiceNumber} • ${inv.billingPeriod}'),
                                      subtitle: Text(
                                        'Total ${formatInr(inv.totalAmount)} • Concession ${formatInr(inv.concessionAmount)} • Paid ${formatInr(inv.paidAmount)}',
                                      ),
                                      trailing: Wrap(
                                        spacing: 8,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              InrMoneyText(amount: inv.balanceAmount, style: const TextStyle(fontWeight: FontWeight.w700)),
                                              Text(inv.status, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                            ],
                                          ),
                                          if (inv.balanceAmount > 0 && safeStudentId != null)
                                            OutlinedButton.icon(
                                              onPressed: () => _createOnlineOrderDialog(studentId: safeStudentId, invoice: inv),
                                              icon: const Icon(Icons.qr_code_2, size: 16),
                                              label: const Text('Pay UPI'),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ))
                              .toList(),
                    ),
                    ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      children: _receipts.isEmpty
                          ? [const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No payment receipts issued yet.')))]
                          : _receipts
                              .map((rc) => Card(
                                    child: ModuleRecord(
                                      leading: const Icon(Icons.receipt_long_outlined, color: OmegaTheme.secondaryTeal),
                                      title: Text('${rc['receiptNumber']} • ${formatInr((rc['amount'] as num?) ?? 0)}'),
                                      subtitle: Text('${rc['method'] ?? ''} • ${rc['issuedAtUtc']?.toString().substring(0, (rc['issuedAtUtc'].toString().length).clamp(0, 10)) ?? ''}'),
                                      trailing: OutlinedButton.icon(
                                        onPressed: () => _downloadReceiptById(rc['id'].toString(), rc['receiptNumber'].toString()),
                                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                        label: const Text('PDF'),
                                      ),
                                    ),
                                  ))
                              .toList(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final totalDebit = _trialBalanceRows.fold<num>(0, (a, r) => a + ((r['debit'] as num?) ?? 0));
    final totalCredit = _trialBalanceRows.fold<num>(0, (a, r) => a + ((r['credit'] as num?) ?? 0));
    final safeInvoiceId = _invoices.any((i) => i.id == _selectedInvoiceId)
        ? _selectedInvoiceId
        : (_invoices.isNotEmpty ? _invoices.first.id : null);
    final activeInv = _invoices.where((i) => i.id == safeInvoiceId).firstOrNull;

    return ModuleTabs(
      length: 3,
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
                ModuleHeading('Fees & Double-Entry Ledger', icon: Icons.payments_outlined, color: const Color(0xFF315FB1)),
                StatusIndicatorBadge(
                  level: _isBalanced == null ? OmegaHealthLevel.degraded : _isBalanced! ? OmegaHealthLevel.normal : OmegaHealthLevel.failed,
                  label: _isBalanced == null ? 'Ledger unverified' : _isBalanced! ? 'Ledger Balanced' : 'Ledger Imbalance!',
                ),
                OutlinedButton.icon(onPressed: _loadAll, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh')),
              ],
            ),
            const SizedBox(height: 10),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Cashier Desk'),
                Tab(text: 'Fee Heads & Runs'),
                Tab(text: 'Trial Balance & Close'),
              ],
            ),
            if (_statusMsg != null) ...[
              const SizedBox(height: 10),
              OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      const OmegaStepHint(
                        text: 'Select a student and invoice. Check the amount and payment method before issuing the receipt.',
                      ),
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_students.isNotEmpty)
                                DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  initialValue: safeStudentId,
                                  decoration: const InputDecoration(labelText: 'Select Student'),
                                  items: _students
                                      .map((s) => DropdownMenuItem(value: s.id, child: Text('${s.admissionNumber} • ${s.fullName}', overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: _collecting ? null : (v) {
                                    if (v != null) _loadStudentInvoices(v);
                                  },
                                ),
                              const SizedBox(height: 10),
                              if (_invoices.isNotEmpty)
                                DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  key: ValueKey('invoice-$safeStudentId-$safeInvoiceId'),
                                  initialValue: safeInvoiceId,
                                  decoration: const InputDecoration(labelText: 'Open Invoice'),
                                  items: _invoices
                                      .map((i) => DropdownMenuItem(
                                            value: i.id,
                                            child: Text('${i.invoiceNumber} (${i.billingPeriod}) • Bal ${formatInr(i.balanceAmount)} [${i.status}]',
                                                overflow: TextOverflow.ellipsis),
                                          ))
                                      .toList(),
                                  onChanged: _collecting ? null : (v) {
                                    final inv = _invoices.where((x) => x.id == v).firstOrNull;
                                    setState(() {
                                      _selectedInvoiceId = v;
                                      if (inv != null) _amountCtrl.text = inv.balanceAmount.toStringAsFixed(2);
                                    });
                                  },
                                )
                              else
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: Text('No invoices found for the selected student.'),
                                ),
                              if (activeInv != null) ...[
                                const Divider(height: 18),
                                _FeeRow(label: 'Invoice Total', amount: activeInv.totalAmount),
                                _FeeRow(label: 'Approved Concession', amount: -activeInv.concessionAmount),
                                _FeeRow(label: 'Already Paid', amount: -activeInv.paidAmount),
                                const Divider(height: 12),
                                _FeeRow(label: 'Balance Due', amount: activeInv.balanceAmount, bold: true),
                              ],
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 180,
                                    child: TextField(textInputAction: TextInputAction.next,
                                      controller: _amountCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(prefixIcon: Icon(Icons.currency_rupee), labelText: 'Amount (INR)'),
                                    ),
                                  ),
                                  if (activeInv != null && activeInv.balanceAmount > 0)
                                    ActionChip(
                                      avatar: const Icon(Icons.done, size: 16),
                                      label: const Text('Exact Balance'),
                                      onPressed: () => setState(() => _amountCtrl.text = activeInv.balanceAmount.toStringAsFixed(2)),
                                    ),
                                  SizedBox(
                                    width: 240,
                                    child: TextField(textInputAction: TextInputAction.next,
                                      controller: _refCtrl,
                                      decoration: const InputDecoration(labelText: 'UPI / Bank Ref (optional)'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                children: ['Cash', 'UPI', 'BankTransfer']
                                    .map((m) => ChoiceChip(
                                          label: Text(m == 'BankTransfer' ? 'Bank Transfer' : m),
                                          selected: _method == m,
                                          onSelected: (_) => setState(() => _method = m),
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _collecting || session.roles.contains('Auditor') ||
                                        (_isLive && (activeInv == null || activeInv.balanceAmount <= 0)) ? null : _collectPayment,
                                    icon: const Icon(Icons.receipt_long),
                                    label: const Text('Collect & Issue Receipt'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _lastReceiptNo == null ? null : () => _downloadReceiptPdf(copy: false),
                                    icon: const Icon(Icons.picture_as_pdf_outlined),
                                    label: const Text('Original PDF'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _lastReceiptNo == null ? null : () => _downloadReceiptPdf(copy: true),
                                    icon: const Icon(Icons.print_outlined),
                                    label: const Text('Reprint COPY PDF'),
                                  ),
                                  if (_lastPaymentId != null)
                                    TextButton.icon(
                                      onPressed: _reverseLastPayment,
                                      icon: const Icon(Icons.undo, color: OmegaTheme.dangerRed),
                                      label: const Text('Reverse', style: TextStyle(color: OmegaTheme.dangerRed)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text('Online Payments (UPI / Razorpay)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: _configureGatewayDialog,
                                        icon: const Icon(Icons.settings_outlined, size: 16),
                                        label: const Text('Configure Gateway'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => _createOnlineOrderDialog(),
                                        icon: const Icon(Icons.qr_code_2, size: 16),
                                        label: const Text('Generate UPI QR Order'),
                                      ),
                                      if (_isLive) OutlinedButton.icon(
                                        onPressed:() => _createOnlineOrderDialog(provider:'Razorpay'),
                                        icon:const Icon(Icons.science_outlined),label:const Text('Razorpay order')),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (_isLive && session.hasAnyRole(['Principal','SchoolAdmin','Accountant','Auditor']))
                              OutlinedButton.icon(
                                icon: const Icon(Icons.compare_arrows),
                                label: const Text('Compare settlements'),
                                onPressed: () => reviewStatement(context,
                                  'Use provider payment references for gross receipts and refund references for negative posted refunds. Limited to the loaded orders and refunds (up to 200 each).',
                                  () => [
                                    ...ledgerRows(_onlineOrders.where((o) => ['Captured','Refunded'].contains(o['status'])), 'providerPaymentId','amount'),
                                    ...ledgerRows(_refunds.where((r) => r['status'] == 1 || r['status'] == 'Approved'), 'providerRefundId','amount', debit: true)
                                  ])),
                            for (final r in _refunds.where((r) => r['status'] == 0 || r['status'] == 'Pending'))
                              ModuleRecord(title:Text("Refund request • ${r['orderNumber']} • ₹${r['amount']}"),
                                subtitle:Text("${r['reason']}\n${r['provider']} • ${r['providerState'] ?? 'Requested'} ${r['providerRefundId'] ?? ''}"),
                                trailing:session.hasAnyRole(['Principal','SchoolAdmin','Accountant']) && session.userId != r['requestedByUserId'] && (r['provider'] != 'Razorpay' || r['providerState'] == 'Processed')
                                  ? TextButton(onPressed:() => _refund(r,confirm:true),child:const Text('Review')) : null),
                            if (_onlineOrders.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text('No online payment orders created yet. Webhook endpoint: /api/v1/fees/webhooks/razorpay',
                                    style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
                              )
                            else
                              ..._onlineOrders.map((o) {
                                final isCaptured = o['status'] == 'Captured';
                                return ModuleRecord(
                                  dense: true,
                                  leading: Icon(isCaptured ? Icons.check_circle_outline : Icons.pending_outlined,
                                      color: isCaptured ? OmegaTheme.secondaryTeal : OmegaTheme.primaryNavy),
                                  title: Text('${o['orderNumber']} • ${formatInr((o['amount'] as num?) ?? 0)}'),
                                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children:[
                                    Text('${o['provider']} • ${o['status']}${o['providerPaymentId'] != null ? ' • Ref ${o['providerPaymentId']}' : ''}'),
                                    if (_isLive && o['provider']=='Razorpay' && (isCaptured || o['status']=='Refunded') &&
                                        session.hasAnyRole(['SchoolAdmin','Principal','Accountant']))
                                      TextButton.icon(icon:const Icon(Icons.verified_outlined),
                                        label:Text(_checking.contains(o['id']) ? 'Checking…' : 'Verify with Razorpay'),
                                        onPressed:_checking.contains(o['id']) ? null : () => _checkPayment(o['id'])),
                                  ]),
                                  trailing: o['status'] == 'Refunded' ? const Text('Refunded') : isCaptured
                                      ? _isLive && session.hasAnyRole(['SchoolAdmin','Principal','Accountant','Cashier']) &&
                                          !_refunds.any((r) => r['paymentId'] == o['paymentId'] && (r['status'] == 0 || r['status'] == 'Pending'))
                                        ? TextButton(onPressed:() => _refund(o),child:const Text('Request refund'))
                                        : const Text('Reconciled')
                                      : o['provider'] == 'Razorpay' ? null : OutlinedButton(
                                          onPressed: () => _reconcileOrderDialog(o),
                                          child: const Text('Reconcile UTR'),
                                        ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ModuleRecord(
                              title: const Text('Configured Fee Heads & Invoice Runs', style: TextStyle(fontWeight: FontWeight.w700)),
                              trailing: Wrap(
                                spacing: 8,
                                children: [
                                  if (session.hasAnyRole(['SchoolAdmin', 'Principal', 'Accountant'])) ...[
                                  OutlinedButton.icon(onPressed: _createPlan, icon: const Icon(Icons.receipt_long_outlined), label: const Text('New plan')),
                                  OutlinedButton.icon(onPressed: _addFeeHeadDialog, icon: const Icon(Icons.add, size: 16), label: const Text('Add Head')),
                                  FilledButton.icon(onPressed: _runInvoicesDialog, icon: const Icon(Icons.playlist_add_check, size: 16), label: const Text('Run Invoices')),
                                  ],
                                ],
                              ),
                            ),
                            ..._feePlans.map((plan) => ModuleRecord(
                              leading: const Icon(Icons.receipt_long_outlined),
                              title: Text(plan['name'].toString()),
                              subtitle: Text("${plan['billingFrequency']} • ${(plan['rules'] as List?)?.length ?? 0} fee heads"),
                            )),
                            ..._feeHeads.map((h) => ModuleRecord(
                                  dense: true,
                                  leading: const Icon(Icons.label_outline),
                                  title: Text('${h['code']} • ${h['name']}'),
                                )),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Service-Scoped & Ad-Hoc Billing', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              const SizedBox(height: 4),
                              const Text(
                                'Bills only actively allocated hostel boarders or transport riders at their assigned room/route rate.',
                                style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => _runServiceInvoicesDialog(isHostel: true),
                                    icon: const Icon(Icons.hotel_outlined, size: 16),
                                    label: const Text('Bill Hostel Boarders'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _runServiceInvoicesDialog(isHostel: false),
                                    icon: const Icon(Icons.directions_bus_outlined, size: 16),
                                    label: const Text('Bill Bus / Van Riders'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: _createAdHocInvoiceDialog,
                                    icon: const Icon(Icons.post_add_outlined, size: 16),
                                    label: const Text('Ad-Hoc Student Invoice'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const ModuleRecord(title: Text('Concessions Queue', style: TextStyle(fontWeight: FontWeight.w700))),
                            if (_isLive) TextButton.icon(onPressed: _selectedStudentId == null ? null : _requestConcession,
                              icon: const Icon(Icons.add), label: const Text('Request concession')),
                            if (_concessions.isEmpty)
                              const Padding(padding: EdgeInsets.all(14), child: Text('No concession requests.')),
                            ..._concessions.map((c) => ModuleRecord(
                                  dense: true,
                                  title: Text('${c['reason']}'),
                                  subtitle: Text('Status: ${c['status']}'),
                                  trailing: (c['status'] == 0 || c['status'] == 'Pending') &&
                                      session.hasAnyRole(['SchoolAdmin','Principal','Accountant']) && session.userId != c['requestedByUserId']
                                      ? OutlinedButton(
                                          onPressed: () async {
                                            try {
                                              await ref.read(appSessionProvider.notifier).client!.approveConcession(c['id'].toString());
                                              if (mounted) await _loadAll();
                                            } catch (e) {
                                              if (mounted) setState(() => _statusMsg = 'Approval failed: $e');
                                            }
                                          },
                                          child: const Text('Approve'),
                                        )
                                      : StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: '${c['status']}'),
                                )),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (_isBalanced != null && _statements != null)
                        Card(child:ExpansionTile(title:const Text('Financial statements • all postings'),
                          subtitle:Text(_statements!['reconciles'] == true ? 'Balance sheet reconciles' : 'Check balance sheet'),
                          childrenPadding:const EdgeInsets.all(16),
                          children:[
                            for (final field in [('income','Income'),('expenses','Expenses'),('surplus','Net surplus'),
                              ('assets','Assets'),('liabilities','Liabilities'),('equity','Equity before surplus')])
                              _FeeRow(label:field.$2,amount:_statements![field.$1] as num),
                            const Text('Assets = liabilities + equity + net surplus'),
                          ])),
                      if (_isBalanced == null)
                        const Card(child: ListTile(title: Text('Trial balance unavailable')))
                      else if (MediaQuery.sizeOf(context).width < 840)
                        Card(
                          child: Column(children: [
                            for (final row in _trialBalanceRows)
                              ModuleRecord(
                                title: Text('${row['code']} · ${row['name']}'),
                                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${row['type']}'),
                                  _FeeRow(label: 'Debit', amount: (row['debit'] as num?) ?? 0),
                                  _FeeRow(label: 'Credit', amount: (row['credit'] as num?) ?? 0),
                                ]),
                              ),
                            ModuleRecord(
                              title: const Text('Totals'),
                              subtitle: Column(children: [
                                _FeeRow(label: 'Debit', amount: totalDebit, bold: true),
                                _FeeRow(label: 'Credit', amount: totalCredit, bold: true),
                              ]),
                            ),
                          ]),
                        )
                      else
                      Card(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('Code')),
                              DataColumn(label: Text('Account')),
                              DataColumn(label: Text('Type')),
                              DataColumn(label: Text('Debit (INR)'), numeric: true),
                              DataColumn(label: Text('Credit (INR)'), numeric: true),
                            ],
                            rows: [
                              ..._trialBalanceRows.map((r) => DataRow(cells: [
                                    DataCell(Text('${r['code']}')),
                                    DataCell(Text('${r['name']}')),
                                    DataCell(Text('${r['type']}')),
                                    DataCell(InrMoneyText(amount: (r['debit'] as num?) ?? 0)),
                                    DataCell(InrMoneyText(amount: (r['credit'] as num?) ?? 0)),
                                  ])),
                              DataRow(cells: [
                                const DataCell(Text('TOTAL', style: TextStyle(fontWeight: FontWeight.w700))),
                                const DataCell(Text('Double-Entry Check')),
                                const DataCell(Text('')),
                                DataCell(InrMoneyText(amount: totalDebit, style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(InrMoneyText(amount: totalCredit, style: const TextStyle(fontWeight: FontWeight.w700))),
                              ]),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ModuleRecord(
                              title: const Text('Cash Sessions & Day-End Close', style: TextStyle(fontWeight: FontWeight.w700)),
                              trailing: OutlinedButton.icon(onPressed: _openCashSessionDialog, icon: const Icon(Icons.point_of_sale, size: 16), label: const Text('Open Session')),
                            ),
                            if (_cashSessions.isEmpty)
                              const Padding(padding: EdgeInsets.all(14), child: Text('No cash sessions recorded.')),
                            ..._cashSessions.map((cs) {
                              final isOpen = cs['closedAtUtc'] == null && cs['status'] != 'Closed';
                              return ModuleRecord(
                                dense: true,
                                title: Text('Opening: ${formatInr((cs['openingCash'] as num?) ?? 0)}'),
                                subtitle: Text(isOpen ? 'Open' : 'Closed • Variance: ${formatInr((cs['varianceAmount'] as num?) ?? 0)}'),
                                trailing: isOpen && (session.isDemoMode || cs['cashierUserId'] == session.userId || session.hasAnyRole(['SchoolAdmin','Principal','Accountant']))
                                    ? OutlinedButton(onPressed: () => _closeCashSessionDialog(cs['id'].toString()), child: const Text('Close'))
                                    : const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Closed'),
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const ModuleRecord(title: Text('Fiscal Periods', style: TextStyle(fontWeight: FontWeight.w700))),
                            if (_isLive && ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin','Principal','Accountant']))
                              OutlinedButton.icon(icon:const Icon(Icons.date_range),label:const Text('Open financial year'),onPressed:()async{
                                final selected = await showDialog<int>(context:context,builder:(ctx){
                                  final now=DateTime.now().toUtc().add(const Duration(hours:5,minutes:30));
                                  final year=now.year-(now.month<4?1:0);
                                  return SimpleDialog(title:const Text('Open financial year'),children:[
                                    for(final y in [year,year+1])SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,y),child:Text('1 April $y – 31 March ${y+1}'))
                                  ]);
                                });
                                if(selected==null||!mounted)return;
                                try{
                                  await ref.read(appSessionProvider.notifier).client!.openFiscalYear(selected);
                                  if(mounted)await _loadAll();
                                }catch(e){if(mounted)setState(()=>_statusMsg='Could not open financial year. $e');}
                              }),
                            if (_fiscalPeriods.isEmpty)
                              const Padding(padding: EdgeInsets.all(14), child: Text('Open the current year before posting.')),
                            ..._fiscalPeriods.map((fp) {
                              final locked = fp['isLocked'] == true;
                              return ModuleRecord(
                                dense: true,
                                title: Text('${fp['name']}'),
                                subtitle: Text('${fp['startDate']} → ${fp['endDate']}'),
                                trailing: locked
                                    ? const StatusIndicatorBadge(level: OmegaHealthLevel.maintenance, label: 'Locked')
                                    : TextButton(
                                        onPressed: () async {
                                          final ok = await confirmDestructiveDialog(
                                            context,
                                            title: 'Lock Fiscal Period',
                                            message: 'Lock ${fp['name']}? No further journals can be posted into it.',
                                            confirmLabel: 'Lock Period',
                                          );
                                          if (!ok || !mounted || !_isLive) return;
                                          await ref.read(appSessionProvider.notifier).client!.lockFiscalPeriod(fp['id'].toString());
                                          await _loadAll();
                                        },
                                        child: const Text('Lock', style: TextStyle(color: OmegaTheme.dangerRed)),
                                      ),
                              );
                            }),
                          ],
                        ),
                      ),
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

class _FeeRow extends StatelessWidget {
  final String label;
  final num amount;
  final bool bold;
  const _FeeRow({required this.label, required this.amount, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, fontSize: bold ? 15 : 13);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: style, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          InrMoneyText(amount: amount, style: style),
        ],
      ),
    );
  }
}
