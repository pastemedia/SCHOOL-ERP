import 'package:flutter/material.dart';
import 'package:omega_design_system/omega_design_system.dart';

typedef RecordMap = Map<String, dynamic>;

/// Keep the selected id independent from the displayed, possibly repeated name.
Widget recordChoice(String label, Iterable<RecordMap> records,
    String Function(RecordMap) describe, ValueChanged<String> select,
    {bool optional = false}) {
  return DropdownButtonFormField<String>(
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      if (optional) const DropdownMenuItem(value: '', child: Text('None')),
      for (final record in records)
        DropdownMenuItem(
            value: record['id'].toString(),
            child: Text(describe(record), overflow: TextOverflow.ellipsis)),
    ],
    validator: (value) =>
        !optional && (value == null || value.isEmpty) ? 'Select $label' : null,
    onChanged: (value) => select(value ?? ''),
  );
}

Future<bool> editWorkflow(
    BuildContext context, String title, IconData icon, List<Widget> fields,
    {String action = 'Save'}) async {
  final form = GlobalKey<FormState>();
  final saved = await showModuleDialog<bool>(
    context: context,
    builder: (ctx) => ModuleDialog(
      title: Text(title),
      icon: icon,
      content: Form(
          key: form,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final field in fields)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: field)
              ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              Navigator.pop(ctx, true);
            },
            child: Text(action)),
      ],
    ),
  );
  return saved == true && context.mounted;
}

Widget requiredValue(String label, ValueChanged<String> save) => TextFormField(
      decoration: InputDecoration(labelText: label),
      textInputAction: TextInputAction.next,
      validator: (v) => (v ?? '').trim().isEmpty ? 'Enter $label' : null,
      onSaved: (v) => save(v!.trim()),
    );

/// Validate INR input before the numeric JSON boundary. Keep calculations in paise.
int? parsePaise(String input) {
  final parts = input.trim().split('.');
  if (parts.length > 2 || !RegExp(r'^[0-9]{1,12}$').hasMatch(parts.first)) {
    return null;
  }
  if (parts.length == 2 && !RegExp(r'^[0-9]{1,2}$').hasMatch(parts.last)) {
    return null;
  }
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}
