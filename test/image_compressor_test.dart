import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pocketcode/services/image_compressor.dart';

Future<File> _writeNoisyPng(Directory directory, int width, int height) async {
  final image = img.Image(width: width, height: height);
  final random = Random(7);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixel(x, y, img.ColorRgb8(random.nextInt(256), random.nextInt(256), random.nextInt(256)));
    }
  }
  final file = File('${directory.path}${Platform.pathSeparator}source.png');
  await file.writeAsBytes(img.encodePng(image), flush: true);
  return file;
}

const _budgetLimit = 1024 * 1024 + 200 * 1024;

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('pocketcode_img_');
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  group('ImageCompressor', () {
    test('large photos are downscaled and re-encoded well below the budget', () async {
      final source = await _writeNoisyPng(directory, 3200, 2400);
      expect(source.lengthSync(), greaterThan(_budgetLimit));

      final result = await ImageCompressor.sanitize(source.readAsBytesSync());
      expect(result, isNotNull);
      expect(ImageCompressor.looksLikeJpeg(result), isTrue);
      expect(result.length, lessThan(source.lengthSync()));
      expect(result.length, lessThan(_budgetLimit), reason: 'base64 (~1.6 MB request share) must fit a 4 MB request');

      final decoded = img.decodeImage(Uint8List.fromList(result));
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(1568));
      expect(decoded.height, lessThanOrEqualTo(1568));
    });

    test('small images are re-encoded', () async {
      final path = '${directory.path}${Platform.pathSeparator}tiny.png';
      final tiny = File(path);
      await tiny.writeAsBytes(img.encodePng(img.Image(width: 40, height: 40)), flush: true);
      expect(await ImageCompressor.sanitize(tiny.readAsBytesSync()), isNotEmpty);
    });

    test('undecodable files fail closed', () async {
      final path = '${directory.path}${Platform.pathSeparator}photo.heic';
      final fake = File(path);
      final bytes = <int>[
        0x00,
        0x00,
        0x00,
        0x18,
        0x66,
        0x74,
        0x79,
        0x70,
        0x68,
        0x65,
        0x69,
        0x63,
        ...List.filled(800 * 1024, 0x41)
      ];
      await fake.writeAsBytes(bytes, flush: true);
      await expectLater(ImageCompressor.sanitize(fake.readAsBytesSync()), throwsA(anything));
    });

    test('a parallel batch all complete through the concurrency queue', () async {
      final source = await _writeNoisyPng(directory, 1600, 1200);
      final results = await Future.wait([
        for (var i = 0; i < 5; i++) ImageCompressor.sanitize(source.readAsBytesSync()),
      ]);
      for (final result in results) {
        expect(result, isNotNull);
        expect(ImageCompressor.looksLikeJpeg(result), isTrue);
        expect(result.length, lessThan(source.lengthSync()));
      }
    });
  });
}
