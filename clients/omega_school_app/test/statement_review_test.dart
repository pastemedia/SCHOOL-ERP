import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/statement_review.dart';

void main() {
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
