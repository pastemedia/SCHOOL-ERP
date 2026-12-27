import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../core/network/lan_discovery.dart';
import '../core/state/app_state.dart';
import '../localization/app_localizations.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _endpointCtrl = TextEditingController(text: 'https://192.168.1.10:54800');
  final _qrCtrl = TextEditingController();
  final _emailCtrl = TextEditingController(text: 'admin@kvps.test');
  final _passCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _qrCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _applyQrPayload() {
    try {
      final parsed = QrPairingPayload.parse(_qrCtrl.text.trim());
      ref.read(appSessionProvider.notifier).pairServer(
            endpoint: parsed.endpoint,
            certPinSha256: parsed.certPinSha256,
            deviceId: 'pending-device',
          );
      setState(() => _error = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Paired trust pin for ${parsed.endpoint}')),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: SingleChildScrollView(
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
                            const Icon(Icons.school, size: 32, color: OmegaTheme.primaryNavy),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(l10n.t('appTitle'),
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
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
                    const SizedBox(height: 8),
                    const Text('Local-first, offline-capable school ERP. LAN HTTPS pairing required.'),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _qrCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: l10n.t('pairQr'),
                        hintText: '{"v":1,"instanceId":"...","endpoint":"https://...","certPinSha256":"...","token":"...","expiresAtUtc":"..."}',
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _applyQrPayload,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(l10n.t('pairQr')),
                    ),
                    const Divider(height: 28),
                    TextField(
                      controller: _endpointCtrl,
                      decoration: const InputDecoration(labelText: 'Server Endpoint (Advanced Fallback)'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email / Username'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: OmegaTheme.dangerRed, fontSize: 12)),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => ref.read(appSessionProvider.notifier).enterDemoWorkspace(
                            roles: ['SchoolAdmin', 'Principal'],
                            userName: _emailCtrl.text.trim().isEmpty ? 'Principal Admin' : _emailCtrl.text.trim(),
                          ),
                      child: Text(l10n.t('login')),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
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

class DashboardView extends ConsumerWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(appSessionProvider);
    final l10n = AppLocalizations.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.t('dashboard'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            StatusIndicatorBadge(
              level: session.isOffline ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal,
              label: session.isOffline ? 'Offline Cache Active' : 'Server Healthy (LAN)',
            ),
            StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Backup: ${session.backupHealthLabel}'),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxis = constraints.maxWidth >= 900 ? 4 : (constraints.maxWidth >= 560 ? 2 : 1);
            return GridView.count(
              crossAxisCount: crossAxis,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 2.1,
              children: [
                _KpiCard(title: 'Active Students', value: '482', subtitle: 'Session ${session.academicYear}', icon: Icons.people),
                _KpiCard(title: 'Today Attendance', value: '94.6%', subtitle: '12 / 12 sections synced', icon: Icons.fact_check),
                _KpiCard(title: 'Fee Collection (Month)', value: formatInr(348500), subtitle: 'Ledger balanced', icon: Icons.payments),
                _KpiCard(title: 'Pending Offline Queue', value: '${session.pendingSyncCount}', subtitle: 'Server-confirmed required', icon: Icons.sync),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline, color: OmegaTheme.primaryNavy),
            title: Text(l10n.t('offlineDraftNotice')),
            trailing: Switch(
              value: session.isOffline,
              onChanged: (v) => ref.read(appSessionProvider.notifier).setOfflineMode(v),
            ),
          ),
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  const _KpiCard({required this.title, required this.value, required this.subtitle, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, color: Color(0xFF475569), fontWeight: FontWeight.w600)),
                Icon(icon, size: 18, color: OmegaTheme.primaryNavy),
              ],
            ),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: OmegaTheme.primaryNavy)),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          ],
        ),
      ),
    );
  }
}

class AttendanceView extends ConsumerStatefulWidget {
  const AttendanceView({super.key});

  @override
  ConsumerState<AttendanceView> createState() => _AttendanceViewState();
}

