part of 'smartboards.dart';

List<String> readSlideText(Uint8List bytes) {
  if (bytes.length > 12000000) throw const FormatException();
  final archive = ZipDecoder().decodeBytes(bytes);
  final pattern = RegExp(r'^ppt/slides/slide([0-9]+)\.xml$');
  final files = archive.files.where((f) => pattern.hasMatch(f.name)).toList();
  int number(ArchiveFile f) => int.parse(pattern.firstMatch(f.name)![1]!);
  files.sort((a, b) => number(a).compareTo(number(b)));
  if (files.isEmpty ||
      files.length > 100 ||
      files.fold<int>(0, (sum, f) => sum + f.size) > 5000000) {
    throw const FormatException();
  }
  final output = <String>[];
  for (final file in files) {
    final source = utf8.decode(file.content);
    if (source.contains('<!DOCTYPE') || source.contains('<!ENTITY')) {
      throw const FormatException();
    }
    final doc = XmlDocument.parse(source);
    final paragraphs = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'p');
    final text = paragraphs
        .map((p) => p.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')
            .map((e) => e.innerText)
            .join()
            .trim())
        .where((s) => s.isNotEmpty)
        .join('\n');
    output.add(text);
  }
  return output;
}

class _Pendulum extends StatefulWidget {
  const _Pendulum();
  @override
  State<_Pendulum> createState() => _Lab();
}

class _Lab extends State<_Pendulum> with SingleTickerProviderStateMixin {
  late final AnimationController clock;
  double length = 1, gravity = 9.81;
  bool run = true;
  double get period => 2 * math.pi * math.sqrt(length / gravity);
  void reset() {
    clock.stop();
    clock.value = 0;
    if (run) {
      clock.repeat(period: Duration(milliseconds: (1000 * period).round()));
    }
  }

  @override
  void initState() {
    super.initState();
    clock = AnimationController(vsync: this);
    reset();
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Pendulum lab')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Period ${period.toStringAsFixed(2)} s',
            style: Theme.of(context).textTheme.headlineMedium),
        const Text('Small-angle model · T = 2π√(L/g) · No friction'),
        SizedBox(
            height: 270,
            child: AnimatedBuilder(
                animation: clock,
                builder: (_, child) => CustomPaint(
                    painter: _Swing(clock.value, length,
                        Theme.of(context).colorScheme.primary)))),
        Text('Length ${length.toStringAsFixed(1)} m'),
        Slider(
            value: length,
            min: .2,
            max: 2,
            divisions: 18,
            onChanged: (v) => setState(() {
                  length = v;
                  reset();
                })),
        Wrap(spacing: 8, children: [
          for (final e in {'Earth': 9.81, 'Moon': 1.62, 'Mars': 3.71}.entries)
            ChoiceChip(
                label: Text(e.key),
                selected: gravity == e.value,
                onSelected: (_) => setState(() {
                      gravity = e.value;
                      reset();
                    }))
        ]),
        Text(
            'Gravity $gravity m/s² · How does doubling the length change the period?'),
        FilledButton(
            onPressed: () => setState(() {
                  run = !run;
                  if (run) {
                    clock.repeat(
                        period:
                            Duration(milliseconds: (1000 * period).round()));
                  } else {
                    clock.stop();
                  }
                }),
            child: Text(run ? 'Pause' : 'Resume'))
      ])));
}

class _Swing extends CustomPainter {
  final double phase, length;
  final Color color;
  _Swing(this.phase, this.length, this.color);
  @override
  bool shouldRepaint(_Swing old) => true;
  @override
  void paint(Canvas c, Size size) {
    final pivot = Offset(size.width / 2, 18);
    final ball = pivot +
        Offset.fromDirection(
            math.pi / 2 + .2 * math.cos(phase * 2 * math.pi), length * 110);
    final brush = Paint()
      ..color = color
      ..strokeWidth = 3;
    c.drawLine(pivot, ball, brush);
    c.drawCircle(pivot, 5, brush);
    c.drawCircle(ball, 17, brush);
  }
}

