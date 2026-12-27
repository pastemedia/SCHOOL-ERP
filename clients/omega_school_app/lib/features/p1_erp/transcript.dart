import 'dart:convert';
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

Future<void> showTranscript(
    BuildContext context, OmegaApiClient api, StudentSummary student) async {
  try {
    final rows = await api.transcript(student.id);
    final text = transcriptText(student, rows);
    if (!context.mounted) return;
    final save = await showDialog<bool>(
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
                    FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.download),
                        label: const Text('Save text')),
                ]));
    if (save != true) return;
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