class _AttendanceViewState extends ConsumerState<AttendanceView> {
  final Map<String, String> _marks = {
    'ADM-2026-00001 • Thoiba Singh (Demo) • ꯊꯣꯏꯕ ꯁꯤꯡꯍ': 'Present',
    'ADM-2026-00002 • Linthoi Devi (Demo) • ꯂꯤꯟꯊꯣꯏ ꯗꯦꯕꯤ': 'Present',
    'ADM-2026-00003 • Aarav Sharma (Demo) • आरव शर्मा': 'Absent',
    'ADM-2026-00004 • Chingkheinganbi Chanu (Demo)': 'Late',
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(l10n.t('attendance'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            FilledButton.icon(
              onPressed: () {
                if (session.isOffline) {
                  ref.read(appSessionProvider.notifier).enqueueOfflineAttendanceDraft({
                    'sectionId': 'demo-section',
                    'sessionDate': DateTime.now().toIso8601String().substring(0, 10),
                    'items': _marks,
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Queued offline attendance draft (pending server confirmation).')),
                  );
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Attendance batch submitted atomically to server.')),
                  );
                }
              },
              icon: Icon(session.isOffline ? Icons.save_outlined : Icons.cloud_upload_outlined),
              label: Text(session.isOffline ? 'Queue Offline Draft' : 'Save Attendance'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: _marks.entries.map((entry) {
              return ListTile(
                title: Text(entry.key),
                trailing: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Present', label: Text('P')),
                    ButtonSegment(value: 'Absent', label: Text('A')),
                    ButtonSegment(value: 'Late', label: Text('L')),
                    ButtonSegment(value: 'Excused', label: Text('E')),
                  ],
                  selected: {entry.value},
                  onSelectionChanged: (sel) => setState(() => _marks[entry.key] = sel.first),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class FeesCashierView extends StatefulWidget {
  const FeesCashierView({super.key});

  @override
  State<FeesCashierView> createState() => _FeesCashierViewState();
}

class _FeesCashierViewState extends State<FeesCashierView> {
  final num _tuitionDue = 2500;
  final num _transportDue = 800;
  final num _concession = 300;
  String _method = 'Cash';

  @override
  Widget build(BuildContext context) {
    final netPayable = _tuitionDue + _transportDue - _concession;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Fees & Double-Entry Cashier', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Active Student: ADM-2026-00001 • Thoiba Singh (Demo)', style: TextStyle(fontWeight: FontWeight.w700)),
                const Divider(height: 20),
                _FeeRow(label: 'Tuition Fee (2026-04)', amount: _tuitionDue),
                _FeeRow(label: 'Transport Fee (2026-04)', amount: _transportDue),
                _FeeRow(label: 'Approved Concession', amount: -_concession),
                const Divider(height: 20),
                _FeeRow(label: 'Net Payable', amount: netPayable, bold: true),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  children: ['Cash', 'UPI', 'Bank Transfer'].map((m) => ChoiceChip(
                        label: Text(m),
                        selected: _method == m,
                        onSelected: (_) => setState(() => _method = m),
                      )).toList(),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Receipts require live server confirmation (no official offline receipts). Reprints preserve exact receipt number with COPY watermark.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Prepared $_method payment for ${formatInr(netPayable)} with Idempotency-Key.')),
                        );
                      },
                      icon: const Icon(Icons.receipt_long),
                      label: const Text('Collect & Issue Receipt'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.balance),
                      label: const Text('Day-End Cash Close'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FeeRow extends StatelessWidget {
  final String label;
  final num amount;
  final bool bold;
  const _FeeRow({required this.label, required this.amount, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, fontSize: bold ? 15 : 13);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          InrMoneyText(amount: amount, style: style),
        ],
      ),
    );
  }
}

class ModulePlaceholderView extends StatelessWidget {
  final String title;
  final String description;
  final List<String> capabilities;
  final IconData icon;

  const ModulePlaceholderView({
    super.key,
    required this.title,
    required this.description,
    required this.capabilities,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Icon(icon, size: 28, color: OmegaTheme.primaryNavy),
            const SizedBox(width: 10),
            Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 8),
        Text(description),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: capabilities
                .map((c) => ListTile(
                      leading: const Icon(Icons.check_circle_outline, color: OmegaTheme.successGreen, size: 20),
                      title: Text(c),
                    ))
                .toList(),
          ),
        ),
      ],
    );
  }
}
