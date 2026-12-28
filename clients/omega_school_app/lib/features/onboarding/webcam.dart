import 'dart:io';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';

class SchoolWebcam extends StatefulWidget {
  const SchoolWebcam({super.key, required this.decode});
  final Future<String> Function(List<int>) decode;

  @override
  State<SchoolWebcam> createState() => _SchoolWebcamState();
}

class _SchoolWebcamState extends State<SchoolWebcam> {
  final camera = CameraPlatform.instance;
  int? id;
  bool busy = true;
  String? message;
  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    int? pending;
    try {
      final cameras = await camera.availableCameras();
      if (!mounted) return;
      pending = await camera.createCamera(cameras.first, ResolutionPreset.high,
          enableAudio: false);
      await camera.initializeCamera(pending);
      if (!mounted) return;
      setState(() {
        id = pending;
        busy = false;
      });
      pending = null;
    } catch (_) {
      if (mounted)
        setState(() {
          message =
              'No camera available. Check Windows camera permissions or open a QR image.';
          busy = false;
        });
    } finally {
      if (pending != null) await camera.dispose(pending);
    }
  }

  Future<void> scan() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final frame = await camera.takePicture(id!);
      final file = File(frame.path);
      late final List<int> bytes;
      try {
        bytes = await frame.readAsBytes();
      } finally {
        await file.delete();
      }
      final raw = await widget.decode(bytes);
      if (mounted && ModalRoute.of(context)?.isCurrent == true)
        Navigator.pop(context, raw);
    } catch (_) {
      if (mounted)
        setState(() {
          message =
              'No valid school QR detected. Center the code and try again.';
          busy = false;
        });
    }
  }

  @override
  void dispose() {
    if (id != null) camera.dispose(id!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
            child: Center(
                child: id == null
                    ? (busy
                        ? const CircularProgressIndicator()
                        : const Icon(Icons.no_photography, size: 48))
                    : AspectRatio(
                        aspectRatio: 16 / 9, child: camera.buildPreview(id!)))),
        Padding(
            padding: const EdgeInsets.all(16),
            child: Text(message ?? 'Center the school QR in the preview.')),
        if (id != null)
          FilledButton.icon(
              autofocus: true,
              onPressed: busy ? null : scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Read QR code')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to pairing'))
      ]);
}
