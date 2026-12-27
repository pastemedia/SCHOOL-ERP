library omega_design_system;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

part 'module_widgets.dart';

/// Core color and typography tokens for Omega School ERP.
/// Designed for readability, high-contrast options, and multi-script legibility.
class OmegaTheme {
  static const Color primaryNavy = Color(0xFF19365B);
  static const Color secondaryTeal = Color(0xFF006F65);
  static const Color accentAmber = Color(0xFF995000);
  static const Color dangerRed = Color(0xFFB42318);
  static const Color successGreen = Color(0xFF067647);
  static const Color surfaceTint = Color(0xFFF2F5FA);

  static const _scripts = ['NotoSansBengali', 'NotoSansDevanagari', 'NotoSansMeeteiMayek'];

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primaryNavy,
      primary: primaryNavy,
      secondary: secondaryTeal,
      error: dangerRed,
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      fontFamilyFallback: _scripts,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceTint,
      focusColor: const Color(0x332D71E5),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(color: const Color(0xFFD1F4EB), borderRadius: BorderRadius.circular(12)),
        labelColor: secondaryTeal,
        unselectedLabelColor: const Color(0xFF475569),
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: Color(0xFFB7C7D6)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: Color(0xFFD1F4EB),
        elevation: 0,
      ),
      navigationRailTheme: const NavigationRailThemeData(
        indicatorColor: Color(0xFFD1F4EB),
        selectedIconTheme: IconThemeData(color: secondaryTeal),
        selectedLabelTextStyle: TextStyle(
            fontFamily: 'Roboto', fontFamilyFallback: _scripts, color: primaryNavy, fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: primaryNavy,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFBECDDC)),
        ),
        floatingLabelStyle: const TextStyle(color: secondaryTeal, fontWeight: FontWeight.w600),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: secondaryTeal, width: 2),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
      ),
    );
  }

  static ThemeData highContrast() {
    final scheme = const ColorScheme.highContrastLight().copyWith(
      primary: const Color(0xFF002244),
      secondary: const Color(0xFF004D40),
      error: const Color(0xFF8B0000),
    );
    return ThemeData(
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      fontFamilyFallback: _scripts,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.white,
    );
  }
}

/// Formats numeric currency values using Indian lakh/crore grouping (e.g. ₹1,23,456.78).
String formatInr(num amount, {bool includeSymbol = true}) {
  final negative = amount < 0;
  final fixed = amount.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final decPart = parts[1];

  String grouped;
  if (intPart.length <= 3) {
    grouped = intPart;
  } else {
    final last3 = intPart.substring(intPart.length - 3);
    var rest = intPart.substring(0, intPart.length - 3);
    final chunks = <String>[];
    while (rest.length > 2) {
      chunks.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) chunks.insert(0, rest);
    grouped = '${chunks.join(',')},$last3';
  }

  final sign = negative ? '-' : '';
  final symbol = includeSymbol ? '₹' : '';
  return '$sign$symbol$grouped.$decPart';
}

class InrMoneyText extends StatelessWidget {
  final num amount;
  final TextStyle? style;
  const InrMoneyText({super.key, required this.amount, this.style});

