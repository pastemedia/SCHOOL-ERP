import 'package:dio/dio.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';

void main() {
  test('Restart after pairing preserves the school before first sign in',
      () async {
    final vault = SecureVault(useMemoryOnly: true);
    final session =
        AppSessionNotifier(cache: LocalOfflineCache(), vault: vault);
    addTearDown(session.dispose);
    await vault.write('server_endpoint', 'https://erp.school.org');
    await vault.write('cert_pin', 'a' * 64);
    await vault.write('device_id', 'phone');
    await session.checkConnection(startup: true);
    expect(session.state.isPaired, isTrue);
    expect(session.state.isAuthenticated, isFalse);
    expect(session.state.deviceId, 'phone');
    await session.logout();
    expect(await vault.read('device_id'), 'phone');
    expect(await session.pairedSchools(), ['https://erp.school.org']);
  });
  test(
      'Network failure preserves the refresh token, recovery rotates it, revocation clears it',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final loopback = 'http://127.0.0.1:${server.port}';
    addTearDown(() => server.close(force: true));
    var phase = 'outage';
    server.listen((r) async {
      final refresh = r.uri.path.endsWith('/refresh');
      await r.drain<void>();
      final ok = phase == 'online' &&
          r.headers.value('authorization') == 'Bearer updated';
      r.response.headers.contentType = ContentType.json;
      r.response.statusCode = refresh && phase == 'outage'
          ? 503
          : phase == 'online' && (refresh || ok)
              ? 200
              : 401;
      r.response.write(jsonEncode(refresh && phase == 'online'
          ? {'accessToken': 'updated', 'refreshToken': 'rotated'}
          : ok
              ? {
                  'schoolId': 's',
                  'userId': 'u',
                  'roles': ['Teacher']
                }
              : {
                  'code': phase == 'revoked' ? 'DEVICE_REVOKED' : 'UNAUTHORIZED'
                }));
      await r.response.close();
    });
    final vault = SecureVault(useMemoryOnly: true);
    final session = AppSessionNotifier(
        transportFactory: () => Dio(BaseOptions(baseUrl: loopback)),
        cache: LocalOfflineCache(),
        vault: vault);
    addTearDown(session.dispose);
    await vault.write('server_endpoint', 'https://erp.school.org');
    await vault.write('device_id', 'phone');
    await vault.write('cert_pin', 'a' * 64);
    await vault.write('access_token', 'expired');
    await vault.write('refresh_token', 'original');
    await session.checkConnection(startup: true);
    expect(await vault.read('refresh_token'), 'original');
    expect(session.state.isAuthenticated, isFalse);
    phase = 'online';
    await session.checkConnection();
    expect(session.state.isAuthenticated, isTrue);
    expect(await vault.read('refresh_token'), 'rotated');
    phase = 'revoked';
    await session.checkConnection();
    expect(session.state.isAuthenticated, isFalse);
    expect(await vault.read('device_id'), 'phone');
    expect(await vault.read('access_token'), isNull);
    expect(await vault.read('refresh_token'), isNull);
  });
}
