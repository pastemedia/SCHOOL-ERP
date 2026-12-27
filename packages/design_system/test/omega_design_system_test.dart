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
}
