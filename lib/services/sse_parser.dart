import 'dart:convert';
import 'dart:typed_data';

class SseEvent {
  const SseEvent({required this.data, this.event});

  final String data;
  final String? event;
}

class SseEventAccumulator {
  static const _maxEventBytes = 8 * 1024 * 1024;

  final List<String> _data = <String>[];
  String? _event;
  void _addLine(String line) {
    final separator = line.indexOf(':');
    final field = separator < 0 ? line : line.substring(0, separator);
    var value = separator < 0 ? '' : line.substring(separator + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'data') _data.add(value);
    if (field == 'event') _event = value;
  }

  SseEvent? _emit() {
    if (_data.isEmpty && _event == null) return null;
    final event = SseEvent(data: _data.join('\n'), event: _event);
    _data.clear();
    _event = null;
    return event;
  }

  static Stream<SseEvent> fromBytes(Stream<List<int>> bytes,
      {int maxBytes = 8 * 1024 * 1024, int maxEventBytes = _maxEventBytes}) async* {
    final event = SseEventAccumulator();
    final line = BytesBuilder();
    var total = 0;
    var size = 0;
    var hasLine = false;
    var afterCr = false;
    await for (final chunk in bytes) {
      if ((total += chunk.length) > maxBytes) throw const FormatException('Reply too large.');
      for (final byte in chunk) {
        if (afterCr && byte == 10) {
          afterCr = false;
          continue;
        }
        afterCr = byte == 13;
        if (afterCr || byte == 10) {
          if (!hasLine) {
            final output = event._emit();
            if (output != null) yield output;
            size = 0;
          } else {
            event._addLine(utf8.decode(line.takeBytes()));
            size++;
          }
          hasLine = false;
        } else {
          hasLine = true;
          if (++size > maxEventBytes) throw const FormatException('Event too large.');
          line.addByte(byte);
        }
      }
    }
    if (hasLine) event._addLine(utf8.decode(line.takeBytes()));
    final output = event._emit();
    if (output != null) yield output;
  }
}
