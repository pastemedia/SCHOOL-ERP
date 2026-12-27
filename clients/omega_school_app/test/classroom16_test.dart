import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/smartboards.dart';

void main() {
  test('Sync refuses divergent copies and transfers single-sided changes', () {
    expect(compareBoard(2, 'b', 'a', 1, 'a'), SyncAction.conflict);
    expect(compareBoard(1, 'b', 'a', 1, 'a'), SyncAction.pull);
    expect(compareBoard(2, 'b', 'a', 1, 'b'), SyncAction.push);
    expect(compareBoard(2, 'b', 'b', null, null), SyncAction.same);
    expect(compareBoard(1, 'b', 'a', null, null), SyncAction.conflict);
  });
  testWidgets('Slide order, wipe animation and keyboard and touch navigation',
      (tester) async {
    final zip = Archive();
    zip.addFile(ArchiveFile.string('ppt/presentation.xml',
        '<presentation xmlns:r="rel"><sldId id="12" r:id="r2"/><sldId id="13" r:id="r1"/></presentation>'));
    zip.addFile(ArchiveFile.string('ppt/_rels/presentation.xml.rels',
        '<Relationships><Relationship Id="r1" Target="slides/slide1.xml"/><Relationship Id="r2" Target="slides/slide2.xml"/></Relationships>'));
    for (final i in [1, 2]) {
      zip.addFile(ArchiveFile.string('ppt/slides/slide$i.xml',
          '<sld><sp><cNvPr id="4"/><p><t>Lesson $i</t></p></sp><timing><animEffect filter="wipe"><cTn dur="700"/><spTgt spid="4"/></animEffect></timing></sld>'));
    }
    final slides =
        readPresentation(Uint8List.fromList(ZipEncoder().encode(zip)));
    expect(slides.first['cues'].single['type'], 'wipe');
    await tester.pumpWidget(MaterialApp(home: ClassroomDeck(slides)));
    expect(find.text('Lesson 2'), findsOneWidget);
    expect(
        tester
            .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
            .opacity,
        0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
            .opacity,
        1);
    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Lesson 1'), findsOneWidget);
  });
}
