import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:uuid/uuid.dart';

typedef _Row = Map<String, dynamic>;

class ChatScreen extends StatefulWidget {
  final OmegaApiClient? api;
  final bool demo, parent;
  const ChatScreen(
      {super.key, required this.api, required this.demo, required this.parent});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  List<_Row>? rooms;
  _Row? room;
  String search = '';
  bool failed = false;
  Timer? directoryTimer;
  @override
  void dispose() {
    directoryTimer?.cancel();
    super.dispose();
  }

  final samples = <String, List<_Row>>{};
  final drafts = <String, String>{};
  @override
  void initState() {
    super.initState();
    load();
    if (!widget.demo) {
      directoryTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          load();
        }
      });
    }
  }

  Future<void> load() async {
    try {
      final data = widget.demo
          ? <_Row>[
              if (!widget.parent)
                {'key': 'staff', 'name': 'All staff', 'kind': 'School'},
              {
                'key': 'class',
                'name': 'Grade 6 · A · 2026–27',
                'kind': 'Class'
              },
              if (!widget.parent)
                {'key': 'dm', 'name': 'Anita Devi', 'kind': 'Direct'}
            ]
          : await widget.api!.chatRooms();
      if (!mounted) return;
      setState(() {
        failed = false;
        rooms = data;
        room = data.where((r) => r['key'] == room?['key']).firstOrNull;
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void denied() {
    drafts.remove(room?['key']);
    setState(() => room = null);
    load();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Access to this conversation has changed.')));
  }

  Widget directory() {
    final visible = rooms
            ?.where((r) =>
                '${r['name']} ${r['kind']}'.toLowerCase().contains(search))
            .toList() ??
        [];
    return Column(children: [
      ListTile(
          title: Text(widget.demo ? 'Chat · Demo' : 'Chat',
              style: Theme.of(context).textTheme.titleLarge),
          trailing: IconButton(
              tooltip: 'Refresh conversations',
              onPressed: load,
              icon: const Icon(Icons.refresh))),
      Padding(
          padding: const EdgeInsets.all(10),
          child: TextField(
              onChanged: (s) => setState(() => search = s.trim().toLowerCase()),
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Find a conversation'))),
      if (failed)
        TextButton(
            onPressed: load, child: const Text('Could not load chats. Retry')),
      if (rooms == null && !failed) const LinearProgressIndicator(),
      if (rooms != null && visible.isEmpty)
        const Expanded(child: Center(child: Text('No matching conversations'))),
      if (visible.isNotEmpty)
        Expanded(
            child: ListView.builder(
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final r = visible[i];
                  final selected = room?['key'] == r['key'];
                  return ListTile(
                      selected: selected,
                      selectedTileColor:
                          Theme.of(context).colorScheme.secondaryContainer,
                      leading: CircleAvatar(
                          child: Icon(switch (r['kind']) {
                        'Class' => Icons.school_outlined,
                        'Direct' => Icons.person_outline,
                        _ => Icons.groups_outlined
                      })),
                      title: Text(r['name']),
                      subtitle: Text(r['kind']),
                      trailing: (r['unread'] ?? 0) > 0 && !selected
                          ? Badge(label: Text("${r['unread']}"))
                          : null,
                      onTap: () => setState(() => room = r));
                }))
    ]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final wide = size.maxWidth >= 740;
        final r = room;
        final thread = r == null
            ? const Center(child: Text('Choose a conversation'))
            : _Thread(
                key: ValueKey(r['key']),
                room: r,
                api: widget.api,
                demo: widget.demo
                    ? samples.putIfAbsent(r['key'], () => [])
                    : null,
                drafts: drafts,
                denied: denied,
                reload: load,
                back: wide ? null : () => setState(() => room = null));
        return Material(
            child: wide
                ? Row(children: [
                    SizedBox(width: 288, child: directory()),
                    const VerticalDivider(width: 1),
                    Expanded(child: thread)
                  ])
                : PopScope(
                    canPop: r == null,
                    onPopInvokedWithResult: (popped, _) {
                      if (!popped && mounted) setState(() => room = null);
                    },
                    child: r == null ? directory() : thread));
      });
}

class _Thread extends StatefulWidget {
  final _Row room;
  final OmegaApiClient? api;
  final List<_Row>? demo;
  final Map<String, String> drafts;
  final VoidCallback denied, reload;
  final VoidCallback? back;
  const _Thread(
      {super.key,
      required this.room,
      required this.api,
      required this.demo,
      required this.drafts,
      required this.denied,
      required this.reload,
      this.back});
  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  String get room => widget.room['key'];
  late final input = TextEditingController(text: widget.drafts[room]);
  final scroll = ScrollController();
  final focus = FocusNode();
  final rows = <_Row>[];

  bool reading = false,
      sending = false,
      loaded = false,
      more = false,
      offline = false,
      sendFailed = false;
  String? retryId;
  String? latest, reply;
  bool get locked =>
      widget.room['announcementsOnly'] == true &&
      widget.room['moderate'] != true;
  Future<void> listen() async {
    await refresh();
    while (true) {
      if (!mounted) return;
      if (offline ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (mounted &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            ModalRoute.of(context)?.isCurrent == true) {
          await refresh();
        }
        continue;
      }
      try {
        final changed = await widget.api!.waitForChat(room, latest);
        if (!mounted) return;
        if (changed) {
          latest = null;
          widget.reload();
        }
        await refresh();
      } catch (e) {
        if (!mounted) return;
        if (blocked(e)) {
          widget.denied();
          return;
        }
        setState(() => offline = true);
      }
    }
  }

  Future<void> action(String name,
      {bool? remove, Map<String, dynamic>? data}) async {
    try {
      await widget.api!.chatAction(room, name, remove: remove, data: data);
      if (!mounted) return;
      widget.reload();
      latest = null;
      rows.clear();
      await refresh();
      if (mounted && remove == false) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Reported to class moderators.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not save. Check your permissions and retry.')));
      }
    }
  }

  Future<void> policy() async {
    var announcements = widget.room['announcementsOnly'] == true;
    int? days = widget.room['retentionDays'];
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                    title: const Text('Class chat settings'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      SwitchListTile(
                          title: const Text('Announcements only'),
                          subtitle: const Text(
                              'Only teachers and school leaders can post.'),
                          value: announcements,
                          onChanged: (v) => update(() => announcements = v)),
                      if (widget.room['manager'] == true) ...[
                        DropdownButtonFormField<int>(
                            initialValue: days ?? 0,
                            decoration: const InputDecoration(
                                labelText: 'Keep messages for'),
                            items: [
                              for (final n in {
                                0,
                                30,
                                90,
                                365,
                                if (days != null) days!
                              })
                                DropdownMenuItem(
                                    value: n,
                                    child:
                                        Text(n == 0 ? 'No limit' : '$n days'))
                            ],
                            onChanged: (v) => days = v == 0 ? null : v),
                        const Text(
                            'Older messages will be permanently deleted during hourly cleanup.')
                      ]
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Save'))
                    ])));
    if (ok == true && mounted) {
      await action('policy',
          data: {'announcementsOnly': announcements, 'retentionDays': days});
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.demo != null) {
      rows.addAll(widget.demo!);
      loaded = true;
      return;
    }
    unawaited(listen());
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool blocked(Object e) =>
      e is OmegaApiException && [401, 403].contains(e.statusCode);
  Future<void> refresh({bool older = false}) async {
    if (reading) return;
    reading = true;
    try {
      final page = await widget.api!.messages(room,
          before: older ? rows.last['id'] : null,
          latest: older ? null : latest);
      if (!mounted) return;
      if (!older && page.isNotEmpty) {
        latest = page.first['id'];
        if (WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            ModalRoute.of(context)?.isCurrent == true) {
          unawaited(
              widget.api!.chatAction(room, 'seen/$latest').catchError((_) {}));
          widget.room['unread'] = 0;
        }
        for (final record in page) {
          final index = rows.indexWhere((r) => r['id'] == record['id']);
          if (index >= 0) rows[index] = record;
        }
      }
      final ids = rows.map((m) => m['id']).toSet();
      final fresh = page.where((m) => !ids.contains(m['id'])).toList();
      if (!loaded || offline || page.isNotEmpty || older) {
        setState(() {
          if (!loaded || older) more = page.length == 50;
          if (!older && page.length == 50 && fresh.length == 50) {
            rows.clear();
            more = true;
          }
          if (older) {
            rows.addAll(fresh);
          } else {
            rows.insertAll(0, fresh);
            rows.sort((a, b) {
              final time = DateTime.parse(b['createdAtUtc'])
                  .compareTo(DateTime.parse(a['createdAtUtc']));
              return time != 0 ? time : (b['id'] as String).compareTo(a['id']);
            });
          }
          loaded = true;
          offline = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (blocked(e)) {
        widget.denied();
        return;
      }
      if (!offline) setState(() => offline = true);
    } finally {
      reading = false;
    }
  }

  Future<void> send() async {
    final body = input.text.trim();
    if (locked || sending || body.isEmpty || !loaded) return;
    final id = retryId ??= const Uuid().v4();
    setState(() {
      sending = true;
      sendFailed = false;
    });
    try {
      final message = widget.demo != null
          ? <String, dynamic>{
              'id': id,
              'mine': true,
              'body': body,
              'senderName': 'You',
              'createdAtUtc': DateTime.now().toIso8601String()
            }
          : await widget.api!.sendChat(room, id, body, replyTo: reply);
      widget.demo?.insert(0, message);
      if (widget.drafts[room]?.trim() == body) widget.drafts.remove(room);
      if (!mounted) return;
      if (!rows.any((m) => m['id'] == message['id'])) rows.insert(0, message);
      input.clear();
      reply = null;
      retryId = null;
      focus.requestFocus();
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      if (blocked(e)) {
        widget.denied();
        return;
      }
      sendFailed = true;
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget bubble(_Row m) {
    final mine = m['mine'] == true;
    final colors = Theme.of(context).colorScheme;
    final time = DateTime.parse(m['createdAtUtc']).toLocal();
    return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
            constraints: const BoxConstraints(maxWidth: 500),
            margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
                color: mine
                    ? colors.primaryContainer
                    : colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      "${mine ? 'You' : m['senderName']}  ·  ${DateFormat('MMM d, HH:mm').format(time)}",
                      style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  if (m['reported'] == true)
                    const Text('Reported', style: TextStyle(color: Colors.red)),
                  if (m['replyTo'] != null)
                    Text(
                        '↳ ${rows.where((r) => r['id'] == m['replyTo']).firstOrNull?['body'] ?? 'Earlier message'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  SelectableText(m['body']),
                  if (widget.demo == null && m['removed'] != true)
                    PopupMenuButton<String>(
                        tooltip: 'Message options',
                        onSelected: (v) async {
                          if (v == 'Reply') {
                            setState(() {
                              reply = m['id'];
                              retryId = null;
                            });
                            focus.requestFocus();
                            return;
                          }
                          final yes = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                      title: Text('$v message?'),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('Cancel')),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: Text(v))
                                      ]));
                          if (yes == true && mounted) {
                            await action("moderate/${m['id']}",
                                remove: v == 'Remove');
                          }
                        },
                        itemBuilder: (_) => [
                              if (!locked)
                                const PopupMenuItem(
                                    value: 'Reply', child: Text('Reply')),
                              if (widget.room['kind'] == 'Class')
                                const PopupMenuItem(
                                    value: 'Report', child: Text('Report')),
                              if (widget.room['moderate'] == true)
                                const PopupMenuItem(
                                    value: 'Remove', child: Text('Remove'))
                            ])
                ])));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        ListTile(
            leading:
                widget.back == null ? null : BackButton(onPressed: widget.back),
            trailing: widget.room['moderate'] == true
                ? IconButton(
                    tooltip: 'Class chat settings',
                    onPressed: policy,
                    icon: const Icon(Icons.tune))
                : null,
            title: Text(widget.room['name'],
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(switch (widget.room['kind']) {
              'Class' => 'Visible to parents, teachers and school leaders',
              'Direct' => 'Private conversation',
              _ => 'School staff only'
            })),
        const Divider(height: 1),
        if (offline) const Text('Connection lost. Retrying…'),
        if (!loaded && !offline) const LinearProgressIndicator(),
        Expanded(
            child: loaded && rows.isEmpty
                ? const Center(child: Text('Start the conversation'))
                : ListView.builder(
                    controller: scroll,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    itemCount: rows.length + (more ? 1 : 0),
                    itemBuilder: (_, i) => i == rows.length
                        ? TextButton(
                            onPressed: () => refresh(older: true),
                            child: const Text('Load earlier messages'))
                        : bubble(rows[i]))),
        if (reply != null)
          ListTile(
              title: Text(
                  'Reply to ${rows.where((r) => r['id'] == reply).firstOrNull?['senderName'] ?? 'message'}'),
              trailing: IconButton(
                  tooltip: 'Cancel reply',
                  onPressed: () => setState(() {
                        reply = null;
                        retryId = null;
                      }),
                  icon: const Icon(Icons.close))),
        if (sendFailed)
          const Text('Send failed. Your draft is saved here. Retry with Send.'),
        if (locked)
          const Padding(
              padding: EdgeInsets.all(16), child: Text('Announcements only'))
        else
          Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        controller: input,
                        focusNode: focus,
                        readOnly: sending,
                        maxLength: 2000,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => send(),
                        onChanged: (text) {
                          retryId = null;
                          widget.drafts[room] = text;
                        },
                        decoration: const InputDecoration(
                            hintText: 'Write a message', counterText: ''))),
                const SizedBox(width: 8),
                IconButton.filled(
                    tooltip: 'Send',
                    onPressed: sending || !loaded ? null : send,
                    icon: const Icon(Icons.send_rounded))
              ]))
      ]);
}
