import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../models/provider_config.dart';
import '../services/api_client.dart';
import '../services/storage_service.dart';
import '../utils/endpoint_utils.dart';

class AppController extends ChangeNotifier {
  AppController(this.storage, {ApiClient? apiClient})
      : api = apiClient ?? ApiClient(readAttachment: (path) => storage.files.attachment(path)) {
    api.onExtra = () {
      followingUp = true;
      _notify();
    };
  }
  bool followingUp = false;

  static const _streamFlushInterval = Duration(milliseconds: 60);
  static const _dirtyFlushInterval = Duration(milliseconds: 1500);
  static const _maxRetryAttempts = 3;
  static const _retryDelays = <Duration>[Duration(milliseconds: 800), Duration(milliseconds: 2000)];

  final ApiClient api;
  final StorageService storage;

  List<ProviderConfig> providers = <ProviderConfig>[];
  List<Conversation> conversations = <Conversation>[];
  String? activeProviderId;
  String? activeModel;
  String? activeConversationId;
  bool ready = false;
  bool sending = false;
  String? errorMessage;

  bool darkMode = false;

  Future<void> toggleTheme() async {
    darkMode = !darkMode;
    final selected = darkMode;
    _notify();
    await _guard(() => storage.setDarkMode(selected));
  }

  double _uiScale = 1.0;

  double get uiScale => _uiScale;

  Future<void> setUiScale(double value) async {
    final clamped = value.clamp(0.85, 1.35);
    if ((clamped - _uiScale).abs() < 0.001) return;
    _uiScale = clamped;
    _notify();
    await _guard(() => storage.setUiScale(clamped));
  }

  StreamSubscription<ChatDelta>? _subscription;
  Completer<void>? _streamDone;
  bool _cancelRequested = false;
  String? _assistantId;
  Future<void>? _generation;
  String? _lastStreamFailure;
  bool _disposed = false;
  Timer? _flushTimer;
  Timer? _persistTimer;
  final StringBuffer _pendingText = StringBuffer();
  final Set<String> _dirtyConversationIds = <String>{};

  ProviderConfig? get activeProvider => providers.where((item) => item.id == activeProviderId).firstOrNull;

  Conversation? get activeConversation => conversations.where((item) => item.id == activeConversationId).firstOrNull;

  Future<void> initialize() async {
    try {
      darkMode = storage.darkMode;
      providers = storage.loadProviders();
      final summaries = await storage.loadSummaries();
      conversations = [for (final (summary, _) in summaries) summary];
      for (final (summary, paths) in summaries) {
        _unloaded[summary.id] = paths;
      }
      activeProviderId = storage.activeProviderId;
      activeModel = storage.activeModel;
      activeConversationId = storage.activeConversationId;
      _uiScale = storage.uiScale;
      if (activeProviderId == null || !providers.any((provider) => provider.id == activeProviderId)) {
        activeProviderId = providers.isEmpty ? null : providers.first.id;
      }
      if (activeConversationId == null ||
          !conversations.any((conversation) => conversation.id == activeConversationId)) {
        activeConversationId = conversations.isEmpty ? null : conversations.first.id;
      }
      if (activeConversationId != null) await _hydrate(activeConversationId!);
      final provider = activeProvider;
      if (provider == null || !provider.models.contains(activeModel)) {
        activeModel = provider?.models.firstOrNull;
        if (provider != null && provider.models.contains(provider.activeModel)) activeModel = provider.activeModel;
      }
    } catch (error) {
      errorMessage = 'Could not load saved data.';
      providers = <ProviderConfig>[];
      conversations = <Conversation>[];
    } finally {
      ready = true;
      _notify();
    }
  }

