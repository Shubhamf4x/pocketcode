import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pocketcode/models/chat_message.dart';
import 'package:pocketcode/models/provider_config.dart';
import 'package:pocketcode/services/api_client.dart';
import 'package:pocketcode/services/storage_service.dart';
import 'package:pocketcode/state/app_controller.dart';

void _mockSecureStorage() {
  final values = <String, String>{};
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    channel,
    (call) async => switch (call.method) {
      'read' => values[call.arguments['key']],
      'write' => values[call.arguments['key'] as String] = call.arguments['value'] as String,
      'delete' => values.remove(call.arguments['key']),
      'readAll' => Map.of(values),
      _ => null,
    },
  );
}

class _DelayedDiscovery extends FakeApi {
  final models = Completer<List<String>>();
  @override
  Future<List<String>> discoverModels(ProviderConfig provider, {String apiKey = ''}) => models.future;
}

class FakeApi extends ApiClient {
  FakeApi({this.reply = 'ok', this.holdsFirstCall = false, this.error, this.failuresBeforeSuccess = 0});
  final String reply;
  final bool holdsFirstCall;
  final ApiException? error;
  int failuresBeforeSuccess;
  int _calls = 0;

  @override
  Stream<ChatDelta> stream({
    required ProviderConfig provider,
    required String apiKey,
    required String model,
    required List<ChatMessage> messages,
    required String systemPrompt,
    required double temperature,
  }) async* {
    if (error != null) throw error!;
    _calls++;
    final call = _calls;
    if (failuresBeforeSuccess > 0) {
      failuresBeforeSuccess--;
      throw const ApiException('Connection failed: socket closed', retriable: true);
    }
    if (holdsFirstCall && call == 1) {
      yield const ChatDelta(text: 'partial');
      await Completer<void>().future;
    }
    yield ChatDelta(
        text: call == 1 ? reply : 'ok', done: true, inputTokens: 12, outputTokens: 34, finishReason: 'stop');
  }
}

ProviderConfig _provider() => ProviderConfig(
      id: 'p1',
      name: 'Test',
      baseUrl: 'https://api.test/v1',
      protocol: ProviderProtocol.openAiCompatible,
      models: const ['m1'],
    );

Directory _tempDir() => Directory.systemTemp.createTempSync('pc_controller');

