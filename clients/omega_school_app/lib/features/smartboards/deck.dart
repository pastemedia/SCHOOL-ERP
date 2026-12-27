part of 'smartboards.dart';

Iterable<XmlElement> _nodes(XmlNode? node, String name) =>
    node?.descendants
        .whereType<XmlElement>()
        .where((n) => n.name.local == name) ??
    const [];
XmlElement? _first(XmlNode? n, String name) => _nodes(n, name).firstOrNull;
String? _attr(XmlElement? e, String name) =>
    e?.attributes.where((a) => a.name.local == name).firstOrNull?.value;

List<Map<String, dynamic>> readPresentation(Uint8List bytes) {
  if (bytes.length > 12000000) throw const FormatException();
  final zip = ZipDecoder().decodeBytes(bytes);
  if (zip.files.length > 4000) throw const FormatException();
  int budget = 30000000;
  XmlDocument? xml(String path) {
    final f = zip.findFile(path);
    if (f == null) return null;
    if (f.size > 5000000 || (budget -= f.size) < 0) {
      throw const FormatException();
    }
    final source = utf8.decode(f.content);
    if (source.contains('<!DOCTYPE') || source.contains('<!ENTITY')) {
      throw const FormatException();
    }
    return XmlDocument.parse(source);
  }

  Map<String, String> links(String path) => {
        for (final r in _nodes(xml(path), 'Relationship'))
          if (r.getAttribute('TargetMode') != 'External')
            r.getAttribute('Id')!: r.getAttribute('Target')!
      };
  final root = xml('ppt/presentation.xml');
  final ids = links('ppt/_rels/presentation.xml.rels');
  final order = <String>[];
  for (final slide in _nodes(root, 'sldId')) {
    final key = slide.attributes
        .where((a) => a.name.local == 'id' && a.name.prefix != null)
        .firstOrNull
        ?.value;
    final target = ids[key];
    if (target != null) {
      order.add(target.startsWith('/') ? target.substring(1) : 'ppt/$target');
    }
  }
  if (order.isEmpty) {
    order.addAll(zip.files
        .map((f) => f.name)
        .where((s) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(s)));
    int num(String s) => int.parse(RegExp(r'\d+').firstMatch(s)![0]!);
    order.sort((a, b) => num(a).compareTo(num(b)));
  }
  if (order.isEmpty || order.length > 100) throw const FormatException();
  double value(XmlElement? e, String k, double fallback) =>
      int.tryParse(_attr(e, k) ?? '')?.toDouble() ?? fallback;
  final size = _first(root, 'sldSz');
  final w = value(size, 'cx', 12192000), h = value(size, 'cy', 6858000);
  if (w <= 0 || h <= 0 || w / h > 5 || h / w > 5) throw const FormatException();
  int? rgb(XmlNode? node) {
    final hex = _attr(_first(node, 'srgbClr'), 'val');
    return hex != null && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
        ? int.parse('ff$hex', radix: 16)
        : null;
  }

  final result = <_Json>[];
  for (final path in order) {
    final slide = xml(path)!;
    if (_first(slide, 'sld')?.getAttribute('show') == '0') continue;
    final rel = links('ppt/slides/_rels/${path.split('/').last}.rels');
    final cues = <_Json>[];
    for (final effect in slide.descendants.whereType<XmlElement>().where((n) =>
        ['animEffect', 'animMotion', 'set', 'anim'].contains(n.name.local))) {
      final target = _attr(_first(effect, 'spTgt'), 'spid');
      if (target == null) continue;
      final exiting = _attr(effect, 'transition') == 'out' ||
          _attr(_first(effect, 'strVal'), 'val') == 'hidden';
      final type = _attr(effect, 'filter') ??
          (effect.name.local == 'animMotion' ? 'fly' : 'fade');
      final i =
          cues.indexWhere((c) => c['id'] == target && c['out'] == exiting);
      final cue = {
        'id': target,
        'out': exiting,
        'type': type,
        'ms': value(_first(effect, 'cTn'), 'dur', 400).clamp(100, 5000).toInt()
      };
      if (i < 0) {
        cues.add(cue);
      } else if (effect.name.local == 'animEffect') {
        cues[i] = cue;
      }
      if (cues.length > 400) throw const FormatException();
    }
    final shapes = <_Json>[];
    for (final sp in slide.descendants
        .whereType<XmlElement>()
        .where((n) => ['sp', 'pic'].contains(n.name.local))) {
      if (shapes.length >= 200) throw const FormatException();
      final transform = _first(sp, 'xfrm'),
          off = _first(transform, 'off'),
          ext = _first(transform, 'ext');
      final text = _nodes(sp, 'p')
          .map((p) => _nodes(p, 't').map((t) => t.innerText).join())
          .join('\n');
      final img = rel[_attr(_first(sp, 'blip'), 'embed')];
      Uint8List? image;
      if (img != null &&
          RegExp(r'^\.\./media/[\w.-]+\.(png|jpg|jpeg)$', caseSensitive: false)
              .hasMatch(img)) {
        final f = zip.findFile('ppt/${img.substring(3)}');
        if (f != null && f.size < 5000000 && (budget -= f.size) >= 0) {
          image = f.content;
        }
      }
      final style = _first(sp, 'rPr');
      final fill = rgb(_first(_first(sp, 'spPr'), 'solidFill'));
      if (text.isEmpty && image == null && fill == null) continue;
      shapes.add({
        'id': _attr(_first(sp, 'cNvPr'), 'id'),
        'text': text,
        'image': image,
        'x': (value(off, 'x', w * .05) / w).clamp(-1.0, 2.0),
        'y': (value(off, 'y', h * (.06 + .21 * shapes.length)) / h)
            .clamp(-1.0, 2.0),
        'w': (value(ext, 'cx', w * .9) / w).clamp(.01, 2.0),
        'h': (value(ext, 'cy', h * .2) / h).clamp(.01, 2.0),
        'size': (value(style, 'sz', 2600) * 127 / h).clamp(.015, .3),
        'color': rgb(style),
        'fill': fill,
        'bold': _attr(style, 'b') == '1'
      });
    }
    cues.removeWhere((c) => !shapes.any((s) => s['id'] == c['id']));
    result.add({
      'shapes': shapes,
      'cues': cues,
      'aspect': w / h,
      'background': rgb(_first(slide, 'bg')),
      'push': _first(slide, 'push') != null || _first(slide, 'wipe') != null
    });
  }
  if (result.isEmpty) throw const FormatException();
  return result;
}

