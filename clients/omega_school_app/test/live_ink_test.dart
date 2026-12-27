import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_api_client/omega_api_client.dart';
import 'package:omega_school_app/features/smartboards/smartboards.dart';

typedef Json = Map<String, dynamic>;

class _LiveApi extends OmegaApiClient {
  _LiveApi() : super(baseUrl: 'https://school.invalid');
  bool enabled = false;
  final lines = <Json>[];
  @override
  Future<List<Json>> boardList(String path) async => [
        {
          'id': 'poll',
          'sectionId': 'section',
          'choices': ['A', 'B'],
          'counts': [0, 0],
          'hands': [],
          'question': 'Draw a triangle'
        }
      ];
  @override
  Future<Json> boardRequest(String path,
      {String method = 'GET', Json? body}) async {
    if (method == 'PATCH') {
      if (body!['action'] == 'open') enabled = true;
      if (body['action'] == 'draw')
        lines.add({'teacher': true, 'points': body['points']});
      return {};
    }
    final offset = int.parse(Uri.parse(path).queryParameters['after']!);
    return {
      'offset': offset,
      'generation': 0,
      'open': enabled,
      'lines': lines.skip(offset).toList()
    };
  }
}

void main() {
  testWidgets('Teacher unlocks shared drawing and sends normalized ink',
      (t) async {
    final api = _LiveApi();
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (ctx) => Scaffold(
                body: TextButton(
                    onPressed: () => showClassPolls(ctx, api, instructor: true),
                    child: const Text('Go'))))));
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Shared board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Shared board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Allow students'));
    await t.pumpAndSettle();
    expect(find.text('Lock board'), findsOneWidget);
    final g = await t.startGesture(t.getCenter(find.byType(AspectRatio).last));
    await g.moveBy(const Offset(40, 40));
    await t.pump(const Duration(seconds: 1));
    await g.moveBy(const Offset(50, 30));
    await g.up();
    await t.pumpAndSettle();
    expect(api.lines, hasLength(1));
    expect(api.lines.single['points'], everyElement(inInclusiveRange(0, 1)));
    expect(find.textContaining('1/400'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
  });
}
