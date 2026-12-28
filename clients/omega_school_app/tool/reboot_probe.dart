// Disposable CI only. This entry point is never packaged in production.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_school_app/features/onboarding/pairing_scan.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  const url = String.fromEnvironment('PROBE_URL');
  const nonce = String.fromEnvironment('PROBE_NONCE');
  if (!RegExp(r'^https://[a-z0-9-]+\.trycloudflare\.com$').hasMatch(url) ||
      nonce.length != 32) throw StateError('CI only');
  final container = ProviderContainer();
  final vault = container.read(secureVaultProvider);
  final session = container.read(appSessionProvider.notifier);
  final returning = await vault.readPersistent('refresh_token') != null;
  if (!returning) {
    final payload = jsonEncode({
      'v': 1,
      'endpoint': url,
      'token': nonce,
      'instanceId': '1f5183d8-6088-4f52-97f6-bbb9d19a958a',
      'certPinSha256': 'a' * 64,
      'expiresAtUtc': DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 5))
          .toIso8601String()
    });
    validateSchoolCode(payload);
    await session.redeemPairingQr(payload);
    await session.loginLive(
        endpoint: url, email: 'fixture', password: 'fixture');
    await vault.writePersistent('access_token', 'expired');
  } else {
    await session.checkConnection(startup: true);
    for (int i = 0;
        i < 10 && !container.read(appSessionProvider).isAuthenticated;
        i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      await session.checkConnection();
    }
  }
  if (!container.read(appSessionProvider).isAuthenticated ||
      container.read(appSessionProvider).deviceId != nonce ||
      await vault.readPersistent('refresh_token') !=
          (returning ? 'rotated' : 'initial'))
    throw StateError('Session did not persist');
  final client = HttpClient();
  final req = await client.postUrl(
      Uri.parse('$url/check/$nonce/${returning ? "resumed" : "paired"}'));
  final response = await req.close();
  await response.drain<void>();
  client.close();
  container.dispose();
  if (Platform.isWindows) exit(0);
}
