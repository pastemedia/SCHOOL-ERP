import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:omega_api_client/omega_api_client.dart';
import '../../core/files/file_saver.dart';

String transcriptText(StudentSummary student, List<Map<String, dynamic>> rows) {
  final text = StringBuffer(
      'Academic transcript • Published results\n${student.fullName} • ${student.admissionNumber}\n');
  for (final r in rows) {
    text.writeln(
        "\n${r['startDate']} • ${r['name']} • Revision ${r['revisionNumber']}");
    for (final s in jsonDecode(r['snapshotJson']) as List) {
      text.writeln(
          "${s['subjectName']}   ${s['obtainedDisplay']} / ${s['maxMarks']}   ${s['status']}");
    }
    text.writeln(
        "Total ${r['totalObtained']} / ${r['totalMaxMarks']} • ${r['percentage']}% • ${r['grade']} • ${r['passed'] == true ? 'Pass' : 'Review'}");
  }
  return text.toString();
}

Future<Uint8List> transcriptPdf(String text, PdfPageFormat format) async {
  final fonts = <pw.Font>[];
  for (final name in [
    "Roboto",
    "NotoSansDevanagari",
    "NotoSansBengali",
    "NotoSansMeeteiMayek"
  ]) {
    final data = await rootBundle.load("assets/fonts/$name-Regular.ttf");
    fonts.add(pw.Font.ttf(data));
  }
  final doc = pw.Document();
  final lines = text.trim().split('\n');
  doc.addPage(pw.MultiPage(
    pageFormat: format,
    margin: const pw.EdgeInsets.all(32),
    theme: pw.ThemeData.withFont(
        base: fonts.first, fontFallback: fonts.skip(1).toList()),
    footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Page ${ctx.pageNumber} / ${ctx.pagesCount}')),
    build: (_) => [
      pw.Text(lines.first,
          style: const pw.TextStyle(fontSize: 20, color: PdfColors.indigo900)),
      pw.SizedBox(height: 6),
      for (final line in lines.skip(1))
        if (line.isEmpty)
          pw.Divider(color: PdfColors.blueGrey200)
        else
          pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Text(line,
                  style: pw.TextStyle(
                      fontSize: 11,
                      color: line.startsWith('Total ')
                          ? PdfColors.indigo800
                          : PdfColors.blueGrey900))),
    ],
  ));
  return doc.save();
}

Future<void> showTranscript(
    BuildContext context, OmegaApiClient api, StudentSummary student) async {
  try {
    final rows = await api.transcript(student.id);
    final text = transcriptText(student, rows);
    if (!context.mounted) return;
    final save = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Academic transcript'),
                content: SingleChildScrollView(
                    child: SelectableText(
                        rows.isEmpty ? 'No published results.' : text)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close')),
                  if (rows.isNotEmpty)
                    TextButton.icon(
                        onPressed: () => Navigator.pop(ctx, 'print'),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Print or save PDF')),
                  if (rows.isNotEmpty)
                    FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, 'text'),
                        icon: const Icon(Icons.download),
                        label: const Text('Save text')),
                ]));
    if (save == 'print') {
      await Printing.layoutPdf(
          name: 'Transcript',
          onLayout: (format) => transcriptPdf(text, format));
      return;
    }
    if (save != 'text') return;
    final result = await saveExportBytes(
        fileName: 'transcript.txt', bytes: utf8.encode(text));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Transcript unavailable. Check access and try again.')));
    }
  }
}