  Future<void> selectProvider(String id) async {
    if (sending || !providers.any((provider) => provider.id == id)) return;
    activeProviderId = id;
    final provider = activeProvider;
    if (provider != null) {
      activeModel = provider.activeModel ?? (provider.models.isEmpty ? null : provider.models.first);
    }
    await _guard(() async {
      await storage.setActiveProvider(id);
      final model = activeModel;
      if (model != null) await storage.setActiveModel(model);
    });
    _notify();
  }

  Future<void> selectModel(String model) async {
    if (sending || model.trim().isEmpty) return;
    final provider = activeProvider;
    if (provider == null || !provider.models.contains(model)) return;
    try {
      await updateProvider(provider.copyWith(activeModel: model));
    } catch (error) {
      storageError = 'Could not save model selection.';
      _notify();
      return;
    }
    activeModel = model;
    await _guard(() => storage.setActiveModel(model));
    _notify();
  }

  final _unloaded = <String, Set<String>>{};
  final _deleting = <String>{};
  final _discardedPaths = <String, Set<String>>{};
  int _selection = 0;
  String? storageError;

  Future<bool> _hydrate(String id) async {
    if (!_unloaded.containsKey(id)) return true;
    try {
      var chat = await storage.readConversation(id);
      final index = conversations.indexWhere((item) => item.id == id);
      if (index < 0) return false;
      if (_unloaded.remove(id) == null) return true;
      if (chat.messages.any((item) => item.status == MessageStatus.streaming)) {
        chat = chat.copyWith(messages: [
          for (final message in chat.messages)
            if (message.status == MessageStatus.streaming)
              message.copyWith(status: MessageStatus.canceled)
            else
              message,
        ]);
        _dirtyConversationIds.add(id);
      }
      conversations = [...conversations]..[index] = chat;
      await _persistDirtyConversations();
      return true;
    } catch (error) {
      storageError = 'Could not open conversation.';
      _notify();
      return false;
    }
  }

  Future<void> selectConversation(String id) async {
    if (sending || !conversations.any((conversation) => conversation.id == id)) return;
    if (id == activeConversationId && !_unloaded.containsKey(id)) return;
    final selection = ++_selection;
    if (!await _hydrate(id) || selection != _selection || sending || _deleting.contains(id)) return;
    activeConversationId = id;
    await _guard(() => storage.setActiveConversation(id));
    _notify();
  }

  Future<void> addConversation() async {
    if (sending) return;
    await _createConversation();
  }

  Future<void> _createConversation() async {
    _selection++;
    final now = DateTime.now();
    final conversation = Conversation(
      id: _id(),
      title: 'New conversation',
      updatedAt: now,
      messages: const <ChatMessage>[],
    );
    conversations = [conversation, ...conversations];
    activeConversationId = conversation.id;
    _dirtyConversationIds.add(conversation.id);
    await _flushDirtyConversations();
    await _guard(() => storage.setActiveConversation(conversation.id));
    _notify();
  }

  Future<void> updateConversationSettings({required String systemPrompt, required double temperature}) async {
    final conversation = activeConversation;
    if (sending ||
        conversation == null ||
        _unloaded.containsKey(conversation.id) ||
        _deleting.contains(conversation.id)) {
      return;
    }
    _replaceConversation(conversation.copyWith(
      destination: conversation.messages.isEmpty && activeProvider != null
          ? _destination(activeProvider!)
          : conversation.destination,
      systemPrompt: systemPrompt,
      temperature: temperature.clamp(0.0, 2.0),
    ));
    await _persistDirtyConversations();
    _notify();
  }

  Future<void> deleteConversation(String id) async {
    if (sending || !_deleting.add(id)) return;
    _selection++;
    try {
      final removed = conversations.where((item) => item.id == id).firstOrNull;
      if (removed == null) return;
      final paths = {...?_unloaded[id], ..._attachmentPaths(removed), ...?_discardedPaths[id]};
      await storage.deleteConversationFile(id);
      conversations = conversations.where((item) => item.id != id).toList();
      _dirtyConversationIds.remove(id);
      _unloaded.remove(id);
      _discardedPaths.remove(id);
      if (activeConversationId == id) {
        activeConversationId = null;
        if (conversations.isNotEmpty) await selectConversation(conversations.first.id);
      }
      await _cleanAttachments(paths);
    } catch (error) {
      storageError = 'Could not finish deleting the conversation.';
    } finally {
      _deleting.remove(id);
      _notify();
    }
  }

