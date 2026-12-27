import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

String _base(List<int> v) => base64UrlEncode(v).replaceAll('=', '');
String _random() =>
    _base(List.generate(32, (_) => Random.secure().nextInt(256)));
const graph = 'https://graph.microsoft.com/v1.0/me/drive';
const googleApi = 'https://www.googleapis.com/drive/v3/files';
const microsoft = 'https://login.microsoftonline.com/common/oauth2/v2.0';

/// Short lived desktop session. No refresh tokens are requested or cached.
Future<DriveSession> connectDrive(
    bool google, String client, String secret) async {
  final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final redirect = 'http://127.0.0.1:${listener.port}/';
  final verifier = _random(), state = _random();
  final auth = Uri.parse(google
          ? 'https://accounts.google.com/o/oauth2/v2/auth'
          : '$microsoft/authorize')
      .replace(queryParameters: {
    'client_id': client,
    'redirect_uri': redirect,
    'response_type': 'code',
    'state': state,
    'prompt': 'select_account',
    'code_challenge_method': 'S256',
    'code_challenge': _base(sha256.convert(ascii.encode(verifier)).bytes),
    'scope': google
        ? 'https://www.googleapis.com/auth/drive.appdata'
        : 'https://graph.microsoft.com/Files.ReadWrite.AppFolder'
  });
  final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      followRedirects: false));
  try {
    if (!await launchUrl(auth, mode: LaunchMode.externalApplication)) {
      throw const FormatException();
    }
    final request = await listener.first.timeout(const Duration(minutes: 3));
    final query = request.uri.queryParameters;
    final valid = query['state'] == state &&
        query['code'] != null &&
        request.uri.path == '/';
    request.response.headers.contentType = ContentType.text;
    request.response.write(valid
        ? 'Return to Omega School to continue.'
        : 'Sign-in cancelled. Return to Omega School.');
    await request.response.close();
    if (!valid) throw const FormatException();
    final response = await dio.post(
        google ? 'https://oauth2.googleapis.com/token' : '$microsoft/token',
        data: {
          'client_id': client,
          if (google) 'client_secret': secret,
          'code': query['code'],
          'code_verifier': verifier,
          'grant_type': 'authorization_code',
          'redirect_uri': redirect
        },
        options: Options(contentType: Headers.formUrlEncodedContentType));
    final String token = response.data['access_token'];
    dio.options.headers['Authorization'] = 'Bearer $token';
    return DriveSession(google, dio);
  } catch (_) {
    dio.close(force: true);
    rethrow;
  } finally {
    await listener.close(force: true);
  }
}

class DriveSession {
  final bool google;
  final Dio http;
  DriveSession(this.google, this.http);
  void close() => http.close(force: true);
  Future<List<Map<String, dynamic>>> list() async {
    final r =
        await http.get(google ? googleApi : '$graph/special/approot/children',
            queryParameters: google
                ? {
                    'spaces': 'appDataFolder',
                    'q': 'trashed = false',
                    'orderBy': 'modifiedTime desc',
                    'pageSize': 100,
                    'fields': 'files(id,name,size)'
                  }
                : {
                    r'$top': 100,
                    r'$orderby': 'lastModifiedDateTime desc',
                    r'$select': 'id,name,size'
                  });
    return (r.data[google ? 'files' : 'value'] as List)
        .cast<Map<String, dynamic>>()
        .where((row) =>
            row['name'].toString().startsWith('Omega-') &&
            row['name'].toString().endsWith('.json'))
        .toList();
  }

  Future<void> upload(List<int> bytes, {String? syncName}) async {
    if (bytes.length > 8000000) throw const FormatException();
    final name = syncName ??
        'Omega-${DateTime.now().toUtc().toIso8601String().replaceAll(":", "-")}-${_random().substring(0, 6)}.json';
    if (!google) {
      await http.put('$graph/special/approot:/$name:/content',
          data: Stream.value(bytes),
          options: Options(contentType: 'application/octet-stream', headers: {
            'Content-Length': bytes.length,
            if (syncName != null) 'If-None-Match': '*'
          }));
      return;
    }
    final boundary = _random();
    final metadata = jsonEncode({
      'name': name,
      'parents': ['appDataFolder']
    });
    final body = [
      ...utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n--$boundary\r\nContent-Type: application/json\r\n\r\n'),
      ...bytes,
      ...ascii.encode('\r\n--$boundary--\r\n')
    ];
    await http.post(
        'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart',
        data: Stream.value(body),
        options: Options(
            contentType: 'multipart/related; boundary=$boundary',
            headers: {'Content-Length': body.length}));
  }

  Future<Map<String, dynamic>?> lookup(String name) async {
    if (!RegExp(r'^Omega-Sync-[a-fA-F0-9-]+\.json$').hasMatch(name)) {
      throw const FormatException();
    }
    if (google) {
      final result = await http.get(googleApi, queryParameters: {
        'spaces': 'appDataFolder',
        'q': "trashed = false and name = '$name'",
        'fields': 'files(id,size,version)'
      });
      final files = result.data['files'] as List;
      if (files.isEmpty) return null;
      return Map<String, dynamic>.from(files.single);
    }
    final result = await http.get('$graph/special/approot:/$name',
        options: Options(validateStatus: (code) => code == 200 || code == 404));
    if (result.statusCode == 404) return null;
    return {
      ...result.data as Map<String, dynamic>,
      'version': result.data['eTag']
    };
  }

  Future<void> replace(Map<String, dynamic> item, List<int> bytes) async {
    if (bytes.length > 8000000) throw const FormatException();
    final id = Uri.encodeComponent(item['id']);
    final String? tag = item['tag'] ?? item['eTag'];
    if (tag == null || tag.isEmpty) throw const FormatException();
    await http.request(
        google
            ? 'https://www.googleapis.com/upload/drive/v3/files/$id?uploadType=media'
            : '$graph/items/$id/content',
        data: Stream.value(bytes),
        options: Options(
            method: google ? 'PATCH' : 'PUT',
            contentType: 'application/octet-stream',
            headers: {'If-Match': tag, 'Content-Length': bytes.length}));
  }

  Future<List<int>> download(Map<String, dynamic> item) async {
    if (int.parse(item['size'].toString()) > 8000000) {
      throw const FormatException();
    }
    final id = Uri.encodeComponent(item['id']);
    final options = Options(
        responseType: ResponseType.stream,
        validateStatus: (s) => s == 200 || s == 302);
    var r = await http.get<ResponseBody>(
        google ? '$googleApi/$id?alt=media' : '$graph/items/$id/content',
        options: options);
    if (google && item.containsKey('version')) {
      final tag = r.headers.value('etag');
      if (tag != null) item['tag'] = tag;
    }
    if (!google && r.statusCode == 302) {
      final link = Uri.parse(r.headers.value('location')!);
      if (link.scheme != 'https') throw const FormatException();
      // OneDrive provides a temporary download URL. Never forward the OAuth token.
      r = await Dio(BaseOptions(receiveTimeout: const Duration(seconds: 30)))
          .getUri<ResponseBody>(link,
              options: Options(
                  responseType: ResponseType.stream, followRedirects: false));
    }
    final bytes = <int>[];
    await for (final chunk in r.data!.stream) {
      if (bytes.length + chunk.length > 8000000) throw const FormatException();
      bytes.addAll(chunk);
    }
    return bytes;
  }
}
