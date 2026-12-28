import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/server_manager/remote_test.dart';

void main() {
  final fingerprint = 'a' * 64;
  Dio simulated(String marker, bool remote) {
    final client = Dio();
    addTearDown(client.close);
    client.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.followRedirects, isFalse);
      expect(options.headers.containsKey('Authorization'), isFalse);
      handler.resolve(Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: 200,
          data: options.path.contains('/health/live')
              ? {'status': 'live', 'originFingerprint': marker}
              : {'status': 'ready', 'remote': remote}));
    }));
    return client;
  }

  const endpoint = 'https://erp.school.org';
  test('Published school matches local installation', () async {
    expect(
        await checkSchoolRoute(simulated(fingerprint, true), endpoint,
            pin: fingerprint),
        fingerprint);
  });
  test('Reject wrong school and missing edge protection', () async {
    for (final client in [
      simulated('b' * 64, true),
      simulated(fingerprint, false)
    ]) {
      await expectLater(checkSchoolRoute(client, endpoint, pin: fingerprint),
          throwsA(isA<RemoteCheckFailure>()));
    }
  });
}
