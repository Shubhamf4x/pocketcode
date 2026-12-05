import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class ImageCompressor {
  ImageCompressor._();

  static const _maxEdge = 1568;

  static const _targetBytes = 700 * 1024;

  static const _qualities = <int>[85, 70, 55, 40, 30];

  static const _maxConcurrent = 3;

  static final _queue = Queue<_CompressionJob>();
  static int _active = 0;

  static const _jpegMagic = [0xFF, 0xD8];

  static Future<List<int>?> compressForChat(File file) {
    final job = _CompressionJob(file);
    _queue.add(job);
    _pump();
    return job.completer.future;
  }

  static void _pump() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _active++;
      job.run().whenComplete(() {
        _active--;
        _pump();
      });
    }
  }

  static bool looksLikeJpeg(List<int> bytes) {
    if (bytes.length < 2) return false;
    return bytes[0] == _jpegMagic[0] && bytes[1] == _jpegMagic[1];
  }

  static bool _looksLikeGif(Uint8List bytes) {
    if (bytes.length < 6) return false;
    return bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38;
  }
}

class _CompressionJob {
  _CompressionJob(this.file) : completer = Completer<List<int>?>();

  final File file;
  final Completer<List<int>?> completer;

  Future<void> run() async {
    try {
      Uint8List bytes;
      try {
        if (await file.length() <= ImageCompressor._targetBytes) {
          completer.complete(null);
          return;
        }
        bytes = await file.readAsBytes();
      } catch (_) {
        completer.complete(null);
        return;
      }
      if (bytes.isEmpty || ImageCompressor._looksLikeGif(bytes) || bytes.length <= ImageCompressor._targetBytes) {
        completer.complete(null);
        return;
      }
      completer.complete(await Isolate.run<List<int>?>(() => _compressSync(bytes)));
    } catch (error) {
      if (!completer.isCompleted) completer.completeError(error);
    }
  }
}

List<int>? _compressSync(Uint8List bytes) {
  try {
    final decoder = img.findDecoderForData(bytes);
    if (decoder == null) return null;
    final decoded = decoder.decode(bytes);
    if (decoded == null || decoded.numFrames > 1 || decoded.width == 0 || decoded.height == 0) return null;

    final flattened = img.Image(
      width: decoded.width,
      height: decoded.height,
      numChannels: 3,
    );
    img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flattened, decoded);
    var current = _fitToMaxEdge(flattened);
    List<int>? smallest;
    for (var round = 0; round < 4; round++) {
      for (final quality in ImageCompressor._qualities) {
        final encoded = img.encodeJpg(current, quality: quality);
        if (encoded.length <= ImageCompressor._targetBytes) return encoded;
        if (smallest == null || encoded.length < smallest.length) smallest = encoded;
      }
      final width = (current.width * 0.7).round().clamp(64, ImageCompressor._maxEdge);
      final height = (current.height * 0.7).round().clamp(64, ImageCompressor._maxEdge);
      if (width >= current.width) break;
      current = img.copyResize(
        current,
        width: width,
        height: height,
        interpolation: img.Interpolation.average,
      );
    }
    return smallest;
  } catch (_) {
    return null;
  }
}

img.Image _fitToMaxEdge(img.Image image) {
  final largest = image.width > image.height ? image.width : image.height;
  if (largest <= ImageCompressor._maxEdge) return image;
  final width = (image.width * ImageCompressor._maxEdge / largest).round();
  final height = (image.height * ImageCompressor._maxEdge / largest).round();
  return img.copyResize(
    image,
    width: width,
    height: height,
    interpolation: img.Interpolation.average,
  );
}
