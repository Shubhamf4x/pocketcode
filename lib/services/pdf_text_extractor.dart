import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class PdfTextExtractor {
  PdfTextExtractor._();

  static const _maxStreamBytes = 12 * 1024 * 1024;

  static const _maxContentChars = 4 * 1024 * 1024;

  static String? extract(Uint8List bytes) {
    if (bytes.length < 100) return null;
    if (!_looksLikePdf(bytes)) return null;
    final buffer = StringBuffer();
    try {
      for (final content in _contentStreams(bytes)) {
        final text = _textFromStream(content);
        if (text != null) {
          buffer
            ..write(text)
            ..write('\n');
        }
      }
    } on _PdfLimit {
      return null;
    }
    final result = _cleanUp(buffer.toString());
    if (result.length < 40) return null;
    return result;
  }

  static bool _looksLikePdf(Uint8List bytes) {
    final probe = bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes;
    final header = latin1.decode(probe);
    return header.contains('%PDF-');
  }

  static Iterable<String> _contentStreams(Uint8List bytes) sync* {
    final source = latin1.decode(bytes);
    var remaining = _maxStreamBytes;
    var index = source.indexOf('stream');
    while (index != -1) {
      final isEndMarker = index >= 3 && source.substring(index - 3, index) == 'end';
      var dataStart = index + 'stream'.length;
      if (dataStart < source.length && source[dataStart] == '\r') dataStart++;
      if (dataStart < source.length && source[dataStart] == '\n') dataStart++;
      final dataEnd = source.indexOf('endstream', dataStart);
      if (dataEnd == -1) break;
      if (!isEndMarker && dataEnd > dataStart) {
        var length = dataEnd - dataStart;
        if (length >= 2 && source.substring(dataEnd - 2, dataEnd) == '\r\n') {
          length -= 2;
        } else if (source[dataEnd - 1] == '\n' || source[dataEnd - 1] == '\r') {
          length -= 1;
        }
        if (length > 0 && length <= _maxStreamBytes) {
          final slice = bytes.sublist(dataStart, dataStart + length);
          final inflated = _inflateOrNull(slice, remaining);
          remaining -= inflated?.length ?? slice.length;
          if (remaining < 0) throw _PdfLimit();
          String? content;
          if (inflated != null) {
            content = latin1.decode(inflated);
          } else {
            final raw = latin1.decode(slice);
            content = _looksReadable(raw) ? raw : null;
          }
          if (content != null) yield content;
        }
      }
      index = source.indexOf('stream', dataEnd + 'endstream'.length);
    }
  }

  static List<int>? _inflateOrNull(List<int> slice, int limit) {
    try {
      final output = _LimitedOutput(limit);
      final decoder = zlib.decoder.startChunkedConversion(output);
      for (var offset = 0; offset < slice.length; offset += 1024) {
        decoder.addSlice(slice, offset, (offset + 1024).clamp(0, slice.length), false);
      }
      decoder.close();
      return output.bytes.takeBytes();
    } on _PdfLimit {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  static String? _textFromStream(String content) {
    if (content.length > _maxContentChars) content = content.substring(0, _maxContentChars);
    final out = StringBuffer();
    final line = StringBuffer();
    final pending = StringBuffer();
    bool nextIsKerning = false;

    void flushString(String value) {
      if (value.isEmpty) return;
      if (nextIsKerning && pending.isNotEmpty) {
        pending.write(' ');
        nextIsKerning = false;
      }
      pending.write(value);
    }

    void flush({required bool newline}) {
      if (pending.isNotEmpty) {
        if (nextIsKerning && line.isNotEmpty) line.write(' ');
        line.write(pending);
        pending.clear();
        nextIsKerning = false;
      }
      if (newline && line.isNotEmpty) {
        out.write(line);
        out.write('\n');
        line.clear();
      }
    }

    for (var i = 0; i < content.length; i++) {
      final c = content.codeUnitAt(i);
      switch (c) {
        case 0x27:
        case 0x22:
          if (line.isNotEmpty) {
            out.writeln(line);
            line.clear();
          }
          flush(newline: false);
        case 0x28:
          final parsed = _literalString(content, i);
          if (parsed == null) {
            i = content.length;
            break;
          }
          flushString(parsed.$2);
          i = parsed.$1 - 1;
        case 0x3C:
          if (i + 1 < content.length && content[i + 1] == '<') {
            i = _skipDictionary(content, i) - 1;
          } else {
            final closing = content.indexOf('>', i + 1);
            if (closing == -1) {
              i = content.length;
              break;
            }
            flushString(_hexString(content.substring(i + 1, closing)));
            i = closing;
          }
        case 0x2D:
        case 0x2B:
          final parsed = _number(content, i);
          if (parsed != null) {
            if (parsed.$1.abs() >= 150) nextIsKerning = true;
            i = parsed.$2 - 1;
          }
        default:
          if (c >= 0x30 && c <= 0x39) {
            final parsed = _number(content, i);
            if (parsed != null) {
              if (parsed.$1.abs() >= 150) nextIsKerning = true;
              i = parsed.$2 - 1;
            }
          } else if (c >= 0x41 && c <= 0x5A || c >= 0x61 && c <= 0x7A) {
            final token = _identifier(content, i);
            final op = token.$1;
            if (op == 'Tj' || op == 'TJ') {
              flush(newline: false);
            } else if (op == 'Td' || op == 'TD' || op == 'T*' || op == 'Tm' || op == 'BT' || op == 'ET') {
              flush(newline: true);
            }
            i = token.$2 - 1;
          }
      }
    }
    flush(newline: true);
    final joined = out.toString();
    return _looksReadable(joined) ? joined : null;
  }

  static (int, String)? _literalString(String content, int start) {
    final value = StringBuffer();
    var depth = 1;
    var i = start + 1;
    while (i < content.length) {
      final c = content[i];
      if (c == '\\') {
        if (i + 1 >= content.length) return null;
        final next = content[i + 1];
        i += 2;
        switch (next) {
          case 'n':
            value.write(' ');
          case 'r':
            value.write(' ');
          case 't':
            value.write('\t');
          case 'b':
          case 'f':
            value.write(' ');
          case '0':
          case '1':
          case '2':
          case '3':
          case '4':
          case '5':
          case '6':
          case '7':
            var octal = next;
            var digits = 1;
            while (digits < 3 && i < content.length && content.codeUnitAt(i) >= 0x30 && content.codeUnitAt(i) <= 0x37) {
              octal += content[i];
              i++;
              digits++;
            }
            value.writeCharCode(int.parse(octal, radix: 8));
          default:
            value.write(next);
        }
        continue;
      }
      if (c == '(') {
        depth++;
      } else if (c == ')') {
        depth--;
        if (depth == 0) return (i + 1, value.toString());
      } else if (c == '\n' || c == '\r') {
        value.write(' ');
        i++;
        continue;
      }
      value.write(c);
      i++;
    }
    return null;
  }

  static int _skipDictionary(String content, int start) {
    var depth = 0;
    var i = start;
    while (i < content.length) {
      if (content.startsWith('<<', i)) {
        depth++;
        i += 2;
      } else if (content.startsWith('>>', i)) {
        depth--;
        i += 2;
        if (depth == 0) return i;
      } else {
        i++;
      }
    }
    return content.length;
  }

  static String _hexString(String raw) {
    final digits = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final c = raw.codeUnitAt(i);
      final hex = c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x46 || c >= 0x61 && c <= 0x66;
      if (hex) digits.writeCharCode(c);
    }
    if (digits.length.isOdd) digits.write('0');
    final buffer = StringBuffer();
    for (var i = 0; i + 1 < digits.length; i += 2) {
      buffer.writeCharCode(int.parse(digits.toString().substring(i, i + 2), radix: 16));
    }
    return buffer.toString();
  }

  static (double, int)? _number(String content, int start) {
    var i = start;
    if (i < content.length && (content[i] == '-' || content[i] == '+')) i++;
    var digits = 0;
    while (i < content.length && content.codeUnitAt(i) >= 0x30 && content.codeUnitAt(i) <= 0x39) {
      i++;
      digits++;
    }
    if (i < content.length && content[i] == '.') {
      i++;
      while (i < content.length && content.codeUnitAt(i) >= 0x30 && content.codeUnitAt(i) <= 0x39) {
        i++;
        digits++;
      }
    }
    if (digits == 0) return null;
    try {
      return (double.parse(content.substring(start, i)), i);
    } catch (_) {
      return null;
    }
  }

  static (String, int) _identifier(String content, int start) {
    var i = start;
    while (i < content.length) {
      final c = content.codeUnitAt(i);
      final letter = c >= 0x41 && c <= 0x5A || c >= 0x61 && c <= 0x7A;
      final starOrQuote = c == 0x2A || c == 0x27 || c == 0x22;
      if (!letter && !starOrQuote) break;
      i++;
    }
    return (content.substring(start, i), i);
  }

  static bool _looksReadable(String text) {
    var good = 0;
    var bad = 0;
    final limit = text.length > 4000 ? 4000 : text.length;
    for (var i = 0; i < limit; i++) {
      final c = text.codeUnitAt(i);
      final whitespace = c == 0x9 || c == 0xA || c == 0xD || c == 0x20;
      final printable = c >= 0x21 && c <= 0x7E;
      if (whitespace || printable) {
        good++;
      } else {
        bad++;
      }
    }
    if (good == 0) return false;
    return good / (good + bad) >= 0.75;
  }

  static String _cleanUp(String text) {
    var cleaned = text
        .replaceAll('\r', '\n')
        .replaceAll('\t', ' ');
    final spaces = RegExp(' {2,}');
    cleaned = cleaned.split('\n').map((line) {
      var trimmed = line.replaceAll(spaces, ' ');
      while (trimmed.startsWith(' ')) {
        trimmed = trimmed.substring(1);
      }
      while (trimmed.endsWith(' ')) {
        trimmed = trimmed.substring(0, trimmed.length - 1);
      }
      return trimmed;
    }).join('\n');
    cleaned = cleaned.replaceAll(RegExp('\n{3,}'), '\n\n');
    return cleaned.trim();
  }
}

class _PdfLimit implements Exception {}

class _LimitedOutput implements Sink<List<int>> {
  _LimitedOutput(this.limit);
  final int limit;
  final bytes = BytesBuilder();

  @override
  void add(List<int> data) {
    if (data.length > limit - bytes.length) throw _PdfLimit();
    bytes.add(data);
  }

  @override
  void close() {}
}
