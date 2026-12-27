part of 'smartboards.dart';

class _Shared extends StatefulWidget {
  final OmegaApiClient api;
  final _Json poll;
  final bool teacher;
  const _Shared(this.api, this.poll, this.teacher);
  @override
  State<_Shared> createState() => _SharedState();
}

class _SharedState extends State<_Shared> {
  late final Timer timer;
  late final path =
      "polls/${widget.poll['sectionId']}/${widget.poll['id']}/ink";
  final lines = <_Json>[];
  List<double>? draft;
  int generation = -1, revision = 0;
  bool open = false, reading = false, ending = false;
  String? error;
  Future<void> queue = Future.value();
  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(const Duration(milliseconds: 900), (_) => read());
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> read() async {
    if (reading || !mounted || ending) return;
    reading = true;
    try {
      final data = await widget.api
          .boardRequest('$path?generation=$generation&after=${lines.length}');
      if (!mounted) return;
      if (generation != data['generation'] ||
          (data['offset'] == 0 && lines.isNotEmpty)) {
        lines.clear();
        draft = null;
      }
      generation = data['generation'];
      open = data['open'];
      if (!open && !widget.teacher) draft = null;
      lines.addAll((data['lines'] as List).cast<_Json>());
      error = null;
    } catch (e) {
      if (e is OmegaApiException && [403, 404].contains(e.statusCode)) {
        ending = true;
        timer.cancel();
        lines.clear();
        draft = null;
        error = 'This session has ended or access changed.';
      } else {
        error = 'Connection interrupted. Reconnecting…';
      }
    } finally {
      reading = false;
      if (mounted) setState(() => revision++);
    }
  }

  void send(String action, [List<double>? points]) {
    final body = {
      'action': action,
      'key': const Uuid().v4(),
      'generation': generation,
      if (points != null) 'points': points
    };
    queue = queue.then((_) async {
      if (!mounted || ending) return;
      try {
        await widget.api.boardRequest(path, method: 'PATCH', body: body);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Change was not confirmed. Check access and the 400-stroke limit.')));
        }
      }
      await read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = generation >= 0 &&
        error == null &&
        (open || widget.teacher) &&
        lines.length < 400;
    return Scaffold(
        appBar: AppBar(title: const Text('Shared board')),
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.all(10),
              child: Text(widget.poll['question'],
                  maxLines: 2, overflow: TextOverflow.ellipsis)),
          Expanded(
              child: Center(
                  child: AspectRatio(
                      aspectRatio: 1.6,
                      child: LayoutBuilder(builder: (context, c) {
                        void add(Offset p) {
                          if (draft == null || draft!.length >= 1024) return;
                          draft!.addAll([
                            (p.dx / c.maxWidth).clamp(0.0, 1.0).toDouble(),
                            (p.dy / c.maxHeight).clamp(0.0, 1.0).toDouble()
                          ]);
                          setState(() => revision++);
                        }

                        return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanStart: enabled
                                ? (d) {
                                    draft = [];
                                    add(d.localPosition);
                                  }
                                : null,
                            onPanUpdate:
                                enabled ? (d) => add(d.localPosition) : null,
                            onPanCancel: () => setState(() => draft = null),
                            onPanEnd: (_) {
                              final p = draft;
                              setState(() => draft = null);
                              if (enabled && p != null) send('draw', p);
                            },
                            child: CustomPaint(
                                painter: _SharedPainter(
                                    lines, draft, revision, widget.teacher)));
                      })))),
          Text(error ??
              "${open ? 'Students can draw' : 'Teacher only'} · ${lines.length}/400 strokes"),
          if (widget.teacher)
            Wrap(children: [
              FilledButton.tonalIcon(
                  onPressed: generation < 0 || ending
                      ? null
                      : () => send(open ? 'lock' : 'open'),
                  icon: Icon(open ? Icons.lock : Icons.edit),
                  label: Text(open ? 'Lock board' : 'Allow students')),
              TextButton(
                  onPressed: ending
                      ? null
                      : () async {
                          if (await _confirm(
                                  context, 'Clear everyone’s drawings?') &&
                              mounted) {
                            send('clear');
                          }
                        },
                  child: const Text('Clear'))
            ]),
          const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Visible to this section · Temporary session'))
        ])));
  }
}

class _SharedPainter extends CustomPainter {
  final List<_Json> lines;
  final List<double>? draft;
  final int revision;
  final bool teacher;
  _SharedPainter(this.lines, this.draft, this.revision, this.teacher);
  @override
  bool shouldRepaint(_SharedPainter old) => revision != old.revision;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    void stroke(List p, bool owner) {
      final paint = Paint()
        ..color = owner ? const Color(0xff122642) : const Color(0xff175ccd)
        ..strokeWidth = size.width / 330
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(p[0] * size.width, p[1] * size.height);
      for (int i = 2; i < p.length; i += 2) {
        path.lineTo(p[i] * size.width, p[i + 1] * size.height);
      }
      canvas.drawPath(path, paint);
    }

    for (final line in lines) {
      stroke(line['points'], line['teacher']);
    }
    if (draft != null && draft!.isNotEmpty) stroke(draft!, teacher);
  }
}

Future<void> _exportResults(BuildContext context, _Json poll) async {
  try {
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert({
      'question': poll['question'],
      'choices': poll['choices'],
      'counts': poll['counts'],
      'stats': poll['stats'],
      'exported': DateTime.now().toUtc().toIso8601String()
    }));
    final status = await saveExportBytes(
        fileName: "poll-${poll['id']}.json", bytes: bytes);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(status)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report could not be saved.')));
    }
  }
}
