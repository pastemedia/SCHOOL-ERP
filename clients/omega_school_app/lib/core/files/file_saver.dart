import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

Future<String> saveExportBytes({required String fileName, required Uint8List bytes}) async {
  final name = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final path = await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
  if (kIsWeb) return 'Download started: $name';
  return path == null ? 'Save cancelled.' : 'Saved: $path';
}
