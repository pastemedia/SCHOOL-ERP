import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:uuid/uuid.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../core/files/file_saver.dart';

part 'cloud.dart';

class Smartboards extends StatefulWidget {
  final OmegaApiClient? client;
  final String endpoint;
  final bool manager;
  const Smartboards(
      {super.key, this.client, this.endpoint = '', this.manager = false});
  @override
  State<Smartboards> createState() => _HomeState();
}

class _HomeState extends State<Smartboards> {
  Future<void> importFile() async {
    try {
      final file = (await FilePicker.platform
              .pickFiles(withReadStream: true, withData: false))
          ?.files
          .single;
      if (file == null) return;
      if (file.size > 8000000) throw const FormatException();
      final bytes = <int>[];
      if (file.bytes != null) {
        bytes.addAll(file.bytes!);
      } else {
        await for (final chunk in file.readStream!) {
          if (bytes.length + chunk.length > 8000000) {
            throw const FormatException();
          }
          bytes.addAll(chunk);
        }
      }
      final doc = decodeBoardFile(bytes);
      if (!mounted) return;
      await openBoard(context, client: client, title: doc['title'], saved: doc);
      library.currentState?.refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Choose a valid Omega board JSON file up to 8 MB.')));
      }
    }
  }

  final library = GlobalKey<_LibraryState>();
  OmegaApiClient? get client => widget.client;
  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(20), children: [
        Text('Smartboards', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        const Text(
            'Connect or mirror your display, then write with a stylus, finger or mouse.'),
        const SizedBox(height: 20),
        Wrap(spacing: 16, runSpacing: 16, children: [
          for (final grid in [false, true])
            SizedBox(
                width: 300,
                child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                        onTap: () =>
                            openBoard(context, grid: grid, client: client)
                                .then((_) => library.currentState?.refresh()),
                        child: Column(children: [
                          Container(
                              height: 120,
                              color: grid
                                  ? const Color(0xffd3f5ed)
                                  : const Color(0xffdbeafe),
                              child: Center(
                                  child: Icon(
                                      grid
                                          ? Icons.grid_4x4
                                          : Icons.draw_outlined,
                                      size: 64,
                                      color: const Color(0xff164568)))),
                          ListTile(
                              title: Text(grid ? 'Graph paper' : 'Blank board'),
                              trailing: const Icon(Icons.arrow_forward))
                        ]))))
        ]),
        const SizedBox(height: 24),
        Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: importFile,
                icon: const Icon(Icons.folder_open),
                label: const Text('Open from device or cloud drive'))),
        const SizedBox(height: 16),
        const Text('Teaching from a course?',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const Text(
            'Open a lesson in Homework and choose Present on smartboard.'),
        const SizedBox(height: 16),
        if (client != null)
          _Library(client!, widget.manager, widget.endpoint, key: library)
        else
          const Text(
              'Local session · Export each drawing as a PNG before closing. Sign in to the school server to save or cast.')
      ]);
}

Future<void> openBoard(BuildContext context,
    {OmegaApiClient? client,
    Map<String, dynamic>? saved,
    bool grid = false,
    String title = 'Smartboard',
    String lesson = ''}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _Board(grid, title, lesson, client, saved)));
}

class _Board extends StatefulWidget {
  final bool grid;
  final String title, lesson;
  final OmegaApiClient? client;
  final _Json? saved;
  const _Board(this.grid, this.title, this.lesson, this.client, this.saved);
  @override
  State<_Board> createState() => _BoardState();
}

class _Stroke {
  final Color color;
  final double width;
  final Path path;
  final Offset start;
  late final List<double> points = [start.dx, start.dy];
  bool moved = false;
  _Stroke(this.color, this.width, this.start)
      : path = Path()..moveTo(start.dx, start.dy);
}

class _Sheet extends ChangeNotifier {
  final strokes = <_Stroke?>[], redo = <_Stroke?>[];
  void add(_Stroke? stroke) {
    redo.clear();
    strokes.add(stroke);
    notifyListeners();
  }

  void extend(Offset point) {
    final stroke = strokes.last!;
    stroke.path.lineTo(point.dx, point.dy);
    stroke.points.addAll([point.dx, point.dy]);
    stroke.moved = true;
    notifyListeners();
  }

  void transfer(bool back) {
    final from = back ? strokes : redo;
    if (from.isEmpty) return;
    (back ? redo : strokes).add(from.removeLast());
    notifyListeners();
  }
}

