import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/smartboards.dart';

void main() {
  testWidgets('Interrupted lessons recover only for their signed-in account',
      (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    Future<void> launch(String scope) async {
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: Smartboards(scope: scope))));
      await t.pumpAndSettle();
      await t.tap(find.text('Blank board'));
      await t.pumpAndSettle();
    }

    await launch('board.school.teacher');
    await t.drag(find.byKey(const ValueKey('drawing')), const Offset(40, 40));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await launch('board.school.other');
    expect(find.text('Recover'), findsNothing);
    await launch('board.school.teacher');
    await t.tap(find.text('Recover'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Discard pages'));
    await t.pumpAndSettle();
    await launch('board.school.teacher');
    expect(find.text('Recover'), findsNothing);
  });
  testWidgets('Shape, text and function plots survive editable save',
      (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _Api();
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: Smartboards(client: api))));
    await t.pumpAndSettle();
    await t.tap(find.text('Graph paper'));
    await t.pumpAndSettle();
    Future<void> choose(String label) async {
      await t.tap(find.byTooltip('Teaching tools'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await choose('Rectangle');
    final canvas = find.byKey(const ValueKey('drawing'));
    await t.drag(canvas, const Offset(65, 40));
    await t.pumpAndSettle();
    await choose('Text');
    await t.enterText(find.byType(TextField), 'Quadrilateral');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    await t.tap(canvas);
    await t.pumpAndSettle();
    await choose('Plot function');
    await t.tap(find.text('Plot'));
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('Save board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final pages = api.file!['drawing']['pages'];
    expect(pages[0][0]['points'].length, 10);
    expect(pages[0][1]['text'], 'Quadrilateral');
    expect(pages[1].last['text'], 'y = sin(x)');
    await t.tap(find.byTooltip('Close board'));
    await t.pumpAndSettle();
    final entry = find.widgetWithText(ListTile, 'Smartboard');
    await t.ensureVisible(entry);
    await t.pumpAndSettle();
    await t.tap(entry);
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('Next page'));
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('Save board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(api.file!['drawing']['pages'], pages);
  });
  test('Drive files open as copies and reject malformed coordinates', () {
    final points = [10, 20];
    final doc = {
      'format': 'omega-board-1',
      'title': 'Lab',
      'revision': 44,
      'id': 'foreign',
      'drawing': {
        'grid': false,
        'portrait': true,
        'pages': [
          [
            {'points': points, 'color': 0}
          ]
        ]
      }
    };
    Map read() => decodeBoardFile(utf8.encode(jsonEncode(doc)));
    expect(read().keys, unorderedEquals(['title', 'drawing']));
    points.add(1);
    expect(read, throwsFormatException);
  });
  testWidgets('Save editable pages, reopen and cast only current drawing',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _Api();
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: Smartboards(client: api))));
    await t.pumpAndSettle();
    await t.tap(find.text('Blank board'));
    await t.pumpAndSettle();
    Future<void> tool(String name) async {
      await t.tap(find.byTooltip(name));
      await t.pumpAndSettle();
    }

    await t.drag(find.byKey(const ValueKey('drawing')), const Offset(50, 12));
    await t.pump();
    await tool('New page');
    await tool('Save board');
    await t.enterText(find.byType(TextFormField), 'Shapes');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(api.file!['drawing']['pages'].length, 2);
    await tool('Close board');
    expect(find.text('Discard pages'), findsNothing);
    await t.pumpAndSettle();
    expect(api.file!['title'], 'Shapes');
    await t.drag(find.byType(ListView), const Offset(0, -480));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Shapes'));
    await t.pumpAndSettle();
    await t.tap(find.text('Shapes'));
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tool('Cast drawing');
    await t.tap(find.text('Lab · TV'));
    await t.pumpAndSettle();
    expect(api.frame!['drawing']['pages'].length, 1);
    expect(
        api.frame!['drawing']['pages'][0][0]['points'].length, greaterThan(2));
    await tool('Stop casting');
    expect(api.frame!.containsKey('drawing'), isFalse);
  });
  testWidgets('Lesson panel can be hidden without closing the board',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    onPressed: () => openBoard(ctx,
                        title: 'Geometry', lesson: 'Draw a triangle'),
                    child: const Text('Present'))))));
    await t.tap(find.text('Present'));
    await t.pumpAndSettle();
    expect(find.text('Draw a triangle'), findsOneWidget);
    await t.tap(find.byTooltip('Lesson text'));
    await t.pumpAndSettle();
    expect(find.text('Draw a triangle'), findsNothing);
    expect(find.text('Geometry'), findsOneWidget);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(360, 740),
    const Size(640, 320)
  ]) {
    testWidgets('Board drawing, history and exit at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t
          .pumpWidget(const MaterialApp(home: Scaffold(body: Smartboards())));
      await t.tap(find.text('Blank board'));
      await t.pumpAndSettle();
      Future<void> press(String text) async {
        await t.tap(find.byTooltip(text));
        await t.pumpAndSettle();
      }

      bool enabled(String label) =>
          t
              .widget<IconButton>(find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == label))
              .onPressed !=
          null;
      expect(enabled('Undo'), false);
      await t.drag(find.byKey(const ValueKey('drawing')), const Offset(60, 40));
      await t.pumpAndSettle();
      expect(enabled('Undo'), true);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(enabled('Undo'), false);
      await press('Redo');
      await press('Clear page');
      await press('Undo');
      expect(enabled('Clear page'), true);
      await press('New page');
      expect(enabled('Undo'), false);
      await press('Previous page');
      expect(enabled('Undo'), true);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Keep teaching'));
      await t.pumpAndSettle();
      await press('Close board');
      await t.tap(find.text('Discard pages'));
      await t.pumpAndSettle();
      expect(find.text('Blank board'), findsOneWidget);
    });
  }
}

typedef Json = Map<String, dynamic>;

class _Api extends OmegaApiClient {
  _Api() : super(baseUrl: 'https://school.invalid');
  Json? file, frame;
  @override
  Future<List<Json>> boardList(String path) async => path == 'files'
      ? [if (file != null) file!]
      : [
          {
            'room': 'Lab',
            'id': '1',
            'asset': 'TV',
            'online': true,
            'maintenance': false,
            'presenting': false,
            'blanked': false
          }
        ];
  @override
  Future<Json> boardRequest(String path,
      {String method = 'GET', Json? body}) async {
    if (path.startsWith('cast/')) {
      frame = body;
      return {'blanked': false};
    }
    if (method == 'PUT') {
      file = {...body!, 'revision': 1, 'id': '2', 'updated': '2026-12-01'};
    }
    return file!;
  }
}
