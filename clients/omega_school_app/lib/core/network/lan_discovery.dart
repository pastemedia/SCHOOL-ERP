import 'dart:convert';

class QrPairingPayload {
  final int version;
  final String instanceId;
  final String endpoint;
  final String certPinSha256;
  final String token;
  final DateTime expiresAtUtc;

  const QrPairingPayload({
    required this.version,
    required this.instanceId,
    required this.endpoint,
    required this.certPinSha256,
    required this.token,
    required this.expiresAtUtc,
  });

  bool get isExpired => expiresAtUtc.toUtc().isBefore(DateTime.now().toUtc());

  static QrPairingPayload parse(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('QR payload must be a JSON object.');
    }

    final endpoint = decoded['endpoint']?.toString() ?? '';
    final token = decoded['token']?.toString() ?? '';
    final instanceId = decoded['instanceId']?.toString() ?? '';
    final certPin = decoded['certPinSha256']?.toString() ?? '';
    final expiresRaw = decoded['expiresAtUtc']?.toString() ?? '';

    if (endpoint.isEmpty || token.isEmpty || instanceId.isEmpty || certPin.isEmpty || expiresRaw.isEmpty) {
      throw const FormatException('QR pairing payload is missing required fields.');
    }

    final uri = Uri.tryParse(endpoint);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException('Invalid server endpoint URL in QR code.');
    }

    final expires = DateTime.tryParse(expiresRaw);
    if (expires == null) {
      throw const FormatException('Invalid expiry timestamp in QR code.');
    }

    final payload = QrPairingPayload(
      version: (decoded['v'] as num?)?.toInt() ?? 1,
      instanceId: instanceId,
      endpoint: endpoint,
      certPinSha256: certPin,
      token: token,
      expiresAtUtc: expires.toUtc(),
    );

    if (payload.isExpired) {
      throw const FormatException('This pairing QR code has expired. Ask your school administrator for a new one.');
    }

    return payload;
  }
}

class DiscoveredSchoolServer {
  final String instanceId;
  final String endpoint;
  final String apiVersion;
  const DiscoveredSchoolServer({
    required this.instanceId,
    required this.endpoint,
    required this.apiVersion,
  });
}

/// mDNS/DNS-SD discovery contract for `_omegaschool._tcp.local`.
/// Advertises minimal metadata only — never student PII.
abstract class LanServerDiscovery {
  static const String serviceType = '_omegaschool._tcp.local';
  Future<List<DiscoveredSchoolServer>> discover();
}