class _Ink extends CustomPainter {
  final _Sheet sheet;
  final bool grid;
  _Ink(this.sheet, this.grid) : super(repaint: sheet);
  @override
  bool shouldRepaint(_Ink old) => old.sheet != sheet || old.grid != grid;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawColor(Colors.white, BlendMode.srcOver);
    if (grid) {
      final line = Paint()
        ..color = const Color(0xffc2d9e9)
        ..strokeWidth = 1.5;
      for (double x = 0; x < size.width; x += 40) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
      for (double y = 0; y < size.height; y += 40) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
    }
    final first = sheet.strokes.lastIndexOf(null) + 1;
    final erase =
        sheet.strokes.skip(first).any((s) => s!.color == Colors.transparent);
    if (erase) canvas.saveLayer(rect, Paint());
    for (final entry in sheet.strokes.skip(first)) {
      final s = entry!;
      final paint = Paint()
        ..color = s.color
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = s.width;
      if (s.color == Colors.transparent) paint.blendMode = BlendMode.clear;
      if (s.moved) {
        canvas.drawPath(s.path, paint..style = PaintingStyle.stroke);
      } else {
        canvas.drawCircle(s.start, s.width / 2, paint);
      }
    }
    if (erase) canvas.restore();
  }
}

class _BoardState extends State<_Board> {
  static const colors = {
    'Ink': Color(0xff162c47),
    'Blue': Color(0xff185aca),
    'Red': Color(0xffbd2538),
    'Green': Color(0xff007359)
  };
  Color pen = colors.values.first;
  final pages = [_Sheet()];
  int index = 0;
  _Sheet get sheet => pages[index];
  // Keep the page orientation stable when the screen rotates.
  late final Size paper = (widget.saved?['drawing']['portrait'] ??
          (MediaQuery.sizeOf(context).aspectRatio < 0.8))
      ? const Size(900, 1280)
      : const Size(1440, 900);
  late bool grid = widget.grid;
  late bool reading = widget.lesson.isNotEmpty;
  bool busy = false, closing = false;
  int? pointer;
  final capture = GlobalKey();
  late String fileId = widget.saved?['id'] ?? const Uuid().v4();
  late int revision = widget.saved?['revision'] ?? 0;
  late String title = widget.title;
  String? displayId;
  String session = '';
  Timer? timer;
  Future<void>? sending;
  bool blanked = false;
  int changes = 0, sent = -1;
  DateTime last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final saved = widget.saved;
    if (saved != null) {
      final drawing = saved['drawing'];
      grid = drawing['grid'];
      pages.removeLast().dispose();
      for (final page in drawing['pages']) {
        final s = _Sheet();
        for (final line in page) {
          final points = line['points'] as List;
          Offset point(int i) =>
              Offset(points[i].toDouble(), points[i + 1].toDouble());
          final color = Color(line['color']);
          s.add(_Stroke(color, color == Colors.transparent ? 42 : 6, point(0)));
          for (int i = 2; i < points.length; i += 2) {
            s.extend(point(i));
          }
        }
        pages.add(s);
      }
    }
  }

  _Json snapshot(bool cast) => {
        'portrait': paper.height > paper.width,
        'grid': grid,
        'pages': [
          for (final p in cast ? [sheet] : pages)
            [
              for (final stroke
                  in p.strokes.skip(p.strokes.lastIndexOf(null) + 1))
                {
                  'color': stroke!.color.toARGB32(),
                  'points': List<double>.of(stroke.points)
                }
            ]
        ]
      };
  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> exportFile() async {
    if (busy || closing || pointer != null) return;
    setState(() => busy = true);
    try {
      final bytes = utf8.encode(jsonEncode({
        'format': 'omega-board-1',
        'title': title.isEmpty
            ? 'Smartboard'
            : title.substring(0, title.length.clamp(0, 120)),
        'drawing': snapshot(false)
      }));
      decodeBoardFile(bytes);
      message(await saveExportBytes(
          fileName: 'Omega-board-${DateTime.now().millisecondsSinceEpoch}.json',
          bytes: bytes));
    } catch (_) {
      message(
          'Could not export the editable file. Check drawing size and drive access.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> storeBoard() async {
    if (busy || pointer != null || closing) return;
    setState(() => busy = true);
    try {
      var name = title.length > 120 ? title.substring(0, 120) : title;
      final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Save private board'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(
                        initialValue: name,
                        autofocus: true,
                        maxLength: 120,
                        decoration:
                            const InputDecoration(labelText: 'Board name'),
                        onChanged: (v) => name = v.trim()),
                    const Text(
                        'Saves every drawing page to the school server. Lesson text and undo history are excluded.')
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    if (revision > 0)
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, 'copy'),
                          child: const Text('Save a copy')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, 'save'),
                        child: const Text('Save'))
                  ]));
      if (action == null || !mounted) return;
      if (name.trim().isEmpty) {
        message('Enter a board name.');
        return;
      }
      final copy = action == 'copy';
      final id = copy ? const Uuid().v4() : fileId;
      final res = await widget.client!.boardRequest('files/$id',
          method: 'PUT',
          body: {
            'revision': copy ? 0 : revision,
            'title': name,
            'drawing': snapshot(false)
          });
      title = name;
      fileId = id;
      revision = res['revision'];
      message('Saved $title · Revision $revision');
    } catch (e) {
      message(e is OmegaApiException && e.statusCode == 409
          ? 'Newer version or deleted file. Save a copy to keep your work.'
          : _failure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> stopCast() async {
    timer?.cancel();
    final id = displayId, key = session;
    displayId = null;
    blanked = false;
    if (id == null) return;
    final api = widget.client!;
    try {
      await sending;
      await api
          .boardRequest('cast/$id', method: 'PATCH', body: {'session': key});
    } catch (_) {
      message(
          'Could not confirm stop. The display clears after its connection expires.');
    }
  }

  Future<void> updateFrame() async {
    final id = displayId;
    if (id == null || sending != null || closing) return;
    if (sent == changes && DateTime.now().difference(last).inSeconds < 3) {
      return;
    }
    final heartbeat = sent == changes;
    sent = changes;
    last = DateTime.now();
    final key = session;
    Future<void> send() async {
      try {
        final res = await widget.client!.boardRequest('cast/$id',
            method: 'PATCH',
            body: {
              'session': key,
              if (heartbeat) 'heartbeat': true else 'drawing': snapshot(true)
            });
        if (mounted && displayId == id && blanked != res['blanked']) {
          setState(() => blanked = res['blanked']);
        }
      } catch (e) {
        if (mounted && displayId == id) {
          timer?.cancel();
          setState(() => displayId = null);
          message('Cast stopped. ${_failure(e)}');
        }
      }
    }

    sending = send();
    await sending;
    sending = null;
  }

  Future<void> cast() async {
    if (busy || closing || pointer != null) return;
    setState(() => busy = true);
    try {
      if (displayId != null) {
        await stopCast();
        return;
      }
      final displays = await widget.client!.boardList('displays');
      if (!mounted) return;
      final id = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
                  title: const Text('Cast current drawing'),
                  children: [
                    if (displays.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(20),
                          child:
                              Text('Register a display in Smartboards first.')),
                    for (final d in displays)
                      ListTile(
                          title: Text("${d['room']} · ${d['asset']}"),
                          subtitle: Text(d['maintenance']
                              ? 'Maintenance'
                              : !d['online']
                                  ? 'Offline'
                                  : d['presenting']
                                      ? 'In use'
                                      : d['blanked']
                                          ? 'Blanked'
                                          : 'Ready'),
                          enabled: d['online'] &&
                              !d['maintenance'] &&
                              !d['presenting'] &&
                              !d['blanked'],
                          onTap: () => Navigator.pop(ctx, d['id']))
                  ]));
      if (id == null || !mounted) return;
      displayId = id;
      session = const Uuid().v4();
      sent = -1;
      timer = Timer.periodic(
          const Duration(milliseconds: 650), (_) => updateFrame());
      await updateFrame();
    } catch (e) {
      message(_failure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(stopCast());
    for (final page in pages) {
      page.dispose();
    }
    super.dispose();
  }

  void change(VoidCallback action) {
    if (pointer == null && !busy && !closing) {
      changes++;
      setState(action);
    }
  }

  Future<void> close() async {
    if (busy || closing || pointer != null) return;
    if (pages.any((p) => p.strokes.isNotEmpty || p.redo.isNotEmpty)) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('End this session?'),
                  content: const Text(
                      'Unsaved changes will be discarded. Saved boards and exported images will remain.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Keep teaching')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Discard pages'))
                  ]));
      if (leave != true || !mounted) return;
    }
    closing = true;
    Navigator.pop(context);
  }

  Future<void> save() async {
    if (busy || pointer != null || closing) return;
    setState(() => busy = true);
    String message;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        message = await saveExportBytes(
            fileName:
                'board-${DateTime.now().millisecondsSinceEpoch}-page-${index + 1}.png',
            bytes: bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    } catch (_) {
      message = 'Export failed. Your page is still open. Try saving again.';
    }
    if (mounted) {
      setState(() => busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget tool(String name, IconData icon, VoidCallback? action,
          {bool selected = false, Color? color}) =>
      IconButton(
          tooltip: name,
          isSelected: selected,
          style: IconButton.styleFrom(
              minimumSize: const Size.square(48),
              backgroundColor: selected
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null),
          icon: Icon(icon, color: color),
          onPressed: busy ? null : action);
  Widget drawing() => ColoredBox(
      color: const Color(0xffcedbe6),
      child: Center(
          child: FittedBox(
              child: RepaintBoundary(
                  key: capture,
                  child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        if (pointer != null || busy || closing) return;
                        changes++;
                        pointer = e.pointer;
                        setState(() => sheet.add(_Stroke(
                            pen,
                            pen == Colors.transparent ? 42 : 6,
                            e.localPosition)));
                      },
                      onPointerMove: (e) {
                        if (pointer == e.pointer) {
                          changes++;
                          sheet.extend(e.localPosition);
                        }
                      },
                      onPointerCancel: (e) {
                        if (pointer == e.pointer) pointer = null;
                      },
                      onPointerUp: (e) {
                        if (pointer == e.pointer) pointer = null;
                      },
                      child: CustomPaint(
                          key: const ValueKey('drawing'),
                          size: paper,
                          painter: _Ink(sheet, grid)))))));
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;
    final notes = SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(widget.lesson,
            style: const TextStyle(fontSize: 22, height: 1.45)));
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) close();
        },
        child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
                  () => change(() => sheet.transfer(true)),
              const SingleActivator(LogicalKeyboardKey.keyY, control: true):
                  () => change(() => sheet.transfer(false)),
              const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                  save,
              if (widget.client != null)
                const SingleActivator(LogicalKeyboardKey.keyS,
                    control: true, shift: true): storeBoard,
              const SingleActivator(LogicalKeyboardKey.escape): close,
            },
            child: Focus(
                autofocus: true,
                child: Scaffold(
                    appBar: AppBar(
                        leading: tool('Close board', Icons.close, close),
                        title: Text(title, overflow: TextOverflow.ellipsis),
                        actions: [
                          if (widget.lesson.isNotEmpty)
                            tool('Lesson text', Icons.menu_book,
                                () => change(() => reading = !reading),
                                selected: reading),
                          if (widget.client != null) ...[
                            tool('Save board', Icons.cloud_upload_outlined,
                                storeBoard),
                            tool(
                                displayId == null
                                    ? 'Cast drawing'
                                    : blanked
                                        ? 'Blanked · Stop casting'
                                        : 'Stop casting',
                                displayId == null
                                    ? Icons.cast
                                    : blanked
                                        ? Icons.tv_off
                                        : Icons.cast_connected,
                                cast,
                                selected: displayId != null)
                          ],
                          tool('Export page as PNG',
                              Icons.file_download_outlined, save)
                        ]),
                    body: SafeArea(
                        child: Column(children: [
                      Wrap(alignment: WrapAlignment.center, children: [
                        for (final c in colors.entries)
                          tool(
                              c.key,
                              pen == c.value
                                  ? Icons.check_circle
                                  : Icons.circle,
                              () => change(() => pen = c.value),
                              color: c.value,
                              selected: pen == c.value),
                        tool('Eraser', Icons.auto_fix_normal,
                            () => change(() => pen = Colors.transparent),
                            selected: pen == Colors.transparent),
                        tool(
                            'Undo',
                            Icons.undo,
                            sheet.strokes.isEmpty
                                ? null
                                : () => change(() => sheet.transfer(true))),
                        tool(
                            'Redo',
                            Icons.redo,
                            sheet.redo.isEmpty
                                ? null
                                : () => change(() => sheet.transfer(false))),
                        tool('Grid', Icons.grid_4x4,
                            () => change(() => grid = !grid),
                            selected: grid),
                        tool(
                            'Clear page',
                            Icons.delete_outline,
                            sheet.strokes.isEmpty || sheet.strokes.last == null
                                ? null
                                : () => change(() => sheet.add(null)))
                      ]),
                      Expanded(
                          child: Flex(
                              direction: wide ? Axis.horizontal : Axis.vertical,
                              children: [
                            if (reading) Expanded(child: notes),
                            Expanded(flex: 2, child: drawing())
                          ])),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            tool('Save editable file to device or cloud drive',
                                Icons.drive_folder_upload_outlined, exportFile),
                            tool(
                                'Previous page',
                                Icons.chevron_left,
                                index == 0
                                    ? null
                                    : () => change(() => index--)),
                            Text('${index + 1} / ${pages.length}'),
                            tool(
                                'Next page',
                                Icons.chevron_right,
                                index == pages.length - 1
                                    ? null
                                    : () => change(() => index++)),
                            tool(
                                'New page',
                                Icons.note_add_outlined,
                                () => change(() {
                                      if (pages.length >= 100) {
                                        message(
                                            '100 pages per board. Start a new board.');
                                        return;
                                      }
                                      pages.add(_Sheet());
                                      index = pages.length - 1;
                                    }))
                          ])
                    ]))))));
  }
}