  Future<void> renameConversation(String id, String title) async {
    if (sending) return;
    final trimmed = title.trim();
    if (trimmed.isEmpty || _deleting.contains(id) || !await _hydrate(id) || _deleting.contains(id)) return;
    final conversation = conversations.where((item) => item.id == id).firstOrNull;
    if (conversation == null) return;
    _replaceConversation(conversation.copyWith(
        updatedAt: DateTime.now(), title: trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed));
    await _persistDirtyConversations();
    _notify();
  }

  Future<void> addOrEditProvider({
    ProviderConfig? existing,
    required String name,
    required String baseUrl,
    required String apiKey,
    required ProviderProtocol protocol,
    required List<String> models,
    required bool allowInsecureHttp,
    int? maxOutputTokens,
    int? contextWindow,
  }) async {
    final id = existing?.id ?? _id();
    final replaceKey = apiKey.trim().isNotEmpty || existing == null;
    final provider = ProviderConfig(
      slot: replaceKey ? '$id.${_id()}' : existing.credential,
      id: id,
      name: name.trim(),
      baseUrl: baseUrl.trim(),
      protocol: protocol,
      models: models,
      allowInsecureHttp: allowInsecureHttp,
      activeModel: models.contains(existing?.activeModel) ? existing?.activeModel : models.firstOrNull,
      maxOutputTokens: maxOutputTokens,
      contextWindow: contextWindow,
    );
    final endpoint = EndpointUtils.validate(provider.baseUrl, allowInsecureHttp: allowInsecureHttp);
    if (existing != null && apiKey.trim().isEmpty) {
      final previous = EndpointUtils.parseBase(existing.baseUrl, allowInsecureHttp: existing.allowInsecureHttp);
      if (previous.origin != endpoint.origin) {
        throw const EndpointException('Enter the API key for the new provider address.');
      }
    }
    if (apiKey.trim().isNotEmpty || existing == null) {
      await storage.writeApiKey(provider.credential, apiKey, origin: endpoint.origin);
    }
    final index = providers.indexWhere((item) => item.id == id);
    final updated = [...providers];
    if (index < 0) {
      updated.add(provider);
    } else {
      updated[index] = provider;
    }
    await storage.saveProviders(updated);
    providers = updated;
    if (replaceKey && existing != null) await _guard(() => storage.deleteApiKey(existing.credential));
    if (activeProviderId == null || activeProviderId == id) {
      await selectProvider(id);
    }
    _notify();
  }

  Future<void> updateProvider(ProviderConfig provider) async {
    final index = providers.indexWhere((item) => item.id == provider.id);
    if (index < 0) return;
    final updated = [...providers]..[index] = provider;
    await storage.saveProviders(updated);
    providers = updated;
    _notify();
  }

  Future<void> deleteProvider(String id) async {
    if (sending) return;
    final oldSlot = providers.where((p) => p.id == id).firstOrNull?.credential ?? id;
    final remaining = providers.where((provider) => provider.id != id).toList();
    try {
      await storage.saveProviders(remaining);
    } catch (error) {
      storageError = 'Could not delete provider.';
      _notify();
      return;
    }
    providers = remaining;
    await _guard(() => storage.deleteApiKey(oldSlot));
    if (activeProviderId == id) {
      activeProviderId = providers.isEmpty ? null : providers.first.id;
      final provider = activeProvider;
      activeModel = provider?.activeModel ?? provider?.models.firstOrNull;
      if (provider != null) await selectProvider(provider.id);
    }
    _notify();
  }

