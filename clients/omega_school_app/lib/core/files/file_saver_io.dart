import 'dart:io';
import 'dart:typed_data';

/// Saves exported PDF/CSV/XLSX bytes safely to a temporary local file on native platforms.
Future<String> saveExportBytes({required String fileName, required Uint8List bytes}) async {
  final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}omega_school_exports');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final file = File('${dir.path}${Platform.pathSeparator}$safeName');
  await file.writeAsBytes(bytes, flush: true);
  return 'Saved: ${file.path} (${bytes.length} bytes)';
}
