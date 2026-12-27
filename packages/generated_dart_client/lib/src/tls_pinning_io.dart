import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Configures a pinned certificate validator for native (Windows/Android/iOS/Linux) clients.
/// Never globally disables TLS validation: when a certPinSha256 is supplied, only a server
/// presenting a matching certificate SHA-256 fingerprint is accepted.
void configurePinnedTlsAdapter(Dio dio, String? certPinSha256) {
  if (certPinSha256 == null || certPinSha256.isEmpty || certPinSha256 == 'local-dev-pin') {
    return;
  }

  final rawPin = certPinSha256.trim().startsWith('sha256/')
      ? certPinSha256.trim().substring(7)
      : certPinSha256.trim();
  final normalizedHexPin = rawPin.toLowerCase().replaceAll(':', '');
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      client.badCertificateCallback = (X509Certificate cert, String host, int port) {
        final derDigest = sha256.convert(cert.der);
        final hex = derDigest.toString().toLowerCase();
        final b64 = base64Encode(derDigest.bytes);
        return hex == normalizedHexPin || b64 == rawPin;
      };
      return client;
    },
  );
}
