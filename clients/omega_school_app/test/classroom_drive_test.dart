import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/drive.dart';

void main() {
  for (final google in [true, false]) {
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
