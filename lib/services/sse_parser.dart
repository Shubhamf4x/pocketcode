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
  SseEvent? _addLine(String line) {
    if (line.isEmpty) return _emit();
    final separator = line.indexOf(':');
    final field = separator < 0 ? line : line.substring(0, separator);
    var value = separator < 0 ? '' : line.substring(separator + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'data') _data.add(value);
    if (field == 'event') _event = value;
    return null;
  }

  SseEvent? _emit() {
    if (_data.isEmpty && _event == null) return null;
    final event = SseEvent(data: _data.join('\n'), event: _event);
    _data.clear();
    _event = null;
    return event;
  }

  static Stream<SseEvent> fromBytes(Stream<List<int>> bytes, {int maxEventBytes = _maxEventBytes}) async* {
    var event = SseEventAccumulator();
    final line = BytesBuilder();
    var size = 0;
    var discarding = false;
    var hasLine = false;
    var afterCr = false;
    await for (final chunk in bytes) {
      for (final byte in chunk) {
        if (afterCr && byte == 10) {
          afterCr = false;
          continue;
        }
        afterCr = byte == 13;
        if (afterCr || byte == 10) {
          if (!hasLine) {
            final output = event._emit();
            if (!discarding && output != null) yield output;
            size = 0;
            discarding = false;
          } else if (!discarding) {
            event._addLine(utf8.decode(line.takeBytes(), allowMalformed: true));
            size++;
          }
          hasLine = false;
        } else {
          hasLine = true;
          if (discarding) continue;
          if (++size > maxEventBytes) {
            discarding = true;
            event = SseEventAccumulator();
            line.clear();
          } else {
            line.addByte(byte);
          }
        }
      }
    }
    if (discarding) return;
    if (hasLine) event._addLine(utf8.decode(line.takeBytes(), allowMalformed: true));
    final output = event._emit();
    if (output != null) yield output;
  }
}
