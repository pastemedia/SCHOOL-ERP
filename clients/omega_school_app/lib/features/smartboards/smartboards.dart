import 'dart:typed_data' show BytesBuilder;
import "package:crypto/crypto.dart" show sha256;
import 'drive_web.dart' if (dart.library.io) 'drive.dart';
import 'package:url_launcher/url_launcher.dart' show launchUrl;
import 'package:archive/archive.dart' show ZipDecoder, ArchiveFile;
import 'package:xml/xml.dart';
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, kIsWeb;
import 'package:printing/printing.dart' show Printing;
import 'mirror_web.dart' if (dart.library.io) 'mirror.dart';
import '../attendance/attendance_screen.dart';
import '../p1_erp/lms_screen.dart';
import 'dart:math' as math;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:math_expressions/math_expressions.dart'
    show RealEvaluator, GrammarParser, ContextModel, Number;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../core/storage/secure_vault.dart';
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
part 'provider.dart';
part 'sync_board.dart';
part 'shared.dart';
part 'lessons.dart';
part 'deck.dart';
part 'projection.dart';
part "polls.dart";

class Smartboards extends StatefulWidget {
  final OmegaApiClient? client;
  final String endpoint, scope;
  final bool manager;
  const Smartboards(
      {super.key,
      this.client,
      this.endpoint = '',
      this.scope = '',
      this.manager = false});
  @override
  State<Smartboards> createState() => _HomeState();
}

class _HomeState extends State<Smartboards> {
  Future<void> configureMirror() async {
    final vault = SecureVault();
    final key = 'mirror.${widget.scope}';
    try {
      final current = await vault.readPersistent(key);
      if (!mounted) return;
      final enabled = current != null && current.isNotEmpty;
      final ok = await _confirm(
          context,
          enabled
              ? 'Disable future copies to $current? Existing copies will remain.'
              : 'Copy every saved board revision to a private folder? Pick a school-approved Drive or OneDrive folder. Files are readable by anyone with folder access and remain after server deletion.');
      if (!ok || !mounted) return;
      final folder =
          enabled ? '' : await FilePicker.platform.getDirectoryPath();
      if (folder == null) return;
      await vault.writePersistent(key, folder);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(enabled
                ? 'Automatic copies disabled.'
                : 'Future saves will also copy to $folder')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not update the sync folder.')));
      }
    }
  }

  Future<void> schedule() async {
    final api = client!;
    try {
      final result = await Future.wait([
        api.getTimetableSlots(teacherUserId: widget.scope.split('.').last),
        api.getCourses(),
        api.getSections()
      ]);
      if (!mounted) return;
      final today = DateTime.now();
      final day = today.toIso8601String().split('T').first;
      final now = today.toIso8601String().substring(11, 16);
      final rows = <Widget>[];
      for (final slot
          in result[0].where((s) => s['dayOfWeek'] == today.weekday)) {
        final matching = result[1].where((c) =>
            c['sectionId'] == slot['sectionId'] &&
            c['subjectId'] == slot['subjectId']);
        final section =
            result[2].where((s) => s['id'] == slot['sectionId']).firstOrNull;
        if (section == null) continue;
        final start = slot['startTime'].toString().substring(0, 5),
            end = slot['endTime'].toString().substring(0, 5);
        rows.add(ListTile(
            leading: Icon(start.compareTo(now) <= 0 && end.compareTo(now) > 0
                ? Icons.play_circle
                : Icons.schedule),
            title: Text("$start – $end · ${section['name']}"),
            subtitle:
                Text("Period ${slot['periodNumber']} · ${slot['roomNumber']}"),
            trailing: IconButton(
                tooltip: 'Take attendance',
                icon: const Icon(Icons.fact_check_outlined),
                onPressed: () =>
                    Navigator.pop(context, {'section': slot['sectionId']}))));
        for (final course in matching) {
          for (final l in course['lessons']) {
            if (l['locked'] == true ||
                l['plannedDate'] != null && l['plannedDate'] != day) {
              continue;
            }
            rows.add(ListTile(
                leading: const Icon(Icons.menu_book),
                title: Text(l['title']),
                subtitle: Text(course['title']),
                onTap: () => Navigator.pop(context, {'lesson': l})));
          }
        }
      }
      final choice = await showDialog<Map>(
          context: context,
          builder: (ctx) => SimpleDialog(
              title: const Text('My timetable today'),
              children: rows.isEmpty
                  ? [const ListTile(title: Text('No scheduled periods today'))]
                  : rows));
      if (!mounted || choice == null) return;
      if (choice['section'] != null) {
        await Navigator.push<void>(
            context,
            MaterialPageRoute(
                builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Attendance')),
                    body:
                        AttendanceScreen(initialSection: choice['section']))));
      } else {
        final l = choice['lesson'];
        await openBoard(context,
            scope: widget.scope,
            client: api,
            title: l['title'],
            lesson: l['content'] ?? '');
        library.currentState?.refresh();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_failure(e))));
      }
    }
  }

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
      await openBoard(context,
          scope: widget.scope, client: client, title: doc['title'], saved: doc);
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
                        onTap: () => openBoard(context,
                                scope: widget.scope, grid: grid, client: client)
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
        if (supportsMirror && client != null && widget.scope.isNotEmpty)
          _BoardSync(
              client!, widget.scope, () => library.currentState?.refresh(),
              key: ValueKey(widget.scope)),
        if (client != null && widget.scope.isNotEmpty)
          Wrap(spacing: 10, children: [
            if (supportsMirror)
              OutlinedButton.icon(
                  onPressed: () async {
                    final doc = await _provider(context);
                    if (!context.mounted || doc == null) return;
                    await openBoard(context,
                        scope: widget.scope,
                        client: client,
                        title: doc['title'],
                        saved: doc);
                    library.currentState?.refresh();
                  },
                  icon: const Icon(Icons.cloud_download),
                  label: const Text('Restore Drive or OneDrive copy')),
            OutlinedButton.icon(
                onPressed: schedule,
                icon: const Icon(Icons.schedule),
                label: const Text('My timetable today')),
            OutlinedButton.icon(
                onPressed: () =>
                    showClassPolls(context, client!, instructor: true),
                icon: const Icon(Icons.poll),
                label: const Text('Live classroom'))
          ]),
        if (supportsMirror && client != null && widget.scope.isNotEmpty)
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  onPressed: configureMirror,
                  icon: const Icon(Icons.cloud_sync),
                  label: const Text('Automatic folder copies'))),
        const Text('Teaching from a course?',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const Text(
            'Open a lesson in Homework and choose Present on smartboard.'),
        const SizedBox(height: 16),
        if (client != null)
          _Library(client!, widget.manager, widget.endpoint,
              scope: widget.scope, key: library)
        else
          const Text(
              'Local session · Export each drawing as a PNG before closing. Sign in to the school server to save or cast.')
      ]);
}

