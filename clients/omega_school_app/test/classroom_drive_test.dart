import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/drive.dart';

void main() {
  for (final google in [true, false]) {
    test('Two-way sync guards writes with provider version google=$google',
        () async {
      final http = Dio();
      final drive = DriveSession(google, http);
      addTearDown(drive.close);
      final seen = <String>[];
      http.interceptors.add(InterceptorsWrapper(onRequest: (req, handler) {
        seen.add(req.method);
        final meta = {
          'id': 'abc',
          'size': 2,
          if (google) 'version': '1' else 'eTag': '"v1"'
        };
        Object data = google
            ? {
                'files': [meta]
              }
            : meta;
        if (req.responseType == ResponseType.stream) {
          data = ResponseBody(Stream.value(Uint8List.fromList([123, 125])), 200,
              headers: {
                'etag': ['"v1"']
              });
        } else if (req.method != 'GET') {
          expect(req.headers['If-Match'], '"v1"');
        }
        handler.resolve(Response(
            requestOptions: req,
            data: data,
            statusCode: 200,
            headers: Headers.fromMap({
              'etag': ['"v1"']
            })));
      }));
      final item = await drive.lookup('Omega-Sync-a1.json');
      await drive.download(item!);
      await drive.replace(item, [123, 125]);
      await expectLater(
          drive.replace({'id': 'abc'}, [1]), throwsFormatException);
      expect(seen, ['GET', 'GET', google ? 'PATCH' : 'PUT']);
    });
    test('Private cloud snapshot round trip google=$google', () async {
      final dio = Dio();
      final drive = DriveSession(google, dio);
      addTearDown(drive.close);
      final payload = utf8.encode('{"title":"Class 8"}');
      final seen = <String>[];
      dio.interceptors
          .add(InterceptorsWrapper(onRequest: (request, handler) async {
        seen.add(request.method);
        expect(request.uri.scheme, 'https');
        expect(request.uri.host,
            google ? 'www.googleapis.com' : 'graph.microsoft.com');
        Object data;
        if (request.method != 'GET') {
          final bytes = await (request.data as Stream<List<int>>)
              .expand((v) => v)
              .toList();
          expect(utf8.decode(bytes), contains(utf8.decode(payload)));
          if (google) expect(utf8.decode(bytes), contains('appDataFolder'));
          data = {};
        } else if (request.responseType == ResponseType.stream) {
          data = ResponseBody(Stream.value(Uint8List.fromList(payload)), 200);
        } else {
          data = {
            google ? 'files' : 'value': [
              {'name': 'Omega-1.json', 'id': '1', 'size': payload.length},
              {'name': 'foreign.txt'}
            ]
          };
        }
        handler.resolve(
            Response(requestOptions: request, data: data, statusCode: 200));
      }));
      await drive.upload(payload);
      final files = await drive.list();
      expect(await drive.download(files.single), payload);
      await expectLater(
          drive.download({'size': 8000001}), throwsFormatException);
      expect(seen, [google ? 'POST' : 'PUT', 'GET', 'GET']);
    });
  }
}