class ClassroomDeck extends StatefulWidget {
  final List<Map<String, dynamic>> slides;
  const ClassroomDeck(this.slides, {super.key});
  @override
  State<ClassroomDeck> createState() => _DeckState();
}

class _DeckState extends State<ClassroomDeck> with WidgetsBindingObserver {
  final projection = _Projection();
  final area = GlobalKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && projection.running) {
      unawaited(projection.stop());
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(projection.stop());
    super.dispose();
  }

  int index = 0, step = 0;
  _Json get slide => widget.slides[index];
  List<_Json> get cues => slide['cues'];
  void move(bool forward) => setState(() {
        if (forward) {
          if (step < cues.length) {
            step++;
          } else if (index + 1 < widget.slides.length) {
            index++;
            step = 0;
          }
        } else if (step > 0) {
          step--;
        } else if (index > 0) {
          index--;
          step = cues.length;
        }
      });
  Widget shape(_Json s, double w, double h) {
    final sequence = cues.where((c) => c['id'] == s['id']).toList();
    final done = cues.take(step).where((c) => c['id'] == s['id']).lastOrNull;
    final cue = done ?? sequence.firstOrNull;
    final visible = done == null
        ? sequence.isEmpty || sequence.first['out'] == true
        : done['out'] == false;
    final type = cue?['type'] as String? ?? '';
    final duration = Duration(milliseconds: cue?['ms'] ?? 350);
    return Positioned(
        left: w * s['x'],
        top: h * s['y'],
        width: w * s['w'],
        height: h * s['h'],
        child: AnimatedSlide(
            offset: !visible && (type.contains('fly') || type.contains('slide'))
                ? const Offset(-1, 0)
                : Offset.zero,
            duration: duration,
            child: AnimatedScale(
                scale: !visible && type.contains('zoom') ? 0.1 : 1,
                duration: duration,
                child: AnimatedOpacity(
                    opacity: visible ? 1 : 0,
                    duration: duration,
                    child: AnimatedAlign(
                        alignment: Alignment.centerLeft,
                        duration: duration,
                        child: ClipRect(
                            child: TweenAnimationBuilder<double>(
                                tween: Tween(
                                    end: !visible && type.contains('wipe')
                                        ? 0.0
                                        : 1.0),
                                duration: duration,
                                builder: (_, v, child) =>
                                    ClipRect(clipper: _Reveal(v), child: child),
                                child: SizedBox.expand(
                                    child: ColoredBox(
                                        color: Color(s['fill'] ?? 0),
                                        child: s['image'] != null
                                            ? Image.memory(s['image'],
                                                cacheWidth: 1280,
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) =>
                                                    const Icon(Icons.broken_image))
                                            : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(s['text'], style: TextStyle(color: Color(s['color'] ?? 0xff162c47), fontSize: h * s['size'], fontWeight: s['bold'] ? FontWeight.bold : FontWeight.normal))))))))))));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
          bindings: {
            for (final key in [
              LogicalKeyboardKey.space,
              LogicalKeyboardKey.arrowRight,
              LogicalKeyboardKey.pageDown
            ])
              SingleActivator(key): () => move(true),
            for (final key in [
              LogicalKeyboardKey.arrowLeft,
              LogicalKeyboardKey.pageUp
            ])
              SingleActivator(key): () => move(false),
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.pop(context)
          },
          child: Focus(
              autofocus: true,
              child: Scaffold(
                  backgroundColor: Colors.black,
                  body: SafeArea(
                      child: Column(children: [
                    Expanded(
                        child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => move(true),
                            onHorizontalDragEnd: (d) =>
                                move((d.primaryVelocity ?? 0) < 0),
                            child: Center(
                                child: AspectRatio(
                                    aspectRatio: slide['aspect'],
                                    child: RepaintBoundary(
                                        key: area,
                                        child: AnimatedSwitcher(
                                            duration: const Duration(
                                                milliseconds: 350),
                                            transitionBuilder: (child, animation) => slide['push']
                                                ? SlideTransition(
                                                    position: Tween(
                                                            begin: const Offset(
                                                                1, 0),
                                                            end: Offset.zero)
                                                        .animate(animation),
                                                    child: child)
                                                : FadeTransition(
                                                    opacity: animation,
                                                    child: child),
                                            child: ColoredBox(
                                                key: ValueKey(index),
                                                color: Color(slide['background'] ?? 0xffffffff),
                                                child: LayoutBuilder(builder: (_, box) => Stack(fit: StackFit.expand, children: [for (final s in slide['shapes']) shape(s, box.maxWidth, box.maxHeight)]))))))))),
                    IconTheme(
                        data: const IconThemeData(color: Colors.white),
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_canProject)
                                IconButton(
                                    tooltip: projection.running
                                        ? 'Stop projection'
                                        : 'Project slides',
                                    icon: Icon(projection.running
                                        ? Icons.cast_connected
                                        : Icons.cast),
                                    onPressed: () => projection.toggle(
                                        context, area, () => setState(() {}))),
                              IconButton(
                                  onPressed: () => Navigator.pop(context),
                                  tooltip: 'Close presentation',
                                  icon: const Icon(Icons.close)),
                              IconButton(
                                  onPressed: () => move(false),
                                  tooltip: 'Previous',
                                  icon: const Icon(Icons.chevron_left)),
                              Flexible(
                                  child: Text(
                                      '${index + 1} / ${widget.slides.length} · $step / ${cues.length}',
                                      style: const TextStyle(
                                          color: Colors.white))),
                              IconButton(
                                  onPressed: () => move(true),
                                  tooltip: 'Next',
                                  icon: const Icon(Icons.chevron_right)),
                              IconButton(
                                  onPressed: () => setState(() => step = 0),
                                  tooltip: 'Replay slide',
                                  icon: const Icon(Icons.replay))
                            ]))
                  ])))));
}

class _Reveal extends CustomClipper<Rect> {
  final double value;
  _Reveal(this.value);
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * value, size.height);
  @override
  bool shouldReclip(_Reveal oldClipper) => oldClipper.value != value;
}

Future<void> playPresentation(BuildContext context) async {
  try {
    final file = (await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['pptx'],
            withReadStream: true))
        ?.files
        .single;
    if (file == null) return;
    if (file.size > 12000000) throw const FormatException();
    final buffer = BytesBuilder(copy: false);
    if (file.bytes != null) {
      buffer.add(file.bytes!);
    } else {
      await for (final chunk in file.readStream!) {
        if (buffer.length + chunk.length > 12000000) {
          throw const FormatException();
        }
        buffer.add(chunk);
      }
    }
    final slides = await compute(readPresentation, buffer.takeBytes());
    if (context.mounted) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => ClassroomDeck(slides)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Choose a supported PPTX up to 12 MB with at most 100 slides.')));
    }
  }
}
