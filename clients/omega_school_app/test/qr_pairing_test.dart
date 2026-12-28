import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/main.dart';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:omega_school_app/features/onboarding/pairing_scan.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
  testWidgets('Mobile pairing asks for school confirmation before redemption',
      (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer(overrides: [
      secureVaultProvider.overrideWithValue(SecureVault(useMemoryOnly: true)),
    ]);
    addTearDown(container.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
        container: container, child: const OmegaSchoolApp()));
    await t.pumpAndSettle();
    await t.tap(find.text('Pair QR'));
    await t.pumpAndSettle();
    expect(find.text('Scan school QR'), findsOneWidget);
    expect(find.text('Open QR image'), findsOneWidget);
    await t.enterText(
        find.byWidgetPredicate((w) => w is TextField && w.maxLines == 4),
        payload('https://erp.school.org'));
    final verify = find.text('Verify & Pair Device');
    await t.ensureVisible(verify);
    await t.pumpAndSettle();
    await t.tap(verify);
    await t.pumpAndSettle();
    expect(find.text('Connect to this school?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(container.read(appSessionProvider).isPaired, isFalse);
  });
  test('Read a real remote pairing QR image', () async {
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
  });
  test('Refuse expired codes, URLs, insecure origins and embedded credentials',
      () {
    for (final raw in [
      'https://erp.school.org',
      payload('http://erp.school.org'),
      payload('https://127.0.0.1:54800'),
      payload('https://trusted.org@elsewhere.org'),
      payload('https://erp.school.org', minutes: -1)
    ]) {
      expect(() => validateSchoolCode(raw), throwsFormatException);
    }
  });
}
