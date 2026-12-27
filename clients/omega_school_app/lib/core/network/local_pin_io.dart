import 'dart:io';

String installedPin(String endpoint) {
  if (!Platform.isWindows) return '';
  final uri = Uri.tryParse(endpoint);
  if (uri == null || uri.scheme != 'https' || uri.host != '127.0.0.1' || uri.port != 54800) return '';
  final file = File.fromUri(File(Platform.resolvedExecutable).uri.resolve('school-server.pin'));
  if (!file.existsSync()) return '';
  final value = file.readAsStringSync().trim();
  if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value)) throw const FormatException('Invalid local certificate fingerprint.');
  return value;
}