// Extract chapter text only. Never load external references or execute book content.
List<String> readChapters(Uint8List bytes) {
  if (bytes.length > 12000000) throw const FormatException();
  final archive = ZipDecoder().decodeBytes(bytes);
  int remaining = 6000000;
  XmlDocument parse(String name) {
    final file = archive.findFile(name);
    if (file == null || file.size > 1500000 || (remaining -= file.size) < 0) {
      throw const FormatException();
    }
    final source = utf8.decode(file.content);
    if (source.contains('<!ENTITY') ||
        RegExp(r'<!DOCTYPE[^>]*\[').hasMatch(source)) {
      throw const FormatException();
    }
    return XmlDocument.parse(source);
  }

  Iterable<XmlElement> elements(XmlDocument document, String tag) =>
      document.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == tag);
  final root = elements(parse('META-INF/container.xml'), 'rootfile')
      .first
      .getAttribute('full-path')!;
  final manifest = parse(root);
  final paths = {
    for (final e in elements(manifest, 'item'))
      if (e.getAttribute('media-type') == 'application/xhtml+xml')
        e.getAttribute('id'): e.getAttribute('href')
  };
  final chapters = <String>[];
  for (final ref in elements(manifest, 'itemref')) {
    final href = paths[ref.getAttribute('idref')];
    if (href == null) continue;
    final uri = Uri.parse(root).resolve(href);
    if (uri.hasScheme || uri.hasAuthority || chapters.length >= 150) {
      throw const FormatException();
    }
    final doc = parse(Uri.decodeComponent(uri.path));
    final text = doc.descendants
        .whereType<XmlElement>()
        .where((e) => const {'h1', 'h2', 'h3', 'p'}.contains(e.name.local))
        .map((e) => e.innerText.trim())
        .where((s) => s.isNotEmpty)
        .join('\n\n');
    if (text.isNotEmpty) chapters.add(text);
  }
  if (chapters.isEmpty) throw const FormatException();
  return chapters;
}

Future<void> _reader(BuildContext context) async {
  try {
    final file = (await FilePicker.platform.pickFiles(
            type: FileType.custom, allowedExtensions: ['epub'], withData: true))
        ?.files
        .single;
    if (file == null || !context.mounted) return;
    final chapters = await compute(readChapters, file.bytes!);
    if (!context.mounted) return;
    int index = 0;
    double size = 21;
    final completed = <int>{};
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => Scaffold(
                appBar: AppBar(title: Text(file.name), actions: [
                  IconButton(
                      tooltip: 'Smaller text',
                      icon: const Icon(Icons.text_decrease),
                      onPressed:
                          size > 15 ? () => update(() => size -= 2) : null),
                  IconButton(
                      tooltip: 'Larger text',
                      icon: const Icon(Icons.text_increase),
                      onPressed:
                          size < 39 ? () => update(() => size += 2) : null)
                ]),
                body: SafeArea(
                    child: Column(children: [
                  LinearProgressIndicator(
                      value: completed.length / chapters.length),
                  DropdownButton<int>(
                      isExpanded: true,
                      value: index,
                      items: [
                        for (int i = 0; i < chapters.length; i++)
                          DropdownMenuItem(
                              value: i,
                              child: Text(
                                  "${completed.contains(i) ? '✓ ' : ''}${i + 1} · ${chapters[i].split('\n').first}",
                                  overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: (v) => update(() => index = v!)),
                  Expanded(
                      child: SingleChildScrollView(
                          key: ValueKey(index),
                          padding: const EdgeInsets.all(20),
                          child: SelectableText(chapters[index],
                              style: TextStyle(fontSize: size, height: 1.55)))),
                  Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton(
                            tooltip: 'Previous chapter',
                            onPressed:
                                index == 0 ? null : () => update(() => index--),
                            icon: const Icon(Icons.arrow_back)),
                        FilterChip(
                            selected: completed.contains(index),
                            label: Text(
                                'Read · ${completed.length}/${chapters.length}'),
                            onSelected: (v) => update(() {
                                  if (v) {
                                    completed.add(index);
                                  } else {
                                    completed.remove(index);
                                  }
                                })),
                        IconButton(
                            tooltip: 'Next chapter',
                            onPressed: index + 1 == chapters.length
                                ? null
                                : () => update(() => index++),
                            icon: const Icon(Icons.arrow_forward))
                      ])
                ]))))));
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Choose an unlocked EPUB with text chapters, up to 12 MB.')));
    }
  }
}
