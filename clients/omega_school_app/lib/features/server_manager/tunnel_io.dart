import 'dart:io';

File get _script => File.fromUri(File(Platform.resolvedExecutable)
    .uri
    .resolve('../helper/Connect-SchoolTunnel.ps1'));
bool get canInstallTunnel => Platform.isWindows && _script.existsSync();

Future<int> installSchoolTunnel(String host) async {
  if (!canInstallTunnel || !RegExp(r'^[a-z0-9.-]+$').hasMatch(host)) {
    return 10;
  }
  // Both paths are derived locally. No account credentials cross the UAC boundary.
  final shell =
      '${Platform.environment["SystemRoot"]}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  final script = _script.path.replaceAll("'", "''");
  final result = await Process.run(
      shell,
      [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''$ErrorActionPreference='Stop'
    try {
      $p=Start-Process -FilePath "$PSHOME\powershell.exe" -Verb RunAs -PassThru -Wait -ArgumentList '''
            "'-NoProfile -ExecutionPolicy RemoteSigned -File \"$script\" -Hostname $host';"
            r'''
      exit $p.ExitCode
    } catch {exit 17}'''
      ],
      runInShell: false);
  return result.exitCode;
}
