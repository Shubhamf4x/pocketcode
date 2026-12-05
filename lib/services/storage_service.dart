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

class StorageService {
  StorageService(this._prefs, this._secure, this._conversationDirectory);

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
    final storage = StorageService(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true)),
      directory,
    );
    await storage._migrateLegacyConversations();
    return storage;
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

  Future<void> saveProviders(List<ProviderConfig> providers) async {
    final damaged = _damagedProviderData;
    if (damaged != null) {
      final backedUp = await _prefs.setString('providers.recovery.${DateTime.now().microsecondsSinceEpoch}', damaged);
      if (!backedUp) throw StateError('Could not preserve damaged provider records.');
      _damagedProviderData = null;
    }
    final saved = await _prefs.setString(_providersKey, jsonEncode([for (final provider in providers) provider.toJson()]));
    if (!saved) throw StateError('Could not save providers.');
  }

  File _conversationFile(String id) {
    if (id.isEmpty || id.contains(RegExp(r'[\\/:*?"<>|\x00-\x1f]'))) {
      throw const FormatException('Invalid conversation ID');
    }
    return File('${_conversationDirectory.path}${Platform.pathSeparator}c_$id.json');
  }

  static Iterable<Map<String, dynamic>> _records(String directory) sync* {
    for (final file in Directory(directory).listSync(followLinks: false).whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.startsWith('c_') || !name.endsWith('.json')) continue;
      try {
        final record = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        if ('c_${record['id']}.json' == name) yield record;
      } catch (error) {
        debugPrint('Ignoring unreadable conversation $name: $error');
      }
    }
  }

  @visibleForTesting
  List<Conversation> loadConversations() =>
      _records(_conversationDirectory.path).map(Conversation.fromJson).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Future<List<(Conversation, Set<String>)>> loadSummaries() {
    final path = _conversationDirectory.path;
    return Isolate.run(() {
      final summaries = <(Conversation, Set<String>)>[];
      final directory = Directory(path);
      final index = File('$path/history.index');
      Map<String, dynamic> previous = {};
      try {
        if (index.existsSync()) previous = jsonDecode(index.readAsStringSync()) as Map<String, dynamic>;
      } catch (_) {
      }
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
            final record = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
            if ('c_${record['id']}.json' != name) continue;
            final messages = record.remove('messages');
            final paths = <String>{
              if (messages is List)
                for (final message in messages.whereType<Map>())
                  if (message['attachments'] is List)
                    for (final attachment in (message['attachments'] as List).whereType<Map>())
                      if (attachment['path'] is String) attachment['path'] as String,
            };
            summary = {...record, 'paths': paths.toList()};
          }
          summaries.add((Conversation.fromJson(summary), (summary['paths'] as List).whereType<String>().toSet()));
          next[name] = {'stamp': stamp, 'summary': summary};
        } catch (error) {
          debugPrint('Ignoring unreadable conversation summary: $error');
        }
      }
      try {
        final temp = File('${index.path}.tmp');
        temp.writeAsStringSync(jsonEncode(next), flush: true);
        temp.renameSync(index.path);
      } catch (error) {
        debugPrint('Could not cache the history index: $error');
      }
      return summaries..sort((a, b) => b.$1.updatedAt.compareTo(a.$1.updatedAt));
    });
  }

  Future<Conversation> readConversation(String id) {
    final path = _conversationFile(id).path;
    return Isolate.run(() => Conversation.fromJson(jsonDecode(File(path).readAsStringSync())));
  }

  Future<void> deleteOwnedAttachment(String path) async {
    final directory = Directory('${_conversationDirectory.parent.path}/attachments');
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

  Future<void> saveConversation(Conversation conversation) => _queueFileOperation(() async {
        final file = _conversationFile(conversation.id);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(jsonEncode(conversation.toJson()), flush: true);
        await temporary.rename(file.path);
      });

  Future<void> deleteConversationFile(String id) => _queueFileOperation(() async {
        final file = _conversationFile(id);
        final temporary = File('${file.path}.tmp');
        if (await temporary.exists()) await temporary.delete();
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
            final saved = Conversation.fromJson(jsonDecode(await file.readAsString()));
            if (saved.id != conversation.id) remaining.add(item);
          } else {
            await saveConversation(conversation);
          }
        } catch (error) {
          remaining.add(item);
          debugPrint('Could not migrate a legacy conversation: $error');
        }
      }
      if (remaining.isEmpty) {
        await _prefs.remove(_legacyConversationsKey);
      } else if (remaining.length < decoded.length) {
        await _prefs.setString(_legacyConversationsKey, jsonEncode(remaining));
      }
    } catch (error) {
      debugPrint('Could not migrate legacy conversations: $error');
    }
  }

  Future<String?> readApiKey(String providerId, {String? origin}) async {
    try {
      final value = await _secure.read(key: 'apiKey.$providerId');
      if (value == null || !value.startsWith('PocketCode/v1\n')) return value;
      final record = jsonDecode(value.substring('PocketCode/v1\n'.length)) as Map;
      if (origin != null && record['origin'] != origin) return null;
      return record['key'] as String;
    } catch (error) {
      debugPrint('Secure storage read failed: $error');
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
      debugPrint('Secure storage write failed: $error');
      rethrow;
    }
  }

  Future<void> deleteApiKey(String providerId) async {
    try {
      await _secure.delete(key: 'apiKey.$providerId');
    } catch (error) {
      debugPrint('Secure storage delete failed: $error');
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
