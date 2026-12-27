part of 'smartboards.dart';

typedef _Json = Map<String, dynamic>;

String _failure(Object error) {
  if (error is OmegaApiException) {
    switch (error.statusCode) {
      case 409:
        return 'A newer version exists, the display is busy or the asset tag is in use. Refresh and try again.';
      case 403:
        return 'Your account cannot perform this action.';
      case 400:
      case 413:
        return 'Check the title or reduce the drawing size before retrying.';
      case 404:
        return 'Unavailable. Refresh the list and check the school server version.';
    }
  }
  return 'Could not connect. Check the school server and retry.';
}

Future<bool> _confirm(BuildContext context, String question) =>
    showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(title: Text(question), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Confirm'))
            ])).then((v) => v == true);

class _Library extends StatefulWidget {
  final OmegaApiClient api;
  final bool manager;
  final String endpoint, scope;
  const _Library(this.api, this.manager, this.endpoint,
      {super.key, required this.scope});
  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> {
  late Future<List<List<_Json>>> data = load();
  Future<List<List<_Json>>> load() => Future.wait(
      [widget.api.boardList('files'), widget.api.boardList('displays')]);
  void refresh() => setState(() {
        data = load();
      });
  bool working = false;
  String search = '';
  late final Timer poll;
  @override
  void initState() {
    super.initState();
    poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!working && ModalRoute.of(context)?.isCurrent == true) refresh();
    });
  }

  @override
  void dispose() {
    poll.cancel();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (working) return;
    setState(() => working = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_failure(e))));
      }
    } finally {
      if (mounted) {
        working = false;
        refresh();
      }
    }
  }

  Future<void> register() async {
    String room = '', asset = '', model = '', notes = '';
    String? section;
    final sections = await widget.api.getSections();
    if (!mounted) return;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                    title: const Text('Register display'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          autofocus: true,
                          maxLength: 80,
                          decoration: const InputDecoration(labelText: 'Room'),
                          onChanged: (v) => update(() => room = v.trim())),
                      TextField(
                          maxLength: 80,
                          decoration: const InputDecoration(
                              labelText: 'Asset tag or serial number'),
                          onChanged: (v) => update(() => asset = v.trim())),
                      DropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Teacher access'),
                          hint: const Text('Managers only'),
                          items: [
                            for (final x in sections)
                              DropdownMenuItem(
                                  value: x['id'] as String,
                                  child: Text(
                                      "${x['name']} · ${x['id'].toString().substring(0, 6)}"))
                          ],
                          onChanged: (v) => section = v),
                      TextField(
                          maxLength: 100,
                          decoration: const InputDecoration(
                              labelText: 'Manufacturer and model'),
                          onChanged: (v) => model = v.trim()),
                      TextField(
                          maxLength: 500,
                          decoration: const InputDecoration(
                              labelText: 'Warranty and service notes'),
                          onChanged: (v) => notes = v.trim())
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: room.isEmpty || asset.isEmpty
                              ? null
                              : () => Navigator.pop(ctx, true),
                          child: const Text('Register'))
                    ])));
    if (ok != true || !mounted) return;
    final result =
        await widget.api.boardRequest('displays', method: 'PATCH', body: {
      'room': room,
      'asset': asset,
      'sectionId': section,
      'model': model,
      'serviceNotes': notes
    });
    await pair(room, result);
  }

  Future<void> pair(String room, _Json result) async {
    if (!mounted) return;
    final url = Uri.parse(widget.endpoint)
        .resolve('/board')
        .replace(fragment: result['token'])
        .toString();
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('Pair $room'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  QrImageView(
                      data: url, size: 200, backgroundColor: Colors.white),
                  const Text(
                      'Expires after 8 hours. Renew to invalidate the old link.'),
                  const Text(
                      'Open this private link in the display browser. Anyone with it can watch this display. Keep it private.'),
                  const SizedBox(height: 12),
                  SelectableText(url)
                ])),
                actions: [
                  TextButton.icon(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: url)),
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy private link')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Done'))
                ]));
  }

  Widget file(_Json x) => Card(
      child: ListTile(
          leading: const Icon(Icons.draw_outlined),
          title: Text(x['title']),
          subtitle: Text(
              "Revision ${x['revision']} · ${x['updated'].toString().split('T').first}"),
          onTap: x['archived'] == true
              ? null
              : () => run(() async {
                    final saved =
                        await widget.api.boardRequest("files/${x['id']}");
                    if (mounted) {
                      await openBoard(context,
                          scope: widget.scope,
                          client: widget.api,
                          title: saved['title'],
                          saved: saved);
                    }
                  }),
          trailing: PopupMenuButton<String>(
              tooltip: 'Board options',
              itemBuilder: (_) => [
                    PopupMenuItem(
                        value: 'archive',
                        child: Text(x['archived'] == true
                            ? 'Restore'
                            : 'Move to recycle bin')),
                    const PopupMenuItem(
                        value: 'history', child: Text('Version history')),
                    if (x['archived'] == true)
                      const PopupMenuItem(
                          value: 'delete', child: Text('Delete permanently'))
                  ],
              onSelected: (action) => run(() async {
                    final path = "files/${x['id']}";
                    if (action == 'history') {
                      final items = await widget.api.boardList('$path/history');
                      if (!mounted) return;
                      final version = await showDialog<int>(
                          context: context,
                          builder: (ctx) => SimpleDialog(
                                  title: const Text('Open an earlier copy'),
                                  children: [
                                    if (items.isEmpty)
                                      const ListTile(
                                          title: Text('No earlier versions')),
                                    for (final item in items)
                                      ListTile(
                                          title: Text(
                                              "${item['title']} · v${item['revision']}"),
                                          subtitle: Text(item['updated']),
                                          onTap: () => Navigator.pop(
                                              ctx, item['revision']))
                                  ]));
                      if (version == null || !mounted) return;
                      final saved = await widget.api
                          .boardRequest('$path/history/$version');
                      if (mounted) {
                        await openBoard(context,
                            scope: widget.scope,
                            client: widget.api,
                            title: saved['title'],
                            saved: saved);
                      }
                    } else if (action == 'archive') {
                      await widget.api.boardRequest(
                          "$path/${x['revision']}/archive",
                          method: 'PATCH');
                    } else if (await _confirm(context,
                        'Delete this board and all versions permanently?')) {
                      await widget.api.boardRequest("$path/${x['revision']}",
                          method: 'DELETE');
                    }
                  }))));
  Widget display(_Json x) => Card(
      child: ListTile(
          leading: Icon(x['online'] ? Icons.connected_tv : Icons.tv_off),
          title: Text("${x['room']} · ${x['asset']}"),
          subtitle: Text([
            x['online'] ? 'Online' : 'Offline',
            if ((x['model'] ?? '') != '') x['model'],
            if ((x['serviceNotes'] ?? '') != '') x['serviceNotes'],
            if (x['expires'] == null ||
                DateTime.parse(x['expires']).isBefore(DateTime.now()))
              'Pairing expired',
            if (x['maintenance'])
              'Maintenance'
            else if (x['blanked'])
              'Blanked'
            else if (x['presenting'])
              'Casting'
          ].join(' · ')),
          trailing: !widget.manager
              ? null
              : PopupMenuButton<String>(
                  tooltip: 'Manage display',
                  itemBuilder: (_) => [
                        const PopupMenuItem(
                            value: 'renew', child: Text('Renew pairing QR')),
                        if (!x['maintenance'] && !x['blanked'])
                          const PopupMenuItem(
                              value: 'blank', child: Text('Blank screen')),
                        if (x['maintenance'] || x['blanked'])
                          const PopupMenuItem(
                              value: 'resume', child: Text('Resume')),
                        if (!x['maintenance'])
                          const PopupMenuItem(
                              value: 'maintenance',
                              child: Text('Stop for maintenance')),
                        for (final action in x['hardware'] ?? [])
                          PopupMenuItem<String>(
                              enabled: action != 'firmware' ||
                                  x['maintenance'] == true,
                              value: 'panel-$action',
                              child: Text('Hardware · $action')),
                        const PopupMenuItem(
                            value: 'revoke', child: Text('Revoke and remove'))
                      ],
                  onSelected: (cmd) => run(() async {
                        if (cmd.startsWith('panel-') &&
                            !await _confirm(context,
                                "Send ${cmd.substring(6)} to ${x['asset']} in ${x['room']}? This may interrupt a class. Verify device status before retrying.")) {
                          return;
                        }
                        if (!context.mounted) return;
                        if (cmd == 'revoke' &&
                            !await _confirm(context,
                                "Remove ${x['asset']} and invalidate its link?")) {
                          return;
                        }
                        final result = await widget.api.boardRequest(
                            "displays/${x['id']}/$cmd",
                            method: 'PATCH');
                        if (cmd.startsWith('panel-') && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text(
                                  'Command accepted. Check the physical display for completion.')));
                        }
                        if (cmd == 'renew' && mounted) {
                          await pair(x['room'], result);
                        }
                      }))));
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Divider(height: 32),
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('My saved boards',
                  style: Theme.of(context).textTheme.titleLarge),
              IconButton(
                  tooltip: 'Refresh boards and displays',
                  onPressed: working ? null : refresh,
                  icon: const Icon(Icons.refresh))
            ]),
        if (working) const LinearProgressIndicator(),
        FutureBuilder<List<List<_Json>>>(
            future: data,
            builder: (_, s) {
              if (s.hasError) return Text(_failure(s.error!));
              if (!s.hasData) return const LinearProgressIndicator();
              final files = s.data!.first, displays = s.data!.last;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (files.isEmpty)
                      const Text(
                          'Choose Save board in the editor to reopen drawings on another device.'),
                    if (files.isNotEmpty)
                      TextField(
                          decoration: const InputDecoration(
                              labelText: 'Find a board',
                              prefixIcon: Icon(Icons.search)),
                          onChanged: (v) =>
                              setState(() => search = v.toLowerCase())),
                    ...files
                        .where((x) =>
                            x['archived'] != true &&
                            x['title']
                                .toString()
                                .toLowerCase()
                                .contains(search))
                        .map(file),
                    if (files.any((x) => x['archived'] == true))
                      ExpansionTile(
                          title: const Text('Recycle bin'),
                          children: files
                              .where((x) => x['archived'] == true)
                              .map(file)
                              .toList()),
                    const SizedBox(height: 20),
                    Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Classroom displays',
                              style: Theme.of(context).textTheme.titleLarge),
                          if (widget.manager)
                            OutlinedButton.icon(
                                onPressed: working ? null : () => run(register),
                                icon: const Icon(Icons.add),
                                label: const Text('Register display'))
                        ]),
                    if (displays.isEmpty)
                      const Text(
                          'A principal or administrator can pair a browser display for wireless casting.'),
                    ...displays.map(display)
                  ]);
            })
      ]);
}

