import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/p1_erp/quiz_editor.dart';

void main() {
  test('Bank requires a key and copies choices without changing the source',
      () {
    final source = QuizQuestion()
      ..prompt = 'Choose one'
      ..correct = 0
      ..marks = 3;
    source.options.setAll(0, ['One', 'Two', 'Three', 'Four']);
    expect(QuizQuestion.fromBank(source.toJson(1, includeKey: false)), isNull);
    final copy = QuizQuestion.fromBank(source.toJson(1))!;
    copy.options[0] = 'Changed';
    expect(source.options[0], 'One');
    expect(copy.correct, 0);
    expect(copy.marks, 3);
  });

  testWidgets(
      'Adding and removing questions preserves choices and hides the answer key',
      (tester) async {
    final first = QuizQuestion();
    final items = [first];
    final form = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: Form(
          key: form,
          child: StatefulBuilder(
              builder: (context, update) =>
                  QuizEditor(items: items, refresh: () => update(() {})))),
    ))));
    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add question'));
    await tester.tap(find.text('Add question'));
    await tester.pumpAndSettle();
    expect(items, hasLength(2));
    final second = items.last;
    await tester.enterText(find.byType(TextFormField).at(6), 'Second prompt');
    await tester.ensureVisible(find.byTooltip('Remove question 1'));
    await tester.tap(find.byTooltip('Remove question 1'));
    await tester.pumpAndSettle();
    expect(items.single, same(second));
    expect(find.text('Second prompt'), findsOneWidget);
    second.correct = 2;
    expect(second.toJson(1)['correctOptionIndex'], 2);
    expect(
        second.toJson(1, includeKey: false).containsKey('correctOptionIndex'),
        isFalse);
  });
}
