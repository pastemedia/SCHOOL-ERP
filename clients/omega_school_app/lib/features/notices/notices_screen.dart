import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';

class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  List<NoticeDto> _notices = const [
    NoticeDto(
      id: 'n-1',
      title: 'Term I Examination Schedule Published',
      body: 'Please check the published exam timetable. Push payloads never include grades or student PII.',
      priority: 'High',
      publishedAtUtc: '2026-12-27',
    ),
    NoticeDto(
      id: 'n-2',
      title: 'Winter Vacation Dates',
      body: 'School remains closed during winter holidays as per academic calendar.',
      priority: 'Normal',
      publishedAtUtc: '2026-12-20',
    ),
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
      final res = await notifier.client!.getNotices();
      if (mounted) setState(() => _notices = res);
    } catch (_) {}
  }

  Future<void> _createNoticeDialog() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    String priority = 'Normal';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('Publish Notice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
                const SizedBox(height: 8),
                TextField(controller: bodyCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: ['Normal', 'High'].map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                  onChanged: (v) => setModal(() => priority = v ?? 'Normal'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode || notifier.client == null) {
      setState(() {
        _notices = [
          NoticeDto(id: 'n-${_notices.length + 1}', title: titleCtrl.text.trim(), body: bodyCtrl.text.trim(), priority: priority, publishedAtUtc: 'Today'),
          ..._notices,
        ];
        _statusMsg = 'Notice published with sanitized push outbox (demo).';
      });
      return;
    }
    try {
      await notifier.client!.createNotice(title: titleCtrl.text.trim(), body: bodyCtrl.text.trim(), priority: priority);
      await _load();
      if (mounted) setState(() => _statusMsg = 'Notice published to server.');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Publish failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = ref.watch(appSessionProvider).hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Notices & Announcements', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            if (canWrite)
              FilledButton.icon(onPressed: _createNoticeDialog, icon: const Icon(Icons.add_comment_outlined), label: const Text('New Notice')),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        ..._notices.map((n) => Card(
              child: ListTile(
                leading: Icon(Icons.campaign_outlined, color: n.priority == 'High' ? OmegaTheme.accentAmber : OmegaTheme.primaryNavy),
                title: Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${n.body}\n${n.publishedAtUtc}'),
                isThreeLine: true,
                trailing: TextButton(
                  onPressed: () async {
                    final notifier = ref.read(appSessionProvider.notifier);
                    if (!ref.read(appSessionProvider).isDemoMode && notifier.client != null) {
                      await notifier.client!.acknowledgeNotice(n.id);
                    }
                    if (mounted) setState(() => _statusMsg = 'Acknowledged "${n.title}".');
                  },
                  child: const Text('Ack'),
                ),
              ),
            )),
      ],
    );
  }
}
