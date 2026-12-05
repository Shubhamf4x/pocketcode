import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketcode/services/pdf_text_extractor.dart';

List<int> _pdf(List<int> streamData, {required bool flate}) {
  final header = latin1.encode('%PDF-1.4\n');
  final filter = flate ? '/Filter /FlateDecode ' : '';
  final prefix = latin1.encode(
      '1 0 obj\n<< /Length ${streamData.length} $filter>>\nstream\n');
  final suffix = latin1.encode('\nendstream\nendobj\n%%EOF');
  return <int>[...header, ...prefix, ...streamData, ...suffix];
}

void main() {
  group('PdfTextExtractor', () {
    test('reads text from an uncompressed content stream', () {
      const content = 'BT /F1 12 Tf 72 720 Td (Hello from pocketcode.) Tj 0 -24 Td (Second line here.) Tj ET';
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(latin1.encode(content), flate: false)));
      expect(text, isNotNull);
      expect(text, contains('Hello from pocketcode.'));
      expect(text, contains('Second line here.'));
    });

    test('reads text from FlateDecode-compressed content streams', () {
      const content = 'BT\n/F1 12 Tf\n72 700 Td\n(Compressed hello.) Tj\n0 -20 Td\n(Second compressed line.) Tj\nET';
      final compressed = Uint8List.fromList(zlib.encode(Uint8List.fromList(latin1.encode(content))));
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(compressed, flate: true)));
      expect(text, isNotNull);
      expect(text, contains('Compressed hello.'));
      expect(text, contains('Second compressed line.'));
    });

    test('decodes escaped parentheses and octal escapes', () {
      const content = r'(Quote \(test\) and \050oct\051 appear inside the extracted document text) Tj';
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(latin1.encode(content), flate: false)));
      expect(text, isNotNull);
      expect(text, contains('Quote (test) and (oct)'));
    });

    test('kerning gaps inside TJ arrays become spaces', () {
      const content = 'BT [(Kerned) -500 (gap produces) -300 (real spaces) -200 (in extraction)] TJ ET';
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(latin1.encode(content), flate: false)));
      expect(text, isNotNull);
      expect(text, contains('Kerned gap produces real spaces in extraction'));
    });

    test('hex strings are decoded', () {
      const message = 'Hello world extracted from hex encoded pdf strings';
      final hex = latin1.encode(message).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      final content = 'BT <$hex> Tj ET';
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(latin1.encode(content), flate: false)));
      expect(text, isNotNull);
      expect(text, contains(message));
    });

    test('single and double quote operators start a new line', () {
      const content = """BT (First text on the first line.) Tj (Second line.) ' 0 0 (Third line.) " ET""";
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(latin1.encode(content), flate: false)));
      expect(text, contains('first line.\nSecond line.\nThird line.'));
    });

    test('rejects excessive decompressed output', () {
      final compressed = zlib.encode(Uint8List(13 * 1024 * 1024));
      expect(PdfTextExtractor.extract(Uint8List.fromList(_pdf(compressed, flate: true))), isNull);
    });

    test('returns null for binary streams like scanned images', () {
      final binary = <int>[for (var i = 0; i < 400; i++) (i * 89 + 7) % 256];
      final text = PdfTextExtractor.extract(Uint8List.fromList(_pdf(binary, flate: false)));
      expect(text, isNull);
    });

    test('returns null for non-PDF bytes', () {
      final notPdf = utf8.encode('a plain text document that is long enough to exceed the small minimum length of forty characters easily');
      expect(PdfTextExtractor.extract(Uint8List.fromList(notPdf)), isNull);
    });

    test('returns null for truncated files', () {
      expect(PdfTextExtractor.extract(Uint8List.fromList(latin1.encode('%PDF-1.4\n'))), isNull);
    });
  });
}