Future<ui.Image> _readImage(Uint8List bytes, {bool importing = false}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      final longest = math.max(desc.width, desc.height);
      if (desc.width * desc.height > 24000000 ||
          (!importing && longest > 1280)) {
        throw const FormatException();
      }
      final scale = math.min(1.0, 1152 / longest);
      final codec = await desc.instantiateCodec(
          targetWidth: math.max(1, (desc.width * scale).round()),
          targetHeight: math.max(1, (desc.height * scale).round()));
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      desc.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<void> openBoard(BuildContext context,
    {String scope = '',
    OmegaApiClient? client,
    Map<String, dynamic>? saved,
    bool grid = false,
    String title = 'Smartboard',
    String lesson = ''}) async {
  if (scope.isNotEmpty) {
    try {
      final vault = SecureVault();
      final raw = await vault.readPersistent(scope);
      if (!context.mounted) return;
      if (raw != null && raw.isNotEmpty) {
        final restore = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('Recover interrupted board?'),
                    content: const Text(
                        'Reopen the last device draft as a separate copy, or discard it and continue.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Discard draft')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Recover'))
                    ]));
        if (!context.mounted || restore == null) return;
        if (restore) {
          saved = decodeBoardFile(utf8.encode(raw));
          title = saved['title'];
          lesson = '';
        } else {
          await vault.writePersistent(scope, '');
        }
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Cannot access the device draft. Recovery disabled.')));
      }
      scope = '';
    }
  }
  if (!context.mounted) return;
  final pictures = <ui.Image?>[];
  try {
    final images = saved?['drawing']['images'] as List?;
    if (images != null) {
      if (images.length != saved!['drawing']['pages'].length ||
          images.whereType<String>().length > 4) {
        throw const FormatException();
      }
      for (final encoded in images) {
        pictures.add(
            encoded == null ? null : await _readImage(base64Decode(encoded)));
      }
      saved = {...saved, 'decoded': pictures};
    }
  } catch (_) {
    for (final image in pictures) {
      image?.dispose();
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Board contains an unreadable image. Original kept unchanged.')));
    }
    return;
  }
  if (!context.mounted) {
    for (final image in pictures) {
      image?.dispose();
    }
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _Board(grid, title, lesson, client, saved, scope)));
}

class _Board extends StatefulWidget {
  final bool grid;
  final String title, lesson, scope;
  final OmegaApiClient? client;
  final _Json? saved;
  const _Board(
      this.grid, this.title, this.lesson, this.client, this.saved, this.scope);
  @override
  State<_Board> createState() => _BoardState();
}

class _Stroke {
  final Color color;
  final double width;
  final String? text;
  final Path path;
  final Offset start;
  late final List<double> points = [start.dx, start.dy];
  bool moved = false;
  _Stroke(this.color, this.width, this.start, [this.text])
      : path = Path()..moveTo(start.dx, start.dy);
}

class _Sheet extends ChangeNotifier {
  ui.Image? background;
  String? encoded;
  @override
  void dispose() {
    background?.dispose();
    super.dispose();
  }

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
    if (sheet.background != null) {
      paintImage(
          canvas: canvas,
          rect: rect,
          image: sheet.background!,
          fit: BoxFit.contain);
    } else if (grid) {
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
      if (s.text != null) {
        final painter = TextPainter(
            text: TextSpan(
                text: s.text, style: TextStyle(color: s.color, fontSize: 36)),
            textDirection: TextDirection.ltr)
          ..layout();
        painter.paint(canvas, s.start);
        painter.dispose();
      } else if (s.moved) {
        canvas.drawPath(s.path, paint..style = PaintingStyle.stroke);
      } else {
        canvas.drawCircle(s.start, s.width / 2, paint);
      }
    }
    if (erase) canvas.restore();
  }
}

