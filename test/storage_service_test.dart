import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pocketcode/models/chat_message.dart';
import 'package:pocketcode/models/conversation.dart';
import 'package:pocketcode/services/storage_service.dart';

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('pc_storage');
  return dir;
}

Conversation _conversation(String id, {DateTime? updatedAt}) => Conversation(
      id: id,
      title: 'Conversation $id',
      updatedAt: updatedAt ?? DateTime.utc(2026, 1, 1),
      messages: [ChatMessage(id: 'm1', role: MessageRole.user, content: 'hi', createdAt: DateTime.utc(2026))],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('legacy chat migration, attachment encryption, index deletion and missing key', () async {
    SharedPreferences.setMockInitialValues({});
    final root = _tempDir();
    final chats = await Directory('${root.path}/conversations').create();
    final file = await File('${chats.path}/c_x.json').writeAsString(jsonEncode(_conversation('x').toJson()));
    final attachments = await Directory('${root.path}/attachments').create();
    final legacy = await File('${attachments.path}/123_note.txt').writeAsString('unique secret');
    final storage = await StorageService.open(conversationsDir: chats);
    expect(latin1.decode(await file.readAsBytes()), isNot(contains('Conversation x')));
    expect(utf8.decode(await storage.files.attachment(legacy.path)), 'unique secret');
    final bytes = await legacy.readAsBytes();
    expect(latin1.decode(bytes), isNot(contains('unique secret')));
    bytes.last ^= 1;
    await legacy.writeAsBytes(bytes);
    await expectLater(storage.files.attachment(legacy.path), throwsA(anything));
    await expectLater(storage.files.attachment(file.path), throwsA(anything));
    final stored = await storage.files.store(utf8.encode('draft'));
    expect(utf8.decode(await storage.files.attachment(stored)), 'draft');
    await File('${chats.path}/encrypted.v1').delete();
    final next = await StorageService.open(conversationsDir: chats);
    expect((await next.loadSummaries()).single.$1.id, 'x');
    await next.deleteConversationFile('x');
    expect(await File('${chats.path}/history.index').exists(), isFalse);
    FlutterSecureStorage.setMockInitialValues({});
    await expectLater(StorageService.open(conversationsDir: chats), throwsStateError);
  });
  test('legacy URL secrets are removed and unbound keys are refused', () async {
    FlutterSecureStorage.setMockInitialValues({'apiKey.old': 'unbound'});
    SharedPreferences.setMockInitialValues({
      'providers.v1': jsonEncode([
        {'id': 'old', 'baseUrl': 'https://example.org/api?token=secret#fragment'}
      ])
    });
    final storage = await StorageService.open(conversationsDir: _tempDir());
    expect(storage.loadProviders().single.baseUrl, 'https://example.org/api');
    expect(await storage.readApiKey('old', origin: 'https://example.org'), isNull);
  });
  test('restart retires uncommitted and replaced key slots without losing the committed key', () async {
    final dir = _tempDir();
    const url = 'https://example.org';
    SharedPreferences.setMockInitialValues({
      'providers.v1': jsonEncode([
        {'id': 'p', 'baseUrl': url, 'slot': 'p.a'}
      ])
    });
    final first = await StorageService.open(conversationsDir: dir);
    await first.writeApiKey('p.a', 'old', origin: url);
    await first.writeApiKey('p.b', 'staged', origin: url);
    final second = await StorageService.open(conversationsDir: dir);
    expect(await second.readApiKey('p', origin: url), 'old');
    expect(await second.readApiKey('p.b', origin: url), isNull);
    await second.writeApiKey('p.c', 'new', origin: url);
    await (await SharedPreferences.getInstance()).setString(
        'providers.v1',
        jsonEncode([
          {'id': 'p', 'baseUrl': url, 'slot': 'p.c'}
        ]));
    final last = await StorageService.open(conversationsDir: dir);
    expect(await last.readApiKey('p', origin: url), 'new');
    expect(await last.readApiKey('p.a', origin: url), isNull);
  });
  test('providers round trip through preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    await storage.saveProviders([]);
    expect(storage.loadProviders(), isEmpty);
  });

  test('keeps healthy providers and preserves malformed data before a save', () async {
    final raw = jsonEncode([
      {'id': 'usable', 'name': 'Local'},
      {'id': 42}
    ]);
    SharedPreferences.setMockInitialValues({'providers.v1': raw});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    expect(storage.loadProviders().single.id, 'usable');
    await storage.saveProviders(storage.loadProviders());
    final prefs = await SharedPreferences.getInstance();
    final backup = prefs.getKeys().singleWhere((key) => key.startsWith('providers.recovery.'));
    expect(prefs.getString(backup), 'vault:$backup');
    expect(utf8.decode(storage.files.read(File('${storage.files.root.parent.path}/$backup'))), raw);
  });

  test('conversation IDs and attachment cleanup stay inside owned directories', () async {
    SharedPreferences.setMockInitialValues({});
    final root = _tempDir();
    final storage = await StorageService.open(conversationsDir: Directory('${root.path}/conversations'));
    await expectLater(storage.deleteConversationFile('../outside'), throwsFormatException);
    final outside = await File('${root.path}/keep.txt').writeAsString('keep');
    final dir = await Directory('${root.path}/attachments').create();
    final inside = await File('${dir.path}/remove.txt').writeAsString('remove');
    await storage.deleteOwnedAttachment(outside.path);
    await storage.deleteOwnedAttachment(inside.path);
    expect(await outside.exists(), isTrue);
    expect(await inside.exists(), isFalse);
  });

  test('active selections round trip', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    await storage.setActiveProvider('p1');
    await storage.setActiveModel('m1');
    await storage.setActiveConversation('c1');
    expect(storage.activeProviderId, 'p1');
    expect(storage.activeModel, 'm1');
    expect(storage.activeConversationId, 'c1');
  });

  test('conversations persist as individual files, sorted newest first', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = _tempDir();
    final storage = await StorageService.open(conversationsDir: dir);

    await storage.saveConversation(_conversation('older', updatedAt: DateTime.utc(2026, 1, 1)));
    await storage.saveConversation(_conversation('newer', updatedAt: DateTime.utc(2026, 3, 1)));

    final loaded = storage.loadConversations();
    expect(loaded.map((c) => c.id), ['newer', 'older']);
    expect(loaded.first.messages.single.content, 'hi');

    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')), hasLength(2));
  });

  test('saving a conversation updates only its own file', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    await storage.saveConversation(_conversation('c1', updatedAt: DateTime.utc(2026, 1, 1)));
    final updated = _conversation('c1', updatedAt: DateTime.utc(2026, 2, 2));
    await storage.saveConversation(updated);

    final loaded = storage.loadConversations();
    expect(loaded, hasLength(1));
    expect(loaded.single.updatedAt, DateTime.utc(2026, 2, 2));
  });

  test('overlapping saves and deletion finish in request order', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    final original = _conversation('concurrent');
    await Future.wait([
      storage.saveConversation(original),
      storage.saveConversation(original.copyWith(title: 'updated')),
    ]);
    expect(storage.loadConversations().single.title, 'updated');
    await Future.wait([storage.saveConversation(original), storage.deleteConversationFile(original.id)]);
    expect(storage.loadConversations(), isEmpty);
  });

  test('deleting a conversation removes its file', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = _tempDir();
    final storage = await StorageService.open(conversationsDir: dir);
    await storage.saveConversation(_conversation('c1'));
    await storage.deleteConversationFile('c1');
    expect(storage.loadConversations(), isEmpty);
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')), isEmpty);
  });

  test('a corrupt conversation file is skipped and never takes down the rest', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = _tempDir();
    final storage = await StorageService.open(conversationsDir: dir);
    await storage.saveConversation(_conversation('good'));
    File('${dir.path}${Platform.pathSeparator}c_bad.json').writeAsStringSync('{broken json');
    File('${dir.path}${Platform.pathSeparator}stranger.json').writeAsStringSync('"not a conversation"');

    final loaded = storage.loadConversations();
    expect(loaded, hasLength(1));
    expect(loaded.single.id, 'good');
    expect(await File('${dir.path}/c_bad.json').exists(), isTrue);
  });

  test('legacy shared_preferences conversations are migrated to files once', () async {
    final legacy = jsonEncode([_conversation('legacy1').toJson(), _conversation('legacy2').toJson()]);
    SharedPreferences.setMockInitialValues({StorageService.legacyConversationsKey: legacy});
    final dir = _tempDir();

    final storage = await StorageService.open(conversationsDir: dir);
    final loaded = storage.loadConversations();
    expect(loaded.map((c) => c.id).toSet(), {'legacy1', 'legacy2'});

    expect(SharedPreferences.getInstance().then((prefs) => prefs.getString(StorageService.legacyConversationsKey)),
        completion(isNull));
    final reopened = await StorageService.open(conversationsDir: dir);
    expect(reopened.loadConversations(), hasLength(2));
  });

  test('migration resumes beside an already migrated conversation', () async {
    final existing = _conversation('first').copyWith(title: 'newer title');
    final legacy = [existing.copyWith(title: 'old title').toJson(), _conversation('second').toJson()];
    SharedPreferences.setMockInitialValues({StorageService.legacyConversationsKey: jsonEncode(legacy)});
    final dir = _tempDir();
    await File('${dir.path}/c_first.json').writeAsString(jsonEncode(existing.toJson()));
    final storage = await StorageService.open(conversationsDir: dir);
    final loaded = storage.loadConversations();
    expect(loaded.map((item) => item.id), unorderedEquals(['first', 'second']));
    expect(loaded.singleWhere((item) => item.id == 'first').title, 'newer title');
  });

  test('unexpected legacy shapes are handled defensively on migration', () async {
    SharedPreferences.setMockInitialValues(
        {StorageService.legacyConversationsKey: '[{"id":"ok","messages":[{"id":"m"}]}, 42, null]'});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    final loaded = storage.loadConversations();
    expect(loaded, hasLength(1));
    expect(loaded.single.messages.single.id, 'm');
    await storage.deleteConversationFile('ok');
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString(StorageService.legacyConversationsKey)!), [42, null]);
  });

  test('conversation with attachment metadata round trips through files', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    final conversation = Conversation(
      id: 'c1',
      title: 'with files',
      updatedAt: DateTime.utc(2026),
      messages: [
        ChatMessage(
          id: 'm1',
          role: MessageRole.user,
          content: '',
          createdAt: DateTime.utc(2026),
          attachments: [MessageAttachment(name: 'a.png', mimeType: 'image/png', isImage: true, path: '/x/a.png')],
        ),
      ],
    );
    await storage.saveConversation(conversation);
    final loaded = storage.loadConversations();
    expect(loaded.single.messages.single.attachments.single.name, 'a.png');
    expect(loaded.single.messages.single.attachments.single.isImage, isTrue);
  });

  test('ui scale settings round trip with clamping', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.open(conversationsDir: _tempDir());
    expect(storage.uiScale, 1.0);
    await storage.setUiScale(1.2);
    expect(storage.uiScale, 1.2);
    await storage.setUiScale(99);
    expect(storage.uiScale, lessThanOrEqualTo(1.35));
  });
}
