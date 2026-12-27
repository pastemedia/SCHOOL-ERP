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
  test('student search follows all cursors and preserves section and query', () async {
    final adapter = _MockAdapter((opts) {
      final q = opts.queryParameters;
      expect(q['search'], 'Devi');
      expect(q['sectionId'], 'a');
      final page = int.parse(q['cursor'] as String? ?? '0');
      return ResponseBody.fromString(jsonEncode({
        'items': [{'id': 's$page', 'fullName': 'Devi', 'admissionNumber': 'ADM-$page'}],
        'nextCursor': page == 2 ? null : '${page + 1}',
      }), 200, headers: {'content-type': ['application/json']});
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://localhost', dio: dio);
    final rows = await client.getStudents(sectionId: 'a', search: 'Devi', pageSize: 1);
    expect(rows.map((s) => s.id), ['s0', 's1', 's2']);
  });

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

  test('calls MFA, audit chain/listing, and backup endpoints with Bearer header', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/auth/mfa/enroll') {
        return ResponseBody.fromString(
          jsonEncode({'secretBase32': 'JBSWY3DPEHPK3PXP', 'otpAuthUri': 'otpauth://totp/test', 'qrPngBase64': ''}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/auth/mfa/verify') {
        return ResponseBody.fromString(
          jsonEncode({'mfaEnabled': true}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/audit-events/verify-chain') {
        return ResponseBody.fromString(
          jsonEncode({'valid': true, 'totalEvents': 5, 'message': 'Audit hash chain verified intact.'}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/audit-events') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'a1', 'action': 'MfaEnabled', 'outcome': 'Success'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/backups/run') {
        return ResponseBody.fromString(
          jsonEncode({'id': 'b1', 'status': 'Completed', 'isVerified': true, 'bundleSha256': 'abc'}),
          201,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode([{'id': 'b1', 'fileName': 'school.obkp', 'isVerified': true}]),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);
    client.setTokens('bearer-xyz', 'refresh-xyz');

    final enroll = await client.enrollMfa();
    expect(enroll['secretBase32'], 'JBSWY3DPEHPK3PXP');
    expect(adapter.captured.last.headers['Authorization'], 'Bearer bearer-xyz');

    final verify = await client.verifyMfa('123456');
    expect(verify['mfaEnabled'], isTrue);

    final chain = await client.verifyAuditChain();
    expect(chain['valid'], isTrue);
    expect(chain['totalEvents'], 5);

    final events = await client.getAuditEvents(limit: 20);
    expect(events.first['action'], 'MfaEnabled');

    final run = await client.runBackup('StrongPassphrase2026!');
    expect(run['status'], 'Completed');
    expect(adapter.captured.last.headers['Idempotency-Key'], isNotEmpty);

    final backups = await client.getBackups();
    expect(backups.first['fileName'], 'school.obkp');
  });

  test('calls dashboard summary, report jobs, cash/fiscal, employee and library loan endpoints', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/dashboard/summary') {
        return ResponseBody.fromString(
          jsonEncode({'dbStatus': 'up', 'activeStudents': 642, 'totalReceivables': 125000}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/reports/jobs') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'j1', 'jobType': 'ReportExport', 'status': 'Completed'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/finance/cash-sessions' || opts.path == '/api/v1/finance/fiscal-periods') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'x1', 'name': 'Current'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'id': 'ok-1', 'status': 'Created'}),
        201,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    final summary = await client.getDashboardSummary();
    expect(summary['activeStudents'], 642);
    final jobs = await client.getReportJobs();
    expect(jobs.single.status, 'Completed');
    expect((await client.getCashSessions()).single['id'], 'x1');
    expect((await client.getFiscalPeriods()).single['id'], 'x1');
    expect((await client.createEmployee({'employeeCode': 'E1'}))['id'], 'ok-1');
    expect((await client.issueLibraryLoan({'copyId': 'c1'}))['id'], 'ok-1');
  });

  test('calls Teacher UAT endpoints (assignedOnly sections, teacher timetable, exam marks, LMS subs, self leave & payslips, attendance correction)', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/sections' ||
          opts.path == '/api/v1/timetable/slots' ||
          opts.path == '/api/v1/exams/ex-1/marks' ||
          opts.path == '/api/v1/lms/assignments/a-1/submissions' ||
          opts.path == '/api/v1/payroll/payslips/mine') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'item-1', 'status': 'OK'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'id': 'mut-1', 'status': 'Saved'}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    final secs = await client.getSections(assignedOnly: true);
    expect(secs.single['id'], 'item-1');
    expect(adapter.captured.last.queryParameters['assignedOnly'], isTrue);

    final slots = await client.getTimetableSlots(teacherUserId: 'u-teacher');
    expect(slots.single['id'], 'item-1');
    expect(adapter.captured.last.queryParameters['teacherUserId'], 'u-teacher');

    final marks = await client.getExamMarks('ex-1', sectionId: 'sec-1', examSubjectId: 'sub-1');
    expect(marks.single['id'], 'item-1');
    expect(adapter.captured.last.queryParameters['sectionId'], 'sec-1');
    expect(adapter.captured.last.queryParameters['examSubjectId'], 'sub-1');

    final subs = await client.getLmsSubmissions('a-1');
    expect(subs.single['id'], 'item-1');

    final slips = await client.getMyPayslips();
    expect(slips.single['id'], 'item-1');

    final leave = await client.createStaffLeave({'employeeId': '00000000-0000-0000-0000-000000000000', 'leaveType': 'Casual'});
    expect(leave['id'], 'mut-1');

    final corrected = await client.correctAttendance('rec-1', newStatus: 3, reason: 'Medical note');
    expect(corrected['id'], 'mut-1');
    expect(adapter.captured.last.path, '/api/v1/attendance/rec-1/correct');
  });

  test('calls Parent Portal overview, student attendance, receipts, and parses NoticeDto.isAcknowledgedByMe', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/parent/overview') {
        return ResponseBody.fromString(
          jsonEncode({'children': [{'studentId': 'st-1', 'fullName': 'Thoiba Singh', 'attendancePercentage': 95.0, 'canViewFinance': true}]}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/students/st-1/attendance') {
        return ResponseBody.fromString(
          jsonEncode({'studentId': 'st-1', 'summary': {'total': 2, 'present': 2, 'attendancePercentage': 100.0}, 'records': [{'id': 'a1', 'sessionDate': '2026-04-12', 'status': 'Present'}]}),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/students/st-1/receipts') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'rc-1', 'receiptNumber': 'RCP-2026-00001', 'amount': 1500}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode([{'id': 'n1', 'title': 'PTM', 'body': 'Saturday', 'priority': 'High', 'publishedAtUtc': '2026-04-12', 'isAcknowledgedByMe': true}]),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);

    final overview = await client.getParentOverview();
    expect((overview['children'] as List).single['studentId'], 'st-1');

    final att = await client.getStudentAttendance('st-1', year: 2026, month: 4);
    expect(att['summary']['attendancePercentage'], 100.0);
    expect(adapter.captured.last.queryParameters['month'], 4);

    final receipts = await client.getStudentReceipts('st-1');
    expect(receipts.single['receiptNumber'], 'RCP-2026-00001');

    final notices = await client.getNotices();
    expect(notices.single.isAcknowledgedByMe, isTrue);
  });

  test('deduplicates concurrent 401 refreshes into a single /auth/refresh call', () async {
    var refreshCalls = 0;
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/auth/refresh') {
        refreshCalls++;
        return ResponseBody.fromString(
          jsonEncode({
            'accessToken': 'new-access',
            'refreshToken': 'new-refresh',
            'userId': 'u1',
            'schoolId': 's1',
            'roles': ['SchoolAdmin'],
          }),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.headers['Authorization'] == 'Bearer old-access') {
        return ResponseBody.fromString(
          jsonEncode({'code': 'UNAUTHORIZED', 'message': 'Expired'}),
          401,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'ok': true, 'path': opts.path}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);
    client.setTokens('old-access', 'old-refresh');

    final results = await Future.wait([
      client.getMe(),
      client.getDashboardSummary(),
      client.getParentOverview(),
    ]);

    expect(refreshCalls, 1);
    expect(results, hasLength(3));
    expect(results.every((r) => r['ok'] == true), isTrue);
    expect(client.accessToken, 'new-access');
    expect(client.refreshToken, 'new-refresh');
  });

  test('does not loop infinitely when retried request also returns 401', () async {
    var refreshCalls = 0;
    var targetCalls = 0;
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/auth/refresh') {
        refreshCalls++;
        return ResponseBody.fromString(
          jsonEncode({
            'accessToken': 'still-rejected',
            'refreshToken': 'new-refresh',
          }),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      targetCalls++;
      return ResponseBody.fromString(
        jsonEncode({'code': 'UNAUTHORIZED', 'message': 'Still unauthorized'}),
        401,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);
    client.setTokens('old-access', 'old-refresh');

    await expectLater(
      () => client.getMe(),
      throwsA(isA<OmegaApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
    expect(refreshCalls, 1);
    expect(targetCalls, 2);
  });

  test('calls Milestone 11 attachment, service billing, question paper, and assessment endpoints', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/attachments/att-1' || opts.path == '/api/v1/question-papers/qp-1/pdf') {
        return ResponseBody.fromBytes(
          utf8.encode('%PDF-1.4'),
          200,
          headers: {'content-type': ['application/pdf']},
        );
      }
      if (opts.path == '/api/v1/question-papers' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'qp-1', 'paperCode': 'QP-2026-00001', 'title': 'Math Mid-Term'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/assessments' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'asm-1', 'title': 'Unit 1 Quiz', 'isPublished': true}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/assessments/asm-1/attempts') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'at-1', 'autoScore': 10, 'finalScore': 10}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'ok': true, 'path': opts.path, 'createdInvoices': 1, 'status': 'Approved'}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);
    client.setTokens('tok', 'ref');

    final attBytes = await client.downloadAttachment('att-1');
    expect(attBytes, isNotEmpty);

    final hst = await client.runHostelInvoiceRun({'academicYearId': 'ay1', 'billingPeriod': '2026-04-HST'});
    expect(hst['createdInvoices'], 1);

    final trn = await client.runTransportInvoiceRun({'academicYearId': 'ay1', 'billingPeriod': '2026-04-TRN'});
    expect(trn['createdInvoices'], 1);

    final adhoc = await client.createAdHocInvoice({'studentId': 's1', 'amount': 500});
    expect(adhoc['ok'], isTrue);

    final papers = await client.getQuestionPapers();
    expect(papers.single['paperCode'], 'QP-2026-00001');
    final createdPaper = await client.createQuestionPaper({'title': 'Math'});
    expect(createdPaper['ok'], isTrue);
    final approvedPaper = await client.approveQuestionPaper('qp-1', releaseToStudents: true);
    expect(approvedPaper['status'], 'Approved');
    final qpPdf = await client.downloadQuestionPaperPdf('qp-1');
    expect(qpPdf, isNotEmpty);

    final assessments = await client.getAssessments();
    expect(assessments.single['title'], 'Unit 1 Quiz');
    await client.createAssessment({'title': 'Quiz 2'});
    await client.publishAssessment('asm-1');
    await client.submitAssessment('asm-1', {'studentId': 's1', 'answers': []});
    final attempts = await client.getAssessmentAttempts('asm-1');
    expect(attempts.single['autoScore'], 10);
    await client.gradeAssessmentAttempt('at-1', {'finalScore': 9.5});
  });

  test('calls Milestone 12 Tally XML, UDISE+/APAAR, online payment gateway, biometric import, and report card format endpoints', () async {
    final adapter = _MockAdapter((opts) {
      if (opts.path == '/api/v1/finance/exports/tally-xml' ||
          opts.path == '/api/v1/exports/udise-students' ||
          opts.path == '/api/v1/exports/apaar-roster' ||
          opts.path == '/api/v1/results/rev-1/report-card/pdf') {
        return ResponseBody.fromBytes(
          utf8.encode('OK-BYTES'),
          200,
          headers: {'content-type': ['application/octet-stream']},
        );
      }
      if (opts.path == '/api/v1/fees/gateway-config' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'provider': 'Razorpay', 'isEnabled': true, 'hasWebhookSecret': true}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/fees/online-orders' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'ord-1', 'orderNumber': 'PGO-2026-000001', 'status': 'Created'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/attendance/biometric/devices' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'deviceCode': 'GATE-01', 'name': 'Main Gate'}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      if (opts.path == '/api/v1/attendance/biometric/logs' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode([{'id': 'log-1', 'matchedStudents': 2}]),
          200,
          headers: {'content-type': ['application/json']},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'ok': true, 'matchedStudents': 2, 'status': 'reconciled', 'totalActiveStudents': 10}),
        200,
        headers: {'content-type': ['application/json']},
      );
    });

    final dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:54800'));
    dio.httpClientAdapter = adapter;
    final client = OmegaApiClient(baseUrl: 'https://127.0.0.1:54800', dio: dio);
    client.setTokens('tok', 'ref');

    expect(await client.downloadTallyXml(fromDate: '2026-04-01'), isNotEmpty);
    expect(await client.downloadUdiseStudentsCsv(), isNotEmpty);
    expect(await client.downloadApaarRosterCsv(onlyMissing: true), isNotEmpty);
    expect(adapter.captured.last.queryParameters['onlyMissing'], isTrue);
    expect((await client.getComplianceSummary())['totalActiveStudents'], 10);

    expect((await client.getPaymentGatewayConfigs()).single['provider'], 'Razorpay');
    await client.savePaymentGatewayConfig({'provider': 'Razorpay', 'isEnabled': true});
    await client.createOnlinePaymentOrder({'studentId': 's1', 'invoiceId': 'i1'});
    expect((await client.getOnlinePaymentOrders()).single['orderNumber'], 'PGO-2026-000001');
    final rec = await client.reconcileOnlinePaymentOrder('ord-1', externalReference: 'UTR123');
    expect(rec['status'], 'reconciled');

    expect((await client.getBiometricDevices()).single['deviceCode'], 'GATE-01');
    await client.saveBiometricDevice({'deviceCode': 'GATE-01', 'name': 'Gate'});
    final imp = await client.importBiometricAttendanceCsv('admission_number,date,in_time\nA1,2026-04-01,08:15', dryRun: true);
    expect(imp['matchedStudents'], 2);
    expect((await client.getBiometricImportLogs()).single['matchedStudents'], 2);

    expect(await client.downloadReportCardPdf('rev-1', format: 'nep2020'), isNotEmpty);
    expect(adapter.captured.last.queryParameters['format'], 'nep2020');
  });
}

