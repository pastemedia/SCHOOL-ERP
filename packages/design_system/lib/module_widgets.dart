part of omega_design_system;

EdgeInsets moduleInsets(BuildContext context) => EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 22);

class ModuleHeading extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  const ModuleHeading(this.title, {super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Semantics(
        header: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox.square(
              dimension: compact ? 40 : 52,
              child: FittedBox(
                child: ModuleThumbnail(icon: icon, color: color),
              )),
          const SizedBox(width: 12),
          Flexible(
              child: Text(title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: compact ? 18 : 23,
                        fontWeight: FontWeight.w700,
                      ))),
        ]));
  }
}

/// Keep secondary actions below their record when text needs the full line.
class ModuleRecord extends StatelessWidget {
  final Widget title;
  final Widget? leading, subtitle, trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? contentPadding;
  final bool dense;
  const ModuleRecord(
      {super.key,
      required this.title,
      this.leading,
      this.subtitle,
      this.trailing,
      this.onTap,
      this.contentPadding,
      this.dense = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, box) {
      final stack = box.maxWidth < 660 * MediaQuery.textScalerOf(context).scale(14) / 14;
      final details = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (leading != null) ...[
          IconTheme.merge(data: IconThemeData(color: theme.colorScheme.secondary), child: leading!),
          const SizedBox(width: 12),
        ],
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DefaultTextStyle.merge(
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700), child: title),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            DefaultTextStyle.merge(
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
                child: subtitle!),
          ],
        ])),
      ]);
      return DecoratedBox(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: .16)))),
        child: Padding(
            padding: contentPadding ?? EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 10 : 14),
            child: Flex(
                direction: stack ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: stack ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (stack) _open(details) else Expanded(child: _open(details)),
                  if (trailing != null) ...[
                    const SizedBox(height: 10, width: 16),
                    ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: stack ? box.maxWidth : box.maxWidth * .45),
                        child: trailing!),
                  ],
                ])),
      );
    });
  }

  Widget _open(Widget details) => onTap == null
      ? details
      : InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: details),
        );
}

/// A dialog's pop result arrives before its reverse animation finishes.
/// Wait for overlay removal before callers release field controllers.
Future<T?> showModuleDialog<T>({required BuildContext context, required WidgetBuilder builder}) async {
  ModalRoute<dynamic>? dialog;
  final result = await showDialog<T>(
    context: context,
    builder: (context) {
      dialog = ModalRoute.of(context);
      return builder(context);
    },
  );
  await dialog?.completed;
  return result;
}

/// Keep the title, errors, fields and actions reachable even with the IME open.
class ModuleDialog extends StatelessWidget {
  final Widget title, content;
  final List<Widget> actions;
  final IconData icon;
  const ModuleDialog(
      {super.key, required this.title, required this.content, required this.actions, required this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final inset = narrow ? 16.0 : 24.0;
    return Dialog(
      insetPadding: EdgeInsets.all(narrow ? 10 : 32),
      constraints: const BoxConstraints(maxWidth: 580),
      clipBehavior: Clip.antiAlias,
      backgroundColor: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: FocusTraversalGroup(child: LayoutBuilder(builder: (context, box) {
        // On short screens even the actions must scroll above the software keyboard.
        final pinActions = box.maxHeight >= 480 && MediaQuery.textScalerOf(context).scale(14) <= 19;
        final footer =
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Divider(height: 1),
          Padding(
              padding: EdgeInsets.all(inset),
              child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 10,
                  overflowSpacing: 8,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: actions)),
        ]);
        final fields = SingleChildScrollView(
            primary: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ColoredBox(
                  color: theme.colorScheme.surfaceContainerLow,
                  child: Padding(
                      padding: EdgeInsets.all(inset),
                      child: Row(children: [
                        Icon(icon, color: theme.colorScheme.secondary),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Semantics(
                                namesRoute: true,
                                header: true,
                                child: DefaultTextStyle(
                                    style: theme.textTheme.titleMedium!
                                        .copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary),
                                    child: title))),
                      ]))),
              Padding(padding: EdgeInsets.all(inset), child: content),
              if (!pinActions) footer,
            ]));
        if (!pinActions) return fields;
        return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Flexible(child: fields), footer]);
      })),
    );
  }
}

class ModuleDateField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  const ModuleDateField({super.key, required this.controller, required this.label});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
          labelText: label,
          hintText: 'YYYY-MM-DD',
          suffixIcon: IconButton(
              tooltip: 'Pick date',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () async {
                final current = DateTime.tryParse(controller.text.trim()) ?? DateTime.now();
                final picked = await showDatePicker(
                    context: context,
                    initialDate: current,
                    firstDate: DateTime(current.year < 1900 ? current.year : 1900),
                    lastDate: DateTime(current.year > 2200 ? current.year : 2200, 12, 31));
                if (context.mounted && picked != null) {
                  controller.text = picked.toIso8601String().split('T').first;
                }
              })),
    );
  }
}

/// Tab navigation works while a field or a button inside the page has focus.
class ModuleTabs extends StatelessWidget {
  final int length, initialIndex;
  final Widget child;
  const ModuleTabs({super.key, required this.length, this.initialIndex = 0, required this.child});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
        length: length,
        initialIndex: initialIndex,
        child: Builder(builder: (context) {
          final tabs = DefaultTabController.of(context);
          void shift(int amount) => tabs.animateTo((tabs.index + amount) % tabs.length);
          return CallbackShortcuts(bindings: {
            const SingleActivator(LogicalKeyboardKey.pageDown, alt: true): () => shift(1),
            const SingleActivator(LogicalKeyboardKey.pageUp, alt: true): () => shift(-1),
          }, child: Focus(autofocus: true, skipTraversal: true, child: child));
        }));
  }
}

/// Let related fields share a row only if every label has room.
class FieldGroup extends StatelessWidget {
  final List<Widget> fields;
  final double minFieldWidth;
  const FieldGroup({super.key, required this.fields, this.minFieldWidth = 145});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final fit = constraints.maxWidth >= fields.length * MediaQuery.textScalerOf(context).scale(minFieldWidth);
        return Wrap(spacing: 10, runSpacing: 12, children: [
          for (final field in fields)
            SizedBox(
                width: fit ? (constraints.maxWidth - (fields.length - 1) * 10) / fields.length : constraints.maxWidth,
                child: field),
        ]);
      });
}
