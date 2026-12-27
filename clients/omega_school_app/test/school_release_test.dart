import 'package:flutter_test/flutter_test.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/features/p1_erp/transcript.dart';

void main() {
  test('school switching retains only explicitly remembered pairings',
      () async {
    final vault = SecureVault(useMemoryOnly: true);
    final session =
        AppSessionNotifier(cache: LocalOfflineCache(), vault: vault);
    addTearDown(session.dispose);
    for (final name in ['a', 'b']) {
      session.pairServer(
          endpoint: 'https://$name.example.org',
          certPinSha256: name * 64,
          deviceId: 'device-$name');
      await session.rememberPairing();
    }
    await vault.write('access_token', 'synthetic');
    session.client = null;
    await session.logout();
    expect(await vault.read('access_token'), isNull);
    expect(await session.pairedSchools(), hasLength(2));
    await session.selectSchool('https://a.example.org');
    expect(session.state.deviceId, 'device-a');
    expect(session.state.certPinSha256, 'a' * 64);
    expect(session.state.isAuthenticated, isFalse);
    await expectLater(
        session.loginLive(
            endpoint: 'https://b.example.org', email: '', password: ''),
        throwsStateError);
    await session.forgetSchool('https://a.example.org');
    expect(await session.pairedSchools(), ['https://b.example.org']);
    expect(session.state.isPaired, isFalse);
  });
  test('transcript preserves absence, exemption and zero marks', () {
    final text = transcriptText(
        const StudentSummary(
            id: 'a', admissionNumber: 'S1', fullName: 'Example'),
        [
          {
            'name': 'Term 1',
            'revisionNumber': 2,
            'startDate': '2026-05-01',
            'percentage': 0,
            'totalObtained': 0,
            'totalMaxMarks': 20,
            'passed': false,
            'grade': 'F',
            'snapshotJson':
                '[{"subjectName":"Math","obtainedDisplay":"0","maxMarks":"10","status":"Fail"},{"subjectName":"Art","obtainedDisplay":"EX","maxMarks":"10","status":"Exempt"},{"subjectName":"Music","obtainedDisplay":"AB","maxMarks":"10","status":"Absent"}]'
          }
        ]);
    for (final label in ['Revision 2', '0 / 10', 'EX / 10', 'AB / 10']) {
      expect(text, contains(label));
    }
  });
}
