import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/smartboards.dart';

void main() {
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
