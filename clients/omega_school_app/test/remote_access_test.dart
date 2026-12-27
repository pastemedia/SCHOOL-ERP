import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/server_manager/remote_access_wizard.dart';

void main() {
  test('Only school subdomains may be used for remote access', () {
    expect(schoolHostname(' https://ERP.School.org/ '), 'erp.school.org');
    for (final value in ['127.0.0.1', 'localhost', 'evil@erp.school.org',
      'erp.school.org:54800', 'try.trycloudflare.com', 'erp.school.org/path',
      'http://erp.school.org', 'a..org', 'a.b.local']) {
      expect(schoolHostname(value), isNull);
    }
  });

  testWidgets('Setup requires connector and route confirmation on a phone', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: RemoteAccessWizard(
      issue: (_) async => throw StateError('No pairing expected'),
      verified: (_) => fail('Unverified hostname'),
    )));
    await t.enterText(find.byType(TextField), 'erp.school.org');
    Future<void> press(String label) async {
      final target = find.text(label);
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }
    await press('Continue');
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await press('Cloudflare shows a healthy connector on the school server');
    await press('Continue');
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await press('I have saved the route and verified origin TLS settings');
    await press('Continue');
    expect(find.text('Verify and pair'), findsWidgets);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });
}