  @override
  Widget build(BuildContext context) {
    return Text(
      formatInr(amount),
      style: (style ?? Theme.of(context).textTheme.bodyMedium)?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

enum OmegaHealthLevel { normal, degraded, failed, maintenance }

/// Accessible status indicator displaying icon + label + color (never color alone).
class StatusIndicatorBadge extends StatelessWidget {
  final OmegaHealthLevel level;
  final String label;

  const StatusIndicatorBadge({
    super.key,
    required this.level,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (level) {
      OmegaHealthLevel.normal => (const Color(0xFFECFDF3), OmegaTheme.successGreen, Icons.check_circle_outline),
      OmegaHealthLevel.degraded => (const Color(0xFFFFFBEB), OmegaTheme.accentAmber, Icons.warning_amber_rounded),
      OmegaHealthLevel.failed => (const Color(0xFFFEF3F2), OmegaTheme.dangerRed, Icons.error_outline),
      OmegaHealthLevel.maintenance => (const Color(0xFFEFF6FF), OmegaTheme.primaryNavy, Icons.build_circle_outlined),
    };

    return Semantics(
      label: 'Status: $label',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: fg.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }
}

class OfflineSyncBanner extends StatelessWidget {
  final bool isOffline;
  final int pendingCommands;
  final String? lastSyncLabel;
  final VoidCallback? onSyncPressed;

  const OfflineSyncBanner({
    super.key,
    required this.isOffline,
    required this.pendingCommands,
    this.lastSyncLabel,
    this.onSyncPressed,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOffline && pendingCommands == 0) return const SizedBox.shrink();
    final bg = isOffline ? const Color(0xFFFEF3F2) : const Color(0xFFFFFBEB);
    final fg = isOffline ? OmegaTheme.dangerRed : OmegaTheme.accentAmber;
    final text = isOffline
        ? 'Offline mode — drafts saved locally ($pendingCommands pending)'
        : '$pendingCommands local change(s) pending server confirmation';

    return Material(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(isOffline ? Icons.cloud_off : Icons.sync, color: fg, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                lastSyncLabel == null ? text : '$text • Last sync: $lastSyncLabel',
                style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            if (!isOffline && onSyncPressed != null)
              TextButton.icon(
                onPressed: onSyncPressed,
                icon: Icon(Icons.sync, size: 16, color: fg),
                label: Text('Sync now', style: TextStyle(color: fg)),
              ),
          ],
        ),
      ),
    );
  }
}

class OmegaNavItem {
  final String label;
  final IconData icon;
  final String route;

  const OmegaNavItem({required this.label, required this.icon, required this.route});
}

/// Responsive adaptive shell: left navigation rail on desktop (>=960px), bottom bar on mobile.
class OmegaShellScaffold extends StatelessWidget {
  final String schoolName;
  final String academicYear;
  final List<OmegaNavItem> navItems;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final Widget? syncBanner;
  final List<Widget>? actions;

  const OmegaShellScaffold({
    super.key,
    required this.schoolName,
    required this.academicYear,
    required this.navItems,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.body,
    this.syncBanner,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;

    final overflow = navItems.length > 4;
    final current = navItems[selectedIndex];
    final showSchool = isDesktop || current.route == '/dashboard';
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: isDesktop ? 22 : 8,
        toolbarHeight: 68,
        title: Row(
          children: [
            if (isDesktop) ...[
              const CircleAvatar(
                  backgroundColor: OmegaTheme.primaryNavy, child: Icon(Icons.school_rounded, color: Colors.white)),
              const SizedBox(width: 12),
            ],
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(showSchool ? schoolName : current.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: isDesktop ? 17 : 15)),
                Text(showSchool ? academicYear : '$schoolName · $academicYear',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ],
            )),
          ],
        ),
        actions: !isDesktop ? actions?.take(1).toList() : actions,
      ),
      body: SafeArea(
          top: false,
          child: Column(children: [
            if (syncBanner != null) syncBanner!,
            Expanded(
                child: isDesktop
                    ? Row(
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) => SingleChildScrollView(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                                child: IntrinsicHeight(
                                  child: NavigationRail(
                                    selectedIndex: selectedIndex,
                                    onDestinationSelected: onDestinationSelected,
                                    extended: width >= 1120 && MediaQuery.textScalerOf(context).scale(14) < 19,
                                    backgroundColor: Colors.white,
                                    destinations: navItems
                                        .map((n) => NavigationRailDestination(icon: Icon(n.icon), label: Text(n.label)))
                                        .toList(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: body),
                        ],
                      )
                    : body),
          ])),
      drawer: !isDesktop
          ? Drawer(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      color: const Color(0xFFE6F0F8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            schoolName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 16, color: OmegaTheme.primaryNavy),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            academicYear,
                            style: const TextStyle(fontSize: 12, color: OmegaTheme.primaryNavy),
                          ),
                        ],
                      ),
                    ),
                    if (actions != null)
                      Wrap(alignment: WrapAlignment.spaceEvenly, children: actions!.skip(1).toList()),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        itemCount: navItems.length,
                        itemBuilder: (ctx, i) {
                          final item = navItems[i];
                          return ListTile(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            selectedTileColor: const Color(0xFFD1F4EB),
                            leading: Icon(item.icon, color: i == selectedIndex ? OmegaTheme.primaryNavy : null),
                            title: Text(item.label,
                                style: TextStyle(fontWeight: i == selectedIndex ? FontWeight.w700 : FontWeight.w400)),
                            selected: i == selectedIndex,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onDestinationSelected(i);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      bottomNavigationBar: isDesktop
          ? null
          : Builder(
              builder: (ctx) => NavigationBar(
                    selectedIndex: overflow && selectedIndex >= 3 ? 3 : selectedIndex,
                    onDestinationSelected: (i) {
                      if (overflow && i == 3) {
                        Scaffold.of(ctx).openDrawer();
                      } else {
                        onDestinationSelected(i);
                      }
                    },
                    labelBehavior: width < 480
                        ? NavigationDestinationLabelBehavior.onlyShowSelected
                        : NavigationDestinationLabelBehavior.alwaysShow,
                    destinations: [
                      for (final item in navItems.take(overflow ? 3 : 4))
                        NavigationDestination(icon: Icon(item.icon), label: item.label),
                      if (overflow)
                        NavigationDestination(
                            icon: const Icon(Icons.apps_rounded),
                            label: MaterialLocalizations.of(context).moreButtonTooltip),
                    ],
                  )),
    );
  }
}

