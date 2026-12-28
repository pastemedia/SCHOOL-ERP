import 'dart:convert';
import 'package:flutter/material.dart';

typedef StatementEntry = ({String reference, int paise});

int? _paise(String value) {
  if (!RegExp(r'^-?\d{1,12}(\.\d{1,2})?$').hasMatch(value)) return null;
  final parts = value.replaceFirst('-', '').split('.');
  final magnitude = int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return value.startsWith('-') ? -magnitude : magnitude;
}

List<StatementEntry> payrollReferenceRows(Map<String, dynamic> run) {
  final results = <StatementEntry>[];
  var gross = 0, deductions = 0, net = 0;
  int amount(dynamic n) {
    final value = _paise(n.toString().replaceAll(',', ''));
    if (value == null || value < 0)
      throw const FormatException('Check payroll amounts');
    return value;
  }

  for (final slip in run['payslips'] as List) {
    final employee = (slip['employeeCodeSnapshot'] as String?)?.trim() ?? '';
    if (employee.isEmpty) throw const FormatException('Missing employee code');
    final pay = amount(slip['basicPay']) + amount(slip['totalAllowances']);
    final takeHome = amount(slip['netPay']);
    var withheld = 0;
    for (final component in jsonDecode(slip['breakdownJson'] ?? '[]') as List) {
      if (component['type'] != 'Deduction') continue;
      final paise = amount(component['amount']);
      withheld += paise;
      results.add((reference: '$employee/${component["name"]}', paise: paise));
    }
    if (withheld != amount(slip['totalDeductions']) ||
        pay - withheld != takeHome) {
      throw FormatException('Payslip totals do not reconcile for $employee');
    }
    gross += pay;
    net += takeHome;
    deductions += withheld;
    results.add((reference: '$employee/GROSS', paise: pay));
    results.add((reference: '$employee/NET', paise: takeHome));
  }
  if (results.isEmpty ||
      gross != amount(run['totalGross']) ||
      net != amount(run['totalNet']) ||
      deductions != amount(run['totalDeductions'])) {
    throw const FormatException('Payroll run and employee totals differ');
  }
  return results;
}

List<StatementEntry> ledgerRows(
    Iterable<Map<String, dynamic>> rows, String reference, String amount,
    {bool debit = false}) {
  return rows.map((row) {
    final value = _paise(row[amount].toString());
    if (value == null) throw const FormatException('Invalid ERP amount');
    return (
      reference: row[reference]?.toString().trim() ?? '',
      paise: debit ? -value : value
    );
  }).toList();
}

({int matched, List<String> issues}) compareStatement(
    List<StatementEntry> expected, String pasted) {
  final actual = <StatementEntry>[];
  final issues = <String>[];
  final lines = pasted.split(RegExp(r'\r?\n'));
  if (lines.length > 5001) throw const FormatException('Maximum 5,000 rows');
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trim().isEmpty) continue;
    final cells = lines[i]
        .split(lines[i].contains('\t') ? '\t' : ',')
        .map((v) => v.trim())
        .toList();
    if (cells.length != 2 ||
        cells.first.isEmpty ||
        _paise(cells.last) == null) {
      issues.add('Line ${i + 1} • invalid reference or amount');
      continue;
    }
    actual.add((reference: cells.first, paise: _paise(cells.last)!));
  }
  Map<String, List<int>> index(List<StatementEntry> rows) {
    final map = <String, List<int>>{};
    for (final row in rows) {
      if (row.reference.isEmpty) {
        issues.add('Missing ERP reference');
      } else {
        (map[row.reference] ??= []).add(row.paise);
      }
    }
    return map;
  }

  final ledger = index(expected), bank = index(actual);
  var matched = 0;
  for (final key in {...ledger.keys, ...bank.keys}) {
    final a = ledger[key] ?? [], b = bank[key] ?? [];
    if (a.length > 1 || b.length > 1) {
      issues.add(
          '$key • duplicate reference (ERP ${a.length}, statement ${b.length})');
    } else if (a.isEmpty || b.isEmpty) {
      issues.add(
          '$key • missing from ${a.isEmpty ? "loaded ERP records" : "statement"}');
    } else if (a.single != b.single) {
      issues.add(
          '$key • ERP ₹${(a.single / 100).toStringAsFixed(2)}, statement ₹${(b.single / 100).toStringAsFixed(2)}');
    } else {
      matched++;
    }
  }
  if (actual.isEmpty) issues.add('No valid rows to compare');
  return (matched: matched, issues: issues);
}

Future<void> reviewStatement(BuildContext context, String instructions,
    List<StatementEntry> Function() load) async {
  var input = '';
  String? summary;
  List<String> issues = [];
  await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
          builder: (_, update) => AlertDialog(
                  title: const Text('Compare statement'),
                  scrollable: true,
                  content: SizedBox(
                      width: 490,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(instructions),
                            const Text(
                                'Paste two columns without headings, separated by a tab or comma. Use INR with no thousands separators. This check stays on this device and does not change the ledger.'),
                            TextField(
                                minLines: 3,
                                maxLines: 6,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                    labelText: 'Reference and amount',
                                    hintText: 'REF001,1250.50'),
                                onChanged: (text) => update(() {
                                      input = text;
                                      summary = null;
                                      issues = [];
                                    })),
                            if (summary != null)
                              Semantics(
                                  liveRegion: true, child: Text(summary!)),
                            for (final issue in issues.take(100))
                              SelectableText(issue),
                            if (issues.length > 100)
                              const Text('Showing the first 100 exceptions.'),
                          ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close')),
                    FilledButton(
                        onPressed: input.trim().isEmpty
                            ? null
                            : () => update(() {
                                  try {
                                    final result =
                                        compareStatement(load(), input);
                                    summary =
                                        '${result.matched} matched • ${result.issues.length} exceptions';
                                    issues = result.issues;
                                  } on FormatException catch (e) {
                                    summary = e.message;
                                    issues = [];
                                  }
                                }),
                        child: const Text('Compare'))
                  ])));
}
