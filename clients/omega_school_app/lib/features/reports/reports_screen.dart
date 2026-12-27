import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/files/file_saver.dart';
import '../../core/state/app_state.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _reportType = 'StudentStrength';
  String _format = 'csv';
  List<ReportJobDto> _jobs = [];
  Map<String, dynamic>? _complianceSummary;
  Timer? _pollTimer;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadJobs());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  bool get _isLive {
    final notifier = ref.read(appSessionProvider.notifier);
    return !ref.read(appSessionProvider).isDemoMode && notifier.client != null;
  }

  void _syncPolling() {
    final hasInFlight = _jobs.any((j) => j.status == 'Queued' || j.status == 'Running');
    if (_isLive && hasInFlight) {
      _pollTimer ??= Timer.periodic(const Duration(seconds: 3), (_) => _loadJobs());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _loadJobs() async {
    if (!_isLive) return;
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      final list = await client.getReportJobs();
      Map<String, dynamic>? comp;
      try {
        comp = await client.getComplianceSummary();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _jobs = list;
        if (comp != null) _complianceSummary = comp;
      });
      _syncPolling();
    } catch (_) {}
  }

  Future<void> _exportDirect(String kind) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'Generated $kind export (demo preview).');
      return;
    }
    final client = ref.read(appSessionProvider.notifier).client!;
    try {
      if (kind == 'tally') {
        final bytes = await client.downloadTallyXml();
        final saved = await saveExportBytes(fileName: 'TallyExport.xml', bytes: bytes);
        if (mounted) setState(() => _statusMsg = 'Tally XML saved (${bytes.length} bytes) → $saved');
      } else if (kind == 'udise') {
        final bytes = await client.downloadUdiseStudentsCsv();
        final saved = await saveExportBytes(fileName: 'UDISE-Students.csv', bytes: bytes);
        if (mounted) setState(() => _statusMsg = 'UDISE+ CSV saved (${bytes.length} bytes) → $saved');
      } else if (kind == 'apaar') {
        final bytes = await client.downloadApaarRosterCsv();
        final saved = await saveExportBytes(fileName: 'APAAR-Roster.csv', bytes: bytes);
        if (mounted) setState(() => _statusMsg = 'APAAR Roster CSV saved (${bytes.length} bytes) → $saved');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Export failed: ${friendlyErrorMessage(e)}');
    }
  }

  Future<void> _queueReport() async {
    if (!_isLive) {
      setState(() {
        _jobs = [
          ReportJobDto(
            id: 'demo-${_jobs.length + 1}',
            jobType: _reportType,
            status: 'Completed',
            resultFileName: '${_reportType}_demo.$_format',
          ),
          ..._jobs,
        ];
        _statusMsg = 'Generated formula-safe $_reportType.$_format (demo preview).';
      });
      return;
    }
    try {
      final job = await ref.read(appSessionProvider.notifier).client!.queueReportJob(reportType: _reportType, format: _format);
      if (!mounted) return;
      setState(() {
        _jobs = [job, ..._jobs];
        _statusMsg = 'Queued async report job ${job.id.substring(0, 8)} (${job.status}). Auto-refreshing...';
      });
      _syncPolling();
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Report queue failed: ${friendlyErrorMessage(e)}');
    }
  }

  Future<void> _refreshJob(ReportJobDto job) async {
    if (!_isLive) return;
    try {
      final updated = await ref.read(appSessionProvider.notifier).client!.getJobStatus(job.id);
      if (!mounted) return;
      setState(() {
        final idx = _jobs.indexWhere((j) => j.id == job.id);
        if (idx >= 0) _jobs[idx] = updated;
      });
      _syncPolling();
    } catch (_) {}
  }

  Future<void> _downloadJob(ReportJobDto job) async {
    if (!_isLive) {
      setState(() => _statusMsg = 'Ready to export ${job.resultFileName} (formula injection neutralized).');
      return;
    }
    try {
      final bytes = await ref.read(appSessionProvider.notifier).client!.downloadJobResult(job.id);
      final saved = await saveExportBytes(fileName: job.resultFileName ?? 'report.$_format', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Download failed: ${friendlyErrorMessage(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final comp = _complianceSummary;
    final formats = _reportType == 'TallyXml' ? ['xml'] : ['csv', 'xlsx'];
    final safeFormat = formats.contains(_format) ? _format : formats.first;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: moduleInsets(context),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ModuleHeading('Reports & Exports', icon: Icons.bar_chart_outlined, color: const Color(0xFF315FB1)),
            OutlinedButton.icon(onPressed: _loadJobs, icon: const Icon(Icons.refresh, size: 16), label: const Text('Refresh History')),
          ],
        ),
        const SizedBox(height: 8),
        const OmegaStepHint(
          text: 'Use the buttons below for instant Tally XML, UDISE+, or APAAR files. All CSV/Excel exports neutralize spreadsheet formulas automatically.',
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          OmegaFeedbackBanner(message: _statusMsg!, onDismiss: () => setState(() => _statusMsg = null)),
        ],
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Compliance & Accounting Exports (Tally / UDISE+ / APAAR)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 6),
                if (comp != null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'UDISE+: ${(comp['udiseCode'] ?? '').toString().isEmpty ? 'Unset' : comp['udiseCode']}'),
                      StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Active: ${comp['totalActiveStudents'] ?? 0}'),
                      StatusIndicatorBadge(
                        level: ((comp['missingPenCount'] as num?) ?? 0) > 0 ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal,
                        label: 'PEN Linked: ${comp['penLinkedCount'] ?? 0}',
                      ),
                      StatusIndicatorBadge(
                        level: ((comp['missingApaarCount'] as num?) ?? 0) > 0 ? OmegaHealthLevel.degraded : OmegaHealthLevel.normal,
                        label: 'APAAR Valid: ${comp['apaarValidFormatCount'] ?? 0}',
                      ),
                      StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Consents: ${comp['apaarConsentCount'] ?? 0}'),
                    ],
                  )
                else
                  const Text('Direct one-click statutory exports formatted for Tally Prime, UDISE+ portal upload, and APAAR readiness.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _exportDirect('tally'),
                      icon: const Icon(Icons.account_balance_outlined, size: 16),
                      label: const Text('Export Tally XML'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _exportDirect('udise'),
                      icon: const Icon(Icons.school_outlined, size: 16),
                      label: const Text('Export UDISE+ CSV'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _exportDirect('apaar'),
                      icon: const Icon(Icons.badge_outlined, size: 16),
                      label: const Text('Export APAAR Roster CSV'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _reportType,
                    decoration: const InputDecoration(labelText: 'Report Type'),
                    items: ['StudentStrength', 'FeeDues', 'TrialBalance', 'CollectionRegister', 'UdiseStudents', 'ApaarRoster', 'TallyXml']
                        .map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      final next = v ?? 'StudentStrength';
                      setState(() {
                        _reportType = next;
                        _format = next == 'TallyXml' ? 'xml' : (_format == 'xml' ? 'csv' : _format);
                      });
                    },
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('fmt-$_reportType'),
                    isExpanded: true,
                    initialValue: safeFormat,
                    decoration: const InputDecoration(labelText: 'Format'),
                    items: formats.map((f) => DropdownMenuItem(value: f, child: Text(f.toUpperCase()))).toList(),
                    onChanged: (v) => setState(() => _format = v ?? safeFormat),
                  ),
                ),
                FilledButton.icon(onPressed: _queueReport, icon: const Icon(Icons.play_arrow), label: const Text('Generate Report')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_jobs.isNotEmpty)
          Card(
            child: Column(
              children: _jobs
                  .map((j) => ModuleRecord(
                        leading: const Icon(Icons.bar_chart_outlined, color: OmegaTheme.primaryNavy),
                        title: Text(j.resultFileName ?? j.jobType),
                        subtitle: Text('Job ${j.id} • ${j.status}'),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            if (j.status != 'Completed')
                              IconButton(icon: const Icon(Icons.refresh), onPressed: () => _refreshJob(j)),
                            if (j.status == 'Completed')
                              OutlinedButton.icon(
                                onPressed: () => _downloadJob(j),
                                icon: const Icon(Icons.download_outlined, size: 16),
                                label: const Text('Export'),
                              ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
      ],
    );
  }
}
