import 'dart:typed_data';

/// Web-safe stub for saving downloaded PDF/CSV/XLSX binary bytes.
Future<String> saveExportBytes({required String fileName, required Uint8List bytes}) async {
  return 'Ready: $fileName (${bytes.length} bytes)';
}
