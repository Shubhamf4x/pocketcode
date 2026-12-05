import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketcode/services/reply_file.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('multiple complete files survive saved chat text, unsafe paths and CRLF',
      () {
    const reply =
        'Here you go:\r\n[[file:../Plan.DOCX]]\r\n# Plan\r\nLine 2\r\n[[/file]]\r\n[[file:data.csv]]\na,b\n[[/file]]\n[[file:partial.pdf]]\npartial';
    final files = ReplyFile.find(reply).map((part) => part.file).toList();
    expect(files.map((file) => file.name), ['Plan.docx', 'data.csv']);
    expect(files.first.content, '# Plan\r\nLine 2');
  });

  test(
      'DOCX contains a related Word document and preserves text and line breaks',
      () async {
    final bytes =
        await const ReplyFile('notes.docx', '# Title\n\nCafé <A> & B').encode();
    final zip = ZipDecoder().decodeBytes(bytes, verify: true);
    String read(String path) => utf8.decode(zip.findFile(path)!.content);
    expect(read('[Content_Types].xml'), contains('/word/document.xml'));
    expect(read('_rels/.rels'), contains('Target="word/document.xml"'));
    final doc = XmlDocument.parse(read('word/document.xml'));
    expect(doc.findAllElements('w:p').length, 3);
    expect(doc.findAllElements('w:t').last.innerText, 'Café <A> & B');
  });

  test('generates multipage PDF bytes with the bundled font', () async {
    final font = await rootBundle.load('assets/fonts/GoogleSans-Regular.ttf');
    final bytes = await ReplyFile(
            'long.pdf', List.generate(150, (i) => 'Section $i').join('\n'))
        .encode(font: font);
    final pdf = latin1.decode(bytes);
    expect(pdf, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, greaterThan(1));
  });

  test('text exports preserve content, invalid JSON surfaces a format error',
      () async {
    expect(utf8.decode(await const ReplyFile('notes.md', '# Hello').encode()),
        '# Hello');
    await expectLater(const ReplyFile('data.json', 'not json').encode(),
        throwsFormatException);
  });
}
