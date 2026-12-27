import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../core/files/file_saver.dart';

class Smartboards extends StatelessWidget {
  const Smartboards({super.key});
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
                        onTap: () => openBoard(context, grid: grid),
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
        const Text('Teaching from a course?',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const Text(
            'Open a lesson in Homework and choose Present on smartboard.'),
        const SizedBox(height: 16),
        const Text(
            'Pages are temporary. Export each drawing as a PNG before closing.')
      ]);
}

void openBoard(BuildContext context,
    {bool grid = false, String title = 'Smartboard', String lesson = ''}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true, builder: (_) => _Board(grid, title, lesson)));
}

class _Board extends StatefulWidget {
  final bool grid;
  final String title, lesson;
  const _Board(this.grid, this.title, this.lesson);
  @override
  State<_Board> createState() => _BoardState();
}

class _Stroke {
  final Color color;
  final double width;
  final Path path;
  final Offset start;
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
  late final Size paper = MediaQuery.sizeOf(context).aspectRatio < 0.8
      ? const Size(900, 1280)
      : const Size(1440, 900);
  late bool grid = widget.grid;
  late bool reading = widget.lesson.isNotEmpty;
  bool busy = false, closing = false;
  int? pointer;
  final capture = GlobalKey();
  @override
  void dispose() {
    for (final page in pages) {
      page.dispose();
    }
    super.dispose();
  }

  void change(VoidCallback action) {
    if (pointer == null && !busy && !closing) setState(action);
  }

  Future<void> close() async {
    if (busy || closing || pointer != null) return;
    if (pages.any((p) => p.strokes.isNotEmpty || p.redo.isNotEmpty)) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('End this session?'),
                  content: const Text(
                      'All pages will be discarded. Only exported images will remain.'),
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
                        pointer = e.pointer;
                        setState(() => sheet.add(_Stroke(
                            pen,
                            pen == Colors.transparent ? 42 : 6,
                            e.localPosition)));
                      },
                      onPointerMove: (e) {
                        if (pointer == e.pointer) sheet.extend(e.localPosition);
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
              const SingleActivator(LogicalKeyboardKey.escape): close,
            },
            child: Focus(
                autofocus: true,
                child: Scaffold(
                    appBar: AppBar(
                        leading: tool('Close board', Icons.close, close),
                        title:
                            Text(widget.title, overflow: TextOverflow.ellipsis),
                        actions: [
                          if (widget.lesson.isNotEmpty)
                            tool('Lesson text', Icons.menu_book,
                                () => change(() => reading = !reading),
                                selected: reading),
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
                                      pages.add(_Sheet());
                                      index = pages.length - 1;
                                    }))
                          ])
                    ]))))));
  }
}
