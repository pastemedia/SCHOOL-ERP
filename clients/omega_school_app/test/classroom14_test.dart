import 'dart:typed_data';
import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omega_school_app/features/smartboards/smartboards.dart';
import 'package:omega_school_app/features/smartboards/mirror.dart';

void main() {
  test('EPUB uses spine order and excludes script elements', () {
    final a = Archive();
    a.addFile(ArchiveFile.string('META-INF/container.xml',
        '<container><rootfile full-path="OPS/book.opf"/></container>'));
    a.addFile(ArchiveFile.string('OPS/book.opf',
        '<package><manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="b" href="b.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>'));
    for (final i in ['a', 'b']) {
      a.addFile(ArchiveFile.string('OPS/$i.xhtml',
          '<html><body><script>ignored</script><p>$i</p></body></html>'));
    }
    expect(
        readChapters(Uint8List.fromList(ZipEncoder().encode(a))), ['b', 'a']);
  });
  test('PPTX imports slide text in numeric order and rejects DTDs', () {
    final archive = Archive();
    for (final i in [10, 2]) {
      archive.addFile(ArchiveFile.string('ppt/slides/slide$i.xml',
          '<root xmlns:a="urn:a"><a:p><a:r><a:t>Slide $i</a:t></a:r></a:p></root>'));
    }
    expect(readSlideText(Uint8List.fromList(ZipEncoder().encode(archive))),
        ['Slide 2', 'Slide 10']);
    archive.addFile(
        ArchiveFile.string('ppt/slides/slide3.xml', '<!DOCTYPE root><root/>'));
    expect(
        () => readSlideText(Uint8List.fromList(ZipEncoder().encode(archive))),
        throwsFormatException);
  });
  test('Opt-in revision mirrors preserve older copies and refuse invalid names',
      () async {
    final dir = await Directory.systemTemp.createTemp('classroom');
    addTearDown(() => dir.delete(recursive: true));
    await mirrorBoard(dir.path, 'abc', 1, jsonEncode({'title': 'First'}));
    await mirrorBoard(dir.path, 'abc', 2, 'Second');
    await expectLater(mirrorBoard(dir.path, 'abc', 1, 'conflict'),
        throwsA(isA<FileSystemException>()));
    await expectLater(
        mirrorBoard(dir.path, '../outside', 2, 'bad'), throwsFormatException);
    expect(await dir.list().length, 2);
    expect(await File('${dir.path}/Omega-abc-v1.json').readAsString(),
        contains('First'));
  });
}