Future<AppController> _readyController({ApiClient? apiClient, Directory? directory}) async {
  SharedPreferences.setMockInitialValues({});
  _mockSecureStorage();
  final storage = await StorageService.open(conversationsDir: directory ?? _tempDir());
  final controller = AppController(storage, apiClient: apiClient);
  await controller.initialize();
  controller.providers = [_provider()];
  await storage.saveProviders(controller.providers);
  await storage.setActiveProvider('p1');
  controller.activeProviderId = 'p1';
  controller.activeModel = 'm1';
  await storage.setActiveModel('m1');
  await controller.addConversation();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('changing provider with same model requires consent on retry edit and send even after restart', () async {
    final api = FakeApi();
    final c = await _readyController(apiClient: api);
    await c.sendMessage('keep private');
    final original = c.activeConversation!.messages.first.id;
    await c.addOrEditProvider(
        name: 'Second',
        baseUrl: 'https://other.test/v1',
        apiKey: 'fake',
        protocol: ProviderProtocol.openAiCompatible,
        models: ['m1'],
        allowInsecureHttp: false);
    await c.deleteProvider('p1');
    await c.retryLast();
    expect(await c.editUserMessage(original, 'edited'), isFalse);
    await c.sendMessage('blocked');
    expect(api._calls, 1);
    final restored = AppController(c.storage, apiClient: api);
    await restored.initialize();
    await restored.retryLast();
    expect(api._calls, 1);
    restored.confirmHistory = (_, __) async => true;
    await restored.sendMessage('approved');
    expect(api._calls, 2);
    expect(restored.activeConversation!.destination, contains('other.test'));
    restored.dispose();
    c.dispose();
  });
  test('one request mode stops automatic network retries', () async {
    final api = FakeApi(failuresBeforeSuccess: 1)..allowExtra = false;
    final c = await _readyController(apiClient: api);
    await c.sendMessage('test');
    expect(api._calls, 1);
    expect(c.activeConversation!.messages.last.status, MessageStatus.error);
    c.dispose();
  });

  test('sendMessage streams reply, completes status, and persists', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'hello world'));
    await controller.sendMessage('hi');

    final messages = controller.activeConversation!.messages;
    expect(messages, hasLength(2));
    expect(messages[0].content, 'hi');
    expect(messages[0].status, MessageStatus.complete);
    expect(messages[1].content, 'hello world');
    expect(messages[1].status, MessageStatus.complete);
    expect(controller.sending, isFalse);
  });

  test('provider usage is folded into the assistant message when reported', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.sendMessage('hi');
    final assistant = controller.activeConversation!.messages.last;
    expect(assistant.promptTokens, 12);
    expect(assistant.completionTokens, 34);
    expect(assistant.finishReason, 'stop');
  });

  test('retryLast replaces the previous answer instead of stacking one', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'first'));
    await controller.sendMessage('question');
    await controller.retryLast();

    final messages = controller.activeConversation!.messages;
    expect(messages, hasLength(2));
    expect(messages.where((m) => m.role == MessageRole.assistant).map((m) => m.content), ['ok']);
  });

  test('retry without a model preserves the previous answer', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.sendMessage('question');
    controller.activeModel = null;
    await controller.retryLast();
    expect(controller.activeConversation!.messages.last.content, 'ok');
    expect(controller.errorMessage, contains('model'));
  });

  test('editUserMessage truncates after the edited turn and regenerates', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'stale answer'));
    await controller.sendMessage('original');
    final conversation = controller.activeConversation!;
    final userId = conversation.messages.first.id;

    final ok = await controller.editUserMessage(userId, 'revised');
    expect(ok, isTrue);

    final messages = controller.activeConversation!.messages;
    expect(messages, hasLength(2));
    expect(messages[0].content, 'revised');
    expect(messages[1].content, 'ok');
    expect(messages[1].status, MessageStatus.complete);
  });

  test('editUserMessage rejects unknown ids and empty text', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.sendMessage('hi');
    expect(await controller.editUserMessage('missing', 'x'), isFalse);
    final userId = controller.activeConversation!.messages.first.id;
    expect(await controller.editUserMessage(userId, '   '), isFalse);
  });

  test('stream errors land in errorMessage and mark the assistant error', () async {
    final controller =
        await _readyController(apiClient: FakeApi(error: const ApiException('Provider error (401): nope')));
    await controller.sendMessage('hi');

    expect(controller.errorMessage, contains('401'));
    expect(controller.activeConversation!.messages.last.status, MessageStatus.error);
    expect(controller.sending, isFalse);
  });

  test('connection-phase failures are retried before surfacing an error', () async {
    final api = FakeApi()..failuresBeforeSuccess = 2;
    final controller = await _readyController(apiClient: api);
    await controller.sendMessage('hi');

    expect(api._calls, 3);
    expect(controller.errorMessage, isNull);
    expect(controller.activeConversation!.messages.last.status, MessageStatus.complete);
    expect(controller.activeConversation!.messages.last.content, 'ok');
  });

  test('cancelGeneration stops the stream and persists the partial answer', () async {
    final controller = await _readyController(apiClient: FakeApi(holdsFirstCall: true));
    final firstSend = controller.sendMessage('hi');
    expect(controller.sending, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    await controller.cancelGeneration();
    final messages = controller.activeConversation!.messages;
    expect(messages.last.status, MessageStatus.canceled);
    expect(messages.last.content, 'partial');
    expect(controller.sending, isFalse);
    await firstSend;
    await controller.sendMessage('again');
    expect(controller.activeConversation!.messages.last.content, 'ok');
    expect(controller.sending, isFalse);
  });

  test('renameConversation updates and persists the title', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.renameConversation(controller.activeConversationId!, '  Renamed  ');
    expect(controller.activeConversation!.title, 'Renamed');

    final storage = controller.storage;
    final reloaded = AppController(storage, apiClient: FakeApi());
    await reloaded.initialize();
    expect(reloaded.conversations.first.title, 'Renamed');
  });

  test('persisted conversations reload from per-conversation files', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'persisted'));
    await controller.sendMessage('remember me');
    expect(controller.sending, isFalse);

    final reloaded = AppController(controller.storage, apiClient: FakeApi());
    await reloaded.initialize();
    expect(reloaded.conversations.first.messages.map((m) => m.content), containsAll(['remember me', 'persisted']));
    expect(reloaded.conversations.first.messages.last.status, MessageStatus.complete);
  });

  test('deleting a conversation removes it from storage permanently', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'x'));
    await controller.sendMessage('then delete');
    final id = controller.activeConversationId!;
    await controller.deleteConversation(id);

    expect(controller.conversations, isEmpty);
    final reloaded = AppController(controller.storage, apiClient: FakeApi());
    await reloaded.initialize();
    expect(reloaded.conversations.where((c) => c.id == id), isEmpty);
  });

  test('double-send is blocked by the sending flag', () async {
    final controller = await _readyController(apiClient: FakeApi(reply: 'r'));
    final first = controller.sendMessage('one');
    final second = controller.sendMessage('two');
    await Future.wait([first, second]);

    final userMessages = controller.activeConversation!.messages.where((m) => m.role == MessageRole.user).toList();
    expect(userMessages, hasLength(1));
  });

  test('two sends into an empty workspace create one exchange', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.deleteConversation(controller.activeConversationId!);
    await Future.wait([controller.sendMessage('first'), controller.sendMessage('second')]);
    expect(controller.conversations, hasLength(1));
    expect(controller.activeConversation!.messages.map((m) => m.content), ['first', 'ok']);
  });

  test('restart keeps partial content and ends the interrupted generation', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.sendMessage('hi');
    final conversation = controller.activeConversation!;
    await controller.storage.saveConversation(conversation.copyWith(messages: [
      conversation.messages.first,
      conversation.messages.last.copyWith(status: MessageStatus.streaming, content: 'partial'),
    ]));
    final restarted = AppController(controller.storage);
    await restarted.initialize();
    final last = restarted.activeConversation!.messages.last;
    expect(last.status, MessageStatus.canceled);
    expect(last.content, 'partial');
    expect(controller.storage.loadConversations().single.messages.last.status, MessageStatus.canceled);
  });

  test('failed saves stay pending and can be retried without regenerating', () async {
    final dir = _tempDir();
    final controller = await _readyController(apiClient: FakeApi(), directory: dir);
    final file = File('${dir.path}/c_${controller.activeConversationId}.json');
    final obstruction = await Directory('${file.path}.tmp').create();
    await controller.renameConversation(controller.activeConversationId!, 'keep me');
    expect(controller.hasPendingSaves, isTrue);
    expect(controller.storageError, contains('saved'));
    await obstruction.delete();
    await controller.retryStorage();
    expect(controller.hasPendingSaves, isFalse);
    expect(controller.storage.loadConversations().single.title, 'keep me');
  });

  test('loading summaries and renaming an unopened chat preserves all messages', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.sendMessage('first');
    final first = controller.activeConversationId!;
    await controller.addConversation();
    await controller.sendMessage('second');
    final loaded = AppController(controller.storage);
    await loaded.initialize();
    expect(loaded.conversations.singleWhere((item) => item.id == first).messages, isEmpty);
    await loaded.renameConversation(first, 'first renamed');
    await loaded.selectConversation(first);
    expect(loaded.activeConversation!.messages.first.content, 'first');
    await loaded.sendMessage('');
    expect(loaded.activeConversation!.title, 'first renamed');
  });

  test('editing an earlier turn cleans only unreferenced app-owned files', () async {
    final root = _tempDir();
    final dir = Directory('${root.path}/conversations');
    final controller = await _readyController(apiClient: FakeApi(), directory: dir);
    final attachments = await Directory('${root.path}/attachments').create();
    final file = await File('${attachments.path}/later.txt').writeAsString('later');
    await controller.sendMessage('first');
    final first = controller.activeConversation!.messages.first.id;
    await controller.sendMessage('second', attachments: [
      MessageAttachment(name: 'later.txt', mimeType: 'text/plain', isImage: false, path: file.path),
    ]);
    await controller.editUserMessage(first, 'revised');
    expect(await file.exists(), isFalse);
  });

  test('discovery preserves edits made while the request was pending', () async {
    final api = _DelayedDiscovery();
    final controller = await _readyController(apiClient: api);
    final provider = controller.activeProvider!;
    final discovery = controller.discoverModels(provider);
    await controller.updateProvider(provider.copyWith(name: 'Renamed', models: ['manual']));
    api.models.complete(['found']);
    expect(await discovery, ['found', 'manual']);
    expect(controller.activeProvider!.name, 'Renamed');
  });

  test('failed chat deletion preserves the in-memory chat and its attachment', () async {
    final root = _tempDir();
    final dir = Directory('${root.path}/conversations');
    final controller = await _readyController(apiClient: FakeApi(), directory: dir);
    final attachmentDir = await Directory('${root.path}/attachments').create();
    final file = await File('${attachmentDir.path}/keep.txt').writeAsString('keep');
    await controller.sendMessage('keep', attachments: [
      MessageAttachment(name: 'keep.txt', mimeType: 'text/plain', isImage: false, path: file.path),
    ]);
    final id = controller.activeConversationId!;
    final record = File('${dir.path}/c_$id.json');
    final backup = await record.rename('${record.path}.backup');
    final obstruction = await Directory(record.path).create();
    await controller.deleteConversation(id);
    expect(controller.activeConversationId, id);
    expect(controller.storageError, contains('delet'));
    expect(await file.exists(), isTrue);
    await obstruction.delete();
    await backup.rename(record.path);
    await controller.deleteConversation(id);
    expect(controller.conversations, isEmpty);
    expect(await file.exists(), isFalse);
  });

  test('first launch is light and both theme choices survive restart', () async {
    final controller = await _readyController();
    expect(controller.darkMode, isFalse);
    await controller.toggleTheme();
    final next = AppController(controller.storage);
    await next.initialize();
    expect(next.darkMode, isTrue);
    await next.toggleTheme();
    expect(controller.storage.darkMode, isFalse);
  });

  test('ui scale persists through the controller', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.setUiScale(1.2);
    expect(controller.uiScale, 1.2);

    final reloaded = AppController(controller.storage, apiClient: FakeApi());
    await reloaded.initialize();
    expect(reloaded.uiScale, 1.2);
  });

  test('changing a provider origin requires a new key and binds it to that origin', () async {
    final controller = await _readyController(apiClient: FakeApi());
    final original = controller.providers.first;
    Future<void> change(String key) => controller.addOrEditProvider(
        existing: original,
        name: original.name,
        baseUrl: 'https://second.test/v1',
        apiKey: key,
        protocol: original.protocol,
        models: original.models,
        allowInsecureHttp: false);
    await expectLater(change(''), throwsA(predicate((error) => error.toString().contains('new provider address'))));
    await change('replacement');
    expect(await controller.storage.readApiKey(original.id, origin: 'https://api.test'), isNull);
    expect(await controller.storage.readApiKey(original.id, origin: 'https://second.test'), 'replacement');
  });

  test('provider save includes optional limits', () async {
    final controller = await _readyController(apiClient: FakeApi());
    await controller.addOrEditProvider(
      existing: null,
      name: 'Limits',
      baseUrl: 'https://api.test/v1',
      apiKey: 'k',
      protocol: ProviderProtocol.anthropic,
      models: const ['m'],
      allowInsecureHttp: false,
      maxOutputTokens: 4096,
      contextWindow: 200000,
    );
    final provider = controller.providers.where((item) => item.name == 'Limits').single;
    expect(provider.maxOutputTokens, 4096);
    expect(provider.contextWindow, 200000);
  });
}
