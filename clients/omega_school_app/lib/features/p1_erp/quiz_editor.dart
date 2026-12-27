import 'package:flutter/material.dart';

class QuizQuestion {
  String prompt = '';
  final options = List.filled(4, '');
  int? correct;
  int marks = 1;

  static QuizQuestion? fromBank(Map<String, dynamic> source) {
    final prompt = source['Prompt'] ?? source['prompt'];
    final choices = source['Options'] ?? source['options'];
    final key = source['CorrectOptionIndex'] ?? source['correctOptionIndex'];
    final points = source['Marks'] ?? source['marks'];
    if (prompt is! String ||
        choices is! List ||
        choices.length != 4 ||
        choices.any((v) => v is! String) ||
        key is! int ||
        key < 0 ||
        key >= 4 ||
        points is! num ||
        points < 1 ||
        points > 10000 ||
        points != points.toInt()) {
      return null;
    }
    final question = QuizQuestion()
      ..prompt = prompt
      ..correct = key
      ..marks = points.toInt();
    question.options.setAll(0, choices.cast<String>());
    return question;
  }

  Map<String, dynamic> toJson(int number, {bool includeKey = true}) => {
        'number': number,
        'prompt': prompt.trim(),
        'options': options.map((v) => v.trim()).toList(),
        if (includeKey) 'correctOptionIndex': correct,
        'marks': marks,
      };
}

class QuizEditor extends StatelessWidget {
  const QuizEditor({super.key, required this.items, required this.refresh});
  final List<QuizQuestion> items;
  final VoidCallback refresh;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, q) in items.indexed)
            Column(key: ObjectKey(q), children: [
              Row(children: [
                Expanded(
                    child: Text('Question ${i + 1}',
                        style: Theme.of(context).textTheme.titleMedium)),
                if (items.length > 1)
                  IconButton(
                      tooltip: 'Remove question ${i + 1}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        items.removeAt(i);
                        refresh();
                      }),
              ]),
              TextFormField(
                  initialValue: q.prompt,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Question text'),
                  onChanged: (v) => q.prompt = v,
                  validator: (_) =>
                      q.prompt.trim().isEmpty ? 'Enter a question' : null),
              for (var j = 0; j < 4; j++)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextFormField(
                      initialValue: q.options[j],
                      textInputAction: TextInputAction.next,
                      decoration:
                          InputDecoration(labelText: 'Option ${"ABCD"[j]}'),
                      onChanged: (v) => q.options[j] = v,
                      validator: (v) {
                        final value = (v ?? '').trim().toLowerCase();
                        if (value.isEmpty) return 'Enter a choice';
                        if (q.options
                            .take(j)
                            .any((o) => o.trim().toLowerCase() == value)) {
                          return 'Use distinct choices';
                        }
                        return null;
                      },
                    )),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                  initialValue: q.correct,
                  decoration:
                      const InputDecoration(labelText: 'Correct answer'),
                  items: [
                    for (var j = 0; j < 4; j++)
                      DropdownMenuItem(
                          value: j, child: Text('Option ${"ABCD"[j]}'))
                  ],
                  onChanged: (v) => q.correct = v,
                  validator: (v) => v == null ? 'Choose an answer' : null),
              const SizedBox(height: 8),
              TextFormField(
                  initialValue: q.marks.toString(),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Marks'),
                  onChanged: (v) {
                    q.marks = int.tryParse(v) ?? 0;
                    refresh();
                  },
                  validator: (_) => q.marks < 1 || q.marks > 10000
                      ? 'Enter 1 to 10000 marks'
                      : null),
              const Divider(height: 24),
            ]),
          Text(
              'Maximum score: ${items.fold<int>(0, (sum, q) => sum + q.marks)}'),
          OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add question'),
              onPressed: () {
                items.add(QuizQuestion());
                refresh();
              }),
        ],
      );
}