  Future<List<String>> discoverModels(ProviderConfig provider) async {
    final key = await storage.readApiKey(provider.id,
            origin: EndpointUtils.parseBase(provider.baseUrl, allowInsecureHttp: provider.allowInsecureHttp).origin) ??
        '';
    final found = await api.discoverModels(provider, apiKey: key);
    final current = providers.where((item) => item.id == provider.id).firstOrNull;
    if (current == null || current.baseUrl != provider.baseUrl || current.protocol != provider.protocol) {
      throw const ApiException('Provider changed during discovery. Discover models again.');
    }
    final updated = current.copyWith(models: {...current.models, ...found}.toList()..sort());
    await updateProvider(updated);
    return updated.models;
  }

  Future<bool> Function(ProviderConfig, bool)? confirmHistory;
  String _destination(ProviderConfig p) => '${p.id}|${p.protocol.name}|${p.baseUrl}';
  bool needsConsent(Conversation? chat, ProviderConfig p) =>
      chat != null && (chat.messages.isNotEmpty || chat.systemPrompt.isNotEmpty) && chat.destination != _destination(p);
  Future<bool> approveHistory() async {
    final p = activeProvider;
    final chat = activeConversation;
    if (p == null || chat == null || sending) return false;
    if (!needsConsent(chat, p)) return true;
    if (await confirmHistory?.call(p, chat.messages.any((m) => m.attachments.isNotEmpty)) != true ||
        sending ||
        activeConversation != chat ||
        activeProvider != p ||
        _disposed) {
      return false;
    }
    _replaceConversation(chat.copyWith(destination: _destination(p)));
    return true;
  }

  Future<void> flush() {
    _flushPendingText();
    return _flushDirtyConversations();
  }

  Future<void> sendMessage(String text, {List<MessageAttachment> attachments = const <MessageAttachment>[]}) async {
    if (!canAcceptMessage) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return;
    final provider = activeProvider;
    final model = activeModel;
    if (provider == null || model == null || model.trim().isEmpty) {
      errorMessage = 'Choose a provider and model before sending.';
      _notify();
      return;
    }
    if (needsConsent(activeConversation, provider) && !await approveHistory()) return;
    sending = true;
    _cancelRequested = false;
    if (activeConversation == null) await _createConversation();
    final conversation = activeConversation;
    if (conversation == null || _cancelRequested || _disposed) {
      sending = false;
      _notify();
      return;
    }

    errorMessage = null;
    final user = ChatMessage(
      id: _id(),
      role: MessageRole.user,
      content: trimmed,
      createdAt: DateTime.now(),
      attachments: attachments,
    );
    final assistant = ChatMessage(
      id: _id(),
      role: MessageRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      status: MessageStatus.streaming,
    );
    _assistantId = assistant.id;
    _replaceConversation(conversation.copyWith(
      destination: _destination(provider),
      title: conversation.messages.isEmpty ? _title(trimmed, attachments) : conversation.title,
      updatedAt: DateTime.now(),
      messages: [...conversation.messages, user, assistant],
    ));
    await _persistDirtyConversations();
    _notify();
    await (_generation = _runStream(provider, model));
  }

  Future<void> retryLast() async {
    if (sending) return;
    final conversation = activeConversation;
    if (conversation == null) return;
    final cutoff = conversation.messages.lastIndexWhere((message) => message.role == MessageRole.user);
    if (cutoff < 0) return;
    final lastUser = conversation.messages[cutoff];
    if (lastUser.content.isEmpty && lastUser.attachments.isEmpty) return;
    if (activeProvider == null || (activeModel?.trim().isEmpty ?? true)) {
      errorMessage = 'Choose a provider and model before sending.';
      _notify();
      return;
    }
    if (needsConsent(conversation, activeProvider!) && !await approveHistory()) return;
    _replaceConversation(activeConversation!.copyWith(messages: conversation.messages.sublist(0, cutoff + 1)));
    await _beginAssistantReply();
  }