Future<bool> confirmDestructiveDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: OmegaTheme.dangerRed),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

enum OmegaFeedbackKind {
  success,
  info,
  warning,
  error;

  static OmegaFeedbackKind fromMessage(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('failed') ||
        lower.contains('error') ||
        lower.contains('blocked') ||
        lower.contains('invalid') ||
        lower.contains('cannot') ||
        lower.contains('exceeds') ||
        lower.contains('incorrect') ||
        lower.contains('more than')) {
      return OmegaFeedbackKind.error;
    }
    if (lower.contains('warning') ||
        lower.contains('locked') ||
        lower.contains('offline') ||
        lower.contains('missing') ||
        lower.contains('unmatched') ||
        lower.contains('conflict') ||
        lower.contains('restricted') ||
        lower.contains('required')) {
      return OmegaFeedbackKind.warning;
    }
    if (lower.contains('saved') ||
        lower.contains('posted') ||
        lower.contains('created') ||
        lower.contains('reconciled') ||
        lower.contains('complete') ||
        lower.contains('verified') ||
        lower.contains('issued') ||
        lower.contains('approved') ||
        lower.contains('published') ||
        lower.contains('exported') ||
        lower.contains('paired') ||
        lower.contains('ready') ||
        lower.contains('online')) {
      return OmegaFeedbackKind.success;
    }
    return OmegaFeedbackKind.info;
  }
}

/// Semantic, icon+color+text banner with optional dismiss button.
class OmegaFeedbackBanner extends StatelessWidget {
  final String message;
  final OmegaFeedbackKind? kind;
  final VoidCallback? onDismiss;

