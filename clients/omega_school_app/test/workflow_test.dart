import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/workflow_form.dart';

void main() {
  test('Enter INR amounts exactly without rounding sub-paise input', () {
    expect(parsePaise(' 0.01 '), 1);
    expect(parsePaise('150.5'), 15050);
    expect(parsePaise('999999999999.99'), 99999999999999);
    for (final invalid in ['', 'NaN', 'Infinity', '1.001', '-1', '1e2', '1.']) {
      expect(parsePaise(invalid), isNull);
    }
  });
}
