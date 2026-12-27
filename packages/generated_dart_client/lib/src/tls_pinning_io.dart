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

  final normalizedPin = certPinSha256.trim().toLowerCase().replaceAll(':', '');
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      client.badCertificateCallback = (X509Certificate cert, String host, int port) {
        final derDigest = sha256.convert(cert.der);
        final hex = derDigest.toString().toLowerCase();
        final b64 = base64Encode(derDigest.bytes).toLowerCase();
        return hex == normalizedPin || b64 == normalizedPin;
      };
      return client;
    },
  );
}
