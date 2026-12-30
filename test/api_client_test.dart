import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:pocketcode/services/reply_file.dart';
import 'package:pocketcode/models/chat_message.dart';
import 'package:pocketcode/models/provider_config.dart';
import 'package:pocketcode/services/api_client.dart';

ProviderConfig _provider(
  ProviderProtocol protocol, {
  int? maxOutputTokens,
  int? contextWindow,
}) =>
    ProviderConfig(
      id: 'p1',
      name: 'Test',
      baseUrl: 'https://api.test/v1',
      protocol: protocol,
      models: const ['m1'],
      maxOutputTokens: maxOutputTokens,
      contextWindow: contextWindow,
    );

List<dynamic> _chatMessages(Map<String, dynamic> body) => (body['messages'] as List<dynamic>)
    .where((message) => (message as Map<String, dynamic>)['role'] != 'system')
    .toList();

void main() {
  late ApiClient api;

  setUp(() {
    api = ApiClient(readAttachment: (path) => File(path).readAsBytes());
  });

  Future<Stream<ChatDelta>> streamResponse(ProviderProtocol protocol, String events) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.write(events);
      await request.response.close();
    });
    final provider = _provider(protocol).copyWith(baseUrl: 'http://127.0.0.1:${server.port}', allowInsecureHttp: true);
    return api.stream(provider: provider, apiKey: 'test', model: 'm1', messages: [], systemPrompt: '', temperature: 0);
  }

  test('a malformed event before DONE cannot complete a partial response', () async {
    final stream = await streamResponse(ProviderProtocol.openAiCompatible,
        'data: {"choices":[{"delta":{"content":"partial"}}]}\n\ndata: {invalid\n\ndata: [DONE]\n\n');
    await expectLater(
        stream,
        emitsInOrder(
            [isA<ChatDelta>().having((v) => v.text, 'text', 'partial'), emitsError(isA<ApiException>()), emitsDone]));
  });
  test('stream errors cannot echo personal content', () async {
    final stream =
        await streamResponse(ProviderProtocol.openAiCompatible, 'data: {"error":{"message":"private text"}}\n\n');
    await expectLater(
        stream, emitsError(isA<ApiException>().having((e) => e.message, 'message', isNot(contains('private text')))));
  });
  test('an interrupted HTTP stream reports a failure after delivering its partial text', () async {
    final stream = await streamResponse(
        ProviderProtocol.openAiCompatible, 'data: {"choices":[{"delta":{"content":"partial"}}]}\n\n');
    await expectLater(
        stream,
        emitsInOrder([
          isA<ChatDelta>().having((value) => value.text, 'text', 'partial'),
          emitsError(isA<ApiException>()),
          emitsDone,
        ]));
  });

  test('Anthropic input usage comes from the message_start envelope', () async {
    final stream = await streamResponse(
        ProviderProtocol.anthropic,
        'data: {"type":"message_start","message":{"usage":{"input_tokens":17}}}\n\n'
        'data: {"type":"message_stop"}\n\n');
    final deltas = await stream.toList();
    expect(deltas.first.inputTokens, 17);
    expect(deltas.last.done, isTrue);
  });

  for (final protocol in ProviderProtocol.values) {
    test('file creation is advertised and streamed via ${protocol.name}', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const file = '[[file:notes.docx]]\nDocument body\n[[/file]]';
      final requestCheck = server.first.then((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join());
        final instructions =
            protocol == ProviderProtocol.anthropic ? body['system'] : body['messages'].first['content'];
        expect(instructions, contains('Use short sentences.'));
        expect(instructions, contains('[[file:filename.ext]]'));
        final event = protocol == ProviderProtocol.anthropic
            ? {
                'type': 'content_block_delta',
                'delta': {'type': 'text_delta', 'text': file}
              }
            : {
                'choices': [
                  {
                    'delta': {'content': file}
                  }
                ]
              };
        request.response.write('data: ${jsonEncode(event)}\n\n');
        request.response
            .write(protocol == ProviderProtocol.anthropic ? 'data: {"type":"message_stop"}\n\n' : 'data: [DONE]\n\n');
        await request.response.close();
      });
      final provider =
          _provider(protocol).copyWith(baseUrl: 'http://127.0.0.1:${server.port}', allowInsecureHttp: true);
      final deltas = await api
          .stream(
              provider: provider,
              apiKey: 'test',
              model: 'm1',
              messages: [
                ChatMessage(
                    id: 'q', role: MessageRole.user, content: 'Create a Word document', createdAt: DateTime(2026))
              ],
              systemPrompt: 'Use short sentences.',
              temperature: 0)
          .toList();
      await requestCheck;
      expect(deltas.map((d) => d.text).join(), file);
    });
  }

  for (final protocol in ProviderProtocol.values) {
    for (final scenario in ['file only', 'summary only', 'both']) {
      test('${protocol.name} completes combined request after $scenario', () async {
        const summary = 'The project expanded access to local services.';
        final format = protocol == ProviderProtocol.anthropic ? 'pdf' : 'docx';
        final file = '[[file:report.$format]]\nFull report about local services.\n[[/file]]';
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final bodies = <Map<String, dynamic>>[];
        server.listen((request) async {
          bodies.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>);
          final first = bodies.length == 1;
          final text = switch (scenario) {
            'file only' => first ? "Here’s the document text for your $format:\n$file" : summary,
            'summary only' => first ? summary : file,
            _ => '$summary\n$file',
          };
          final event = protocol == ProviderProtocol.anthropic
              ? {
                  'type': 'content_block_delta',
                  'delta': {'type': 'text_delta', 'text': text}
                }
              : {
                  'choices': [
                    {
                      'delta': {'content': text}
                    }
                  ]
                };
          request.response.write('data: ${jsonEncode(event)}\n\n');
          request.response
              .write(protocol == ProviderProtocol.anthropic ? 'data: {"type":"message_stop"}\n\n' : 'data: [DONE]\n\n');
          await request.response.close();
        });
        final provider =
            _provider(protocol).copyWith(baseUrl: 'http://127.0.0.1:${server.port}', allowInsecureHttp: true);
        final prompt = format == 'pdf'
            ? 'Give me a summary and generate me a PDF too'
            : 'Create me a DOCX on the project and give me a short summary about its impact';
        final deltas = await api
            .stream(
                provider: provider,
                apiKey: 'test',
                model: 'm1',
                messages: [ChatMessage(id: 'q', role: MessageRole.user, content: prompt, createdAt: DateTime(2026))],
                systemPrompt: '',
                temperature: 0)
            .toList();
        final reply = deltas.map((d) => d.text).join();
        expect(ReplyFile.chatText(reply), contains(summary));
        expect(ReplyFile.find(reply).single.file.content, 'Full report about local services.');
        expect(deltas.where((d) => d.done).length, 1);
        expect(bodies.length, scenario == 'both' ? 1 : 2);
      });
    }
  }

  test('authenticated model discovery stops at a redirect', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      await request.drain<void>();
      if (paths.length == 1) {
        await request.response.redirect(Uri.parse('http://127.0.0.1:${server.port}/other'));
      } else {
        await request.response.close();
      }
    });
    final provider = _provider(ProviderProtocol.openAiCompatible)
        .copyWith(baseUrl: 'http://127.0.0.1:${server.port}', allowInsecureHttp: true);
    await expectLater(api.discoverModels(provider, apiKey: 'custom'), throwsA(isA<ApiException>()));
    expect(paths, ['/models']);
  });

  group('request body', () {
    test('uses only the user system prompt — no hidden identity injection', () {
      final body =
          api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'my-model-x', const [], 'Be terse', 0.4);
      final messages = body['messages'] as List<dynamic>;
      expect(messages.first['role'], 'system');
      expect(messages.first['content'], 'Be terse');
      expect((messages.first['content'] as String).contains('my-model-x'), isFalse);
    });

    test('no system message is injected when the prompt is empty', () {
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', const [], '   ', 0.4);
      final messages = body['messages'] as List<dynamic>;
      expect(messages, isEmpty);
    });

    test('anthropic system prompt is passed through verbatim', () {
      final body = api.bodyForTest(_provider(ProviderProtocol.anthropic), 'm1', const [], 'Stay brief', 0.5);
      expect(body['system'], 'Stay brief');
      expect(body['stream'], true);
    });

    test('anthropic temperature is clamped to 1.0 and default max_tokens is 8192', () {
      final body = api.bodyForTest(_provider(ProviderProtocol.anthropic), 'm1', const [], '', 2.0);
      expect(body['temperature'], 1.0);
      expect(body['max_tokens'], 8192);
    });

    test('anthropic honors a configured max output tokens', () {
      final body =
          api.bodyForTest(_provider(ProviderProtocol.anthropic, maxOutputTokens: 4096), 'm1', const [], '', 0.5);
      expect(body['max_tokens'], 4096);
    });

    test('openai-compatible requests omit max_tokens unless configured', () {
      final omitted = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', const [], '', 0.5);
      expect(omitted.containsKey('max_tokens'), isFalse);
      final set = api.bodyForTest(
        _provider(ProviderProtocol.openAiCompatible, maxOutputTokens: 2048),
        'm1',
        const [],
        '',
        0.5,
      );
      expect(set['max_tokens'], 2048);
    });

    test('openai temperature is clamped to the supported range', () {
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', const [], '', 9.5);
      expect(body['temperature'], 2.0);
    });

    test('excludes incomplete (streaming/error) messages from context', () {
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'q', createdAt: DateTime(2025)),
        ChatMessage(
            id: 'a1', role: MessageRole.assistant, content: '', createdAt: DateTime(2025), status: MessageStatus.error),
        ChatMessage(id: 'u2', role: MessageRole.user, content: 'q2', createdAt: DateTime(2025)),
      ];
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', messages, '', 0.4);
      expect(_chatMessages(body).map((m) => m['content']), ['q', 'q2']);
    });

    test('anthropic merges consecutive same-role messages so roles alternate', () {
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'first question', createdAt: DateTime(2025)),
        ChatMessage(
            id: 'c1',
            role: MessageRole.assistant,
            content: 'partial',
            createdAt: DateTime(2025),
            status: MessageStatus.canceled),
        ChatMessage(id: 'u2', role: MessageRole.user, content: 'second question', createdAt: DateTime(2025)),
      ];
      final body = api.bodyForTest(_provider(ProviderProtocol.anthropic), 'm1', messages, '', 0.4);
      final context = body['messages'] as List<dynamic>;
      expect(context, hasLength(1));
      expect(context.single['role'], 'user');
      expect(context.single['content'], 'first question\n\nsecond question');
    });

    test('text-only messages keep plain string content with attachments empty', () {
      final messages = [ChatMessage(id: 'u1', role: MessageRole.user, content: 'hi', createdAt: DateTime(2025))];
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', messages, '', 0.4);
      expect(_chatMessages(body).first['content'], 'hi');
    });

    test('blank messages are dropped from context', () {
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: '   ', createdAt: DateTime(2025)),
        ChatMessage(id: 'u2', role: MessageRole.user, content: 'real', createdAt: DateTime(2025)),
      ];
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', messages, '', 0.4);
      expect(_chatMessages(body), hasLength(1));
      expect(_chatMessages(body).single['content'], 'real');
    });

    test('openai image attachment becomes image_url data part', () async {
      final file = File('${Directory.systemTemp.createTempSync('att').path}${Platform.pathSeparator}pixel.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 4, numChannels: 4)));
      final messages = [
        ChatMessage(
            id: 'u1',
            role: MessageRole.user,
            content: 'what is this?',
            createdAt: DateTime(2025),
            attachments: [MessageAttachment(name: 'pixel.png', mimeType: 'image/png', isImage: true, path: file.path)]),
      ];
      final provider = _provider(ProviderProtocol.openAiCompatible);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = _chatMessages(body).first['content'] as List<dynamic>;
      expect(content.first['type'], 'text');
      expect(content.first['text'], 'what is this?');
      expect(content.last['type'], 'image_url');
      expect((content.last['image_url'] as Map)['url'], startsWith('data:image/png;base64,'));
    });

    test('text attachments are inlined as fenced text blocks in the prompt', () async {
      final file = File('${Directory.systemTemp.createTempSync('att').path}${Platform.pathSeparator}main.dart')
        ..writeAsStringSync('void main() {}');
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'review this', createdAt: DateTime(2025), attachments: [
          MessageAttachment(name: 'main.dart', mimeType: 'text/plain', isImage: false, path: file.path)
        ]),
      ];
      final provider = _provider(ProviderProtocol.openAiCompatible);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = _chatMessages(body).first['content'] as List<dynamic>;
      expect(content, hasLength(2));
      expect((content.last as Map)['text'], contains('void main() {}'));
      expect((content.last as Map)['text'], contains('```dart'));
    });

    test('text attachment inlining also works for anthropic providers', () async {
      final file = File('${Directory.systemTemp.createTempSync('att').path}${Platform.pathSeparator}notes.txt')
        ..writeAsStringSync('hello from a note');
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'summarize', createdAt: DateTime(2025), attachments: [
          MessageAttachment(name: 'notes.txt', mimeType: 'text/plain', isImage: false, path: file.path)
        ]),
      ];
      final provider = _provider(ProviderProtocol.anthropic);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = (body['messages'] as List<dynamic>).first['content'] as List<dynamic>;
      expect((content.last as Map)['text'], contains('hello from a note'));
    });

    test('openai document attachment becomes file part', () async {
      final file = File('${Directory.systemTemp.createTempSync('att').path}${Platform.pathSeparator}notes.pdf')
        ..writeAsStringSync('%PDF-1.4\n%%EOF');
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: '', createdAt: DateTime(2025), attachments: [
          MessageAttachment(name: 'notes.pdf', mimeType: 'application/pdf', isImage: false, path: file.path)
        ]),
      ];
      final provider = _provider(ProviderProtocol.openAiCompatible);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = _chatMessages(body).first['content'] as List<dynamic>;
      expect(content.single['type'], 'file');
      expect((content.single['file'] as Map)['filename'], 'notes.pdf');
    });

    test('anthropic image attachment becomes base64 image source block', () async {
      final file = File('${Directory.systemTemp.createTempSync('att').path}${Platform.pathSeparator}cat.jpg')
        ..writeAsBytesSync(img.encodeJpg(img.Image(width: 4, height: 4)));
      final messages = [
        ChatMessage(
            id: 'u1',
            role: MessageRole.user,
            content: 'look',
            createdAt: DateTime(2025),
            attachments: [MessageAttachment(name: 'cat.jpg', mimeType: 'image/jpeg', isImage: true, path: file.path)]),
      ];
      final provider = _provider(ProviderProtocol.anthropic);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = _chatMessages(body).first['content'] as List<dynamic>;
      expect(content.last['type'], 'image');
      expect((content.last['source'] as Map)['media_type'], 'image/jpeg');
      expect((content.last['source'] as Map)['type'], 'base64');
    });

    test('missing attachment files are surfaced as a placeholder, not dropped', () async {
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'hello', createdAt: DateTime(2025), attachments: [
          MessageAttachment(name: 'gone.png', mimeType: 'image/png', isImage: true, path: 'Z:/definitely/missing.png')
        ]),
      ];
      final provider = _provider(ProviderProtocol.openAiCompatible);
      final prepared = await api.prepareForTest(messages, provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final content = _chatMessages(body).first['content'] as List<dynamic>;
      expect(content, hasLength(2));
      expect(content.first['type'], 'text');
      expect(content.first['text'], 'hello');
      expect(content.last['type'], 'text');
      expect((content.last as Map)['text'], contains('could not be loaded'));
      expect((content.last as Map)['text'], contains('gone.png'));
    });

    test('history is trimmed to fit a configured context window, newest kept', () {
      ChatMessage message(String id, String text) =>
          ChatMessage(id: id, role: MessageRole.user, content: text, createdAt: DateTime(2025));
      final messages = [
        message('u1', 'q' * 20000),
        message('u2', 'q' * 20000),
        message('u3', 'q' * 20000),
        message('u4', 'final question that must stay'),
      ];
      final body = api.bodyForTest(
        _provider(ProviderProtocol.openAiCompatible, maxOutputTokens: 100, contextWindow: 6000),
        'm1',
        messages,
        '',
        0.4,
      );
      final context = _chatMessages(body);
      expect(context.length, lessThan(messages.length));
      expect((context.last['content'] as String).startsWith('final question'), isTrue);
    });

    test('openai context keeps full history when no window is configured', () {
      final messages = [
        ChatMessage(id: 'u1', role: MessageRole.user, content: 'one', createdAt: DateTime(2025)),
        ChatMessage(id: 'u2', role: MessageRole.user, content: 'two', createdAt: DateTime(2025)),
      ];
      final body = api.bodyForTest(_provider(ProviderProtocol.openAiCompatible), 'm1', messages, '', 0.4);
      expect(_chatMessages(body), hasLength(2));
    });
  });

  group('Office attachments', () {
    Future<dynamic> content(String name, List<int> bytes, ProviderProtocol protocol) async {
      final dir = await Directory.systemTemp.createTemp('office_');
      addTearDown(() => dir.delete(recursive: true));
      final file = await File('${dir.path}/$name').writeAsBytes(bytes);
      final provider = _provider(protocol);
      final messages = await api.prepareForTest([
        ChatMessage(
            id: 'office',
            role: MessageRole.user,
            content: 'summarize',
            createdAt: DateTime(2026),
            attachments: [
              MessageAttachment(name: name, mimeType: 'application/octet-stream', isImage: false, path: file.path)
            ]),
      ], provider: provider);
      return _chatMessages(api.bodyForTest(provider, 'm1', messages, '', 0)).last['content'].last;
    }

    for (final protocol in ProviderProtocol.values) {
      test('Word is sent as readable text via ${protocol.name}', () async {
        final bytes = await const ReplyFile('report.docx', 'Delimitation & representation').encode();
        final part = await content('Report.DOCX', bytes, protocol);
        expect(part['type'], 'text');
        expect(part['text'], contains('Delimitation & representation'));
        expect(part.containsKey('file'), isFalse);
      });
    }

    test('spreadsheets resolve shared strings and preserve cell coordinates', () async {
      final zip = Archive()
        ..addFile(ArchiveFile.string('xl/sharedStrings.xml', '<sst><si><t>Votes</t></si></sst>'))
        ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml',
            '<worksheet><row><c r="A1" t="s"><v>0</v></c><c r="B1"><v>37</v></c></row></worksheet>'));
      final part = await content('report.xlsx', ZipEncoder().encodeBytes(zip), ProviderProtocol.openAiCompatible);
      expect(part['text'], contains('A1 Votes\nB1 37'));
    });

    test('presentations send slide text in numeric slide order', () async {
      final zip = Archive()
        ..addFile(ArchiveFile.string('ppt/slides/slide10.xml', '<slide><p><t>last</t></p></slide>'))
        ..addFile(ArchiveFile.string('ppt/slides/slide2.xml', '<slide><p><t>first</t></p></slide>'));
      final part = await content('brief.pptx', ZipEncoder().encodeBytes(zip), ProviderProtocol.anthropic);
      expect(part['text'], contains('first\nlast'));
    });

    test('mislabelled PDF fails before upload', () async {
      await expectLater(content('bad.pdf', utf8.encode('not a document'), ProviderProtocol.openAiCompatible),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('not a valid PDF'))));
    });
  });

  group('pdf attachments', () {
    Future<File> writeExtractablePdf(Directory directory) async {
      const content = 'BT\n/F1 12 Tf\n72 700 Td\n(PDF extraction works as expected in pocketcode) Tj\nET';
      final data = Uint8List.fromList(zlib.encode(Uint8List.fromList(latin1.encode(content))));
      final bytes = <int>[
        ...latin1.encode('%PDF-1.4\n'),
        ...latin1.encode('1 0 obj\n<< /Length ${data.length} /Filter /FlateDecode >>\nstream\n'),
        ...data,
        ...latin1.encode('\nendstream\nendobj\n%%EOF'),
      ];
      final file = File('${directory.path}${Platform.pathSeparator}report.pdf');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }

    List<ChatMessage> messageWith(File file) => [
          ChatMessage(
            id: 'u1',
            role: MessageRole.user,
            content: 'summarize this',
            createdAt: DateTime(2025),
            attachments: [
              MessageAttachment(name: 'report.pdf', mimeType: 'application/pdf', isImage: false, path: file.path)
            ],
          ),
        ];

    test('openai-compatible providers receive the extracted text inline, not a file part', () async {
      final directory = await Directory.systemTemp.createTemp('pocketcode_pdf_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = await writeExtractablePdf(directory);
      final provider = _provider(ProviderProtocol.openAiCompatible);

      final prepared = await api.prepareForTest(messageWith(file), provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final parts = _chatMessages(body).first['content'] as List<dynamic>;
      final pdfPart = parts.last as Map;
      expect(pdfPart['type'], 'text');
      expect(pdfPart['text'], contains('Attached PDF document'));
      expect(pdfPart['text'], contains('PDF extraction works'));
    });

    test('anthropic protocol keeps the native base64 document part', () async {
      final directory = await Directory.systemTemp.createTemp('pocketcode_pdf_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = await writeExtractablePdf(directory);
      final provider = _provider(ProviderProtocol.anthropic);

      final prepared = await api.prepareForTest(messageWith(file), provider: provider);
      final body = api.bodyForTest(provider, 'm1', prepared, '', 0.4);
      final parts = _chatMessages(body).first['content'] as List<dynamic>;
      final document = parts.last as Map;
      expect(document['type'], 'document');
      final source = document['source'] as Map;
      expect(source['media_type'], 'application/pdf');
      expect(source['data'], isNotEmpty);
    });
  });

  group('error body mapping', () {
    test('openai 401 keeps status and hides provider text', () {
      final message =
          api.errorBodyForTest('{"error":{"message":"Incorrect API key","type":"invalid_request_error"}}', 401);
      expect(message, isNot(contains('Incorrect API key')));
      expect(message, contains('401'));
    });

    test('api keys inside provider errors are redacted', () {
      final message = api.errorBodyForTest('{"error":{"message":"Invalid key sk-abcd1234efgh5678 supplied"}}', 401);
      expect(message, isNot(contains('sk-***')));
      expect(message, isNot(contains('abcd1234efgh5678')));
    });

    test('other key formats are redacted too', () {
      final groq = api.errorBodyForTest('{"error":{"message":"bad gsk_0123456789abcdef key"}}', 401);
      expect(groq, isNot(contains('gsk_***')));
      expect(groq, isNot(contains('0123456789abcdef')));
      final google = api.errorBodyForTest('{"error":{"message":"AIza0123456789abcdefghij rejected"}}', 401);
      expect(google, isNot(contains('AIza***')));
      expect(google, isNot(contains('0123456789abcdefghij')));
    });

    test('context-overflow errors get an actionable message', () {
      final message =
          api.errorBodyForTest('{"error":{"message":"This model maximum context length is 4096 tokens"}}', 400);
      expect(message, contains('Context window limit'));
      expect(message, contains('Providers → Edit'));
    });

    test('rate limit and server errors get actionable text', () {
      expect(api.errorBodyForTest('{}', 429), contains('Rate limited'));
      expect(api.errorBodyForTest('{}', 503), contains('unavailable'));
      expect(api.errorBodyForTest('{}', 404), contains('Not found'));
    });

    test('anthropic 401 keeps status and hides provider text', () {
      final message = api.errorBodyForTest(
          '{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}', 401);
      expect(message, isNot(contains('invalid x-api-key')));
      expect(message, contains('401'));
    });

    test('non-json body falls back to generic message', () {
      expect(api.errorBodyForTest('<html>gateway</html>', 502), contains('502'));
    });
  });
}