class _BoardState extends State<_Board> with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && !closing) {
      unawaited(projection.stop());
      if (clean != changes) unawaited(persist(false));
      if (displayId != null) {
        unawaited(stopCast());
        setState(() {});
      }
    }
  }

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
  final penClock = Stopwatch()..start();
  int suppressTouchUntil = 0;
  bool touchDrawing = false;
  void nearPen(PointerEvent e) {
    if (e.kind != ui.PointerDeviceKind.stylus &&
        e.kind != ui.PointerDeviceKind.invertedStylus) {
      return;
    }
    suppressTouchUntil = penClock.elapsedMilliseconds + 500;
    if (pointer != null && touchDrawing) {
      pointer = null;
      sheet.transfer(true);
      dirty();
    }
  }

  final capture = GlobalKey();
  final projection = _Projection();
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
    WidgetsBinding.instance.addObserver(this);
    final saved = widget.saved;
    if (saved != null) {
      if (saved['id'] == null) clean = -1;
      final drawing = saved['drawing'];
      grid = drawing['grid'];
      pages.removeLast().dispose();
      for (final page in drawing['pages']) {
        final s = _Sheet();
        if (drawing['images'] != null) {
          s.background = saved['decoded'][pages.length];
          s.encoded = drawing['images'][pages.length];
        }
        for (final line in page) {
          final points = line['points'] as List;
          Offset point(int i) =>
              Offset(points[i].toDouble(), points[i + 1].toDouble());
          final color = Color(line['color']);
          s.add(_Stroke(
              color,
              color == Colors.transparent
                  ? 42
                  : (line['width'] as num?)?.toDouble() ?? 6,
              point(0),
              line['text']));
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
        'images': [
          for (final p in cast ? [sheet] : pages) p.encoded
        ],
        'pages': [
          for (final p in cast ? [sheet] : pages)
            [
              for (final stroke
                  in p.strokes.skip(p.strokes.lastIndexOf(null) + 1))
                {
                  'color': stroke!.color.toARGB32(),
                  'width': stroke.width,
                  if (stroke.text != null) 'text': stroke.text,
                  'points': List<double>.of(stroke.points)
                }
            ]
        ]
      };
  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 56),
            content: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis)));
    }
  }

  Future<void> exportFile({bool provider = false}) async {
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
      if (provider) {
        if (mounted) await _provider(context, upload: bytes);
        return;
      }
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

  final vault = SecureVault();
  Future<void> writes = Future.value();
  Timer? draftTimer;
  int clean = 0;
  int remaining = 0;
  bool capacityWarned = false;
  bool capacity(int reserve) {
    int count = 0;
    for (final page in pages) {
      final start = page.strokes.lastIndexOf(null) + 1;
      final lines = page.strokes.length - start;
      if (page == sheet && lines >= 5000) {
        message('Page full. Add a new page.');
        return false;
      }
      for (final stroke in page.strokes.skip(start)) {
        count += stroke!.points.length ~/ 2;
      }
    }
    remaining = 150000 - count;
    if (remaining < reserve) {
      message('Board full. Save this board and start another.');
      return false;
    }
    if (remaining < 15000 && !capacityWarned) {
      capacityWarned = true;
      message('Less than 10% drawing space remains. Save soon.');
    }
    return true;
  }

  void selectPage(int position) {
    if (busy || pointer != null) return;
    setState(() {
      index = position;
      sent = -1;
    });
  }

  Future<void> graph() async {
    String value = 'sin(x)';
    final formula = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Plot y = f(x)'),
                content: TextFormField(
                    initialValue: value,
                    maxLength: 80,
                    decoration: const InputDecoration(
                        helperText: 'Radians · 40 pixels per unit'),
                    onChanged: (v) => value = v),
                actions: [
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, value),
                      child: const Text('Plot'))
                ]));
    if (formula == null || !mounted || !capacity(800)) return;
    try {
      final expression = GrammarParser().parse(formula);
      final values = ContextModel();
      final evaluator = RealEvaluator(values);
      final origin = Offset(paper.width / 2, paper.height / 2);
      final curve = <List<Offset>>[];
      var current = <Offset>[];
      for (double x = 0; x < paper.width; x += 2) {
        values.bindVariableName('x', Number((x - origin.dx) / 40));
        final y = origin.dy - 40 * evaluator.evaluate(expression);
        if (!y.isFinite || y < 0 || y > paper.height) {
          if (current.length > 1) curve.add(current);
          current = [];
        } else {
          current.add(Offset(x, y));
        }
      }
      if (current.length > 1) curve.add(current);
      if (curve.isEmpty || curve.length > 100 || pages.length >= 100) {
        message('Check the graph range or available pages.');
        return;
      }
      final page = _Sheet();
      void add(List<Offset> points, Color color) {
        page.add(_Stroke(color, 4, points.first));
        for (final p in points.skip(1)) {
          page.extend(p);
        }
      }

      add([Offset(0, origin.dy), Offset(paper.width, origin.dy)],
          colors.values.first);
      add([Offset(origin.dx, 0), Offset(origin.dx, paper.height)],
          colors.values.first);
      for (final line in curve) {
        add(line, colors['Blue']!);
      }
      page.add(_Stroke(
          colors.values.first, 6, const Offset(12, 12), 'y = $formula'));
      change(() {
        pages.add(page);
        index = pages.length - 1;
      });
    } catch (_) {
      message('Check the expression. Try sin(x) or x^2.');
    }
  }

  bool warned = false;
  void dirty() {
    changes++;
    if (widget.scope.isEmpty || draftTimer?.isActive == true) return;
    draftTimer = Timer(const Duration(seconds: 2), () => persist(false));
  }

  Future<void> persist(bool clear) {
    if (widget.scope.isEmpty) return Future.value();
    draftTimer?.cancel();
    final key = widget.scope;
    final value = clear
        ? ''
        : jsonEncode({
            'format': 'omega-board-1',
            'title': title.isEmpty
                ? 'Smartboard'
                : title.substring(0, title.length.clamp(0, 120)),
            'drawing': snapshot(false)
          });
    return writes = writes.then((_) async {
      try {
        await vault.writePersistent(key, value);
      } catch (_) {
        if (!warned) {
          warned = true;
          message(
              'Device recovery unavailable. Save on the school server or export a file.');
        }
      }
    });
  }

  String mode = 'Pen';
  double thickness = 6;
  String? label;
  bool stylusOnly = false;
  bool pan = false, focus = false;
  int failures = 0;
  final transform = TransformationController();
  void extend(Offset end) {
    final s = sheet.strokes.last!;
    final a = s.start;
    if (s.text != null) return;
    if (mode == 'Pen' || mode == 'Highlighter' || pen == Colors.transparent) {
      final p = s.points;
      if ((Offset(p[p.length - 2], p.last) - end).distance >= 1.5) {
        sheet.extend(end);
      }
      return;
    }
    s.path.reset();
    s.path.moveTo(a.dx, a.dy);
    s.points.removeRange(2, s.points.length);
    if (mode == 'Rectangle') {
      for (final p in [Offset(end.dx, a.dy), end, Offset(a.dx, end.dy), a]) {
        sheet.extend(p);
      }
    } else if (mode == 'Circle') {
      for (int i = 1; i <= 64; i++) {
        final angle = i * math.pi / 32;
        sheet.extend(a +
            Offset((end.dx - a.dx) * (1 - math.cos(angle)) / 2,
                (end.dy - a.dy) * math.sin(angle) / 2));
      }
    } else {
      sheet.extend(end);
      if (mode == 'Arrow') {
        final angle = (end - a).direction;
        for (final offset in [-0.5, 0.5]) {
          sheet.extend(end - Offset.fromDirection(angle + offset, 28));
          sheet.extend(end);
        }
      }
    }
  }

  Future<void> recognize() async {
    final lines = sheet.strokes
        .skip(sheet.strokes.lastIndexOf(null) + 1)
        .whereType<_Stroke>()
        .where((s) => s.text == null && s.color != Colors.transparent)
        .map((s) => List<double>.of(s.points))
        .toList();
    if (lines.isEmpty || lines.length > 100) {
      message('Write up to 100 pen strokes on a fresh page.');
      return;
    }
    if (!await _confirm(context,
        'Read English handwriting on this page? Android downloads the model on first use. Erased strokes may still be read.')) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final words = await const MethodChannel('omega/display')
          .invokeListMethod<String>('recognize', {'lines': lines});
      if (!mounted) return;
      final options =
          words?.where((s) => s.trim().isNotEmpty && s.length <= 150).toSet() ??
              {};
      if (options.isEmpty) {
        message('Try a shorter word on a clean page.');
        return;
      }
      final value = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
                  title: const Text('Choose text to place'),
                  children: [
                    for (final word in options)
                      SimpleDialogOption(
                          onPressed: () => Navigator.pop(ctx, word),
                          child: Text(word))
                  ]));
      if (value != null && mounted) {
        label = value;
        message('Tap to place $value');
      }
    } catch (_) {
      message('Check model download access and try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> presentSlides() async {
    try {
      if (!await _confirm(context,
          'Open a trusted PPTX in the installed presentation app for original layouts and animations?')) {
        return;
      }
      if (supportsMirror) {
        final path = (await FilePicker.platform
                .pickFiles(type: FileType.custom, allowedExtensions: ['pptx']))
            ?.files
            .single
            .path;
        if (path == null) return;
        if (path.toLowerCase().endsWith('.pptx') &&
            await launchUrl(Uri.file(path))) {
          return;
        }
      } else if (await const MethodChannel('omega/display')
              .invokeMethod<bool>('presentation') ==
          true) {
        return;
      }
    } catch (_) {}
    message('Install a compatible PowerPoint viewer and retry.');
  }

  Future<void> slides() async {
    if (busy || pointer != null || pages.length >= 100) return;
    setState(() => busy = true);
    try {
      final file = (await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: ['pptx'],
              withData: true))
          ?.files
          .single;
      if (file == null || !mounted) return;
      final texts = await compute(readSlideText, file.bytes!);
      if (!mounted) return;
      final text = await showDialog<String>(
          context: context,
          builder: (ctx) =>
              SimpleDialog(title: const Text('Import slide text'), children: [
                for (int i = 0; i < texts.length; i++)
                  ListTile(
                      title: Text('Slide ${i + 1}'),
                      subtitle: Text(texts[i].isEmpty ? 'No text' : texts[i],
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      enabled: texts[i].isNotEmpty,
                      onTap: () => Navigator.pop(ctx, texts[i]))
              ]));
      if (text == null || !mounted) return;
      final result = <_Sheet>[];
      final painter = TextPainter(textDirection: TextDirection.ltr);
      double y = paper.height;
      for (final paragraph in text.split('\n')) {
        var line = '';
        for (final char in paragraph.characters) {
          painter.text =
              TextSpan(text: line + char, style: const TextStyle(fontSize: 36));
          painter.layout();
          if (line.isNotEmpty &&
              (painter.width > paper.width - 96 ||
                  line.length + char.length > 300)) {
            y = _put(result, line, y);
            line = '';
          }
          line += char;
        }
        if (line.isNotEmpty) y = _put(result, line, y);
        y += 12;
      }
      painter.dispose();
      if (result.isEmpty ||
          pages.length + result.length > 100 ||
          !capacity(result.fold(0, (s, p) => s + p.strokes.length))) {
        throw const FormatException();
      }
      changeSlides(result);
    } catch (_) {
      message('Choose a PPTX with text, up to 100 slides and 12 MB.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  double _put(List<_Sheet> output, String text, double y) {
    if (y > paper.height - 70) {
      if (output.length >= 100) throw const FormatException();
      output.add(_Sheet());
      y = 32;
    }
    output.last
        .add(_Stroke(_BoardState.colors.values.first, 6, Offset(40, y), text));
    return y + 52;
  }

  void changeSlides(List<_Sheet> result) {
    dirty();
    setState(() {
      index = pages.length;
      pages.addAll(result);
    });
  }

  Future<void> devicePanel() async {
    const channel = MethodChannel('omega/display');
    try {
      final data = (await channel.invokeMapMethod<String, dynamic>('status'))!;
      if (!mounted) return;
      var auto = data['brightness'] < 0;
      double brightness =
          auto ? 0.7 : (data['brightness'] as double).clamp(.1, 1.0);
      double volume = (data['volume'] as int).toDouble();
      final maximum = (data['maximum'] as int).toDouble();
      bool awake = data['awake'];
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => AlertDialog(
                      title: Text(data['model']),
                      content: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(
                            "Android ${data['android']} · ${data['freeMB']} MB available"),
                        SwitchListTile(
                            title: const Text('Keep app awake'),
                            value: awake,
                            onChanged: (v) => update(() => awake = v)),
                        SwitchListTile(
                            title: const Text('System brightness'),
                            value: auto,
                            onChanged: (v) => update(() => auto = v)),
                        if (!auto)
                          Slider(
                              min: .1,
                              value: brightness,
                              onChanged: (v) => update(() => brightness = v)),
                        const Text('Device media volume'),
                        Slider(
                            max: maximum,
                            divisions: maximum.toInt(),
                            value: volume.clamp(0.0, maximum),
                            onChanged: data['fixed']
                                ? null
                                : (v) => update(() => volume = v))
                      ])),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Apply'))
                      ])));
      if (ok == true && mounted) {
        await channel.invokeMethod<bool>('apply', {
          'awake': awake,
          'brightness': auto ? -1.0 : brightness,
          if (volume.round() != data['volume']) 'volume': volume.round()
        });
      }
    } catch (_) {
      message('Device controls unavailable or restricted by Android.');
    }
  }

  Future<void> systemDisplay() async {
    if (!await _confirm(context,
            'System casting can mirror the whole device, including notifications. Open your display settings?') ||
        !mounted) {
      return;
    }
    try {
      if (Theme.of(context).platform == TargetPlatform.android) {
        if (await const MethodChannel('omega/display')
                .invokeMethod<bool>('castSettings') ==
            true) {
          return;
        }
      } else if (Theme.of(context).platform == TargetPlatform.windows) {
        if (await launchUrl(
            Uri.parse('ms-settings-connectabledevices:devicediscovery'))) {
          return;
        }
        if (await launchUrl(Uri.parse('ms-settings:display'))) return;
      }
      message('Open system screen mirroring or use the classroom QR receiver.');
    } catch (_) {
      message('Use Win+K on Windows or Cast in Android quick settings.');
    }
  }

  Future<void> photo({bool pdf = false}) async {
    if (busy || pointer != null) return;
    if (pages.length >= 100 ||
        pages.where((p) => p.background != null).length >= 4) {
      message('Up to four image pages per board.');
      return;
    }
    setState(() => busy = true);
    ui.Image? pending;
    try {
      final choice = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: pdf ? ['pdf'] : ['png', 'jpg', 'jpeg'],
          withData: true);
      if (choice == null || !mounted) return;
      final bytes = choice.files.single.bytes;
      if (bytes == null || bytes.length > 12000000) {
        throw const FormatException();
      }
      var source = bytes;
      if (pdf) {
        var page = '1';
        final selected = await showDialog<int>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('Annotate PDF page'),
                    content: TextFormField(
                        initialValue: page,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Page number'),
                        onChanged: (v) => page = v),
                    actions: [
                      FilledButton(
                          onPressed: () =>
                              Navigator.pop(ctx, int.tryParse(page)),
                          child: const Text('Import'))
                    ]));
        if (selected == null || !mounted) return;
        if (selected < 1 || selected > 10000) throw const FormatException();
        final pageImage =
            await Printing.raster(bytes, pages: [selected - 1], dpi: 96).first;
        source = await pageImage.toPng();
      }
      final image = await _readImage(source, importing: true);
      pending = image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final encoded = base64Encode(png!.buffer.asUint8List());
      if (encoded.length > 1500000 ||
          pages.fold<int>(0, (n, p) => n + (p.encoded?.length ?? 0)) +
                  encoded.length >
              3000000) {
        message(
            'Image too large. Try a smaller worksheet or start a new board.');
        return;
      }
      if (!mounted) return;
      final page = _Sheet()
        ..background = image
        ..encoded = encoded;
      pending = null;
      dirty();
      setState(() {
        pages.add(page);
        index = pages.length - 1;
      });
    } catch (_) {
      message(pdf
          ? 'Check the page number and choose an unlocked PDF up to 12 MB.'
          : 'Choose a PNG or JPEG up to 12 MB and 24 megapixels.');
    } finally {
      pending?.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pdfExport({bool homework = false}) async {
    if (busy || pointer != null) return;
    setState(() => busy = true);
    try {
      final doc = pw.Document();
      for (final page in pages) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..clipRect(Offset.zero & paper);
        _Ink(page, grid).paint(canvas, paper);
        final picture = recorder.endRecording();
        final image =
            await picture.toImage(paper.width.toInt(), paper.height.toInt());
        picture.dispose();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final bitmap = pw.MemoryImage(bytes!.buffer.asUint8List());
        doc.addPage(pw.Page(
            pageFormat: PdfPageFormat(paper.width, paper.height),
            build: (_) => pw.Image(bitmap)));
      }
      if (homework) {
        final data = await doc.save();
        if (!mounted) return;
        if (data.length > 10 * 1024 * 1024) {
          message('The homework PDF exceeds 10 MB. Export fewer pages.');
          return;
        }
        if (displayId != null) await stopCast();
        if (!mounted) return;
        await Navigator.push<void>(
            context,
            MaterialPageRoute(
                builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Prepare homework')),
                    body: LmsScreen(
                        boardPdf: PlatformFile(
                            name: 'Classroom.pdf',
                            size: data.length,
                            bytes: data),
                        boardTitle: title))));
        return;
      }
      message(await saveExportBytes(
          fileName: 'Classroom-${DateTime.now().millisecondsSinceEpoch}.pdf',
          bytes: await doc.save()));
    } catch (_) {
      message('PDF export failed. Save your editable board.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> options() async {
    if (pointer != null || busy) return;
    final choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
            child: FractionallySizedBox(
                heightFactor: .75,
                child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Drawing tools',
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold)),
                          Wrap(spacing: 8, children: [
                            for (final name in [
                              'Pen',
                              'Highlighter',
                              'Line',
                              'Arrow',
                              'Rectangle',
                              'Circle',
                              'Text',
                              'Calculator'
                            ])
                              ActionChip(
                                  label: Text(name),
                                  onPressed: () => Navigator.pop(ctx, name))
                          ]),
                          StatefulBuilder(
                              builder: (ctx, update) => Slider(
                                  label: '${thickness.round()} px',
                                  min: 2,
                                  max: 36,
                                  divisions: 17,
                                  value: thickness,
                                  onChanged: (v) =>
                                      update(() => thickness = v))),
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            for (final item in {
                              if (widget.client != null)
                                'Live classroom': Icons.poll,
                              if (widget.client != null)
                                'Prepare homework': Icons.assignment,
                              'Annotate image':
                                  Icons.add_photo_alternate_outlined,
                              'Annotate PDF': Icons.picture_as_pdf,
                              'Play animated PPTX': Icons.slideshow_outlined,
                              'Import PowerPoint text': Icons.slideshow,
                              if (supportsMirror ||
                                  Theme.of(context).platform ==
                                      TargetPlatform.android)
                                'Present PowerPoint': Icons.present_to_all,
                              if (Theme.of(context).platform ==
                                  TargetPlatform.android)
                                'Recognize writing': Icons.gesture,
                              'Stylus only': Icons.edit_outlined,
                              'Read EPUB': Icons.menu_book,
                              'Pendulum lab': Icons.science,
                              'Handwriting input': Icons.edit_note,
                              'All pages': Icons.grid_view,
                              'Plot function': Icons.show_chart,
                              if (index > 0)
                                'Move page earlier': Icons.arrow_back,
                              if (index < pages.length - 1)
                                'Move page later': Icons.arrow_forward,
                              if (supportsMirror && widget.scope.isNotEmpty)
                                'Upload to Drive or OneDrive':
                                    Icons.cloud_upload,
                              'Export all pages to PDF': Icons.picture_as_pdf,
                              'Countdown': Icons.timer,
                              'Zoom and pan': Icons.zoom_in,
                              'Reset zoom': Icons.zoom_out_map,
                              'Focus mode': Icons.fullscreen,
                              if (Theme.of(context).platform ==
                                  TargetPlatform.android)
                                'Android device controls':
                                    Icons.settings_brightness,
                              if (_canProject)
                                (projection.running
                                    ? 'Stop projection'
                                    : 'Project board'): Icons.cast_connected,
                              'System display settings': Icons.cast,
                              'Custom colour': Icons.palette
                            }.entries)
                              OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48)),
                                  icon: Icon(item.value),
                                  label: Text(item.key),
                                  onPressed: () => Navigator.pop(ctx, item.key))
                          ])
                        ])))));
    if (choice == null || !mounted) return;
    if (choice == 'Prepare homework') return pdfExport(homework: true);
    if (choice == 'Upload to Drive or OneDrive') {
      return exportFile(provider: true);
    }
    if (choice == 'Export all pages to PDF') return pdfExport();
    if (choice == 'Live classroom') {
      return showClassPolls(context, widget.client!, instructor: true);
    }
    if (choice == 'Annotate PDF') return photo(pdf: true);
    if (choice == 'Recognize writing') return recognize();
    if (choice == 'Present PowerPoint') return presentSlides();
    if (choice == 'Play animated PPTX') {
      await projection.stop();
      if (mounted) await playPresentation(context);
      return;
    }
    if (choice == 'Import PowerPoint text') return slides();
    if (choice == 'Stylus only') {
      setState(() => stylusOnly = !stylusOnly);
      message(stylusOnly
          ? 'Finger drawing off. Use your pen or mouse.'
          : 'Finger drawing enabled.');
      return;
    }
    if (choice == 'Read EPUB') return _reader(context);
    if (choice == 'Pendulum lab') {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const _Pendulum()));
      return;
    }
    if (choice == 'Annotate image') return photo();
    if (choice == 'Plot function') return graph();
    if (choice.startsWith('Move page')) {
      change(() {
        final page = pages.removeAt(index);
        index += choice.endsWith('earlier') ? -1 : 1;
        pages.insert(index, page);
      });
      return;
    }
    if (choice == 'All pages') {
      final selected = await showDialog<int>(
          context: context,
          builder: (ctx) => AlertDialog(
              title: const Text('Jump to page'),
              content: SizedBox(
                  width: 540,
                  height: 400,
                  child: GridView.builder(
                      itemCount: pages.length,
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 170),
                      itemBuilder: (_, i) => InkWell(
                          onTap: () => Navigator.pop(ctx, i),
                          child: Card(
                              child: Column(children: [
                            Expanded(
                                child: FittedBox(
                                    child: CustomPaint(
                                        size: paper,
                                        painter: _Ink(pages[i], grid)))),
                            Text('Page ${i + 1}')
                          ])))))));
      if (selected != null && mounted) selectPage(selected);
      return;
    }
    if (choice == 'Zoom and pan') {
      setState(() => pan = !pan);
      return;
    }
    if (choice == 'Reset zoom') {
      transform.value = Matrix4.identity();
      setState(() => pan = false);
      return;
    }
    if (choice == 'Android device controls') return devicePanel();
    if (choice == 'Project board' || choice == 'Stop projection') {
      return projection.toggle(context, capture, () => setState(() {}),
          version: () => changes);
    }
    if (choice == 'System display settings') return systemDisplay();
    if (choice == 'Focus mode') {
      setState(() => focus = !focus);
      return;
    }
    if ([
      'Handwriting input',
      'Text',
      'Calculator',
      'Countdown',
      'Custom colour'
    ].contains(choice)) {
      String input = '';
      final value = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(choice),
                  content: TextField(
                      autofocus: true,
                      maxLength: 150,
                      decoration: InputDecoration(
                          hintText: switch (choice) {
                        'Calculator' => 'sqrt(81) + 2^3',
                        'Countdown' => 'Minutes (1–120)',
                        'Handwriting input' =>
                          'Use your OS handwriting keyboard',
                        'Custom colour' => '#164568',
                        _ => 'Tap the canvas to place this text'
                      }),
                      onChanged: (v) => input = v.trim(),
                      onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
                  actions: [
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, input),
                        child: const Text('Apply'))
                  ]));
      if (value == null || value.isEmpty || !mounted) return;
      if (choice == 'Countdown') {
        final n = int.tryParse(value);
        if (n == null || n < 1 || n > 120) {
          message('Enter 1–120 minutes.');
          return;
        }
        countdown?.cancel();
        deadline = DateTime.now().add(Duration(minutes: n));
        countdown = Timer.periodic(const Duration(seconds: 1), (t) {
          if (DateTime.now().isAfter(deadline!)) {
            t.cancel();
            deadline = null;
            message('Time is up');
          }
          setState(() {});
        });
        setState(() {});
        return;
      }
      if (choice == 'Custom colour') {
        if (!RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(value)) {
          message('Enter six hexadecimal digits.');
          return;
        }
        setState(() => pen = Color(
            0xff000000 | int.parse(value.replaceAll('#', ''), radix: 16)));
        return;
      }
      try {
        label = choice == 'Text' || choice == 'Handwriting input'
            ? value
            : '$value = ${RealEvaluator().evaluate(GrammarParser().parse(value))}';
      } catch (_) {
        message('Check the expression and try again.');
        return;
      }
      message('Tap to place $label');
    } else {
      label = null;
    }
    setState(() {
      mode = choice;
      pan = false;
      if (pen == Colors.transparent) pen = colors.values.first;
    });
  }

  Timer? countdown;
  DateTime? deadline;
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
      clean = changes;
      await persist(true);
      if (supportsMirror && widget.scope.isNotEmpty) {
        try {
          final folder = await vault.readPersistent('mirror.${widget.scope}');
          if (folder != null && folder.isNotEmpty) {
            final data = jsonEncode({
              'format': 'omega-board-1',
              'title': title,
              'drawing': snapshot(false)
            });
            decodeBoardFile(utf8.encode(data));
            await mirrorBoard(folder, fileId, revision, data);
            message('Saved to server and copied to your sync folder.');
            return;
          }
        } catch (_) {
          message('Saved on server. Folder copy failed. Check drive access.');
          return;
        }
      }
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
        failures = 0;
        if (mounted && displayId == id && blanked != res['blanked']) {
          setState(() => blanked = res['blanked']);
        }
      } catch (e) {
        if (mounted && displayId == id) {
          if ((e is! OmegaApiException ||
                  e.statusCode == 0 ||
                  e.statusCode >= 500) &&
              ++failures <= 4) {
            sent = -1;
            if (failures == 1) message('Connection lost. Retrying cast…');
            return;
          }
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
          const Duration(milliseconds: 400), (_) => updateFrame());
      await updateFrame();
    } catch (e) {
      message(_failure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    draftTimer?.cancel();
    countdown?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(projection.stop());
    transform.dispose();
    unawaited(stopCast());
    for (final page in pages) {
      page.dispose();
    }
    super.dispose();
  }

  void change(VoidCallback action) {
    if (pointer == null && !busy && !closing) {
      dirty();
      setState(action);
    }
  }

  Future<void> close() async {
    if (busy || closing || pointer != null) return;
    if (clean != changes) {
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
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    await persist(true);
    if (!mounted) return;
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
                      onPointerHover: nearPen,
                      onPointerDown: (e) {
                        nearPen(e);
                        if (pointer != null || busy || closing) return;
                        if ((stylusOnly ||
                                penClock.elapsedMilliseconds <
                                    suppressTouchUntil ||
                                e.radiusMajor > 35) &&
                            e.kind == ui.PointerDeviceKind.touch) {
                          return;
                        }
                        if (!capacity(66)) return;
                        remaining--;
                        dirty();
                        touchDrawing = e.kind == ui.PointerDeviceKind.touch;
                        pointer = e.pointer;
                        setState(() => sheet.add(_Stroke(
                            mode == 'Highlighter' && pen != Colors.transparent
                                ? pen.withAlpha(85)
                                : pen,
                            pen == Colors.transparent
                                ? 42
                                : mode == 'Highlighter'
                                    ? 32
                                    : thickness,
                            e.localPosition,
                            label)));
                        if (label != null) {
                          label = null;
                          mode = 'Pen';
                        }
                      },
                      onPointerMove: (e) {
                        nearPen(e);
                        if (pointer == e.pointer) {
                          if (remaining <= 0) {
                            pointer = null;
                            message('Drawing limit reached. Save your work.');
                            return;
                          }
                          remaining--;
                          dirty();
                          extend(e.localPosition);
                        }
                      },
                      onPointerCancel: (e) {
                        if (pointer == e.pointer) pointer = null;
                      },
                      onPointerUp: (e) {
                        nearPen(e);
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
                        title: Text(
                            deadline != null
                                ? '⏱ ${deadline!.difference(DateTime.now()).inSeconds}s'
                                : pan
                                    ? 'Pan · tap hand to draw'
                                    : mode == 'Pen'
                                        ? title
                                        : mode,
                            overflow: TextOverflow.ellipsis),
                        actions: [
                          if (widget.lesson.isNotEmpty)
                            tool('Lesson text', Icons.menu_book,
                                () => setState(() => reading = !reading),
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
                      if (!focus)
                        Wrap(alignment: WrapAlignment.center, children: [
                          tool('Teaching tools', Icons.construction, options),
                          for (final c in colors.entries)
                            tool(
                                c.key,
                                pen == c.value
                                    ? Icons.check_circle
                                    : Icons.circle,
                                () => setState(() => pen = c.value),
                                color: c.value,
                                selected: pen == c.value),
                          tool(
                              'Eraser',
                              Icons.auto_fix_normal,
                              () => setState(() {
                                    pen = Colors.transparent;
                                    mode = 'Pen';
                                    label = null;
                                  }),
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
                              sheet.strokes.isEmpty ||
                                      sheet.strokes.last == null
                                  ? null
                                  : () => change(() => sheet.add(null)))
                        ]),
                      Expanded(
                          child: Flex(
                              direction: wide ? Axis.horizontal : Axis.vertical,
                              children: [
                            if (reading) Expanded(child: notes),
                            Expanded(
                                flex: 2,
                                child: InteractiveViewer(
                                    transformationController: transform,
                                    minScale: 1,
                                    maxScale: 6,
                                    panEnabled: pan,
                                    scaleEnabled: pan,
                                    child: IgnorePointer(
                                        ignoring: pan, child: drawing())))
                          ])),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (pan)
                              tool('Draw', Icons.pan_tool,
                                  () => setState(() => pan = false))
                            else if (focus)
                              tool('Show tools', Icons.fullscreen_exit,
                                  () => setState(() => focus = false)),
                            tool('Save editable file to device or cloud drive',
                                Icons.drive_folder_upload_outlined, exportFile),
                            tool(
                                'Previous page',
                                Icons.chevron_left,
                                index == 0
                                    ? null
                                    : () => selectPage(index - 1)),
                            Text('${index + 1} / ${pages.length}'),
                            tool(
                                'Next page',
                                Icons.chevron_right,
                                index == pages.length - 1
                                    ? null
                                    : () => selectPage(index + 1)),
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
