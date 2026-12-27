import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_design_system/omega_design_system.dart';

void main() {
  testWidgets('Compact records put the action below the title and accept a tap', (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(
        theme: OmegaTheme.light(),
        home: Scaffold(
          body: SizedBox(
              width: 300,
              child: ModuleRecord(
                title: const Text('Student account'),
                subtitle: const Text('Admission number and guardian'),
                trailing: OutlinedButton(onPressed: () => opened = true, child: const Text('Open')),
              )),
        )));
    expect(tester.getTopLeft(find.text('Open')).dy, greaterThan(tester.getBottomLeft(find.text('Student account')).dy));
    await tester.tap(find.text('Open'));
    expect(opened, isTrue);
  });

  testWidgets('Page shortcuts advance and wrap the active tab', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ModuleTabs(
      length: 2,
      child: TabBarView(children: [Text('Fees'), Text('Ledger')]),
    ))));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    for (final title in ['Ledger', 'Fees']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(find.text(title).hitTestable(), findsOneWidget);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  });

  testWidgets('A compact form stacks fields and supports direct date input and picker', (tester) async {
    tester.view.physicalSize = const Size(340, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final date = TextEditingController();
    addTearDown(date.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: OmegaTheme.light(),
        home: Scaffold(
            body: ModuleDialog(
          title: const Text('Schedule exam'),
          icon: Icons.event,
          actions: const [],
          content: FieldGroup(fields: [
            const TextField(decoration: InputDecoration(labelText: 'Subject')),
            ModuleDateField(controller: date, label: 'Date'),
          ]),
        ))));
    await tester.enterText(find.byType(TextField).last, '2026-09-01');
    expect(date.text, '2026-09-01');
    await tester.tap(find.byTooltip('Pick date'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
