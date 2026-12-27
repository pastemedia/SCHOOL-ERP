import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _endpointCtrl = TextEditingController(text: 'https://127.0.0.1:54800');
  final _emailCtrl = TextEditingController(text: 'admin@kvps.test');
  final _passCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  final _qrCtrl = TextEditingController();
  final _deviceNameCtrl = TextEditingController(text: 'Office Client');

  final _bootTokenCtrl = TextEditingController();
  final _schoolNameCtrl = TextEditingController(text: 'Kangla Valley Public School');
  final _boardCtrl = TextEditingController(text: 'BSEM');
  final _cityCtrl = TextEditingController(text: 'Imphal');
  final _stateCtrl = TextEditingController(text: 'Manipur');
  final _yearCodeCtrl = TextEditingController(text: '2026-27');
  final _adminNameCtrl = TextEditingController(text: 'Principal Admin');
  final _adminEmailCtrl = TextEditingController(text: 'admin@school.local');
  final _adminPassCtrl = TextEditingController();

  bool _busy = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    for (final c in [
      _endpointCtrl, _emailCtrl, _passCtrl, _totpCtrl, _qrCtrl, _deviceNameCtrl,
      _bootTokenCtrl, _schoolNameCtrl, _boardCtrl, _cityCtrl, _stateCtrl, _yearCodeCtrl,
      _adminNameCtrl, _adminEmailCtrl, _adminPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _probeServer() async {
    setState(() { _busy = true; _statusMessage = null; _isError = false; });
    try {
      final res = await ref.read(appSessionProvider.notifier).probeHealth(_endpointCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Server ${res['status'] ?? 'ok'} (DB: ${res['database'] ?? 'unknown'}, bootstrapped: ${res['bootstrapped']})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMessage = 'Probe failed: $e'; _isError = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginLive() async {
    setState(() { _busy = true; _statusMessage = null; _isError = false; });
    try {
      await ref.read(appSessionProvider.notifier).loginLive(
            endpoint: _endpointCtrl.text.trim(),
            email: _emailCtrl.text.trim(),
            password: _passCtrl.text,
            totpCode: _totpCtrl.text.trim(),
          );
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMessage = '$e'; _isError = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairQr() async {
    setState(() { _busy = true; _statusMessage = null; _isError = false; });
    try {
      final parsed = await ref.read(appSessionProvider.notifier).redeemPairingQr(
            _qrCtrl.text.trim(),
            deviceName: _deviceNameCtrl.text.trim().isEmpty ? 'Omega Device' : _deviceNameCtrl.text.trim(),
          );
      if (!mounted) return;
      _endpointCtrl.text = parsed.endpoint;
      setState(() { _statusMessage = 'Paired securely with ${parsed.endpoint}'; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMessage = '$e'; _isError = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _bootstrapServer() async {
    setState(() { _busy = true; _statusMessage = null; _isError = false; });
    try {
      await ref.read(appSessionProvider.notifier).bootstrapLiveServer(
            endpoint: _endpointCtrl.text.trim(),
            bootstrapToken: _bootTokenCtrl.text.trim(),
            schoolName: _schoolNameCtrl.text.trim(),
            board: _boardCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            stateName: _stateCtrl.text.trim(),
            academicYearCode: _yearCodeCtrl.text.trim(),
            startDate: '2026-04-01',
            endDate: '2027-03-31',
            adminFullName: _adminNameCtrl.text.trim(),
            adminEmail: _adminEmailCtrl.text.trim(),
            adminPassword: _adminPassCtrl.text,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMessage = '$e'; _isError = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Card(
              margin: const EdgeInsets.all(20),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.school, size: 30, color: OmegaTheme.primaryNavy),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                l10n.t('appTitle'),
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        DropdownButton<Locale>(
                          value: session.locale,
                          underline: const SizedBox.shrink(),
                          items: AppLocalizations.supportedLocales
                              .map((loc) => DropdownMenuItem(
                                    value: loc,
                                    child: Text(AppLocalizations.localeDisplayName(loc), style: const TextStyle(fontSize: 12)),
                                  ))
                              .toList(),
                          onChanged: (loc) {
                            if (loc != null) ref.read(appSessionProvider.notifier).setLocale(loc);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('Local-first, offline-capable school ERP. Connect via LAN HTTPS or first-run setup.'),
                    const SizedBox(height: 12),
                    const TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [
                        Tab(icon: Icon(Icons.login), text: 'Sign In'),
                        Tab(icon: Icon(Icons.qr_code_scanner), text: 'Pair QR'),
                        Tab(icon: Icon(Icons.rocket_launch_outlined), text: 'Bootstrap'),
                      ],
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _isError ? const Color(0xFFFEF3F2) : const Color(0xFFECFDF3),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(color: _isError ? OmegaTheme.dangerRed : OmegaTheme.successGreen, fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 310,
                      child: TabBarView(
                        children: [
                          SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _endpointCtrl,
                                  decoration: const InputDecoration(labelText: 'Server Endpoint'),
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _busy ? null : _probeServer,
                                    icon: const Icon(Icons.network_check, size: 16),
                                    label: const Text('Probe /health/ready'),
                                  ),
                                ),
                                TextField(
                                  controller: _emailCtrl,
                                  decoration: const InputDecoration(labelText: 'Email / Username'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _passCtrl,
                                  obscureText: true,
                                  decoration: const InputDecoration(labelText: 'Password'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _totpCtrl,
                                  decoration: const InputDecoration(labelText: 'TOTP MFA Code (optional)'),
                                ),
                                const SizedBox(height: 14),
                                FilledButton(
                                  onPressed: _busy ? null : _loginLive,
                                  child: Text(_busy ? 'Signing in...' : l10n.t('login')),
                                ),
                              ],
                            ),
                          ),
                          SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _deviceNameCtrl,
                                  decoration: const InputDecoration(labelText: 'Device Label'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _qrCtrl,
                                  maxLines: 5,
                                  decoration: InputDecoration(
                                    labelText: l10n.t('pairQr'),
                                    hintText: '{"v":1,"instanceId":"...","endpoint":"https://...","certPinSha256":"...","token":"...","expiresAtUtc":"..."}',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _busy ? null : _pairQr,
                                  icon: const Icon(Icons.verified_user_outlined),
                                  label: const Text('Verify Pin & Pair Device'),
                                ),
                              ],
                            ),
                          ),
                          SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _endpointCtrl,
                                  decoration: const InputDecoration(labelText: 'Local Server Endpoint'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _bootTokenCtrl,
                                  decoration: const InputDecoration(labelText: 'One-Time Bootstrap Token'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _schoolNameCtrl,
                                  decoration: const InputDecoration(labelText: 'School Name'),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    SizedBox(width: 140, child: TextField(controller: _boardCtrl, decoration: const InputDecoration(labelText: 'Board'))),
                                    SizedBox(width: 140, child: TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City'))),
                                    SizedBox(width: 140, child: TextField(controller: _yearCodeCtrl, decoration: const InputDecoration(labelText: 'Session'))),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextField(controller: _adminNameCtrl, decoration: const InputDecoration(labelText: 'Admin Full Name')),
                                const SizedBox(height: 8),
                                TextField(controller: _adminEmailCtrl, decoration: const InputDecoration(labelText: 'Admin Email')),
                                const SizedBox(height: 8),
                                TextField(controller: _adminPassCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Admin Password (min 8 chars)')),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: _busy ? null : _bootstrapServer,
                                  child: const Text('Initialize School Server'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => ref.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['SchoolAdmin', 'Principal'], userName: 'Admin Demo'),
                          child: const Text('Preview Admin'),
                        ),
                        TextButton(
                          onPressed: () => ref.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Teacher'], userName: 'Teacher Demo'),
                          child: const Text('Preview Teacher'),
                        ),
                        TextButton(
                          onPressed: () => ref.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Cashier'], userName: 'Cashier Demo'),
                          child: const Text('Preview Cashier'),
                        ),
                        TextButton(
                          onPressed: () => ref.read(appSessionProvider.notifier).enterDemoWorkspace(roles: ['Guardian'], userName: 'Guardian Demo'),
                          child: const Text('Preview Parent'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
