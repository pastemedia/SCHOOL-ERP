import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:omega_school_app/features/p1_erp/transcript.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Published results paginate across terms with bundled fonts', () async {
    final bytes = await transcriptPdf(
      'Academic transcript\nStudent • कक्षा\n\n${'Term assessment 88 / 100\n' * 70}',
      PdfPageFormat.a4,
    );
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length,
        greaterThan(1));
  });
}
