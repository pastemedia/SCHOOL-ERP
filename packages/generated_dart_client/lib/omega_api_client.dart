library omega_api_client;

import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'src/tls_pinning_stub.dart'
    if (dart.library.io) 'src/tls_pinning_io.dart';

class OmegaApiException implements Exception {
  final int statusCode;
  final String code;
  final String message;
  final String? traceId;

  const OmegaApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.traceId,
  });

  @override
  String toString() => 'OmegaApiException($statusCode $code): $message';
}

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  final String? userId;
  final String? schoolId;
  final String? academicYearId;
  final String? fullName;
  final List<String> roles;

  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    this.userId,
    this.schoolId,
    this.academicYearId,
    this.fullName,
    this.roles = const [],
  });

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String,
        userId: (json['userId'] ?? json['adminUserId'])?.toString(),
        schoolId: json['schoolId']?.toString(),
        academicYearId: json['academicYearId']?.toString(),
        fullName: json['fullName']?.toString(),
        roles: (json['roles'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      );
}

class StudentSummary {
  final String id;
  final String admissionNumber;
  final String fullName;
  final String? localScriptName;
  final String? meiteiMayekName;
  final String? rollNumber;
  final String? emergencyPhone;
  final String status;
  final int rowVersion;

  const StudentSummary({
    required this.id,
    required this.admissionNumber,
    required this.fullName,
    this.localScriptName,
    this.meiteiMayekName,
    this.rollNumber,
    this.emergencyPhone,
    this.status = 'Active',
    this.rowVersion = 1,
  });

  factory StudentSummary.fromJson(Map<String, dynamic> json) => StudentSummary(
        id: json['id'].toString(),
        admissionNumber: json['admissionNumber']?.toString() ?? '',
        fullName: json['fullName']?.toString() ?? '',
        localScriptName: json['localScriptName']?.toString(),
        meiteiMayekName: json['meiteiMayekName']?.toString(),
        rollNumber: json['rollNumber']?.toString(),
        emergencyPhone: json['emergencyPhone']?.toString(),
        status: json['status']?.toString() ?? 'Active',
        rowVersion: (json['rowVersion'] as num?)?.toInt() ?? 1,
      );
}

class InvoiceSummary {
  final String id;
  final String? studentId;
  final String invoiceNumber;
  final String billingPeriod;
  final num totalAmount;
  final num concessionAmount;
  final num paidAmount;
  final num balanceAmount;
  final String status;

  const InvoiceSummary({
    required this.id,
    this.studentId,
    required this.invoiceNumber,
    required this.billingPeriod,
    required this.totalAmount,
    required this.concessionAmount,
    required this.paidAmount,
    required this.balanceAmount,
    required this.status,
  });

  factory InvoiceSummary.fromJson(Map<String, dynamic> json) => InvoiceSummary(
        id: json['id'].toString(),
        studentId: json['studentId']?.toString(),
        invoiceNumber: json['invoiceNumber']?.toString() ?? '',
        billingPeriod: json['billingPeriod']?.toString() ?? '',
        totalAmount: (json['totalAmount'] as num?) ?? 0,
        concessionAmount: (json['concessionAmount'] as num?) ?? 0,
        paidAmount: (json['paidAmount'] as num?) ?? 0,
        balanceAmount: (json['balanceAmount'] as num?) ?? 0,
        status: json['status']?.toString() ?? 'Issued',
      );
}

class NoticeDto {
  final String id;
  final String title;
  final String body;
  final String priority;
  final String publishedAtUtc;
  final bool isAcknowledgedByMe;

  const NoticeDto({
    required this.id,
    required this.title,
    required this.body,
    required this.priority,
    required this.publishedAtUtc,
    this.isAcknowledgedByMe = false,
  });

  factory NoticeDto.fromJson(Map<String, dynamic> json) => NoticeDto(
        id: json['id'].toString(),
        title: json['title']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        priority: json['priority']?.toString() ?? 'Normal',
        publishedAtUtc: json['publishedAtUtc']?.toString() ?? '',
        isAcknowledgedByMe: json['isAcknowledgedByMe'] == true,
      );
}

class ReportJobDto {
  final String id;
  final String jobType;
  final String status;
  final String? resultFileName;
  final String? resultContentType;
  final String? errorMessage;

  const ReportJobDto({
    required this.id,
    required this.jobType,
    required this.status,
    this.resultFileName,
    this.resultContentType,
    this.errorMessage,
  });

  factory ReportJobDto.fromJson(Map<String, dynamic> json) => ReportJobDto(
        id: (json['id'] ?? json['jobId']).toString(),
        jobType: json['jobType']?.toString() ?? 'ReportExport',
        status: json['status']?.toString() ?? 'Queued',
        resultFileName: json['resultFileName']?.toString(),
        resultContentType: json['resultContentType']?.toString(),
        errorMessage: json['errorMessage']?.toString(),
      );
}

