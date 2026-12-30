import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketcode/services/sse_parser.dart';
import 'package:pocketcode/services/reply_file.dart';
import 'package:pocketcode/utils/endpoint_utils.dart';

void main() {
  test('rejects remote cleartext even when legacy opt-in is true', () {
    for (final url in [
      'http://api.example.org',
      'http://localhost.example.org',
      'https://api.example.org/v1?key=foo',
      'https://api.example.org/#secret'
    ]) {
      expect(() => EndpointUtils.validate(url, allowInsecureHttp: true), throwsA(isA<EndpointException>()));
    }
  });
  test('strict event parsing surfaces per-event, aggregate and UTF8 errors', () async {
    for (final data in [
      utf8.encode('data:123456789\n\n'),
      utf8.encode('data:x\n\n' * 4),
      [255, 10]
    ]) {
      await expectLater(
          SseEventAccumulator.fromBytes(Stream.value(data), maxEventBytes: 10, maxBytes: 24).drain<void>(),
          throwsFormatException);
    }
  });
  test('safe CSV neutralizes formulas including quoted cells', () {
    final csv = ReplyFile.safeCsv('Name,Total\r\n"Smith, A","=SUM(2,3)"\r\nName, @test');
    expect(csv, contains("'=SUM(2,3)"));
    expect(csv, contains("' @test"));
    expect(csv, contains('Smith, A'));
  });
}
