import 'package:dio/dio.dart';

/// Web/non-IO stub for configuring pinned LAN TLS adapter.
/// Browsers enforce standard CA trust and cannot use dart:io HttpClient pinning.
void configurePinnedTlsAdapter(Dio dio, String? certPinSha256) {
  // No-op on web platforms.
}
