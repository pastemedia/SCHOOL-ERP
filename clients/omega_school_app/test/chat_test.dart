import 'package:omega_api_client/omega_api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/chat/chat_screen.dart';
import 'package:omega_school_app/core/role_navigation.dart';
import 'package:omega_school_app/localization/app_localizations.dart';

void main() {
  testWidgets('An open group receives a reply and closes when membership ends',
      (t) async {
    final api = _ChatApi();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ChatScreen(api: api, demo: false, parent: true))));
    await t.pumpAndSettle();
    await t.tap(find.text('Grade 4'));
    await t.pumpAndSettle();
    expect(find.text('New reply'), findsNothing);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(api.reads, greaterThanOrEqualTo(2));
    expect(find.text('New reply'), findsOneWidget);
    api.revoked = true;
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('New reply'), findsNothing);
    expect(find.text('Grade 4'), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });
  test('Chat is restricted to school employees and guardians', () {
    for (final role in [
      'Guardian',
      'Teacher',
      'Cashier',
      'Principal',
      'SchoolAdmin',
      'Accountant',
      'Librarian',
      'AdmissionClerk',
      'TransportClerk',
      'Student',
      'Auditor',
      'TechnicalSupport'
    ]) {
      final items =
          buildRoleNavItems([role], const AppLocalizations(Locale('en')));
      expect(items.where((x) => x.route == '/chat').length,
          ['Student', 'Auditor', 'TechnicalSupport'].contains(role) ? 0 : 1,
          reason: role);
    }
  });
  for (final parent in [true, false]) {
    testWidgets(
        parent
            ? 'Parent on phone can reply only in class'
            : 'Staff on desktop can send with keyboard and switch rooms',
        (t) async {
      t.view.physicalSize =
          parent ? const Size(375, 700) : const Size(1100, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ChatScreen(api: null, demo: true, parent: parent))));
      expect(find.text('All staff'), parent ? findsNothing : findsOneWidget);
      expect(find.text('Direct'), parent ? findsNothing : findsOneWidget);
      await t.tap(find.textContaining('Grade 6').first);
      await t.pumpAndSettle();
      expect(find.textContaining('Visible to parents'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'Friday meeting');
      if (parent) {
        await t.tap(find.byTooltip('Send'));
      } else {
        await t.testTextInput.receiveAction(TextInputAction.send);
      }
      await t.pumpAndSettle();
      expect(find.text('Friday meeting'), findsOneWidget);
      if (parent) {
        await t.tap(find.byType(BackButton));
      } else {
        await t.tap(find.text('All staff'));
      }
      await t.pumpAndSettle();
      expect(find.text('Friday meeting'), findsNothing);
      await t.tap(find.textContaining('Grade 6').first);
      await t.pumpAndSettle();
      expect(find.text('Friday meeting'), findsOneWidget);
    });
  }
}

class _ChatApi extends Fake implements OmegaApiClient {
  bool revoked = false;
  int reads = 0;
  @override
  Future<bool> waitForChat(String room, String? latest) async {
    await Future<void>.delayed(const Duration(seconds: 2));
    return true;
  }

  @override
  Future<void> chatAction(String room, String action,
      {Map<String, dynamic>? data, bool? remove}) async {}
  @override
  Future<List<Map<String, dynamic>>> chatRooms() async => revoked
      ? []
      : [
          {'name': 'Grade 4', 'key': 'class-a', 'kind': 'Class'}
        ];
  @override
  Future<List<Map<String, dynamic>>> messages(String room,
      {String? before, String? latest}) async {
    if (revoked)
      throw const OmegaApiException(
          statusCode: 403, code: 'FORBIDDEN', message: 'Revoked');
    if (reads++ == 0) return [];
    return [
      {
        'id': 'one',
        'senderName': 'Teacher',
        'body': 'New reply',
        'mine': false,
        'createdAtUtc': '2026-01-01T00:00:00Z'
      }
    ];
  }
}
