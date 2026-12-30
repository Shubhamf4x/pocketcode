import 'dart:ui' as ui;
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math';
import 'package:image/image.dart' as img;

class ImageCompressor {
  static Future<void> _tail = Future.value();
  static Future<Uint8List> sanitize(Uint8List source, {int edge = 1568}) {
    final result = _tail.then((_) => _resize(source, edge));
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<Uint8List> _resize(Uint8List source, int edge) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? frame;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width, h = descriptor.height;
      if (w * h > 64000000 || max(w, h) > 16384 || min(w, h) < 1) throw const FormatException('Unsupported dimensions');
      final scale = min(1.0, edge / max(w, h));
      codec = await descriptor.instantiateCodec(
          targetWidth: max(1, (w * scale).round()), targetHeight: max(1, (h * scale).round()));
      frame = (await codec.getNextFrame()).image;
      final raw = (await frame.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      final width = frame.width, height = frame.height;
      return await _encode(raw, width, height);
    } finally {
      frame?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<Uint8List> _encode(ByteData pixels, int width, int height) => Isolate.run(() {
        final bytes = pixels.buffer.asUint8List();
        final image = img.Image.fromBytes(width: width, height: height, bytes: pixels.buffer, numChannels: 4);
        for (int i = 3; i < bytes.length; i += 4) {
          if (bytes[i] != 255) return img.encodePng(image);
        }
        for (final q in [85, 70, 55]) {
          final jpg = img.encodeJpg(image, quality: q);
          if (jpg.length <= 700 * 1024) return jpg;
        }
        return img.encodeJpg(image, quality: 40);
      });
  static bool looksLikeJpeg(List<int> bytes) => bytes.length >= 2 && bytes[0] == 255 && bytes[1] == 216;
}