  Future<bool> editUserMessage(String messageId, String newText) async {
    if (sending) return false;
    final conversation = activeConversation;
    if (conversation == null) return false;
    final index = conversation.messages.indexWhere((message) => message.id == messageId);
    if (index < 0 || conversation.messages[index].role != MessageRole.user) return false;
    final original = conversation.messages[index];
    final trimmed = newText.trim();
    if (trimmed.isEmpty && original.attachments.isEmpty) return false;
    if (conversation.messages.take(index).any((message) => message.status == MessageStatus.streaming)) return false;

    final provider = activeProvider;
    final model = activeModel;
    if (provider == null || model == null || model.trim().isEmpty) {
      errorMessage = 'Choose a provider and model before sending.';
      _notify();
      return false;
    }

    if (needsConsent(conversation, provider) && !await approveHistory()) return false;
    _discardedPaths.putIfAbsent(conversation.id, () => {}).addAll(_attachmentPaths(conversation));
    final kept = conversation.messages.sublist(0, index);
    final editedUser = ChatMessage(
      id: _id(),
      role: MessageRole.user,
      content: trimmed,
      createdAt: DateTime.now(),
      attachments: original.attachments,
    );
    final assistant = ChatMessage(
      id: _id(),
      role: MessageRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      status: MessageStatus.streaming,
    );
    _assistantId = assistant.id;
    sending = true;
    _cancelRequested = false;
    errorMessage = null;
    _replaceConversation(conversation.copyWith(
      updatedAt: DateTime.now(),
      destination: _destination(provider),
      messages: [...kept, editedUser, assistant],
    ));
    await _persistDirtyConversations();
    _notify();
    await (_generation = _runStream(provider, model));
    return true;
  }

  Future<void> _beginAssistantReply() async {
    final provider = activeProvider;
    final conversation = activeConversation;
    final model = activeModel;
    if (provider == null || conversation == null || model == null) return;
    sending = true;
    _cancelRequested = false;
    errorMessage = null;
    final assistant = ChatMessage(
      id: _id(),
      role: MessageRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      status: MessageStatus.streaming,
    );
    _assistantId = assistant.id;
    _replaceConversation(
        conversation.copyWith(updatedAt: DateTime.now(), messages: [...conversation.messages, assistant]));
    _notify();
    await (_generation = _runStream(provider, model));
  }

  Future<void> _runStream(ProviderConfig provider, String model) async {
    _lastStreamFailure = null;
    try {
      for (var attempt = 1; attempt <= _maxRetryAttempts && !_cancelRequested && !_disposed; attempt++) {
        final retry = await _attemptStream(provider, model);
        if (!retry) break;
        if (attempt >= _maxRetryAttempts) {
          final error = _lastStreamFailure ?? 'Connection failed.';
          _updateAssistantById(_assistantId, (message) => message.copyWith(status: MessageStatus.error, error: error));
          errorMessage = error;
          await _persistDirtyConversations();
          break;
        }
        followingUp = true;
        _notify();
        await Future<void>.delayed(_retryDelays[attempt - 1]);
        if (_cancelRequested || _disposed) break;
      }
    } finally {
      followingUp = false;
      _flushTimer?.cancel();
      _flushTimer = null;
      _pendingText.clear();
      final subscription = _subscription;
      _subscription = null;
      _streamDone = null;
      _assistantId = null;
      if (subscription != null) unawaited(subscription.cancel().catchError((_) {}));
      _generation = null;
      sending = false;
      await _persistDirtyConversations();
      _notify();
    }
  }

