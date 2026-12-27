import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_design_system/omega_design_system.dart';

void main() {
  test('formatInr applies Indian lakh/crore grouping accurately', () {
    expect(formatInr(0), '₹0.00');
    expect(formatInr(999.5), '₹999.50');
    expect(formatInr(1234.56), '₹1,234.56');
    expect(formatInr(123456.78), '₹1,23,456.78');
    expect(formatInr(12345678.9), '₹1,23,45,678.90');
    expect(formatInr(-2500), '-₹2,500.00');
  });

  testWidgets('StatusIndicatorBadge exposes accessible semantics and text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatusIndicatorBadge(
            level: OmegaHealthLevel.normal,
            label: 'Backup Verified',
          ),
        ),
      ),
    );
    expect(find.text('Backup Verified'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('OfflineSyncBanner renders pending count when offline', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OfflineSyncBanner(isOffline: true, pendingCommands: 3),
        ),
      ),
    );
    expect(find.textContaining('3 pending'), findsOneWidget);
  });

  testWidgets('OmegaShellScaffold provides mobile Drawer when navItems exceed 5', (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int tapped = -1;
    final items = const [
      OmegaNavItem(label: 'Portal', icon: Icons.family_restroom, route: '/parent'),
      OmegaNavItem(label: 'Attendance', icon: Icons.fact_check, route: '/attendance'),
      OmegaNavItem(label: 'Fees', icon: Icons.payments, route: '/fees'),
      OmegaNavItem(label: 'Exams', icon: Icons.assignment, route: '/exams'),
      OmegaNavItem(label: 'Homework', icon: Icons.book, route: '/lms'),
      OmegaNavItem(label: 'Timetable', icon: Icons.schedule, route: '/timetable'),
      OmegaNavItem(label: 'Notices', icon: Icons.campaign, route: '/notices'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: OmegaShellScaffold(
          schoolName: 'Test School',
          academicYear: '2026-27',
          navItems: items,
          selectedIndex: 0,
          onDestinationSelected: (i) => tapped = i,
          body: const Center(child: Text('Body')),
        ),
      ),
    );

    final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffoldState.openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('Timetable'), findsOneWidget);
    expect(find.text('Notices'), findsOneWidget);

    await tester.tap(find.text('Notices'));
    await tester.pumpAndSettle();
    expect(tapped, 6);
  });
}
