import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class FeesScreen extends ConsumerStatefulWidget {
  const FeesScreen({super.key});

  @override
  ConsumerState<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends ConsumerState<FeesScreen> {
  final num _tuitionDue = 2500;
  final num _transportDue = 800;
  final num _concession = 300;
  String _method = 'Cash';
  String? _lastReceiptId;
  String? _lastReceiptNo;
  String? _statusMsg;

  List<Map<String, dynamic>> _trialBalanceRows = const [
    {'code': '1000', 'name': 'Cash on Hand', 'type': 'Asset', 'debit': 1500.0, 'credit': 0.0},
    {'code': '1100', 'name': 'Fee Receivables', 'type': 'Asset', 'debit': 10000.0, 'credit': 1500.0},
    {'code': '4000', 'name': 'Tuition & Fee Income', 'type': 'Income', 'debit': 0.0, 'credit': 10000.0},
  ];
  bool _isBalanced = true;

  List<Map<String, dynamic>> _feeHeads = const [
    {'code': 'TUI', 'name': 'Tuition Fee'},
    {'code': 'TRN', 'name': 'Transport Fee'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLedgerAndHeads());
  }

  Future<void> _refreshLedgerAndHeads() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final tb = await notifier.client!.getTrialBalance();
      final heads = await notifier.client!.getFeeHeads();
      if (!mounted) return;
      setState(() {
        _trialBalanceRows = (tb['accounts'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
        _isBalanced = tb['isBalanced'] == true;
        _feeHeads = heads;
      });
    } catch (_) {}
  }

  Future<void> _collectPayment() async {
    final netPayable = _tuitionDue + _transportDue - _concession;
    final notifier = ref.read(appSessionProvider.notifier);
    final session = ref.read(appSessionProvider);
    if (session.isOffline) {
      setState(() => _statusMsg = 'Blocked: Official fee receipts require a live server connection.');
      return;
    }
    if (session.isDemoMode || notifier.client == null) {
      setState(() {
        _lastReceiptId = 'demo-rcp';
        _lastReceiptNo = 'RCP-2026-00001';
        _statusMsg = 'Collected ${formatInr(netPayable)} via $_method. Receipt: $_lastReceiptNo (demo).';
      });
      return;
    }
    setState(() => _statusMsg = 'Select an open student invoice from the live API to post payment.');
  }

  Future<void> _downloadReceiptPdf({bool copy = false}) async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null || _lastReceiptId == null) {
      setState(() => _statusMsg = 'Receipt $_lastReceiptNo PDF prepared (${copy ? 'COPY watermark' : 'Original'}, demo).');
      return;
    }
    try {
      final bytes = await notifier.client!.downloadReceiptPdf(_lastReceiptId!);
      final saved = await saveExportBytes(
        fileName: '${_lastReceiptNo ?? 'receipt'}${copy ? '-COPY' : ''}.pdf',
        bytes: bytes,
      );
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Receipt download failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final netPayable = _tuitionDue + _transportDue - _concession;
    final totalDebit = _trialBalanceRows.fold<num>(0, (a, r) => a + ((r['debit'] as num?) ?? 0));
    final totalCredit = _trialBalanceRows.fold<num>(0, (a, r) => a + ((r['credit'] as num?) ?? 0));

    return DefaultTabController(
      length: 3,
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
                Text('Fees & Double-Entry Ledger', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                StatusIndicatorBadge(
                  level: _isBalanced ? OmegaHealthLevel.normal : OmegaHealthLevel.failed,
                  label: _isBalanced ? 'Ledger Balanced' : 'Ledger Imbalance!',
                ),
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
              Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Student: ADM-2026-00001 • Thoiba Singh (Demo)', style: TextStyle(fontWeight: FontWeight.w700)),
                              const Divider(height: 18),
                              _FeeRow(label: 'Tuition Fee (2026-04)', amount: _tuitionDue),
                              _FeeRow(label: 'Transport Fee (2026-04)', amount: _transportDue),
                              _FeeRow(label: 'Approved Concession', amount: -_concession),
                              const Divider(height: 18),
                              _FeeRow(label: 'Net Payable', amount: netPayable, bold: true),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                children: ['Cash', 'UPI', 'Bank Transfer']
                                    .map((m) => ChoiceChip(
                                          label: Text(m),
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
                                    onPressed: _collectPayment,
                                    icon: const Icon(Icons.receipt_long),
                                    label: const Text('Collect & Issue Receipt'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _lastReceiptNo == null ? null : () => _downloadReceiptPdf(copy: true),
                                    icon: const Icon(Icons.print_outlined),
                                    label: const Text('Reprint COPY PDF'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      Card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const ListTile(title: Text('Configured Fee Heads', style: TextStyle(fontWeight: FontWeight.w700))),
                            ..._feeHeads.map((h) => ListTile(
                                  leading: const Icon(Icons.label_outline),
                                  title: Text('${h['code']} • ${h['name']}'),
                                )),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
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
