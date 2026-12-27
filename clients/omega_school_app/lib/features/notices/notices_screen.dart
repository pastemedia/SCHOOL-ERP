import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../core/workflow_form.dart';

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
  List<Map<String, dynamic>> _sections = [];
  final Set<String> _ackedIds = {};
  String? _statusMsg;
  bool _loading = false;
  bool _unavailable = false;
  final _acknowledging = <String>{};

  @override
  void initState() {
    super.initState();
    if (!ref.read(appSessionProvider).isDemoMode) {
      _notices = [];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted || _loading) return;
    final session = ref.read(appSessionProvider);
    if (session.isDemoMode) return;
    final client = ref.read(appSessionProvider.notifier).client;
    setState(() => _loading = true);
    try {
      if (client == null || session.isOffline) throw StateError('Offline');
      final notices = await client.getNotices();
      if (!mounted) return;
      setState(() {
        _notices = notices;
        _unavailable = false;
        _ackedIds.clear();
      });
      if (session.hasAnyRole(['SchoolAdmin','Principal','Teacher'])) {
        try {
          final sections = await client.getSections();
          if (mounted) setState(() => _sections = sections);
        } catch (_) {
          if (mounted) {
            setState(() {
            _sections = [];
            _statusMsg = 'Section list unavailable. Refresh before targeting a class.';
          });
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
        _unavailable = true;
        _notices = [];
        _sections = [];
      });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _acknowledge(NoticeDto notice) async {
    if (_acknowledging.contains(notice.id)) return;
    setState(() => _acknowledging.add(notice.id));
    try {
      if (!ref.read(appSessionProvider).isDemoMode) {
        final client = ref.read(appSessionProvider.notifier).client;
        if (client == null) throw StateError('No server');
        await client.acknowledgeNotice(notice.id);
      }
      if (mounted) {
        setState(() {
        _ackedIds.add(notice.id);
        _statusMsg = 'Acknowledged "${notice.title}".';
      });
      }
    } catch (_) {
      if (mounted) setState(() => _statusMsg = 'Acknowledgement not confirmed. Refresh and try again.');
    } finally {
      if (mounted) setState(() => _acknowledging.remove(notice.id));
    }
  }

  Future<void> _createNoticeDialog() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    String priority = 'Normal';
    String audience = 'School'; // 'School' or section ID
    final ok = await showModuleDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => ModuleDialog(icon: Icons.campaign_outlined,
          title: const Text('Publish Notice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(textInputAction: TextInputAction.next, controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
                const SizedBox(height: 8),
                TextField(controller: bodyCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: ['Normal', 'High'].map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                  onChanged: (v) => setModal(() => priority = v ?? 'Normal'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: audience,
                  decoration: const InputDecoration(labelText: 'Audience'),
                  items: [
                    const DropdownMenuItem(value: 'School', child: Text('Whole School')),
                    ..._sections.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text('Section: ${s['name']}'))),
                  ],
                  onChanged: (v) => setModal(() => audience = v ?? 'School'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (titleCtrl.text.trim().isEmpty || bodyCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Enter both a title and message.')));
                return;
              }
              Navigator.pop(ctx,true);
            }, child: const Text('Publish')),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final body = bodyCtrl.text.trim();
    titleCtrl.dispose();
    bodyCtrl.dispose();
    if (ok != true || title.isEmpty || !mounted) return;

    final targetType = audience == 'School' ? 'School' : 'Section';
    final targetValue = audience == 'School' ? null : audience;

    final notifier = ref.read(appSessionProvider.notifier);
    if (ref.read(appSessionProvider).isDemoMode) {
      setState(() {
        _notices = [
          NoticeDto(id: 'n-${_notices.length + 1}', title: title, body: body, priority: priority, publishedAtUtc: 'Today'),
          ..._notices,
        ];
        _statusMsg = 'Notice published ($targetType) with sanitized push outbox (demo).';
      });
      return;
    }
    try {
      await notifier.client!.createNotice(
        title: title,
        body: body,
        priority: priority,
        targetType: targetType,
        targetValue: targetValue,
      );
      await _load();
      if (mounted) setState(() => _statusMsg = 'Notice published to server ($targetType).');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Publish failed: $e');
    }
  }

  Future<void> _sendAlert(NoticeDto notice) async {
    final api = ref.read(appSessionProvider.notifier).client;
    if (api == null) return;
    String? channel;
    final ok = await editWorkflow(context,'Send notice alert',Icons.notifications_active_outlined,[
      Text(notice.title),
      const Text('Send a generic reminder to subscribers in this notice’s audience. Provider charges may apply.'),
      recordChoice('Channel', [for (final c in ['Push','SMS','WhatsApp']) {'id':c}], (r)=>r['id'], (v)=>channel=v),
      const Text('Open Omega School ERP to read a new notice.'),
    ],action:'Send alert');
    if (!ok || channel == null) return;
    try {
      final result = await api.sendNoticeAlert(notice.id,channel!);
      if (mounted) setState(() => _statusMsg = '$channel • $result');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = 'Alert not confirmed: $e');
    }
  }

  bool _pendingOnly = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appSessionProvider);
    final canAct = !session.roles.contains('Auditor') && (session.isDemoMode || !session.isOffline && !_loading && !_unavailable);
    final canAlert = canAct && !session.isDemoMode && session.hasAnyRole(['SchoolAdmin','Principal']);
    final canWrite = canAct && session.hasAnyRole(['SchoolAdmin', 'Principal', 'Teacher']);
    final pending = _notices.where((n) => !n.isAcknowledgedByMe && !_ackedIds.contains(n.id));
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
            ModuleHeading('Notices & Announcements', icon: Icons.campaign_outlined, color: const Color(0xFF006F65)),
            if (!session.isDemoMode)
              IconButton(tooltip:'Refresh notices',onPressed:_loading || _acknowledging.isNotEmpty ? null : _load,icon:const Icon(Icons.refresh)),
            if (canWrite)
              FilledButton.icon(onPressed: _createNoticeDialog, icon: const Icon(Icons.add_comment_outlined), label: const Text('New Notice')),
          ],
        ),
        if (_statusMsg != null) ...[
          const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(10), child: Text(_statusMsg!))),
        ],
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: FilterChip(
          selected: _pendingOnly,
          label: Text('Needs acknowledgement (${pending.length})'),
          onSelected: (value) => setState(() => _pendingOnly = value),
        )),
        if (_loading) const LinearProgressIndicator()
        else if (_unavailable)
          const ListTile(leading:Icon(Icons.cloud_off),title:Text('Notices unavailable'),subtitle:Text('Check your school connection and refresh.'))
        else if (_notices.isEmpty)
          const ListTile(title:Text('No active notices'))
        else if (_pendingOnly && pending.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('All notices acknowledged.')),
        ...(_pendingOnly ? pending : _notices).map((n) {
              final isAcked = n.isAcknowledgedByMe || _ackedIds.contains(n.id);
              return Card(
                child: ModuleRecord(
                  leading: Icon(Icons.campaign_outlined, color: n.priority == 'High' ? OmegaTheme.accentAmber : OmegaTheme.primaryNavy),
                  title: Text(n.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children:[
                    Text('${n.body}\n${n.publishedAtUtc}'),
                    if (canAlert) TextButton.icon(onPressed:()=>_sendAlert(n),icon:const Icon(Icons.notifications_outlined),label:const Text('Send alert')),
                  ]),
                  trailing: isAcked
                      ? const StatusIndicatorBadge(level: OmegaHealthLevel.normal, label: 'Acknowledged')
                      : canAct ? TextButton(
                          onPressed: _acknowledging.contains(n.id) ? null : () => _acknowledge(n),
                          child: Text(_acknowledging.contains(n.id) ? 'Saving…' : 'Acknowledge'),
                        ) : null,
                ),
              );
            }),
      ],
    );
  }
}
