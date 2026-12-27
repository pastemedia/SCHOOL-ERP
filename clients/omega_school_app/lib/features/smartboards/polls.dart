part of 'smartboards.dart';

Future<void> showClassPolls(BuildContext context, OmegaApiClient api,
    {required bool instructor}) async {
  await Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => _Live(api, instructor)));
}

class _Live extends StatefulWidget {
  final OmegaApiClient api;
  final bool instructor;
  const _Live(this.api, this.instructor);
  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  late final Timer timer;
  List<_Json>? active;
  String? error;
  bool working = false;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (ModalRoute.of(context)?.isCurrent == true) refresh();
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> refresh([Future<void> Function()? command]) async {
    if (working) return;
    working = true;
    try {
      await command?.call();
      if (!mounted) return;
      active = await widget.api.boardList('polls/active');
      error = null;
    } catch (e) {
      error = e is OmegaApiException && e.statusCode == 409
          ? 'This section has a live poll or your vote is already recorded.'
          : _failure(e);
      if (command == null) active = null;
    } finally {
      working = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> create(bool random) async {
    final sections = await widget.api.getSections(assignedOnly: true);
    if (!mounted) return;
    final section = await showDialog<String>(
        context: context,
        builder: (ctx) =>
            SimpleDialog(title: const Text('Select a section'), children: [
              if (sections.isEmpty)
                const ListTile(title: Text('No assigned sections')),
              for (final s in sections)
                ListTile(
                    title: Text(s['name']),
                    subtitle: Text(s['roomNumber'] ?? s['id']),
                    onTap: () => Navigator.pop(ctx, s['id']))
            ]));
    if (section == null || !mounted) return;
    if (random) {
      final students = (await widget.api.getStudents(sectionId: section))
          .toList()
        ..shuffle();
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Random student'),
                  content: Text(students.isEmpty
                      ? 'No students'
                      : students.first.fullName),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Done'))
                  ]));
      return;
    }
    String question = '';
    final choices = List.filled(4, '');
    int answer = -1;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              final count = choices.where((v) => v.isNotEmpty).length;
              final valid = question.isNotEmpty &&
                  count >= 2 &&
                  choices.take(count).every((v) => v.isNotEmpty) &&
                  answer < count;
              return AlertDialog(
                  title: const Text('Live question'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        maxLength: 300,
                        decoration:
                            const InputDecoration(labelText: 'Question'),
                        onChanged: (v) => update(() => question = v.trim())),
                    for (int i = 0; i < 4; i++)
                      TextField(
                          maxLength: 100,
                          decoration: InputDecoration(
                              labelText:
                                  'Choice ${i + 1}${i > 1 ? " (optional)" : ""}'),
                          onChanged: (v) =>
                              update(() => choices[i] = v.trim())),
                    DropdownButtonFormField<int>(
                        initialValue: -1,
                        items: [
                          const DropdownMenuItem(
                              value: -1, child: Text('Unscored poll')),
                          for (int i = 0; i < 4; i++)
                            DropdownMenuItem(
                                value: i,
                                child: Text('Correct choice ${i + 1}'))
                        ],
                        onChanged: (v) => update(() => answer = v ?? -1))
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed:
                            valid ? () => Navigator.pop(ctx, true) : null,
                        child: const Text('Start'))
                  ]);
            }));
    if (ok == true && mounted) {
      await widget.api.boardRequest('polls/start', method: 'POST', body: {
        'sectionId': section,
        'question': question,
        'choices': choices.where((v) => v.isNotEmpty).toList(),
        'answer': answer < 0 ? null : answer
      });
    }
  }

  void reply(_Json p, _Json payload) => refresh(() async {
        await widget.api.boardRequest("polls/${p['sectionId']}",
            method: 'PATCH', body: {'pollId': p['id'], ...payload});
      });
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Live classroom'), actions: [
        if (widget.instructor)
          IconButton(
              tooltip: "Activity history",
              onPressed: () => _history(context, widget.api),
              icon: const Icon(Icons.history)),
        IconButton(
            tooltip: 'Refresh',
            onPressed: () => refresh(),
            icon: const Icon(Icons.refresh))
      ]),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
              onPressed: () => _reader(context),
              icon: const Icon(Icons.menu_book),
              label: const Text('Read EPUB')),
          OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const _Pendulum())),
              icon: const Icon(Icons.science),
              label: const Text('Pendulum lab'))
        ]),
        if (widget.instructor)
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => refresh(() => create(false)),
                icon: const Icon(Icons.poll),
                label: const Text('Start question')),
            OutlinedButton.icon(
                onPressed: () => refresh(() => create(true)),
                icon: const Icon(Icons.shuffle),
                label: const Text('Random student'))
          ]),
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Text(
                'Live questions expire after one hour or a server restart. Scores are for practice only.')),
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error))
        else if (active == null)
          const LinearProgressIndicator()
        else if (active!.isEmpty)
          const Text('No live questions. This list updates automatically.'),
        for (final p in active ?? <_Json>[])
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(p['question'],
                            style: Theme.of(context).textTheme.headlineSmall),
                        OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) => _Shared(
                                        widget.api, p, widget.instructor))),
                            icon: const Icon(Icons.draw),
                            label: const Text('Shared board')),
                        if (widget.instructor && p['stats'] != null) ...[
                          Text(
                              "${p['stats']['votes']} responses · ${p['stats']['contributors']} student artists · ${p['stats']['marks']} strokes"),
                          if (p['stats']['correctCount'] != null)
                            Text("${p['stats']['correctCount']} correct"),
                          TextButton(
                              onPressed: () => _exportResults(context, p),
                              child: const Text('Export anonymous report'))
                        ],
                        for (int i = 0; i < p['choices'].length; i++)
                          if (widget.instructor)
                            ListTile(
                                title: Text(p['choices'][i]),
                                trailing: Text("${p['counts'][i]} votes"))
                          else
                            OutlinedButton(
                                onPressed: p['voted']
                                    ? null
                                    : () => reply(p, {'vote': i}),
                                child: Text(p['choices'][i])),
                        if (widget.instructor) ...[
                          Text(
                              "Hands raised · ${(p['hands'] as List).join(', ')}"),
                          TextButton(
                              onPressed: () => refresh(() async {
                                    if (await _confirm(context,
                                        'Close and discard these live results?')) {
                                      await widget.api.boardRequest(
                                          "polls/${p['sectionId']}/${p['id']}",
                                          method: 'DELETE');
                                    }
                                  }),
                              child: const Text('End poll'))
                        ] else ...[
                          if (p['voted'])
                            Text(p['correct'] == null
                                ? 'Response recorded'
                                : p['correct']
                                    ? 'Correct'
                                    : 'Incorrect'),
                          FilledButton.tonalIcon(
                              onPressed: () =>
                                  reply(p, {'raised': !p['raised']}),
                              icon: const Icon(Icons.pan_tool),
                              label: Text(
                                  p['raised'] ? 'Lower hand' : 'Raise hand'))
                        ]
                      ])))
      ])));
}

Future<void> _history(BuildContext context, OmegaApiClient api) async {
  try {
    final rows = await api.boardList('polls/history');
    final sections = await api.getSections(assignedOnly: true);
    final names = {for (final s in sections) s['id']: s['name']};
    if (!context.mounted) return;
    int total(String k) => rows.fold<int>(0, (sum, r) => sum + (r[k] as int));
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Completed activities'),
                content: SizedBox(
                    width: 480,
                    child: ListView(shrinkWrap: true, children: [
                      Text(rows.isEmpty
                          ? 'End a live activity to save its summary.'
                          : 'Latest ${rows.length} activities · ${total("votes")} responses'),
                      for (final row in rows)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${names[row["section"]] ?? "Section"} · ${DateTime.parse(row["started"]).toLocal().toString().substring(0, 16)}'),
                            subtitle: Text(
                                '${row["votes"]} responses${row["correct"] == null ? "" : " · ${row["correct"]} correct"}\n${row["contributors"]} writers · ${row["marks"]} current strokes'))
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'))
                ]));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_failure(e))));
    }
  }
}