  Future<bool> _attemptStream(ProviderConfig provider, String model) async {
    final done = Completer<void>();
    _streamDone = done;
    final assistantId = _assistantId;
    var hasText = false;
    Object? failure;
    if (assistantId == null) return false;

    void markFinalized(ChatMessage Function(ChatMessage) update) {
      _updateAssistantById(assistantId, update);
    }

    void handleFailure(Object error) {
      if (_cancelRequested || _disposed) {
        if (!done.isCompleted) done.complete();
        return;
      }
      _flushPendingText();
      failure = error;
      _lastStreamFailure =
          error is ApiException ? error.message : 'Request interrupted. Check your settings and retry.';
      if (!done.isCompleted) done.complete();
    }

    try {
      final key = await storage.readApiKey(provider.id,
              origin:
                  EndpointUtils.parseBase(provider.baseUrl, allowInsecureHttp: provider.allowInsecureHttp).origin) ??
          '';
      if (_cancelRequested || _disposed) return false;
      final conversation = activeConversation;
      if (conversation == null) return false;
      final stream = api.stream(
        provider: provider,
        apiKey: key,
        model: model,
        messages: conversation.messages,
        systemPrompt: conversation.systemPrompt,
        temperature: conversation.temperature,
      );
      _subscription = stream.listen(
        (delta) {
          if (_cancelRequested || _disposed) return;
          _mergeUsage(delta);
          if (delta.text.isNotEmpty) {
            hasText = true;
            _pendingText.write(delta.text);
            _flushTimer ??= Timer(_streamFlushInterval, _flushPendingText);
          }
        },
        onError: handleFailure,
        onDone: () {
          _flushPendingText();
          if (!_cancelRequested && !_disposed && _isMessageStreaming(assistantId)) {
            markFinalized((message) => message.copyWith(status: MessageStatus.complete, clearError: true));
          }
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );
      await done.future;
    } catch (error) {
      if (_cancelRequested || _disposed) return false;
      _flushPendingText();
      failure = error;
      _lastStreamFailure =
          error is ApiException ? error.message : 'Request interrupted. Check your settings and retry.';
    }

    if (failure == null) return false;
    final streamError = failure;
    final retriable = api.allowExtra && streamError is ApiException && streamError.retriable && !hasText;
    if (retriable) {
      return true;
    }
    if (!_cancelRequested && !_disposed) {
      markFinalized((message) => message.copyWith(
            status: MessageStatus.error,
            error: _lastStreamFailure ?? 'Request interrupted.',
          ));
      errorMessage = _lastStreamFailure ?? 'Request interrupted.';
      await _persistDirtyConversations();
    }
    return false;
  }

  void _mergeUsage(ChatDelta delta) {
    if (delta.inputTokens == null && delta.outputTokens == null && delta.finishReason == null) return;
    _updateAssistantById(
        _assistantId,
        (message) => message.copyWith(
              promptTokens: delta.inputTokens,
              completionTokens: delta.outputTokens,
              finishReason: delta.finishReason,
            ));
  }

  void _flushPendingText() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingText.isEmpty) return;
    final chunk = _pendingText.toString();
    _pendingText.clear();
    _updateAssistantById(_assistantId, (message) => message.copyWith(content: message.content + chunk));
  }

  bool _isMessageStreaming(String id) {
    final conversation = activeConversation;
    if (conversation == null) return false;
    for (final message in conversation.messages) {
      if (message.id == id) return message.status == MessageStatus.streaming;
    }
    return false;
  }

  Future<void> cancelGeneration() async {
    if (!sending) return;
    _cancelRequested = true;
    api.cancel();
    _flushPendingText();
    _updateAssistantById(_assistantId, (message) => message.copyWith(status: MessageStatus.canceled));
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel().catchError((_) {}));
    final done = _streamDone;
    if (done != null && !done.isCompleted) done.complete();
    await _generation;
  }

  void clearError() {
    if (errorMessage == null) return;
    errorMessage = null;
    _notify();
  }

  void _updateAssistantById(String? id, ChatMessage Function(ChatMessage) update) {
    final conversation = activeConversation;
    if (conversation == null || id == null) return;
    final index = conversation.messages.lastIndexWhere((m) => m.id == id);
    if (index < 0) return;
    final messages = List<ChatMessage>.of(conversation.messages);
    messages[index] = update(messages[index]);
    _replaceConversation(conversation.copyWith(messages: messages, updatedAt: DateTime.now()), notify: true);
  }

  void _replaceConversation(Conversation updated, {bool notify = false}) {
    final index = conversations.indexWhere((item) => item.id == updated.id);
    if (index < 0) return;
    conversations = [...conversations]..[index] = updated;
    if (index > 0 && updated.updatedAt.isAfter(conversations[index - 1].updatedAt)) {
      conversations.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    _dirtyConversationIds.add(updated.id);
    if (notify) {
      if (sending) unawaited(_persistDirtyConversations());
      _notify();
    }
  }

  Future<void> _persistDirtyConversations() async {
    if (_disposed) return;
    if (_dirtyConversationIds.isEmpty) return;
    if (sending) {
      _persistTimer ??= Timer(_dirtyFlushInterval, () {
        _persistTimer = null;
        unawaited(_flushDirtyConversations());
      });
      return;
    }
    _persistTimer?.cancel();
    _persistTimer = null;
    await _flushDirtyConversations();
  }

  Future<void> _flushDirtyConversations() async {
    if (_dirtyConversationIds.isEmpty || _disposed) return;
    final ids = _dirtyConversationIds.toList();
    for (final id in ids) {
      if (_deleting.contains(id)) continue;
      final chat = conversations.where((item) => item.id == id).firstOrNull;
      if (chat == null) continue;
      try {
        await storage.saveConversation(chat);
        if (identical(chat, conversations.where((item) => item.id == id).firstOrNull)) {
          _dirtyConversationIds.remove(id);
          final paths = _discardedPaths.remove(id);
          if (paths != null) await _cleanAttachments(paths);
        }
      } catch (error) {
        storageError = 'Conversation changes could not be saved. Retry saving.';
        _notify();
      }
    }
  }

  bool get canAcceptMessage =>
      ready && !sending && !_deleting.contains(activeConversationId) && !_unloaded.containsKey(activeConversationId);

  bool get hasPendingSaves => _dirtyConversationIds.isNotEmpty;

  void clearStorageError() {
    storageError = null;
    _notify();
  }

  Future<void> retryStorage() async {
    storageError = null;
    await _flushDirtyConversations();
    _notify();
  }

  Iterable<String> _attachmentPaths(Conversation chat) =>
      chat.messages.expand((message) => message.attachments.map((item) => item.path));

  Future<void> _cleanAttachments(Set<String> paths) async {
    final used = {
      ...conversations.expand(_attachmentPaths),
      ..._unloaded.values.expand((paths) => paths),
      ..._discardedPaths.values.expand((paths) => paths),
    };
    for (final path in paths.difference(used)) {
      await storage.deleteOwnedAttachment(path);
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      storageError = 'Storage operation failed.';
      _notify();
    }
  }

  int _idCounter = 0;

  String _id() {
    _idCounter = (_idCounter + 1) % 0x7fffffff;
    return '${DateTime.now().microsecondsSinceEpoch}-$_idCounter';
  }

  String _title(String text, List<MessageAttachment> attachments) {
    final compact = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (compact.isNotEmpty) {
      return compact.length > 36 ? compact.substring(0, 36) : compact;
    }
    if (attachments.isNotEmpty) {
      return attachments.first.isImage ? 'Image conversation' : attachments.first.name;
    }
    return 'New conversation';
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRequested = true;
    api.cancel();
    _flushTimer?.cancel();
    _persistTimer?.cancel();
    final done = _streamDone;
    if (done != null && !done.isCompleted) done.complete();
    unawaited(_subscription?.cancel().catchError((_) {}) ?? Future<void>.value());
    _subscription = null;
    super.dispose();
  }
}
