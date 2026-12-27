library omega_design_system;

import 'package:flutter/material.dart';

/// Core color and typography tokens for Omega School ERP.
/// Designed for readability, high-contrast options, and multi-script legibility.
class OmegaTheme {
  static const Color primaryNavy = Color(0xFF0F3D5E);
  static const Color secondaryTeal = Color(0xFF0D7377);
  static const Color accentAmber = Color(0xFFD97706);
  static const Color dangerRed = Color(0xFFB42318);
  static const Color successGreen = Color(0xFF067647);
  static const Color surfaceTint = Color(0xFFF4F7FA);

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
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceTint,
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
        fillColor: Colors.white,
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
            Text(
              label,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12),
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

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.school, color: OmegaTheme.primaryNavy),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                schoolName,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFE6F0F8),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                academicYear,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: OmegaTheme.primaryNavy),
              ),
            ),
          ],
        ),
        actions: actions,
        bottom: syncBanner == null
            ? null
            : PreferredSize(preferredSize: const Size.fromHeight(40), child: syncBanner!),
      ),
      body: isDesktop
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  extended: width >= 1220,
                  backgroundColor: Colors.white,
                  destinations: navItems
                      .map((n) => NavigationRailDestination(icon: Icon(n.icon), label: Text(n.label)))
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      drawer: (!isDesktop && navItems.length > 5)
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
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: OmegaTheme.primaryNavy),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            academicYear,
                            style: const TextStyle(fontSize: 12, color: OmegaTheme.primaryNavy),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: navItems.length,
                        itemBuilder: (ctx, i) {
                          final item = navItems[i];
                          return ListTile(
                            leading: Icon(item.icon, color: i == selectedIndex ? OmegaTheme.primaryNavy : null),
                            title: Text(item.label, style: TextStyle(fontWeight: i == selectedIndex ? FontWeight.w700 : FontWeight.w400)),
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
          : NavigationBar(
              selectedIndex: selectedIndex.clamp(0, (navItems.length > 5 ? 4 : navItems.length - 1)),
              onDestinationSelected: onDestinationSelected,
              destinations: navItems
                  .take(5)
                  .map((n) => NavigationDestination(icon: Icon(n.icon), label: n.label))
                  .toList(),
            ),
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
