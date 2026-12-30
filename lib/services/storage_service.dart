import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/conversation.dart';
import '../models/provider_config.dart';
import '../theme/app_theme.dart';
import 'private_files.dart';
import 'package:local_auth/local_auth.dart';

class StorageService {
  StorageService(this._prefs, this._secure, this._conversationDirectory, this.files);

  final PrivateFiles files;

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;
  final Directory _conversationDirectory;

  static const _providersKey = 'providers.v1';
  static const _legacyConversationsKey = 'conversations.v1';
  static const _activeProviderKey = 'activeProvider.v1';
  static const _activeModelKey = 'activeModel.v1';
  static const _activeConversationKey = 'activeConversation.v1';
  static const _uiScaleKey = 'ui.textScale.v1';

  @visibleForTesting
  static const legacyConversationsKey = _legacyConversationsKey;

  static Future<StorageService> open({Directory? conversationsDir}) async {
    final directory = conversationsDir ??
        Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}conversations');
    await directory.create(recursive: true);
    const secure = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
    final files = await PrivateFiles.open(directory, secure);
    await Isolate.run(() => files.migrate(directory));
    final storage = StorageService(await SharedPreferences.getInstance(), secure, directory, files);
    await storage._migrateLegacyConversations();
    await storage._recoverProviders();
    return storage;
  }

  Future<void> _recoverProviders() async {
    final list = loadProviders();
    final damaged = _damagedProviderData != null;
    for (final name in _prefs.getKeys().where((n) => n.startsWith('providers.recovery.')).toList()) {
      if (!RegExp(r'^providers\.recovery\.\d+$').hasMatch(name)) continue;
      final value = _prefs.getString(name);
      if (value != null && !value.startsWith('vault:')) {
        await _backup(name, value);
      }
    }
    final clean = [
      for (final p in list)
        p.copyWith(
            baseUrl: p.baseUrl.split(RegExp('[?#]')).first.replaceFirst(
                RegExp(r'^(?:[^/]+://)?[^/]*@'), p.baseUrl.contains('://') ? '${p.baseUrl.split("://").first}://' : ''))
    ];
    if (damaged || list.indexed.any((e) => e.$2.baseUrl != clean[e.$1].baseUrl)) await saveProviders(clean);
    if (damaged || !_prefs.containsKey(_providersKey)) return;
    try {
      final used = clean.map((p) => 'apiKey.${p.credential}').toSet();
      for (final name in (await _secure.readAll()).keys) {
        if (name.startsWith('apiKey.') &&
            !used.contains(name) &&
            (!_prefs.getKeys().any((k) => k.startsWith('providers.recovery.')) || name.split('.').length == 3)) {
          await _secure.delete(key: name);
        }
      }
    } catch (_) {
      if (kDebugMode) debugPrint('Credential cleanup deferred.');
    }
  }

  String? _damagedProviderData;

  List<ProviderConfig> loadProviders() {
    final raw = _prefs.getString(_providersKey);
    if (raw == null || raw.isEmpty) return [];
    final providers = <ProviderConfig>[];
    try {
      for (final item in jsonDecode(raw) as List) {
        try {
          providers.add(ProviderConfig.fromJson(item as Map<String, dynamic>));
        } catch (_) {
          _damagedProviderData = raw;
        }
      }
    } catch (_) {
      _damagedProviderData = raw;
    }
    return providers;
  }

  Future<void> _backup(String name, String value) async {
    final file = File('${_conversationDirectory.path}/$name');
    files.write(file, utf8.encode(value));
    await _checkPreference(_prefs.setString(name, 'vault:$name'));
  }

  Future<void> saveProviders(List<ProviderConfig> providers) async {
    final damaged = _damagedProviderData;
    if (damaged != null) {
      await _backup('providers.recovery.${DateTime.now().microsecondsSinceEpoch}', damaged);
      _damagedProviderData = null;
    }
    try {
      await _checkPreference(_prefs.setString(_providersKey, jsonEncode([for (final p in providers) p.toJson()])));
    } catch (_) {
      await _prefs.reload();
      rethrow;
    }
  }

  File _conversationFile(String id) {
    if (id.isEmpty || id.contains(RegExp(r'[\\/:*?"<>|\x00-\x1f]'))) {
      throw const FormatException('Invalid conversation ID');
    }
    return File('${_conversationDirectory.path}${Platform.pathSeparator}c_$id.json');
  }

  Iterable<Map<String, dynamic>> _records(String directory) sync* {
    for (final file in Directory(directory).listSync(followLinks: false).whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.startsWith('c_') || !name.endsWith('.json')) continue;
      try {
        final record = jsonDecode(utf8.decode(files.read(file))) as Map<String, dynamic>;
        if ('c_${record['id']}.json' == name) yield record;
      } catch (error) {
        if (kDebugMode) debugPrint('Ignoring unreadable conversation.');
      }
    }
  }

  @visibleForTesting
  List<Conversation> loadConversations() => _records(_conversationDirectory.path).map(Conversation.fromJson).toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Future<List<(Conversation, Set<String>)>> loadSummaries() {
    final path = _conversationDirectory.path;
    final vault = files;
    return Isolate.run(() {
      final summaries = <(Conversation, Set<String>)>[];
      final directory = Directory(path);
      final index = File('$path/history.index');
      Map<String, dynamic> previous = {};
      try {
        if (index.existsSync()) previous = jsonDecode(utf8.decode(vault.read(index))) as Map<String, dynamic>;
      } catch (_) {}
      var complete = true;
      final next = <String, dynamic>{};
      for (final file in directory.listSync(followLinks: false).whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (!name.startsWith('c_') || !name.endsWith('.json')) continue;
        try {
          final stat = file.statSync();
          final stamp = [stat.modified.microsecondsSinceEpoch, stat.size].join('/');
          final cached = previous[name];
          Map<String, dynamic>? summary;
          if (cached is Map && cached['stamp'] == stamp && cached['summary'] is Map<String, dynamic>) {
            final candidate = cached['summary'] as Map<String, dynamic>;
            if (candidate['paths'] is List && 'c_${candidate['id']}.json' == name) summary = candidate;
          }
          if (summary == null) {
            final record = jsonDecode(utf8.decode(vault.read(file))) as Map<String, dynamic>;
            if ('c_${record['id']}.json' != name) {
              complete = false;
              continue;
            }
            final messages = record.remove('messages');
            final paths = <String>{
              if (messages is List)
                for (final message in messages.whereType<Map>())
                  if (message['attachments'] is List)
                    for (final attachment in (message['attachments'] as List).whereType<Map>())
                      if (attachment['path'] is String) attachment['path'] as String,
            };
            record.remove('systemPrompt');
            summary = {...record, 'paths': paths.toList()};
          }
          summaries.add((Conversation.fromJson(summary), (summary['paths'] as List).whereType<String>().toSet()));
          next[name] = {'stamp': stamp, 'summary': summary};
        } catch (error) {
          complete = false;
        }
      }
      try {
        vault.write(index, utf8.encode(jsonEncode(next)));
      } catch (error) {
        if (kDebugMode) debugPrint('Could not cache the history index.');
      }
      if (complete && vault.root.existsSync() && !FileSystemEntity.isLinkSync(vault.root.path)) {
        final used = summaries.expand((pair) => pair.$2).map((p) => File(p).absolute.uri.normalizePath()).toSet();
        final cutoff = DateTime.now().subtract(const Duration(days: 2));
        for (final file in vault.root.listSync(followLinks: false).whereType<File>()) {
          if (!RegExp(r'^\d+_').hasMatch(file.uri.pathSegments.last) ||
              used.contains(file.absolute.uri.normalizePath())) {
            continue;
          }
          try {
            if (file.lastModifiedSync().isBefore(cutoff)) file.deleteSync();
          } on FileSystemException {
            continue;
          }
        }
      }
      return summaries..sort((a, b) => b.$1.updatedAt.compareTo(a.$1.updatedAt));
    });
  }

  Future<Conversation> readConversation(String id) {
    final path = _conversationFile(id).path;
    final vault = files;
    return Isolate.run(() {
      final chat = Conversation.fromJson(jsonDecode(utf8.decode(vault.read(File(path)))));
      if (chat.id != id) throw const FormatException('Invalid conversation record.');
      return chat;
    });
  }

  Future<void> deleteOwnedAttachment(String path) async {
    final directory = files.root;
    final file = File(path);
    if (!await directory.exists() || !await file.exists()) return;
    if (await FileSystemEntity.type(directory.path, followLinks: false) != FileSystemEntityType.directory ||
        await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) {
      return;
    }
    final root = await directory.resolveSymbolicLinks();
    final resolved = File(await file.resolveSymbolicLinks());
    if (await FileSystemEntity.identical(root, resolved.parent.path)) await resolved.delete();
  }

  Future<void> _pendingFileOperation = Future<void>.value();

  Future<void> _queueFileOperation(Future<void> Function() operation) {
    final result = _pendingFileOperation.then((_) => operation());
    _pendingFileOperation = result.catchError((Object _) {});
    return result;
  }

  static Future<void> _save(PrivateFiles vault, File file, Conversation chat) =>
      Isolate.run(() => vault.write(file, utf8.encode(jsonEncode(chat.toJson()))));
  Future<void> saveConversation(Conversation conversation) => _queueFileOperation(() async {
        final file = _conversationFile(conversation.id);
        final vault = files;
        await _save(vault, file, conversation);
      });

  Future<void> deleteConversationFile(String id) => _queueFileOperation(() async {
        final file = _conversationFile(id);
        final temporary = File('${file.path}.tmp');
        if (await temporary.exists()) await temporary.delete();
        final index = File('${_conversationDirectory.path}/history.index');
        if (await index.exists()) await index.delete();
        final type = await FileSystemEntity.type(file.path, followLinks: false);
        if (type != FileSystemEntityType.notFound) await file.delete();
      });

  Future<void> _migrateLegacyConversations() async {
    final legacy = _prefs.getString(_legacyConversationsKey);
    if (legacy == null || legacy.isEmpty) return;
    try {
      final decoded = jsonDecode(legacy);
      if (decoded is! List) return;
      final remaining = <dynamic>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic> || item['id'] is! String) {
          remaining.add(item);
          continue;
        }
        try {
          final conversation = Conversation.fromJson(item);
          final file = _conversationFile(conversation.id);
          if (await file.exists()) {
            final saved = await readConversation(conversation.id);
            if (saved.id != conversation.id) remaining.add(item);
          } else {
            await saveConversation(conversation);
          }
        } catch (error) {
          remaining.add(item);
          if (kDebugMode) debugPrint('Could not migrate a legacy conversation.');
        }
      }
      if (remaining.isEmpty) {
        await _prefs.remove(_legacyConversationsKey);
      } else if (remaining.length < decoded.length) {
        await _prefs.setString(_legacyConversationsKey, jsonEncode(remaining));
      }
    } catch (error) {
      if (kDebugMode) debugPrint('Could not migrate legacy conversations.');
    }
  }

  Future<String?> readApiKey(String providerId, {String? origin}) async {
    try {
      final slot = loadProviders().where((p) => p.id == providerId).firstOrNull?.credential ?? providerId;
      final value = await _secure.read(key: 'apiKey.$slot');
      if (value == null || !value.startsWith('PocketCode/v1\n')) return null;
      final record = jsonDecode(value.substring('PocketCode/v1\n'.length)) as Map;
      if (origin != null && record['origin'] != origin) return null;
      return record['key'] as String;
    } catch (error) {
      if (kDebugMode) debugPrint('Secure storage read failed.');
      return null;
    }
  }

  Future<void> writeApiKey(String providerId, String value, {String? origin}) async {
    try {
      final trimmed = value.trim();
      if (trimmed.isEmpty) {
        await _secure.delete(key: 'apiKey.$providerId');
      } else {
        final record = origin == null ? trimmed : 'PocketCode/v1\n${jsonEncode({'origin': origin, 'key': trimmed})}';
        await _secure.write(key: 'apiKey.$providerId', value: record);
      }
    } catch (error) {
      if (kDebugMode) debugPrint('Secure storage write failed.');
      rethrow;
    }
  }

  Future<void> deleteApiKey(String providerId) async {
    try {
      await _secure.delete(key: 'apiKey.$providerId');
    } catch (error) {
      if (kDebugMode) debugPrint('Secure storage delete failed.');
      rethrow;
    }
  }

  String? get activeProviderId => _prefs.getString(_activeProviderKey);
  String? get activeModel => _prefs.getString(_activeModelKey);
  String? get activeConversationId => _prefs.getString(_activeConversationKey);

  Future<void> _checkPreference(Future<bool> write) async {
    if (!await write) throw StateError('Could not save preference.');
  }

  Future<void> setActiveProvider(String id) => _checkPreference(_prefs.setString(_activeProviderKey, id));
  Future<void> setActiveModel(String model) => _checkPreference(_prefs.setString(_activeModelKey, model));
  Future<void> setActiveConversation(String id) => _checkPreference(_prefs.setString(_activeConversationKey, id));

  bool get locked => _prefs.getBool('lock') ?? false;
  bool get extras => _prefs.getBool('extras') ?? true;
  Future<void> setLock(bool value) => _checkPreference(_prefs.setBool('lock', value));
  Future<void> setExtras(bool value) => _checkPreference(_prefs.setBool('extras', value));
  Future<bool> authenticate() async {
    try {
      return await LocalAuthentication().authenticate(localizedReason: 'Verify your identity to access PocketCode');
    } catch (_) {
      return false;
    }
  }

  bool get darkMode => _prefs.getBool('ui.darkMode.v1') ?? false;

  Future<void> setDarkMode(bool value) => _checkPreference(_prefs.setBool('ui.darkMode.v1', value));

  double get uiScale {
    final value = _prefs.getDouble(_uiScaleKey) ?? AppTheme.defaultTextScale;
    return value.clamp(AppTheme.minTextScale, AppTheme.maxTextScale);
  }

  Future<void> setUiScale(double value) {
    final clamped = value.clamp(AppTheme.minTextScale, AppTheme.maxTextScale);
    return _checkPreference(_prefs.setDouble(_uiScaleKey, clamped));
  }
}
