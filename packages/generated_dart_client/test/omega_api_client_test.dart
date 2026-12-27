import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:test/test.dart';

class _MockAdapter implements HttpClientAdapter {
  final List<RequestOptions> captured = [];
  final ResponseBody Function(RequestOptions options) handler;

  _MockAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    captured.add(options);
    return handler(options);
  }
}

void main() {
  test('injects Bearer token and auto Idempotency-Key on mutations (omitted on /auth/)', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path.contains('/auth/login')) {
        return ResponseBody.fromString(
          jsonEncode({
            'accessToken': 'tok-access',
            'refreshToken': 'tok-refresh',
            'userId': 'u1',
            'schoolId': 's1',
            'roles': ['SchoolAdmin'],
          }),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/payments') {
        return ResponseBody.fromString(
          jsonEncode({'paymentId': 'p1', 'receiptNumber': 'RCP-2026-00001'}),
          201,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'items': [{'id': 'st1', 'admissionNumber': 'ADM-1', 'fullName': 'Thoiba'}]}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    final tokens = await client.login('admin@kvps.test', 'Pass1234');
    expect(tokens.accessToken, 'tok-access');
    expect(adapter.captured.last.headers['Idempotency-Key'], isNull);

    await client.recordPayment({'studentId': 'st1', 'amount': 500});
    expect(adapter.captured.last.headers['Authorization'], 'Bearer tok-access');
    expect(adapter.captured.last.headers['Idempotency-Key'], isNotEmpty);

    final students = await client.getStudents(search: 'Thoiba');
    expect(students, hasLength(1));
    expect(students.first.admissionNumber, 'ADM-1');
  });

  test('maps structured API errors to OmegaApiException', () async {
    final adapter = _MockAdapter((_) => ResponseBody.fromString(
          jsonEncode({'code': 'FORBIDDEN', 'message': 'Guardian access denied.', 'traceId': 'tr-99'}),
          403,
          headers: {'content-type': ['application/json']},
        ));
    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    await expectLater(
      () => client.getStudentDetail('other-child'),
      throwsA(isA<OmegaApiException>()
          .having((e) => e.statusCode, 'statusCode', 403)
          .having((e) => e.code, 'code', 'FORBIDDEN')
          .having((e) => e.traceId, 'traceId', 'tr-99')),
    );
  });

  test('calls P1 payroll and library endpoints cleanly', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path.contains('/library/titles')) {
        return ResponseBody.fromString(
          jsonEncode([{'id': 't1', 'title': 'Manipuri Grammar'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'id': 'run-1', 'status': 'Posted'}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    final titles = await client.getLibraryTitles();
    expect(titles.first['title'], 'Manipuri Grammar');
    final posted = await client.postPayrollRun('run-1');
    expect(posted['status'], 'Posted');
  });
}
