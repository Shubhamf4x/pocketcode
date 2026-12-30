import 'package:csv/csv.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

class ReplyFile {
  const ReplyFile(this.name, this.content);
  final String name;
  final String content;

  static String safeCsv(String text) {
    final rows = const CsvToListConverter(shouldParseNumbers: false, allowInvalid: false, eol: '\n')
        .convert(text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
    final formula = RegExp(r'^(?:[\t\n]|[\s\uFEFF]*[=+@\-＝＋－＠])');
    return const ListToCsvConverter(delimitAllFields: true).convert([
      for (final row in rows) [for (final cell in row) formula.hasMatch(cell.toString()) ? "'$cell" : cell]
    ]);
  }

  static const instruction = 'PocketCode can create downloadable files on the device. '
      'When the user asks for a file, provide its finished contents between two standalone lines: '
      '[[file:filename.ext]] and [[/file]]. Use one block per file. '
      'For PDF and DOCX provide the actual document text, with optional # headings and blank lines. '
      'For TXT, MD, CSV and JSON supply literal file contents. Do not wrap the block in a code fence. '
      'Complete every part of a multi-part request. When the user asks for a summary or answer '
      'and a file, write the substantive answer as normal chat text outside the file block, '
      'and put the complete requested document inside the block. A file announcement is not a summary. '
      'The app renders a Save button. Never claim to have created other binary formats.';
  static const formats = ['pdf', 'docx', 'txt', 'md', 'csv', 'json'];
  static final _block =
      RegExp(r'^\[\[file:([^\r\n\]]+)\]\][ \t]*\r?\n([\s\S]*?)\r?\n\[\[/file\]\][ \t]*\r?$', multiLine: true);

  static Iterable<({int start, int end, ReplyFile file})> find(String text) sync* {
    for (final match in _block.allMatches(text)) {
      final raw = match[1]!.trim().split(RegExp(r'[/\\]')).last;
      final clean = raw.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*\u202a-\u202e\u2066-\u2069]'), '_');
      final dot = clean.lastIndexOf('.');
      if (dot <= 0) continue;
      final ext = clean.substring(dot + 1).toLowerCase();
      if (!formats.contains(ext)) continue;
      final stem = String.fromCharCodes(clean.substring(0, dot).trim().runes.take(80));
      yield (start: match.start, end: match.end, file: ReplyFile('$stem.$ext', match[2]!));
    }
  }

  static String? combinedSummaryFormat(String prompt) {
    final clauses = prompt.toLowerCase().split(RegExp(r'\s*(?:\band\b|\balso\b|\bplus\b|[+;,.!?\n])\s*'));
    final summary = RegExp(r'\b(?:summary|summari[sz]e|recap|overview)\b');
    final format = RegExp(r'\b(pdf|docx|word document)\b');
    for (var i = 0; i < clauses.length; i++) {
      final clause = clauses[i];
      final match = format.firstMatch(clause);
      if (match == null || RegExp(r"\b(?:no|never|without|avoid|not|don't)\b").hasMatch(clause)) continue;
      final asksForFile =
          RegExp(r'\b(?:create|generate|make|save|export|produce|provide|give|send|attach|download|as|into)\b')
                  .hasMatch(clause) ||
              RegExp(r'^(?:(?:a|the) )?(?:pdf|docx|word document)(?: (?:too|please))?$').hasMatch(clause);
      if (asksForFile && clauses.indexed.any((part) => part.$1 != i && summary.hasMatch(part.$2))) {
        return match[1] == 'word document' ? 'docx' : match[1];
      }
    }
    return null;
  }

  static String chatText(String reply) => reply.replaceAll(_block, '').trim();

  static bool hasChatAnswer(String reply) {
    final outside = chatText(reply);
    return outside.split(RegExp(r'[\r\n]+')).any((line) {
      final text = line.trim();
      if (text.isEmpty) return false;
      return !RegExp(
        r"^(?:(?:sure|certainly|of course)[!.,: ]*)?(?:(?:here|below|attached|download|save)\b.*\b(?:pdf|docx|document|file)\b.*|(?:here you go|done|summary|short summary)[:.! ]*)$",
        caseSensitive: false,
      ).hasMatch(text);
    });
  }

  Future<Uint8List> encode({ByteData? font}) async {
    final ext = name.split('.').last.toLowerCase();
    if (ext == 'docx') return _word();
    if (ext == 'pdf') {
      final doc = pw.Document();
      final face = font == null ? pw.Font.helvetica() : pw.Font.ttf(font);
      doc.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          maxPages: 1000,
          build: (_) => [
                for (final line in const LineSplitter().convert(content))
                  if (line.isEmpty)
                    pw.SizedBox(height: 7)
                  else
                    pw.RichText(
                        overflow: pw.TextOverflow.span,
                        text: pw.TextSpan(
                            text: line.replaceFirst(_heading, ''),
                            style: pw.TextStyle(font: face, fontSize: _heading.hasMatch(line) ? 17 : 11))),
              ]));
      return doc.save();
    }
    if (!formats.contains(ext)) {
      throw FormatException('Unsupported file type: $ext');
    }
    if (ext == 'json') jsonDecode(content);
    return Uint8List.fromList(utf8.encode(content));
  }

  static final _heading = RegExp(r'^#{1,6}\s+');
  Uint8List _word() {
    final xml = XmlBuilder();
    xml.element('w:document', attributes: {'xmlns:w': 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'},
        nest: () {
      xml.element('w:body', nest: () {
        for (final line in const LineSplitter().convert(content)) {
          xml.element('w:p', nest: () {
            xml.element('w:r', nest: () {
              if (_heading.hasMatch(line)) {
                xml.element('w:rPr', nest: () {
                  xml.element('w:b');
                  xml.element('w:sz', attributes: {'w:val': '34'});
                });
              }
              final value =
                  line.replaceFirst(_heading, '').replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]'), '');
              xml.element('w:t', attributes: {'xml:space': 'preserve'}, nest: () => xml.text(value));
            });
          });
        }
      });
    });
    final package = Archive();
    void part(String path, String data) => package.addFile(ArchiveFile.string(path, data));
    part(
        '[Content_Types].xml',
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>');
    part(
        '_rels/.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>');
    part('word/document.xml', xml.buildDocument().toXmlString());
    return ZipEncoder().encodeBytes(package);
  }
}
