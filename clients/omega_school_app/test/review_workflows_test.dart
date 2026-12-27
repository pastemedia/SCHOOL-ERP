import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_school_app/core/state/app_state.dart';
import 'package:omega_school_app/core/storage/local_cache.dart';
import 'package:omega_school_app/core/storage/secure_vault.dart';
import 'package:omega_school_app/features/exams/exams_screen.dart';
import 'package:omega_school_app/features/notices/notices_screen.dart';

typedef Row = Map<String, dynamic>;

class _Session extends AppSessionNotifier {
  _Session(OmegaApiClient api, String role)
      : super(
            cache: LocalOfflineCache(),
            vault: SecureVault(useMemoryOnly: true)) {
    client = api;
    state = AppSessionState(
        isDemoMode: false, isAuthenticated: true, roles: [role]);
  }
}

class _School extends OmegaApiClient {
  _School() : super(baseUrl: 'https://school.invalid');
  bool fail = true;
  bool published = false;
  int missing = 1;
  @override
  Future<List<NoticeDto>> getNotices() async {
    if (fail) throw StateError('unreachable');
    return [
      const NoticeDto(
          id: 'a',
          title: 'Reminder',
          body: 'Meeting',
          priority: 'Normal',
          publishedAtUtc: '2026-04-01')
    ];
  }

  @override
  Future<void> acknowledgeNotice(String id) async {
    if (fail) throw StateError('unreachable');
  }

  @override
  Future<List<Row>> getExams() async => [
        {'id': 'e', 'name': 'Spring', 'status': 'Draft', 'subjects': <Row>[]}
      ];
  @override
  Future<List<Row>> getSections(
          {String? academicYearId, bool? assignedOnly}) async =>
      [];
  @override
  Future<List<Row>> getAcademicYears() async => [];
  @override
  Future<List<Row>> getGradeLevels() async => [];
  @override
  Future<List<Row>> getSubjects() async => [];
  @override
  Future<List<Row>> getGradingSchemes() async => [];
  @override
  Future<List<Row>> getQuestionPapers(
          {String? examId, String? gradeLevelId, String? subjectId}) async =>
      [];
  @override
  Future<Row> reviewResults(String examId) async => {
        'name': 'Spring',
        'subjects': 2,
        'marked': 4,
        'missing': missing,
        'incomplete': 0,
        'revision': 0,
        'marksVersion': 7
      };
  @override
  Future<Row> publishResults(String examId,
      {String? correctionReason,
      int? expectedRevision,
      int? expectedMarksVersion}) async {
    published =
        expectedRevision == 0 && expectedMarksVersion == 7 && examId == 'e';
    return {
      'revisionNumber': 1,
      'publishedRevisionIds': ['r']
    };
  }
}

void main() {
  Future<_School> open(WidgetTester tester, Widget screen, String role) async {
    final api = _School();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(overrides: [
      appSessionProvider.overrideWith((ref) => _Session(api, role))
    ], child: MaterialApp(home: Scaffold(body: screen))));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('Notice failure does not imply an empty or acknowledged inbox',
      (tester) async {
    final api = await open(tester, const NoticesScreen(), 'Guardian');
    expect(find.text('Notices unavailable'), findsOneWidget);
    expect(find.text('All notices acknowledged.'), findsNothing);
    api.fail = false;
    await tester.tap(find.byTooltip('Refresh notices'));
    await tester.pumpAndSettle();
    api.fail = true;
    await tester.tap(find.text('Acknowledge'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not confirmed'), findsOneWidget);
    expect(find.text('Acknowledged'), findsNothing);
    api.fail = false;
    await tester.tap(find.text('Acknowledge'));
    await tester.pumpAndSettle();
    expect(find.text('Acknowledged'), findsOneWidget);
  });
  testWidgets(
      'Exam release requires complete review and sends both version checks',
      (tester) async {
    final api = await open(tester, const ExamsScreen(), 'Principal');
    await tester.tap(find.text('Review results'));
    await tester.pumpAndSettle();
    expect(find.text('Publish Results'), findsNothing);
    expect(
        find.textContaining('1 active students without marks'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    api.missing = 0;
    await tester.tap(find.text('Review results'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish Results'));
    await tester.pumpAndSettle();
    expect(api.published, isTrue);
  });
  testWidgets('Auditor cannot edit or release marks', (tester) async {
    await open(tester, const ExamsScreen(), 'Auditor');
    expect(find.text('Review results'), findsNothing);
    expect(find.text('Save Draft'), findsNothing);
  });
}