  const OmegaFeedbackBanner({
    super.key,
    required this.message,
    this.kind,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = kind ?? OmegaFeedbackKind.fromMessage(message);
    final (bg, fg, icon) = switch (resolved) {
      OmegaFeedbackKind.success => (const Color(0xFFECFDF3), OmegaTheme.successGreen, Icons.check_circle_outline),
      OmegaFeedbackKind.info => (const Color(0xFFEFF6FF), OmegaTheme.primaryNavy, Icons.info_outline),
      OmegaFeedbackKind.warning => (const Color(0xFFFFFBEB), OmegaTheme.accentAmber, Icons.warning_amber_rounded),
      OmegaFeedbackKind.error => (const Color(0xFFFEF3F2), OmegaTheme.dangerRed, Icons.error_outline),
    };

    return Semantics(
      liveRegion: resolved == OmegaFeedbackKind.error || resolved == OmegaFeedbackKind.warning,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: fg.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
            if (onDismiss != null) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: onDismiss,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 16, color: fg),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact plain-English guidance strip shown at the top of workflows.
class OmegaStepHint extends StatelessWidget {
  final String text;
  const OmegaStepHint({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline, size: 17, color: OmegaTheme.primaryNavy),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: Color(0xFF0C4A6E), height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Helpful empty-state card with an optional clear next action button.
class OmegaEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const OmegaEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: const Color(0xFFE6F0F8),
              child: Icon(icon, size: 28, color: OmegaTheme.primaryNavy),
            ),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add, size: 16),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Tactile card button for task-first dashboard navigation.
class OmegaQuickActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color? accentColor;

  const OmegaQuickActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? OmegaTheme.primaryNavy;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              ModuleThumbnail(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(fontSize: 13, color: Color(0xFF475569))),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18, color: Color(0xFF64748B)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm confirmation modal for high-stakes non-destructive actions (payments, publishing results).
Future<bool> confirmActionDialog(
  BuildContext context, {
  required String title,
  required String message,
  List<String> details = const [],
  String confirmLabel = 'Confirm',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: details
                      .map((d) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text('• $d', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ))
                      .toList(),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Translates raw technical API / network exceptions into calm, plain-English guidance.
String friendlyErrorMessage(Object error) {
  final raw = error.toString();
  final lower = raw.toLowerCase();

  if (lower.contains('socketexception') ||
      lower.contains('connectionerror') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable')) {
    return 'Cannot reach the school server. Check that Wi-Fi is connected to the school network and the office server PC is turned on.';
  }
  if (lower.contains('timeoutexception') || lower.contains('timed out') || lower.contains('connectiontimeout')) {
    return 'The school server took too long to respond. Please try again in a few seconds.';
  }
  if (lower.contains('invalidcredentials') ||
      lower.contains('unauthorized') ||
      lower.contains('(401') ||
      lower.contains('status 401')) {
    return 'Incorrect email or password, or your session expired. Check Caps Lock and sign in again.';
  }
  if (lower.contains('forbidden') || lower.contains('(403') || lower.contains('status 403')) {
    return 'Your account does not have permission for this action. Ask the Principal or School Admin for access.';
  }
  if (lower.contains('fiscalperiodlocked')) {
    return 'This accounting period is locked. Ask the Principal or Accountant to open a new fiscal period.';
  }
  if (lower.contains('sessionlocked')) {
    return 'This attendance register is locked. Only the Principal or School Admin can make an audited correction.';
  }
  if (lower.contains('notfound') || lower.contains('(404') || lower.contains('status 404')) {
    return 'That record could not be found. Tap Refresh to load the latest data.';
  }
  if (lower.contains('conflict') ||
      lower.contains('already exists') ||
      lower.contains('(409') ||
      lower.contains('status 409')) {
    return 'This record already exists or was already processed. Tap Refresh to see the latest status.';
  }
  if (lower.contains('(413') || lower.contains('payload too large')) {
    return 'The file is too large. Please upload a smaller file.';
  }
  if (lower.contains('(429') || lower.contains('too many requests')) {
    return 'Too many requests in a short time. Please wait a minute and try again.';
  }
  if (lower.contains('validationfailed') || lower.contains('(422') || lower.contains('status 422')) {
    final idx = raw.indexOf('): ');
    if (idx > 0 && idx + 3 < raw.length) {
      return raw.substring(idx + 3).trim();
    }
    return 'Please check the highlighted details and try again.';
  }
  if (lower.contains('(500') || lower.contains('internal server error') || lower.contains('status 500')) {
    return 'Something went wrong on the school server. Please try again or check Server Health.';
  }

  return raw
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .replaceFirst(RegExp(r'^OmegaApiException\([^)]*\):\s*'), '')
      .trim();
}

/// Layered miniature document shared by task cards and search results.
class ModuleThumbnail extends StatelessWidget {
  final IconData icon;
  final Color color;
  const ModuleThumbnail({super.key, required this.icon, this.color = OmegaTheme.secondaryTeal});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Stack(alignment: Alignment.center, children: [
        Transform.rotate(
            angle: -.22,
            child: Container(
              width: 33,
              height: 36,
              decoration: BoxDecoration(color: color.withValues(alpha: .32), borderRadius: BorderRadius.circular(7)),
            )),
        Transform.rotate(
            angle: .08,
            child: Container(
              width: 31,
              height: 35,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(7)),
              child: Icon(icon, color: color, size: 23),
            )),
      ]),
    );
  }
}