// Import drawing data only. File IDs, ownership and revisions never come from a drive.
Map<String, dynamic> decodeBoardFile(List<int> bytes) {
  if (bytes.length > 8000000) throw const FormatException();
  final doc = jsonDecode(utf8.decode(bytes)) as _Json;
  final title = doc['title'] as String;
  final drawing = doc['drawing'] as _Json;
  final pages = drawing['pages'] as List;
  if (doc['format'] != 'omega-board-1' ||
      title.trim().isEmpty ||
      title.length > 120 ||
      drawing['portrait'] is! bool ||
      drawing['grid'] is! bool ||
      pages.isEmpty ||
      pages.length > 100) {
    throw const FormatException();
  }
  final pictures = drawing['images'] as List?;
  if (pictures != null &&
      (pictures.length != pages.length ||
          pictures.whereType<String>().length > 4 ||
          pictures.fold<int>(0, (n, e) => n + ((e as String?)?.length ?? 0)) >
              3000000 ||
          pictures.any((e) =>
              e != null &&
              (e.length > 1500000 || !e.startsWith('iVBORw0KGgo'))))) {
    throw const FormatException();
  }
  int total = 0;
  for (final page in pages) {
    if (page is! List || page.length > 5000) throw const FormatException();
    for (final line in page) {
      final points = line['points'] as List;
      final color = line['color'] as int;
      final width = line['width'] ?? 6;
      if (width is! num ||
          !width.isFinite ||
          width < 1 ||
          width > 90 ||
          (line['text'] != null && (line['text'] as String).length > 300)) {
        throw const FormatException();
      }
      total += points.length;
      if (total > 300000 ||
          points.isEmpty ||
          points.length.isOdd ||
          color < 0 ||
          color > 0xffffffff ||
          points.any((n) => n is! num || !n.isFinite || n.abs() > 10000)) {
        throw const FormatException();
      }
    }
  }
  return {'title': title, 'drawing': drawing};
}
