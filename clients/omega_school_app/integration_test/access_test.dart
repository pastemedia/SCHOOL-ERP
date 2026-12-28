import 'package:dio/dio.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';

import 'dart:ui' as ui;
import 'package:integration_test/integration_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:omega_school_app/features/onboarding/pairing_scan.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  String payload(String endpoint, {int minutes = 10}) => jsonEncode({
        'v': 1,
        'endpoint': endpoint,
        'token': 'Q' * 32,
        'certPinSha256': 'a' * 64,
        'instanceId': '1f5183d8-6088-4f52-97f6-bbb9d19a958a',
        'expiresAtUtc': DateTime.now()
            .toUtc()
            .add(Duration(minutes: minutes))
            .toIso8601String()
      });

  testWidgets('School QR, secure storage, reconnect, revoke and restore',
      (tester) async {
    // Logout wipes the application vault. Only run on disposable CI installations.
    expect(const bool.fromEnvironment('DISPOSABLE_DEVICE'), isTrue);
    final raw = payload('https://erp.school.org');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
      ..translate(60, 60);
    QrPainter(data: raw, version: QrVersions.auto, gapless: true)
        .paint(canvas, const ui.Size.square(720));
    final picture = recorder.endRecording();
    final image = await picture.toImage(840, 840);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final decoded = await decodeSchoolImage(png!.buffer.asUint8List());
    expect(decoded, raw);
    expect(validateSchoolCode(decoded).endpoint, 'https://erp.school.org');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final loopback = 'http://127.0.0.1:${server.port}';
    final school = validateSchoolCode(decoded);
    final endpoint = school.endpoint;
    var phase = 'online';
    server.listen((r) async {
      final path = r.uri.path;
      final body = await utf8.decoder.bind(r).join();
      r.response.headers.contentType = ContentType.json;
      void reply(Object json, [int status = 200]) {
        r.response.statusCode = status;
        r.response.write(jsonEncode(json));
      }

      if (phase == 'outage') {
        reply({'code': 'OFFLINE'}, 503);
      } else if (phase == 'revoked') {
        reply({'code': 'DEVICE_REVOKED'}, 401);
      } else if (path.endsWith('/redeem') &&
          jsonDecode(body)['token'] == school.token) {
        reply({
          'schoolId': school.instanceId,
          'endpoint': endpoint,
          'certPinSha256': school.certPinSha256,
          'deviceId': 'phone'
        });
      } else if (path.endsWith('/login') &&
          jsonDecode(body)['deviceId'] == 'phone') {
        reply({'accessToken': 'fresh', 'refreshToken': 'original'});
      } else if (path.endsWith('/refresh') &&
          jsonDecode(body)['refreshToken'] == 'original') {
        reply({'accessToken': 'updated', 'refreshToken': 'rotated'});
      } else if (['Bearer fresh', 'Bearer updated']
          .contains(r.headers.value('authorization'))) {
        reply({
          'schoolId': school.instanceId,
          'userId': 'teacher',
          'roles': ['Teacher']
        });
      } else {
        reply({'code': 'UNAUTHORIZED'}, 401);
      }
      await r.response.close();
    });
    AppSessionNotifier create() => AppSessionNotifier(
        transportFactory: () => Dio(BaseOptions(baseUrl: loopback)),
        cache: LocalOfflineCache(),
        vault: SecureVault());
    final first = create();
    // Redirect the validated fixture to the isolated loopback school.
    await first.redeemPairingQr(decoded);
    expect(first.state.deviceId, 'phone');
    await first.loginLive(
        endpoint: endpoint, email: 'teacher', password: 'fixture');
    expect(first.state.isAuthenticated, isTrue);
    first.dispose();
    final vault = SecureVault();
    expect(await vault.readPersistent('refresh_token'), 'original');
    await vault.writePersistent('access_token', 'expired');
    final resumed = create();
    addTearDown(resumed.dispose);
    phase = 'outage';
    await resumed.checkConnection(startup: true);
    expect(resumed.state.isAuthenticated, isFalse);
    expect(await vault.readPersistent('refresh_token'), 'original');
    phase = 'online';
    await resumed.checkConnection();
    expect(resumed.state.isAuthenticated, isTrue);
    expect(await vault.readPersistent('refresh_token'), 'rotated');
    phase = 'revoked';
    await resumed.checkConnection();
    expect(resumed.state.isAuthenticated, isFalse);
    expect(await vault.readPersistent('refresh_token'), isNull);
    expect(await vault.readPersistent('device_id'), 'phone');
    phase = 'online';
    await resumed.loginLive(
        endpoint: endpoint, email: 'teacher', password: 'fixture');
    expect(resumed.state.isAuthenticated, isTrue);
    await resumed.logout(contactServer: false);
  });
}
