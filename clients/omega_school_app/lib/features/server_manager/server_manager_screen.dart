import '../../core/storage/secure_vault.dart';
import 'remote_access_wizard.dart';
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
  final _totpCtrl = TextEditingController();
  final _backupPassCtrl = TextEditingController();

  String _dbState = 'up';
  String _backupState = 'unknown';
  Uint8List? _qrPngBytes;
  String? _qrPayloadText;
  List<Map<String, dynamic>> _devices = [
    {'id': 'dev-1', 'deviceName': 'Principal Android Phone', 'platform': 'Android', 'isActive': true},
  ];

  // MFA & Audit state
  String? _mfaSecret;
  String? _mfaUri;
  Uint8List? _mfaQrBytes;
  bool _mfaEnabled = false;
  bool? _auditChainValid;
  int _auditTotalEvents = 0;
  String? _auditChainMessage;
  List<Map<String, dynamic>> _auditEvents = [
    {
      'id': 'evt-demo-1',
      'action': 'SchoolBootstrapped',
      'actorName': 'system',
      'resourceType': 'School',
      'outcome': 'Success',
      'entryHash': '9f2a4c7b1e3d80aa',
    },
  ];

  // Backups state
  List<Map<String, dynamic>> _backups = [
    {
      'id': 'bkp-demo-1',
      'fileName': 'omega-school-demo.obkp',
      'status': 'Completed',
      'isVerified': true,
      'sizeBytes': 245760,
      'bundleSha256': 'a1b2c3d4e5f67890abcdef1234567890abcdef1234567890abcdef1234567890',
    },
  ];

  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _devices = [];
      _backups = [];
      _auditEvents = [];
      _dbState = 'unknown';
      _backupState = 'unknown';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _totpCtrl.dispose();
    _backupPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final h = await notifier.client!.getHealthReady();
      final devs = await notifier.client!.getPairedDevices();
      final events = await notifier.client!.getAuditEvents(limit: 25);
      final backups = await notifier.client!.getBackups();
      if (!mounted) return;
      setState(() {
        _dbState = h['database']?.toString() ?? 'unknown';
        _backupState = h['lastBackup']?.toString() ?? 'unknown';
        _devices = devs;
        _auditEvents = events;
        _backups = backups;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Health check failed: $e');
    }
  }

  Future<void> _remoteAccess({bool pairOnly=false}) async {
    final session = ref.read(appSessionProvider);
    final api = ref.read(appSessionProvider.notifier).client;
    final vault = SecureVault();
    final key = 'remote.${session.schoolId}.${session.userId}';
    final saved = session.isDemoMode ? null : await vault.read(key);
    if (!mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => RemoteAccessWizard(
        initialHost: saved,
        pairOnly: pairOnly,
        localAdmin: !session.isDemoMode && session.isAuthenticated &&
            session.serverEndpoint == 'https://127.0.0.1:54800' &&
            session.hasAnyRole(['SchoolAdmin', 'Principal']),
        verified: (host) { vault.write(key, host); },
        issue: (address) async {
          if (api == null || session.isDemoMode || !mounted ||
              ref.read(appSessionProvider).userId != session.userId) {
            throw StateError('Sign in to your local school server.');
          }
          return api.createPairingToken(endpoint: address, suggestedLabel: 'Remote ERP device');
        },
      ),
    ));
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

  Future<void> _changeDevice(String id, String name, {bool restore = false}) async {
    final ok = await confirmDestructiveDialog(
      context,
      title: restore ? 'Restore device access?' : 'Revoke Paired Device',
      message: restore
          ? 'Allow "$name" to sign in again? Previous sessions will stay signed out.'
          : 'Revoke "$name"? It will be signed out and its cached data purged on next reconnect.',
      confirmLabel: restore ? 'Restore' : 'Revoke',
    );
    if (!ok || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _devices = _devices.map((d) => d['id'] == id ? {...d, 'isActive': restore, 'revokedAtUtc': null} : d).toList();
        _statusMsg = restore ? 'Restored $name (demo).' : 'Revoked $name (demo).';
      });
      return;
    }
    try {
      if (restore) {
        await notifier.client!.restorePairedDevice(id);
      } else {
        await notifier.client!.revokePairedDevice(id);
      }
      if (mounted) await _load();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update access. Refresh and try again.')));
    }
  }

  Future<void> _enrollMfa() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _mfaSecret = 'JBSWY3DPEHPK3PXP';
        _mfaUri = 'otpauth://totp/OmegaSchoolERP:admin@kvps.test?secret=JBSWY3DPEHPK3PXP&issuer=OmegaSchoolERP';
        _statusMsg = 'Generated TOTP MFA secret (demo). Enter any 6-digit code to activate.';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await notifier.client!.enrollMfa();
      final b64 = res['qrPngBase64']?.toString();
      if (!mounted) return;
      setState(() {
        _mfaSecret = res['secretBase32']?.toString();
        _mfaUri = res['otpAuthUri']?.toString();
        _mfaQrBytes = (b64 != null && b64.isNotEmpty) ? base64Decode(b64) : null;
        _statusMsg = 'Scan the QR code in your authenticator app and verify a 6-digit code.';
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'MFA enrollment failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyMfa() async {
    final code = _totpCtrl.text.trim();
    if (code.length < 6) {
      setState(() => _statusMsg = 'Enter a valid 6-digit TOTP code.');
      return;
    }
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _mfaEnabled = true;
        _statusMsg = 'TOTP MFA enabled (demo).';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await notifier.client!.verifyMfa(code);
      if (!mounted) return;
      setState(() {
        _mfaEnabled = res['mfaEnabled'] == true;
        _statusMsg = _mfaEnabled ? 'TOTP MFA is now active on this account.' : 'MFA verification failed.';
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'MFA verification failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyAuditChain() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _auditChainValid = true;
        _auditTotalEvents = _auditEvents.length;
        _auditChainMessage = 'Audit hash chain verified intact (demo).';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await notifier.client!.verifyAuditChain();
      final events = await notifier.client!.getAuditEvents(limit: 25);
      if (!mounted) return;
      setState(() {
        _auditChainValid = res['valid'] == true;
        _auditTotalEvents = (res['totalEvents'] as num?)?.toInt() ?? events.length;
        _auditChainMessage = res['message']?.toString();
        _auditEvents = events;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Audit chain check failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runBackup() async {
    final pass = _backupPassCtrl.text;
    if (pass.length < 10) {
      setState(() => _statusMsg = 'Recovery passphrase must be at least 10 characters.');
      return;
    }
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _backups = [
          {
            'id': 'bkp-demo-${_backups.length + 1}',
            'fileName': 'omega-school-${DateTime.now().toUtc().millisecondsSinceEpoch}.obkp',
            'status': 'Completed',
            'isVerified': true,
            'sizeBytes': 312400,
            'bundleSha256': 'f0e1d2c3b4a5968778695a4b3c2d1e0ff0e1d2c3b4a5968778695a4b3c2d1e0f',
          },
          ..._backups,
        ];
        _backupState = 'verified';
        _backupPassCtrl.clear();
        _statusMsg = 'Encrypted portable backup created (demo).';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await notifier.client!.runBackup(pass);
      _backupPassCtrl.clear();
      if (!mounted) return;
      setState(() {
        _statusMsg = 'Backup completed: ${res['fileName']} (${res['summaryMessage'] ?? ''})';
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Backup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    return ModuleTabs(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ModuleHeading('Omega Server Manager', icon: Icons.dns_outlined, color: const Color(0xFF74419B)),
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
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(_statusMsg!, style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(icon: Icon(Icons.qr_code_2), text: 'Health & Pairing'),
                    Tab(icon: Icon(Icons.verified_user_outlined), text: 'Security & Audit'),
                    Tab(icon: Icon(Icons.backup_outlined), text: 'Encrypted Backups'),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildHealthPairingTab(session.serverEndpoint),
                _buildSecurityAuditTab(),
                _buildBackupsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthPairingTab(String endpoint) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Endpoint: $endpoint', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                const Text('LAN access works offline. Set up remote access for staff, students and parents.'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(onPressed: _generateQr, icon: const Icon(Icons.qr_code_2), label: const Text('Generate Pairing QR')),
                    OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Refresh Health')),
                    OutlinedButton.icon(onPressed: () => _remoteAccess(pairOnly: true), icon: const Icon(Icons.qr_code_scanner), label: const Text('Remote pairing QR')),
                    OutlinedButton.icon(onPressed: () => _remoteAccess(), icon: const Icon(Icons.cloud_outlined), label: const Text('Cloudflare setup')),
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
              const ModuleRecord(title: Text('Paired Devices', style: TextStyle(fontWeight: FontWeight.w700))),
              ..._devices.map((d) => ModuleRecord(
                    leading: const Icon(Icons.smartphone_outlined),
                    title: Text('${d['deviceName']} (${d['platform']})'),
                    subtitle: Text(d['isActive'] == false || d['revokedAtUtc'] != null ? 'Revoked' : 'Active'),
                    trailing: d['isActive'] == false || d['revokedAtUtc'] != null
                        ? TextButton(
                            onPressed: () => _changeDevice(d['id'].toString(), d['deviceName'].toString(), restore: true),
                            child: const Text('Restore'),
                          )
                        : TextButton(
                            onPressed: () => _changeDevice(d['id'].toString(), d['deviceName'].toString()),
                            child: const Text('Revoke', style: TextStyle(color: OmegaTheme.dangerRed)),
                          ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Diagnostics & Offline Simulation', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('For testing offline queues without disconnecting Wi-Fi.'),
            children: [
              SwitchListTile(
                title: const Text('Simulate Offline Mode'),
                subtitle: const Text('Blocks official receipts and routes attendance drafts to the local queue.'),
                value: ref.watch(appSessionProvider).isOffline,
                onChanged: (v) => ref.read(appSessionProvider.notifier).setOfflineMode(v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSecurityAuditTab() {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('TOTP Multi-Factor Authentication', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    if (_mfaEnabled)
                      const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'MFA Active'),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Required for privileged remote logins (Admin, Principal, Accountant).'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _enrollMfa,
                  icon: const Icon(Icons.phonelink_lock),
                  label: const Text('Enroll TOTP MFA'),
                ),
                if (_mfaQrBytes != null) ...[
                  const SizedBox(height: 12),
                  Image.memory(_mfaQrBytes!, width: 160, height: 160),
                ],
                if (_mfaSecret != null) ...[
                  const SizedBox(height: 8),
                  SelectableText('Secret: $_mfaSecret', style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                  if (_mfaUri != null)
                    SelectableText(_mfaUri!, style: const TextStyle(fontSize: 10, fontFamily: 'monospace')),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 180,
                        child: TextField(textInputAction: TextInputAction.next,
                          controller: _totpCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '6-digit TOTP Code'),
                        ),
                      ),
                      FilledButton(
                        onPressed: _busy ? null : _verifyMfa,
                        child: const Text('Verify & Enable MFA'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Tamper-Evident Audit Hash Chain', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    if (_auditChainValid != null)
                      StatusIndicatorBadge(
                        level: _auditChainValid! ? OmegaHealthLevel.normal : OmegaHealthLevel.failed,
                        label: _auditChainValid! ? 'Chain Intact ($_auditTotalEvents)' : 'Tampered',
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _verifyAuditChain,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Verify Hash Chain'),
                ),
                if (_auditChainMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(_auditChainMessage!, style: const TextStyle(fontSize: 12)),
                ],
                const Divider(height: 20),
                ..._auditEvents.map((e) {
                  final hash = e['entryHash']?.toString() ?? '';
                  final shortHash = hash.length > 12 ? hash.substring(0, 12) : hash;
                  return ModuleRecord(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history, size: 18),
                    title: Text('${e['action']} • ${e['resourceType']}'),
                    subtitle: Text('By ${e['actorName'] ?? 'system'} • ${e['outcome']} • hash $shortHash'),
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBackupsTab() {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Create Encrypted Portable Backup (.obkp)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 6),
                const Text('AES-256-GCM encrypted pg_dump + attachment hashes. The passphrase is never stored on the server.'),
                const SizedBox(height: 12),
                TextField(textInputAction: TextInputAction.next,
                  controller: _backupPassCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Recovery Passphrase (min 10 chars)',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _runBackup,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Run Encrypted Backup'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ModuleRecord(title: Text('Backup History', style: TextStyle(fontWeight: FontWeight.w700))),
              if (_backups.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No backups recorded yet.'),
                ),
              ..._backups.map((b) {
                final sizeBytes = (b['sizeBytes'] as num?)?.toInt() ?? 0;
                final sizeKb = (sizeBytes / 1024).toStringAsFixed(1);
                final sha = b['bundleSha256']?.toString() ?? '';
                final shortSha = sha.length > 12 ? '${sha.substring(0, 12)}...' : sha;
                final verified = b['isVerified'] == true;
                return ModuleRecord(
                  leading: Icon(
                    verified ? Icons.verified_outlined : Icons.archive_outlined,
                    color: verified ? OmegaTheme.successGreen : OmegaTheme.primaryNavy,
                  ),
                  title: Text(b['fileName']?.toString() ?? 'backup.obkp'),
                  subtitle: Text('${b['status']} • $sizeKb KB • SHA-256 $shortSha'),
                  trailing: StatusIndicatorBadge(
                    level: verified ? OmegaHealthLevel.normal : OmegaHealthLevel.degraded,
                    label: verified ? 'Restore tested' : (b['status']?.toString() ?? 'Done'),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