/// Typed HTTP client for Omega School ERP `/api/v1`.
class OmegaApiClient {
  Future<List<Map<String, dynamic>>> deliveryStatus() => _guard(() async =>
      (await _dio.get<List<dynamic>>('/api/v1/access/delivery')).data!.cast<Map<String, dynamic>>());

  Future<Map<String,dynamic>> accessLinks() => _guard(() async =>
      (await _dio.get<Map<String,dynamic>>('/api/v1/access/links')).data!);
  Future<void> changeAccess(String section,String id,Map<String,dynamic> body) => _guard(() async {
    await _dio.post('/api/v1/access/$section/$id',data:body);
  });
  Future<List<Map<String,dynamic>>> guardianAccounts() => _guard(() async =>
      (await _dio.get<List<dynamic>>('/api/v1/guardian-accounts')).data!.cast<Map<String,dynamic>>());
  Future<void> openFiscalYear(int year) => _guard(() async {
    await _dio.post('/api/v1/finance/fiscal-periods/open/$year');
  });
  Future<List<Map<String, dynamic>>> chatRooms() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/chat/rooms');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> messages(String room, {String? before, String? latest}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/chat/$room/messages',
            queryParameters: {if (before != null) 'before': before, if (latest != null) 'latest': latest});
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<bool> waitForChat(String room, String? latest) => _guard(() async {
    final response = await _dio.get('/api/v1/chat/$room/wait',
        queryParameters: {if(latest!=null)'latest':latest});
    return response.statusCode == 200;
  });
  Future<void> chatAction(String room, String action, {Map<String,dynamic>? data, bool? remove}) => _guard(() async {
    await _dio.post('/api/v1/chat/$room/$action',data:data,queryParameters:{if(remove!=null)'remove':remove});
  });
  Future<Map<String, dynamic>> sendChat(String room, String clientId, String body,{String? replyTo}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/chat/$room/messages',
            data: {'body': body, 'clientId': clientId,if(replyTo!=null)'replyTo':replyTo});
        return res.data!;
      });
  final Dio _dio;
  final Uuid _uuid = const Uuid();
  String? _accessToken;
  String? _refreshToken;
  Future<bool>? _refreshInFlight;
  FutureOr<void> Function(AuthTokens tokens)? onTokensRefreshed;
  OmegaApiException? sessionRejection;

  OmegaApiClient({
    required String baseUrl,
    String? certPinSha256,
    Dio? dio,
    this.onTokensRefreshed,
  }) : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 25),
              headers: {'Accept': 'application/json'},
            )) {
    configurePinnedTlsAdapter(_dio, certPinSha256);
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (_accessToken != null && _accessToken!.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $_accessToken';
        }
        if ((options.method == 'POST' || options.method == 'PUT') &&
            !options.headers.containsKey('Idempotency-Key') &&
            !options.path.contains('/auth/') &&
            !options.path.contains('/bootstrap')) {
          options.headers['Idempotency-Key'] = _uuid.v4();
        }
        handler.next(options);
      },
      onError: (err, handler) async {
        final path = err.requestOptions.path;
        final alreadyRetried = err.requestOptions.extra['_authRetried'] == true;
        final isAuthPath = path.contains('/auth/') || path.contains('/pairing/redeem');
        if (err.response?.statusCode == 401 &&
            !alreadyRetried &&
            !isAuthPath &&
            _refreshToken != null &&
            _refreshToken!.isNotEmpty) {
          // A concurrent request may have already rotated this access token.
          final refreshedOk = (err.requestOptions.headers['Authorization'] != 'Bearer $_accessToken' &&
              _accessToken != null) || await _refreshSingleFlight();
          if (refreshedOk) {
            try {
              err.requestOptions.extra['_authRetried'] = true;
              err.requestOptions.headers['Authorization'] = 'Bearer $_accessToken';
              final retry = await _dio.fetch(err.requestOptions);
              return handler.resolve(retry);
            } on DioException catch (retryErr) {
              return handler.next(retryErr);
            } catch (_) {
              // Fall through with original 401
            }
          }
        }
        handler.next(err);
      },
    ));
  }

  Future<bool> _refreshSingleFlight() {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    final tokenToUse = _refreshToken;
    if (tokenToUse == null || tokenToUse.isEmpty) {
      return Future.value(false);
    }
    final future = () async {
      try {
        final refreshed = await refreshSession(tokenToUse);
        if (_refreshToken != tokenToUse) return false;
        _accessToken = refreshed.accessToken;
        _refreshToken = refreshed.refreshToken;
        await onTokensRefreshed?.call(refreshed);
        return true;
      } on OmegaApiException catch (e) {
        // A connection error, throttling or a gateway failure is not a logout.
        if (e.statusCode == 401 && (e.code == 'UNAUTHORIZED' || e.code == 'DEVICE_REVOKED') &&
            _refreshToken == tokenToUse) {
          sessionRejection = e;
          _accessToken = null;
          _refreshToken = null;
        }
        return false;
      } catch (_) {
        return false;
      }
    }();
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    });
    return future;
  }

  void setTokens(String? accessToken, String? refreshToken) {
    sessionRejection = null;
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;

  OmegaApiException _mapError(DioException e) {
    final status = e.response?.statusCode ?? 0;
    if (status == 429) {
      return OmegaApiException(statusCode: status, code: 'RATE_LIMITED',
          message: 'Too many requests. Wait one minute before trying again.');
    }
    final data = e.response?.data;
    if (data is Map<String, dynamic>) {
      return OmegaApiException(
        statusCode: status,
        code: data['code']?.toString() ?? 'API_ERROR',
        message: data['message']?.toString() ?? e.message ?? 'Request failed.',
        traceId: data['traceId']?.toString(),
      );
    }
    return OmegaApiException(
      statusCode: status,
      code: 'NETWORK_ERROR',
      message: e.message ?? 'Network request failed.',
    );
  }

  Future<T> _guard<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  // ---- Health / Bootstrap / Auth ----
  Future<Map<String, dynamic>> getHealthReady() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/health/ready');
        return res.data ?? {};
      });

  Future<AuthTokens> bootstrapSchool({
    required String bootstrapToken,
    required String schoolName,
    required String board,
    required String city,
    required String state,
    required String academicYearCode,
    required String academicYearStart,
    required String academicYearEnd,
    required String defaultLanguage,
    required String adminFullName,
    required String adminEmail,
    required String adminPassword,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/bootstrap', data: {
          'bootstrapToken': bootstrapToken,
          'schoolName': schoolName,
          'board': board,
          'city': city,
          'state': state,
          'academicYearCode': academicYearCode,
          'academicYearStart': academicYearStart,
          'academicYearEnd': academicYearEnd,
          'defaultLanguage': defaultLanguage,
          'adminFullName': adminFullName,
          'adminEmail': adminEmail,
          'adminPassword': adminPassword,
        });
        final tokens = AuthTokens.fromJson(res.data!);
        setTokens(tokens.accessToken, tokens.refreshToken);
        return tokens;
      });

  Future<AuthTokens> login(String userNameOrEmail, String password, {String? totpCode, String? deviceId}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/auth/login', data: {
          'userNameOrEmail': userNameOrEmail,
          'password': password,
          if (totpCode != null && totpCode.isNotEmpty) 'totpCode': totpCode,
          if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
        });
        final tokens = AuthTokens.fromJson(res.data!);
        setTokens(tokens.accessToken, tokens.refreshToken);
        return tokens;
      });

  Future<AuthTokens> refreshSession(String refreshToken) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/auth/refresh', data: {'refreshToken': refreshToken});
        return AuthTokens.fromJson(res.data!);
      });

  Future<void> logout() async {
    if (_refreshToken == null) return;
    try {
      await _dio.post('/api/v1/auth/logout', data: {'refreshToken': _refreshToken});
    } finally {
      setTokens(null, null);
    }
  }

  Future<void> checkSession() => _guard(() async {
        await _dio.get<Map<String, dynamic>>('/api/v1/me', queryParameters: {'sessionOnly': 'true'});
      });

  Future<Map<String, dynamic>> getMe() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/me');
        return res.data ?? {};
      });

  // ---- MFA, Audit & Encrypted Backups ----
  Future<Map<String, dynamic>> enrollMfa() => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/auth/mfa/enroll');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> verifyMfa(String totpCode) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/auth/mfa/verify', data: {'totpCode': totpCode});
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> verifyAuditChain() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/audit-events/verify-chain');
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getAuditEvents({int limit = 50}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/audit-events', queryParameters: {'limit': limit});
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getBackups() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/backups');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> runBackup(String recoveryPassphrase) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/backups/run',
          data: {'recoveryPassphrase': recoveryPassphrase},
        );
        return res.data ?? {};
      });

  // ---- Pairing ----
  Future<Map<String, dynamic>> createPairingToken({String? endpoint, String? suggestedLabel, int validMinutes = 10}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/pairing/tokens', data: {
          if (endpoint != null && endpoint.isNotEmpty) 'endpoint': endpoint,
          if (suggestedLabel != null && suggestedLabel.isNotEmpty) 'suggestedLabel': suggestedLabel,
          'validMinutes': validMinutes,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> redeemPairingToken({
    required String token,
    required String deviceName,
    required String platform,
    String appVersion = '1.0.0',
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/pairing/redeem', data: {
          'token': token,
          'deviceName': deviceName,
          'platform': platform,
          'appVersion': appVersion,
        });
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getPairedDevices() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/pairing/devices');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<void> restorePairedDevice(String id) => _guard(() async {
        await _dio.post('/api/v1/pairing/devices/$id/restore');
      });

  Future<void> revokePairedDevice(String id) => _guard(() async {
        await _dio.post('/api/v1/pairing/devices/$id/revoke');
      });

  // ---- School Config (SCH) ----
  Future<Map<String, dynamic>> getSchool() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/school');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> updateSchool(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.put<Map<String, dynamic>>('/api/v1/school', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getAcademicYears() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/academic-years');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createAcademicYear(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/academic-years', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> archiveAcademicYear(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/academic-years/$id/archive');
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getGradeLevels() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/grade-levels');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createGradeLevel({required String code, required String name, required int sortOrder}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/grade-levels', data: {
          'code': code,
          'name': name,
          'sortOrder': sortOrder,
        });
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getSections({String? academicYearId, bool? assignedOnly}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/sections', queryParameters: {
          if (academicYearId != null) 'academicYearId': academicYearId,
          if (assignedOnly != null) 'assignedOnly': assignedOnly,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createSection(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/sections', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getSubjects() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/subjects');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createSubject({required String code, required String name, bool isOptional = false}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/subjects', data: {
          'code': code,
          'name': name,
          'isOptional': isOptional,
        });
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getUsers() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/users');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createUser({
    required String fullName,
    required String email,
    required String password,
    required List<String> roles,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/users', data: {
          'fullName': fullName,
          'email': email,
          'password': password,
          'roles': roles,
        });
        return res.data ?? {};
      });

  // ---- Admissions (ADM) ----
  Future<List<Map<String, dynamic>>> getApplications() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/admissions/applications');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createApplication(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/admissions/applications', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> approveApplication(String id, {String? targetSectionId, String? notes}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/admissions/$id/approve', data: {
          if (targetSectionId != null) 'targetSectionId': targetSectionId,
          if (notes != null) 'notes': notes,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> previewCsvImport(String csvBody) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/admissions/import/preview',
          data: csvBody,
          options: Options(contentType: 'text/csv'),
        );
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> commitCsvImport(String batchId) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/admissions/import/$batchId/commit');
        return res.data ?? {};
      });

  // ---- Students & Guardians (STU / GUA) ----
  Future<List<StudentSummary>> getStudents({String? search, String? sectionId, int pageSize = 50}) =>
      _guard(() async {
        final students = <StudentSummary>[];
        final seen = <String>{};
        String? cursor;
        do {
          final res = await _dio.get<Map<String, dynamic>>('/api/v1/students', queryParameters: {
            if (search != null && search.isNotEmpty) 'search': search,
            if (sectionId != null && sectionId.isNotEmpty) 'sectionId': sectionId,
            if (cursor != null) 'cursor': cursor,
            'pageSize': pageSize,
          });
          final items = res.data!['items'] as List<dynamic>;
          students.addAll(items.map((e) => StudentSummary.fromJson(e as Map<String, dynamic>)));
          cursor = res.data!['nextCursor'] as String?;
          if (cursor != null && !seen.add(cursor)) {
            throw const FormatException('Student list returned a repeated cursor.');
          }
        } while (cursor != null);
        return students;
      });

  Future<Map<String, dynamic>> getStudentDetail(String id) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/students/$id');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createStudent(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/students', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> transferEnrolment(String enrolmentId, Map<String, dynamic> body) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/enrolments/$enrolmentId/transfer', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> withdrawStudent(String studentId, {required String withdrawalDate, required String reason}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/students/$studentId/withdraw', data: {
          'withdrawalDate': withdrawalDate,
          'reason': reason,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createGuardian(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/guardians', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> linkGuardian(String guardianId, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/guardians/$guardianId/links', data: body);
        return res.data ?? {};
      });

  // ---- Attendance (ATT) ----
  Future<Map<String, dynamic>> getSectionAttendance(String sectionId, {String? date, String sessionSlot = 'Morning'}) =>
      _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/sections/$sectionId/attendance', queryParameters: {
          if (date != null) 'date': date,
          'sessionSlot': sessionSlot,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> saveAttendanceBatch(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/attendance/batch', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> correctAttendance(String recordId, {required int newStatus, required String reason}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/attendance/$recordId/correct', data: {
          'newStatus': newStatus,
          'reason': reason,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> getAttendanceMonthlySummary({required String sectionId, required int year, required int month}) =>
      _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/attendance/monthly-summary', queryParameters: {
          'sectionId': sectionId,
          'year': year,
          'month': month,
        });
        return res.data ?? {};
      });

  // ---- Fees & Finance (FEE / ACC) ----
  Future<List<Map<String, dynamic>>> getFeeHeads() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/heads');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createFeeHead({required String code, required String name}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/heads', data: {'code': code, 'name': name});
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getFeePlans() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/plans');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createFeePlan(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/plans', data: body);
        return res.data ?? {};
      });

  Future<List<InvoiceSummary>> getInvoices({String? studentId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/invoices', queryParameters: {
          if (studentId != null) 'studentId': studentId,
        });
        return (res.data ?? []).map((e) => InvoiceSummary.fromJson(e as Map<String, dynamic>)).toList();
      });

  Future<Map<String, dynamic>> runInvoiceBatch(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/invoice-runs', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> recordPayment(Map<String, dynamic> body, {String? idempotencyKey}) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/payments',
          data: body,
          options: idempotencyKey == null ? null : Options(headers: {'Idempotency-Key': idempotencyKey}),
        );
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getRefunds() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/refunds');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<void> requestRefund(Map<String, dynamic> data) => _guard(() async {
        await _dio.post('/api/v1/fees/refunds', data: data);
      });

  Future<void> confirmRefund(String id, String reference) => _guard(() async {
        await _dio.post('/api/v1/fees/refunds/$id/approve', data: {'reason': reference});
      });

  Future<Map<String, dynamic>> reversePayment(String paymentId, String reason) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/payments/$paymentId/reverse', data: {'reason': reason});
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> openCashSession(num openingCash) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/finance/cash-sessions/open', data: {'openingCash': openingCash});
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> closeCashSession(String id, num countedCash, {String? notes}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/finance/cash-sessions/$id/close', data: {
          'countedCash': countedCash,
          if (notes != null) 'notes': notes,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> getTrialBalance() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/finance/trial-balance');
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getLedger({String? accountId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/finance/ledger', queryParameters: {
          if (accountId != null) 'accountId': accountId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  // ---- Exams (EXM) ----
  Future<void> createGradingScheme(Map<String,dynamic> data) => _guard(() async {
        await _dio.post('/api/v1/exams/grading-schemes',data:data);
      });

  Future<Uint8List> enrolmentCertificates(String sectionId) =>
      _downloadBytes('/api/v1/sections/$sectionId/enrolment-certificates/pdf');

  Future<List<Map<String, dynamic>>> getGradingSchemes() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/exams/grading-schemes');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getExams() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/exams');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createExam(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/exams', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getExamMarks(
    String examId, {
    required String sectionId,
    String? examSubjectId,
  }) =>
      _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/exams/$examId/marks', queryParameters: {
          'sectionId': sectionId,
          if (examSubjectId != null) 'examSubjectId': examSubjectId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> saveMarks(String examId, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/exams/$examId/marks', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> reviewResults(String examId) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/results/$examId/review');
        return res.data!;
      });

  Future<Map<String, dynamic>> publishResults(String examId, {String? correctionReason, int? expectedRevision, int? expectedMarksVersion}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/results/$examId/publish', data: {
          if (expectedRevision != null) 'expectedRevision': expectedRevision,
          if (expectedMarksVersion != null) 'expectedMarksVersion': expectedMarksVersion,
          if (correctionReason != null && correctionReason.isNotEmpty) 'correctionReason': correctionReason,
        });
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> transcript(String studentId) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/students/$studentId/transcript');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getStudentResults(String studentId) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/students/$studentId/results');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  // ---- Docs & Binary PDFs (DOC) ----
  Future<List<Map<String, dynamic>>> getTemplates() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/templates');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Uint8List> _downloadBytes(String path, {Map<String, dynamic>? queryParameters}) => _guard(() async {
        final res = await _dio.get<List<int>>(
          path,
          queryParameters: queryParameters,
          options: Options(responseType: ResponseType.bytes),
        );
        return Uint8List.fromList(res.data ?? []);
      });

  Future<Uint8List> downloadReceiptPdf(String receiptId) => _downloadBytes('/api/v1/receipts/$receiptId/pdf');
  Future<Uint8List> downloadReportCardPdf(String revisionId, {String? format}) => _downloadBytes(
        '/api/v1/results/$revisionId/report-card/pdf',
        queryParameters: format != null && format.isNotEmpty ? {'format': format} : null,
      );
  Future<Uint8List> downloadIdCardPdf(String studentId) => _downloadBytes('/api/v1/students/$studentId/id-card/pdf');

  // ---- Notices & Reports (MSG / RPT) ----
  Future<List<NoticeDto>> getNotices() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/notices');
        return (res.data ?? []).map((e) => NoticeDto.fromJson(e as Map<String, dynamic>)).toList();
      });

  Future<Map<String, dynamic>> createNotice({
    required String title,
    required String body,
    String priority = 'Normal',
    String targetType = 'School',
    String? targetValue,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/notices', data: {
          'title': title,
          'body': body,
          'priority': priority,
          'targetType': targetType,
          if (targetValue != null) 'targetValue': targetValue,
        });
        return res.data ?? {};
      });

  Future<void> acknowledgeNotice(String id) => _guard(() async {
        await _dio.post('/api/v1/notices/$id/acknowledge');
      });

  Future<ReportJobDto> queueReportJob({required String reportType, String format = 'csv'}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/reports/jobs', data: {
          'reportType': reportType,
          'format': format,
        });
        return ReportJobDto.fromJson(res.data ?? {});
      });

  Future<ReportJobDto> getJobStatus(String jobId) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/jobs/$jobId');
        return ReportJobDto.fromJson(res.data ?? {});
      });

  Future<Uint8List> downloadJobResult(String jobId) => _downloadBytes('/api/v1/jobs/$jobId/download');

  // ---- Sync ----
  Future<Map<String, dynamic>> getSyncBaseline() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/sync/baseline');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> syncCommands({
    required String deviceId,
    required List<Map<String, dynamic>> commands,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/sync/commands', data: {
          'deviceId': deviceId,
          'commands': commands,
        });
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> syncChanges({required int cursor, String? scopeHash}) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/sync/changes', queryParameters: {
          'cursor': cursor,
          if (scopeHash != null) 'scopeHash': scopeHash,
        });
        return res.data ?? {};
      });

  // ---- P1: Timetable & Events ----
  Future<List<Map<String, dynamic>>> getTimetableSlots({String? sectionId, String? teacherUserId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/timetable/slots', queryParameters: {
          if (sectionId != null) 'sectionId': sectionId,
          if (teacherUserId != null) 'teacherUserId': teacherUserId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> timetableWeek(Map<String, dynamic> data) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/timetable/week', data: data);
        return res.data!;
      });

  Future<Map<String, dynamic>> createTimetableSlot(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/timetable/slots', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getSchoolEvents() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/events');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> importEventsCsv(String csvBody) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/events/import-csv',
          data: csvBody,
          options: Options(contentType: 'text/csv'),
        );
        return res.data ?? {};
      });

  // ---- P1: Staff / HR & Double-Entry Payroll ----
  Future<List<Map<String, dynamic>>> getEmployees() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/staff/employees');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getStaffLeaves() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/staff/leaves');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createStaffLeave(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/staff/leaves', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> decideStaffLeave(String id, bool approve) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/staff/leaves/$id/decide', data: {'approve': approve});
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getSubstitutions() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/timetable/substitutions');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<void> createSubstitution(Map<String, dynamic> body) => _guard(() async {
        await _dio.post('/api/v1/timetable/substitutions', data: body);
      });

  Future<List<Map<String, dynamic>>> getSalaryComponents() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/payroll/components');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<void> createSalaryComponent(Map<String, dynamic> body) => _guard(() async {
        await _dio.post('/api/v1/payroll/components', data: body);
      });

  Future<List<Map<String, dynamic>>> getPayrollRuns() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/payroll/runs');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getMyPayslips() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/payroll/payslips/mine');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> postPayrollRun(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/payroll/runs/$id/post');
        return res.data ?? {};
      });

  Future<Uint8List> downloadPayslipPdf(String payslipId) => _downloadBytes('/api/v1/payroll/payslips/$payslipId/pdf');

  // ---- P1: Library, Transport, Inventory, Hostel ----
  Future<Map<String, dynamic>> endTransportAssignment(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/transport/assignments/$id/end');
        return res.data!;
      });

  Future<List<Map<String, dynamic>>> getPurchaseRequests() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/inventory/purchase-requests');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getHostelAllocations() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/hostel/allocations');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getTransportAssignments() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/transport/assignments');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> schoolBrief() => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/office/brief');
        return res.data!;
      });

  Future<String> sendNoticeAlert(String id, String channel) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/office/notices/$id/alerts/$channel');
        return res.data!['status'] as String;
      });

  Future<Map<String, dynamic>> officeOverview() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/office/overview');
        return res.data!;
      });

  Future<List<Map<String, dynamic>>> officeRegister(String name, {String? day}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/office/$name', queryParameters: {
          if (day != null) 'day': day,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> saveOfficeRecord(String path, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/office/$path', data: body);
        return res.data!;
      });

  Future<List<Map<String, dynamic>>> getCampusStudents() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/campus/students');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getLibraryTitles() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/library/titles');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getTransportRoutes() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/transport/routes');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getTransportVehicles() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/transport/vehicles');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getInventoryItems() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/inventory/items');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> recordStockMovement(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/inventory/movements', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getHostelBuildings() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/hostel/buildings');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  // ---- P1: LMS ----
  Future<List<Map<String, dynamic>>> gradebook(String studentId) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/lms/gradebook/$studentId');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getCourses({String? studentId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/lms/courses', queryParameters: {
          if (studentId != null) 'studentId': studentId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> _saveCourse(String path, [Map<String, dynamic>? data]) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/lms/$path', data: data);
        return res.data!;
      });

  Future<Map<String, dynamic>> createCourse(Map<String, dynamic> body) => _saveCourse('courses', body);
  Future<Map<String, dynamic>> importScorm(String id, Map<String, dynamic> body) => _saveCourse('courses/$id/scorm', body);
  Future<Map<String, dynamic>> addLesson(String id, Map<String, dynamic> body) => _saveCourse('courses/$id/lessons', body);
  Future<Map<String, dynamic>> publishCourse(String id) => _saveCourse('courses/$id/publish');
  Future<Map<String, dynamic>> completeLesson(String id, String studentId) => _saveCourse('lessons/$id/complete/$studentId');

  Future<List<Map<String,dynamic>>> boardList(String path) => _guard(() async {
    final res = await _dio.get<List<dynamic>>('/api/v1/smartboards/$path');
    return res.data!.cast<Map<String,dynamic>>();
  });

  Future<Map<String,dynamic>> boardRequest(String path, {String method='GET', Map<String,dynamic>? body}) => _guard(() async {
    final res = await _dio.request<Map<String,dynamic>>('/api/v1/smartboards/$path',
        data: body, options: Options(method: method));
    return res.data!;
  });

  Future<List<Map<String, dynamic>>> getLmsAssignments({String? sectionId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/lms/assignments', queryParameters: {
          if (sectionId != null) 'sectionId': sectionId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createLmsAssignment(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/lms/assignments', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getLmsSubmissions(String assignmentId) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/lms/assignments/$assignmentId/submissions');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> submitLmsAssignment(String id, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/lms/assignments/$id/submissions', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> gradeLmsSubmission(String id, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/lms/submissions/$id/grade', data: body);
        return res.data ?? {};
      });

  // ---- Dashboard Summary & Report History ----
  Future<Map<String, dynamic>> getDashboardSummary() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/dashboard/summary');
        return res.data ?? {};
      });

  Future<List<ReportJobDto>> getReportJobs() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/reports/jobs');
        return (res.data ?? []).map((e) => ReportJobDto.fromJson(e as Map<String, dynamic>)).toList();
      });

  // ---- Concessions, Cash Sessions & Fiscal Periods ----
  Future<List<Map<String, dynamic>>> getConcessions() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/concessions');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> requestConcession(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/concessions', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> approveConcession(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/concessions/$id/approve');
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getCashSessions() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/finance/cash-sessions');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<List<Map<String, dynamic>>> getFiscalPeriods() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/finance/fiscal-periods');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> lockFiscalPeriod(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/finance/fiscal-periods/$id/lock');
        return res.data ?? {};
      });

  // ---- Teacher Assignment & Bulk Promotion ----
  Future<List<Map<String, dynamic>>> getTeacherAssignments() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/teacher-assignments');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createTeacherAssignment(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/teacher-assignments', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> promoteEnrolments(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/enrolments/promote', data: body);
        return res.data ?? {};
      });

  // ---- P1 Operations Mutations ----
  Future<Map<String, dynamic>> createEmployee(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/staff/employees', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createPayrollRun(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/payroll/runs', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> reversePayrollRun(String id, String reason) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/payroll/runs/$id/reverse', data: {'reason': reason});
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createSchoolEvent(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/events', data: body);
        return res.data ?? {};
      });

  // ---- P1 Campus Mutations ----
  Future<Map<String, dynamic>> createLibraryTitle(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/library/titles', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createLibraryCopy(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/library/copies', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getLibraryLoans() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/library/loans');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> issueLibraryLoan(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/library/loans/issue', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> returnLibraryLoan(String id, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/library/loans/$id/return', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createTransportRoute(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/transport/routes', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createTransportVehicle(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/transport/vehicles', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createTransportAssignment(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/transport/assignments', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createInventoryItem(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/inventory/items', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createPurchaseRequest(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/inventory/purchase-requests', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> approvePurchaseRequest(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/inventory/purchase-requests/$id/approve');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> receivePurchaseRequest(String id, {Map<String,dynamic>? delivery}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/inventory/purchase-requests/$id/receive',queryParameters:delivery);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createHostelBuilding(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/hostel/buildings', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createHostelRoom(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/hostel/rooms', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createHostelAllocation(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/hostel/allocations', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> vacateHostelAllocation(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/hostel/allocations/$id/vacate');
        return res.data ?? {};
      });

  // ---- Parent & Student Portal ----
  Future<Map<String, dynamic>> getParentOverview() => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/parent/overview');
        return res.data ?? {'children': const []};
      });

  Future<Map<String, dynamic>> getStudentAttendance(String studentId, {int? year, int? month}) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/students/$studentId/attendance', queryParameters: {
          if (year != null) 'year': year,
          if (month != null) 'month': month,
        });
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getStudentReceipts(String studentId) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/students/$studentId/receipts');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  // ---- Attachments ----
  Future<String> uploadHomeworkPdf(Uint8List bytes, {bool response = false}) => _guard(() async {
        final data = FormData.fromMap({
          'ownerResourceType': response ? 'HomeworkResponse' : 'Homework',
          'file': MultipartFile.fromBytes(bytes, filename: 'homework.pdf',
              contentType: DioMediaType.parse('application/pdf')),
        });
        final result = await _dio.post<Map<String, dynamic>>('/api/v1/attachments', data: data);
        return result.data!['id'] as String;
      });

  Future<Uint8List> downloadAttachment(String id) => _downloadBytes('/api/v1/attachments/$id');

  // ---- Service-Scoped & Ad-Hoc Billing ----
  Future<Map<String, dynamic>> runHostelInvoiceRun(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/hostel-invoice-runs', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> runTransportInvoiceRun(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/transport-invoice-runs', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createAdHocInvoice(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/invoices/ad-hoc', data: body);
        return res.data ?? {};
      });

  // ---- Question Papers ----
  Future<List<Map<String, dynamic>>> getQuestionPapers({
    String? examId,
    String? gradeLevelId,
    String? subjectId,
  }) =>
      _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/question-papers', queryParameters: {
          if (examId != null) 'examId': examId,
          if (gradeLevelId != null) 'gradeLevelId': gradeLevelId,
          if (subjectId != null) 'subjectId': subjectId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createQuestionPaper(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/question-papers', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> approveQuestionPaper(String id, {bool releaseToStudents = false}) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/question-papers/$id/approve',
          data: {'releaseToStudents': releaseToStudents},
        );
        return res.data ?? {};
      });

  Future<Uint8List> downloadQuestionPaperPdf(String id) => _downloadBytes('/api/v1/question-papers/$id/pdf');

  // ---- Continuous Assessments & Quizzes ----
  Future<List<Map<String, dynamic>>> getAssessments({String? sectionId, String? subjectId}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/assessments', queryParameters: {
          if (sectionId != null) 'sectionId': sectionId,
          if (subjectId != null) 'subjectId': subjectId,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> createAssessment(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/assessments', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> publishAssessment(String id) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/assessments/$id/publish');
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> submitAssessment(String id, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/assessments/$id/submit', data: body);
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getAssessmentAttempts(String id) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/assessments/$id/attempts');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> gradeAssessmentAttempt(String attemptId, Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/assessments/attempts/$attemptId/grade', data: body);
        return res.data ?? {};
      });

  // ---- Milestone 12: Tally XML, UDISE+ & APAAR Compliance Exports ----
  Future<Uint8List> downloadTallyXml({String? fromDate, String? toDate}) => _downloadBytes(
        '/api/v1/finance/exports/tally-xml',
        queryParameters: {
          if (fromDate != null && fromDate.isNotEmpty) 'fromDate': fromDate,
          if (toDate != null && toDate.isNotEmpty) 'toDate': toDate,
        },
      );

  Future<Uint8List> downloadUdiseStudentsCsv({String? academicYearId}) => _downloadBytes(
        '/api/v1/exports/udise-students',
        queryParameters: {
          if (academicYearId != null && academicYearId.isNotEmpty) 'academicYearId': academicYearId,
        },
      );

  Future<Uint8List> downloadApaarRosterCsv({String? academicYearId, bool onlyMissing = false}) => _downloadBytes(
        '/api/v1/exports/apaar-roster',
        queryParameters: {
          if (academicYearId != null && academicYearId.isNotEmpty) 'academicYearId': academicYearId,
          if (onlyMissing) 'onlyMissing': true,
        },
      );

  Future<Map<String, dynamic>> getComplianceSummary({String? academicYearId}) => _guard(() async {
        final res = await _dio.get<Map<String, dynamic>>('/api/v1/exports/compliance-summary', queryParameters: {
          if (academicYearId != null && academicYearId.isNotEmpty) 'academicYearId': academicYearId,
        });
        return res.data ?? {};
      });

  // ---- Milestone 12: Online Payment Gateway (UPI / Razorpay) & Reconciliation ----
  Future<List<Map<String, dynamic>>> getPaymentGatewayConfigs() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/gateway-config');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> savePaymentGatewayConfig(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.put<Map<String, dynamic>>('/api/v1/fees/gateway-config', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> createOnlinePaymentOrder(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/fees/online-orders', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> verifyProviderPayment(String id) => _guard(() async {
    final result = await _dio.post<Map<String, dynamic>>('/api/v1/fees/online-orders/$id/verify');
    return result.data!;
  });

  Future<List<Map<String, dynamic>>> getOnlinePaymentOrders({String? studentId, String? status}) => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/fees/online-orders', queryParameters: {
          if (studentId != null && studentId.isNotEmpty) 'studentId': studentId,
          if (status != null && status.isNotEmpty) 'status': status,
        });
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> reconcileOnlinePaymentOrder(
    String id, {
    required String externalReference,
    String? notes,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/fees/online-orders/$id/reconcile',
          data: {
            'externalReference': externalReference,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          },
        );
        return res.data ?? {};
      });

  // ---- Milestone 12: Biometric Attendance Devices, CSV Import & Logs ----
  Future<List<Map<String, dynamic>>> getBiometricDevices() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/attendance/biometric/devices');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });

  Future<Map<String, dynamic>> saveBiometricDevice(Map<String, dynamic> body) => _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>('/api/v1/attendance/biometric/devices', data: body);
        return res.data ?? {};
      });

  Future<Map<String, dynamic>> importBiometricAttendanceCsv(
    String csvBody, {
    String lateCutoff = '08:30',
    String sessionSlot = 'Morning',
    String? deviceCode,
    bool dryRun = false,
  }) =>
      _guard(() async {
        final res = await _dio.post<Map<String, dynamic>>(
          '/api/v1/attendance/biometric/import-csv',
          data: csvBody,
          queryParameters: {
            'lateCutoff': lateCutoff,
            'sessionSlot': sessionSlot,
            if (deviceCode != null && deviceCode.isNotEmpty) 'deviceCode': deviceCode,
            'dryRun': dryRun,
          },
          options: Options(contentType: 'text/csv'),
        );
        return res.data ?? {};
      });

  Future<List<Map<String, dynamic>>> getBiometricImportLogs() => _guard(() async {
        final res = await _dio.get<List<dynamic>>('/api/v1/attendance/biometric/logs');
        return (res.data ?? []).cast<Map<String, dynamic>>();
      });
}
