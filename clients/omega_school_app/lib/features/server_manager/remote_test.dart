import 'package:dio/dio.dart';

class RemoteCheckFailure implements Exception {
  final String message;
  const RemoteCheckFailure(this.message);
}

/// Dedicated public requests. Never pass an authenticated ERP client here.
Future<String> checkSchoolRoute(Dio probe, String endpoint,
    {String? pin}) async {
  final nonce = DateTime.now().microsecondsSinceEpoch;
  final live = await probe.get<Map<String, dynamic>>(
      '$endpoint/api/v1/health/live',
      queryParameters: {'probe': nonce},
      options: Options(followRedirects: false));
  final fingerprint = live.data?['originFingerprint'];
  if (live.data?['status'] != 'live' ||
      fingerprint is! String ||
      !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(fingerprint)) {
    throw const RemoteCheckFailure(
        'The address did not return a compatible school server.');
  }
  if (pin != null && pin.toLowerCase() != fingerprint.toLowerCase()) {
    throw const RemoteCheckFailure(
        'The school certificate does not match. Check the tunnel destination.');
  }
  final ready = await probe.get<Map<String, dynamic>>(
      '$endpoint/api/v1/health/ready',
      queryParameters: {'probe': nonce},
      options: Options(followRedirects: false));
  if (ready.data?['status'] != 'ready' || ready.data?['remote'] != true) {
    throw const RemoteCheckFailure(
        'The server is unavailable or the remote access safeguards are inactive. Check the server update and proxy settings.');
  }
  return fingerprint;
}
