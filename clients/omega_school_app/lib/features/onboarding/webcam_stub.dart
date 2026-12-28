import 'package:flutter/material.dart';

class SchoolWebcam extends StatelessWidget {
  const SchoolWebcam({super.key, required this.decode});
  final Future<String> Function(List<int>) decode;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
