library omega_api_client;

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
  final String? fullName;
  final List<String> roles;

  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    this.userId,
    this.schoolId,
    this.fullName,
    this.roles = const [],
  });

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String,
        userId: json['userId']?.toString(),
        schoolId: json['schoolId']?.toString(),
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
  final String status;
  final int rowVersion;

  const StudentSummary({
    required this.id,
    required this.admissionNumber,
    required this.fullName,
    this.localScriptName,
    this.meiteiMayekName,
    this.status = 'Active',
    this.rowVersion = 1,
  });

  factory StudentSummary.fromJson(Map<String, dynamic> json) => StudentSummary(
        id: json['id'].toString(),
        admissionNumber: json['admissionNumber']?.toString() ?? '',
        fullName: json['fullName']?.toString() ?? '',
        localScriptName: json['localScriptName']?.toString(),
        meiteiMayekName: json['meiteiMayekName']?.toString(),
        status: json['status']?.toString() ?? 'Active',
        rowVersion: (json['rowVersion'] as num?)?.toInt() ?? 1,
      );
}

class InvoiceSummary {
  final String id;
  final String invoiceNumber;
  final String billingPeriod;
  final num totalAmount;
  final num concessionAmount;
  final num paidAmount;
  final num balanceAmount;
  final String status;

  const InvoiceSummary({
    required this.id,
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

  const NoticeDto({
    required this.id,
    required this.title,
    required this.body,
    required this.priority,
    required this.publishedAtUtc,
  });

  factory NoticeDto.fromJson(Map<String, dynamic> json) => NoticeDto(
        id: json['id'].toString(),
        title: json['title']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        priority: json['priority']?.toString() ?? 'Normal',
        publishedAtUtc: json['publishedAtUtc']?.toString() ?? '',
      );
}

/// Typed HTTP client for Omega School ERP `/api/v1`.
class OmegaApiClient {
  final Dio _dio;
  final Uuid _uuid = const Uuid();
  String? _accessToken;
  String? _refreshToken;
  void Function(AuthTokens tokens)? onTokensRefreshed;

  OmegaApiClient({
    required String baseUrl,
    String? certPinSha256,
    Dio? dio,
    this.onTokensRefreshed,
  }) : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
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
            !options.path.contains('/auth/')) {
          options.headers['Idempotency-Key'] = _uuid.v4();
        }
        handler.next(options);
      },
      onError: (err, handler) async {
        if (err.response?.statusCode == 401 &&
            _refreshToken != null &&
            !err.requestOptions.path.contains('/auth/')) {
          try {
            final refreshed = await refreshSession(_refreshToken!);
            _accessToken = refreshed.accessToken;
            _refreshToken = refreshed.refreshToken;
            onTokensRefreshed?.call(refreshed);
            err.requestOptions.headers['Authorization'] = 'Bearer $_accessToken';
            final retry = await _dio.fetch(err.requestOptions);
            return handler.resolve(retry);
          } catch (_) {
            // Fall through with original 401
          }
        }
        handler.next(err);
      },
    ));
  }

  void setTokens(String? accessToken, String? refreshToken) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  OmegaApiException _mapError(DioException e) {
    final status = e.response?.statusCode ?? 0;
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

  Future<Map<String, dynamic>> getHealthReady() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/v1/health/ready');
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<AuthTokens> login(String userNameOrEmail, String password, {String? totpCode, String? deviceId}) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/login',
        data: {
          'userNameOrEmail': userNameOrEmail,
          'password': password,
          if (totpCode != null && totpCode.isNotEmpty) 'totpCode': totpCode,
          if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
        },
      );
      final tokens = AuthTokens.fromJson(res.data!);
      setTokens(tokens.accessToken, tokens.refreshToken);
      return tokens;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<AuthTokens> refreshSession(String refreshToken) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      return AuthTokens.fromJson(res.data!);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<void> logout() async {
    if (_refreshToken == null) return;
    try {
      await _dio.post('/api/v1/auth/logout', data: {'refreshToken': _refreshToken});
    } finally {
      setTokens(null, null);
    }
  }

  Future<Map<String, dynamic>> getMe() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/v1/me');
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> redeemPairingToken({
    required String token,
    required String deviceName,
    required String platform,
    String appVersion = '1.0.0',
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/pairing/redeem',
        data: {
          'token': token,
          'deviceName': deviceName,
          'platform': platform,
          'appVersion': appVersion,
        },
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<List<StudentSummary>> getStudents({String? search, int pageSize = 50}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/students',
        queryParameters: {
          if (search != null && search.isNotEmpty) 'search': search,
          'pageSize': pageSize,
        },
      );
      final items = res.data?['items'] as List<dynamic>? ?? [];
      return items.map((e) => StudentSummary.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<List<InvoiceSummary>> getInvoices({String? studentId}) async {
    try {
      final res = await _dio.get<List<dynamic>>(
        '/api/v1/fees/invoices',
        queryParameters: {if (studentId != null) 'studentId': studentId},
      );
      return (res.data ?? []).map((e) => InvoiceSummary.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> getTrialBalance() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/v1/finance/trial-balance');
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<List<NoticeDto>> getNotices() async {
    try {
      final res = await _dio.get<List<dynamic>>('/api/v1/notices');
      return (res.data ?? []).map((e) => NoticeDto.fromJson(e as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> syncCommands({
    required String deviceId,
    required List<Map<String, dynamic>> commands,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/api/v1/sync/commands',
        data: {'deviceId': deviceId, 'commands': commands},
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> syncChanges({required int cursor, String? scopeHash}) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/api/v1/sync/changes',
        queryParameters: {
          'cursor': cursor,
          if (scopeHash != null) 'scopeHash': scopeHash,
        },
      );
      return res.data ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }
}
