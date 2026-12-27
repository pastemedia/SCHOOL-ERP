import 'dart:io';
import 'dart:convert';

bool get supportsMirror =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
Future<void> mirrorBoard(
    String folder, String id, int revision, String content) async {
  if (!supportsMirror ||
      !RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(id) ||
      revision <= 0) {
    throw const FormatException();
  }
  if (!await Directory(folder).exists()) {
    throw const FileSystemException('Folder unavailable');
  }
  final target =
      File('$folder${Platform.pathSeparator}Omega-$id-v$revision.json');
  final temporary =
      File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
  try {
    await temporary.create(exclusive: true);
    await temporary.writeAsBytes(utf8.encode(content), flush: true);
    if (await target.exists()) {
      throw const FileSystemException('Revision already exists');
    }
    await temporary.rename(target.path);
  } finally {
    if (await temporary.exists()) await temporary.delete();
  }
}
