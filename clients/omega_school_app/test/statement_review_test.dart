import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/statement_review.dart';

void main() {
  test('Statutory register checks deductions, net and run totals in paise', () {
    final run = <String, dynamic>{
      'totalGross': 21000,
      'totalNet': 19042.5,
      'totalDeductions': 1957.5,
      'payslips': [
        {
          'employeeCodeSnapshot': 'E1',
          'basicPay': 15000,
          'totalAllowances': 6000,
          'totalDeductions': 1957.5,
          'netPay': 19042.5,
          'breakdownJson':
              '[{"type":"Deduction","name":"EPF","amount":"1,800.00"},{"type":"Deduction","name":"ESI","amount":"157.50"}]'
        }
      ]
    };
    final expected = payrollReferenceRows(run);
    expect(
        compareStatement(expected,
                'E1/EPF,1800\nE1/ESI,157.50\nE1/NET,19042.5\nE1/GROSS,21000')
            .issues,
        isEmpty);
    expect(compareStatement(expected, 'E1/EPF,1800').issues.length, 3);
    run['totalNet'] = 19042.51;
    expect(() => payrollReferenceRows(run), throwsFormatException);
  });
  final rows = [(reference: 'A', paise: 101), (reference: 'B', paise: -19)];
  test('Exact paise with signed refunds and mixed spreadsheet delimiters', () {
    final result = compareStatement(rows, 'B,-0.19\r\nA\t1.01');
    expect(result.matched, 2);
    expect(result.issues, isEmpty);
  });
  test('Duplicate, missing, unmatched and imprecise amounts stay exceptions',
      () {
    final result = compareStatement(rows, 'A,1.01\nA,1.01\nC,1\nD,0.001');
    expect(result.matched, 0);
    expect(result.issues.length, 4);
    expect(compareStatement(rows, 'A,1\nB,0.19').issues.length, 2);
  });
}
