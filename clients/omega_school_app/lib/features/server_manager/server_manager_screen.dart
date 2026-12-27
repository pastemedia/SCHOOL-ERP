import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class ServerManagerScreen extends ConsumerStatefulWidget {
  const ServerManagerScreen({super.key});

  @override
  ConsumerState<ServerManagerScreen> createState() => _ServerManagerScreenState();
}

class _ServerManagerScreenState extends ConsumerState<ServerManagerScreen> {
  String _dbState = 'up';
  String _backupState = 'verified';
  Uint8List? _qrPngBytes;
  String? _qrPayloadText;
  List<Map<String, dynamic>> _devices = [
    {'id': 'dev-1', 'deviceName': 'Principal Android Phone', 'platform': 'Android', 'isActive': true},
  ];
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final h = await notifier.client!.getHealthReady();
      final devs = await notifier.client!.getPairedDevices();
      if (!mounted) return;
      setState(() {
        _dbState = h['database']?.toString() ?? 'up';
        _backupState = h['lastBackup']?.toString() ?? 'none';
        _devices = devs;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Health check failed: $e');
    }
  }

  Future<void> _generateQr() async {
    final notifier = ref.read(appSessionProvider.notifier);
    final session = ref.read(appSessionProvider);
    if (session.isDemoMode || notifier.client == null) {
      setState(() {
        _qrPayloadText = jsonEncode({
          'v': 1,
          'instanceId': 'demo-school-uuid',
          'endpoint': session.serverEndpoint,
          'certPinSha256': 'demo-pin',
          'token': 'single-use-demo-token',
          'expiresAtUtc': DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String(),
        });
        _statusMsg = 'Generated single-use expiring pairing token (demo).';
      });
      return;
    }
    try {
      final res = await notifier.client!.createPairingToken(endpoint: session.serverEndpoint, suggestedLabel: 'Staff Phone');
      if (!mounted) return;
      setState(() {
        _qrPayloadText = res['qrPayload']?.toString();
        final b64 = res['qrPngBase64']?.toString();
        _qrPngBytes = (b64 != null && b64.isNotEmpty) ? base64Decode(b64) : null;
        _statusMsg = 'Single-use QR expires at ${res['expiresAtUtc']}';
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'QR generation failed: $e');
    }
  }

  Future<void> _revokeDevice(String id, String name) async {
    final ok = await confirmDestructiveDialog(
      context,
      title: 'Revoke Paired Device',
      message: 'Revoke "$name"? It will be signed out and its cached data purged on next reconnect.',
      confirmLabel: 'Revoke',
    );
    if (!ok || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _devices = _devices.map((d) => d['id'] == id ? {...d, 'isActive': false} : d).toList();
        _statusMsg = 'Revoked $name (demo).';
      });
      return;
    }
    await notifier.client!.revokePairedDevice(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Omega Server Manager', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            StatusIndicatorBadge(
              level: _dbState == 'up' ? OmegaHealthLevel.normal : OmegaHealthLevel.failed,
              label: 'DB: $_dbState',
            ),
            StatusIndicatorBadge(
              level: _backupState == 'verified' ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
              label: 'Backup: $_backupState',
            ),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Endpoint: ${session.serverEndpoint}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                const Text('Remote HTTPS tunnel is disabled by default. LAN operation works without internet.'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(onPressed: _generateQr, icon: const Icon(Icons.qr_code_2), label: const Text('Generate Pairing QR')),
                    OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Refresh Health')),
                  ],
                ),
                if (_qrPngBytes != null) ...[
                  const SizedBox(height: 14),
                  Image.memory(_qrPngBytes!, width: 180, height: 180),
                ],
                if (_qrPayloadText != null) ...[
                  const SizedBox(height: 10),
                  SelectableText(_qrPayloadText!, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ListTile(title: Text('Paired Devices', style: TextStyle(fontWeight: FontWeight.w700))),
              ..._devices.map((d) => ListTile(
                    leading: const Icon(Icons.smartphone_outlined),
                    title: Text('${d['deviceName']} (${d['platform']})'),
                    subtitle: Text(d['isActive'] == false || d['revokedAtUtc'] != null ? 'Revoked' : 'Active'),
                    trailing: d['isActive'] == false || d['revokedAtUtc'] != null
                        ? null
                        : TextButton(
                            onPressed: () => _revokeDevice(d['id'].toString(), d['deviceName'].toString()),
                            child: const Text('Revoke', style: TextStyle(color: OmegaTheme.dangerRed)),
                          ),
                  )),
            ],
          ),
        ),
      ],
    );
  }
}
