import 'webcam_stub.dart' if (dart.library.io) 'webcam.dart';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zxing2/qrcode.dart' as zx;
import '../../core/network/lan_discovery.dart';

bool get supportsPairCamera =>
    !kIsWeb &&
    [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.windows]
        .contains(defaultTargetPlatform);

QrPairingPayload validateSchoolCode(String raw) {
  if (raw.length > 4096) {
    throw const FormatException('Choose a school pairing QR.');
  }
  final qr = QrPairingPayload.parse(raw);
  final url = Uri.parse(qr.endpoint);
  if (qr.version != 1 ||
      url.scheme != 'https' ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasFragment ||
      url.hasQuery ||
      (url.path.isNotEmpty && url.path != '/') ||
      !RegExp(r'^https://[a-zA-Z0-9.-]+(:[0-9]{1,5})?/?$')
          .hasMatch(qr.endpoint) ||
      !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(qr.certPinSha256) ||
      !RegExp(r'^[a-zA-Z0-9_-]{32}$').hasMatch(qr.token) ||
      !RegExp(r'^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
          .hasMatch(qr.instanceId)) {
    throw const FormatException(
        'Use the HTTPS pairing code issued by your school.');
  }
  if (['localhost', '0.0.0.0'].contains(url.host) ||
      url.host.startsWith('127.')) {
    throw const FormatException(
        'This code points to the office PC itself. Ask for a remote QR from Cloudflare setup.');
  }
  return qr;
}

Future<String?> chooseSchoolCode() async {
  final file = (await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['png', 'jpg', 'jpeg'],
          withReadStream: true))
      ?.files
      .single;
  if (file == null) return null;
  const limit = 8000000;
  if (file.size > limit) throw const FormatException();
  final bytes = <int>[];
  if (file.bytes != null) {
    bytes.addAll(file.bytes!);
  } else {
    await for (final chunk in file.readStream!) {
      if (bytes.length + chunk.length > limit) throw const FormatException();
      bytes.addAll(chunk);
    }
  }
  return decodeSchoolImage(Uint8List.fromList(bytes));
}

Future<String> decodeSchoolImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (desc.width * desc.height > 24000000) throw const FormatException();
      final codec = await desc.instantiateCodec(
          targetWidth: desc.width > 1920 ? 1920 : null);
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final data =
              await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (data == null) throw const FormatException();
          return await compute(
              _decode, (image.width, image.height, data.buffer.asInt32List()));
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      desc.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

String _decode((int, int, Int32List) data) {
  final source = zx.RGBLuminanceSource(data.$1, data.$2, data.$3);
  return zx.QRCodeReader()
      .decode(zx.BinaryBitmap(zx.HybridBinarizer(source)))
      .text;
}

class PairCamera extends StatefulWidget {
  const PairCamera({super.key});
  @override
  State<PairCamera> createState() => _PairCameraState();
}

class _PairCameraState extends State<PairCamera> {
  bool done = false;
  String? error;
  void detect(BarcodeCapture capture) {
    if (!mounted || done || ModalRoute.of(context)?.isCurrent != true) return;
    final codes = capture.barcodes
        .where((code) => code.format == BarcodeFormat.qrCode)
        .toList();
    if (codes.length != 1 || codes.single.rawValue == null) {
      if (error == null) {
        setState(() => error = 'Show one school QR at a time.');
      }
      return;
    }
    try {
      validateSchoolCode(codes.single.rawValue!.trim());
    } on FormatException {
      const hint = 'Invalid or expired school QR. Try a new code.';
      if (error != hint) setState(() => error = hint);
      return;
    }
    done = true;
    Navigator.pop(context, codes.single.rawValue);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Scan school QR')),
      body: SafeArea(
          child: defaultTargetPlatform == TargetPlatform.windows
              ? SchoolWebcam(decode: (bytes) async {
                  final code =
                      await decodeSchoolImage(Uint8List.fromList(bytes));
                  validateSchoolCode(code);
                  return code;
                })
              : Column(children: [
                  Expanded(
                      child: MobileScanner(
                          onDetect: detect,
                          errorBuilder: (context, e) => Center(
                              child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                            'Camera unavailable. Allow camera access in settings or open a QR image instead.'),
                                        OutlinedButton(
                                            onPressed: () =>
                                                Navigator.pop(context),
                                            child:
                                                const Text('Back to pairing'))
                                      ]))))),
                  Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(error ??
                          'Center the one-time QR from your school. You will confirm the address before connecting.'))
                ])));
}
