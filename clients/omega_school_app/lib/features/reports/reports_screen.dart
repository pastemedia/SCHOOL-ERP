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
  final List<ReportJobDto> _jobs = [];
  String? _statusMsg;

  Future<void> _queueReport() async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _jobs.insert(
          0,
          ReportJobDto(
            id: 'demo-${_jobs.length + 1}',
            jobType: _reportType,
            status: 'Completed',
            resultFileName: '${_reportType}_demo.$_format',
          ),
        );
        _statusMsg = 'Generated formula-safe $_reportType.$_format (demo preview).';
      });
      return;
    }
    try {
      final job = await notifier.client!.queueReportJob(reportType: _reportType, format: _format);
      if (mounted) {
        setState(() {
          _jobs.insert(0, job);
          _statusMsg = 'Queued async report job ${job.id.substring(0, 8)} (${job.status}).';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Report queue failed: $e');
    }
  }

  Future<void> _refreshJob(ReportJobDto job) async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) return;
    try {
      final updated = await notifier.client!.getJobStatus(job.id);
      if (!mounted) return;
      setState(() {
        final idx = _jobs.indexWhere((j) => j.id == job.id);
        if (idx >= 0) _jobs[idx] = updated;
      });
    } catch (_) {}
  }

  Future<void> _downloadJob(ReportJobDto job) async {
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() => _statusMsg = 'Ready to export ${job.resultFileName} (formula injection neutralized).');
      return;
    }
    try {
      final bytes = await notifier.client!.downloadJobResult(job.id);
      final saved = await saveExportBytes(fileName: job.resultFileName ?? 'report.$_format', bytes: bytes);
      if (mounted) setState(() => _statusMsg = saved);
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Download failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Reports & Exports', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('Async server-generated CSV/XLSX exports with formula injection neutralization and audit logging.'),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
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
                    items: ['StudentStrength', 'FeeDues', 'TrialBalance', 'CollectionRegister']
                        .map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setState(() => _reportType = v ?? 'StudentStrength'),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _format,
                    decoration: const InputDecoration(labelText: 'Format'),
                    items: ['csv', 'xlsx'].map((f) => DropdownMenuItem(value: f, child: Text(f.toUpperCase()))).toList(),
                    onChanged: (v) => setState(() => _format = v ?? 'csv'),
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
              children: _jobs.map((j) => ListTile(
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
                  )).toList(),
            ),
          ),
      ],
    );
  }
}
