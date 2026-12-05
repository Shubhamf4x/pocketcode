import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../models/chat_message.dart';
import '../models/conversation.dart';
import '../services/image_compressor.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'provider_screen.dart';
import 'settings_screen.dart';
import 'reply_file_button.dart';
import '../services/reply_file.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
        drawer: _ConversationDrawer(controller: controller),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= AppMetrics.wideLayoutBreakpoint;
              return Row(children: [
                if (wide)
                  SizedBox(
                    width: AppMetrics.sidebarWidth,
                    child: _ConversationPanel(controller: controller, showHeader: true),
                  ),
                if (wide) Container(width: 1, color: AppPalette.of(context).border),
                Expanded(child: _ChatPanel(controller: controller, showMenuButton: !wide)),
              ]);
            },
          ),
        ),
      );
}

class _ConversationDrawer extends StatelessWidget {
  const _ConversationDrawer({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) => Drawer(
        width: 300,
        child: SafeArea(child: _ConversationPanel(controller: controller, closeOnTap: true, showHeader: true)),
      );
}

class _ConversationPanel extends StatelessWidget {
  const _ConversationPanel({
    required this.controller,
    this.closeOnTap = false,
    this.showHeader = true,
  });

  final AppController controller;
  final bool closeOnTap;
  final bool showHeader;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => ColoredBox(
          color: AppPalette.of(context).sidebar,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
                child: Row(children: [
                  Icon(Icons.code_rounded, size: 22, color: AppPalette.of(context).onSurface),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('PocketCode', style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppType.title)),
                  ),
                  IconButton(
                    tooltip: 'New conversation',
                    onPressed: controller.sending ? null : () => _newConversation(context),
                    icon: const Icon(Icons.edit_square, size: 20),
                  ),
                  IconButton(
                    tooltip: controller.darkMode ? 'Switch to light mode' : 'Switch to dark mode',
                    onPressed: controller.toggleTheme,
                    icon: Icon(controller.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
                  ),
                ]),
              ),
              Container(height: 1, color: AppPalette.of(context).border),
              Expanded(
                child: controller.conversations.isEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Start a conversation to see it here.',
                            style: TextStyle(color: AppPalette.of(context).muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        primary: false,
                        itemCount: controller.conversations.length,
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                        itemBuilder: (context, index) {
                          final conversation = controller.conversations[index];
                          final selected = conversation.id == controller.activeConversationId;
                          return _ConversationTile(
                            key: ValueKey(conversation.id),
                            controller: controller,
                            conversation: conversation,
                            selected: selected,
                            closeOnTap: closeOnTap,
                          );
                        },
                      ),
              ),
              Container(height: 1, color: AppPalette.of(context).border),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Column(children: [
                  ListTile(
                    onTap: () => _openSettings(context),
                    leading: const Icon(Icons.settings_outlined, size: 22),
                    title: const Text('Settings'),
                  ),
                  ListTile(
                    onTap: () => _openProviders(context),
                    leading: const Icon(Icons.tune_rounded, size: 22),
                    title: const Text('Providers'),
                  ),
                ]),
              ),
            ],
          ),
        ),
      );

  Future<void> _newConversation(BuildContext context) async {
    final navigator = Navigator.of(context);
    await controller.addConversation();
    if (closeOnTap && navigator.canPop() && context.mounted) navigator.pop();
  }

  Future<void> _openSettings(BuildContext context) async {
    final navigator = Navigator.of(context);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(controller: controller)));
    if (closeOnTap && navigator.canPop()) navigator.pop();
  }

  Future<void> _openProviders(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProviderScreen(controller: controller)));
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    super.key,
    required this.controller,
    required this.conversation,
    required this.selected,
    required this.closeOnTap,
  });

  final AppController controller;
  final Conversation conversation;
  final bool selected;
  final bool closeOnTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: selected ? AppPalette.of(context).background : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: selected ? BorderSide(color: AppPalette.of(context).border) : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: controller.sending ? null : () => _select(context, conversation.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 0, 0),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                title: Text(
                  conversation.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                ),
                trailing: PopupMenuButton<String>(
                  enabled: !controller.sending,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  onSelected: (action) {
                    switch (action) {
                      case 'rename':
                        _rename(context, conversation);
                      case 'delete':
                        _delete(context, conversation);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('Rename')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> _select(BuildContext context, String id) async {
    final navigator = Navigator.of(context);
    await controller.selectConversation(id);
    if (closeOnTap && navigator.canPop() && context.mounted) navigator.pop();
  }

  Future<void> _rename(BuildContext context, Conversation conversation) async {
    final field = TextEditingController(text: conversation.title);
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Rename conversation'),
          content: TextField(
            controller: field,
            autofocus: true,
            maxLength: 80,
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, field.text), child: const Text('Save')),
          ],
        ),
      );
      if (name != null && name.trim().isNotEmpty) await controller.renameConversation(conversation.id, name);
    } finally {
      field.dispose();
    }
  }

  Future<void> _delete(BuildContext context, Conversation conversation) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: Text('“${conversation.title}” and its attachment files will be removed from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppPalette.of(context).error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) await controller.deleteConversation(conversation.id);
  }
}

class _ChatPanel extends StatefulWidget {
  const _ChatPanel({required this.controller, required this.showMenuButton});

  final AppController controller;
  final bool showMenuButton;

  @override
  State<_ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<_ChatPanel> {
  final _drafts = <String?, TextEditingController>{};
  TextEditingController get _input =>
      _drafts.putIfAbsent(controller.activeConversationId, TextEditingController.new);
  String? _visibleChat;
  int _chatCount = 0;

  final _scroll = ScrollController();
  bool _pinned = true;
  int _scrollFitFrames = 0;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _visibleChat = controller.activeConversationId;
    controller.addListener(_onControllerChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    _scroll.removeListener(_onScroll);
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final atBottom = position.maxScrollExtent - position.pixels <= 80;
    if (_pinned != atBottom && mounted) setState(() => _pinned = atBottom);
  }

  void _onControllerChanged() {
    final selected = controller.activeConversationId;
    if (_visibleChat != selected || _chatCount != controller.conversations.length) {
      final chatIds = controller.conversations.map((chat) => chat.id).toSet();
      setState(() {
        if (_visibleChat == null && selected != null && _drafts.containsKey(null)) {
          _drafts[selected] = _drafts.remove(null)!;
        }
        for (final id in _drafts.keys.toList()) {
          if (id == selected) continue;
          final draft = _drafts[id]!;
          final composer = GlobalObjectKey<_ComposerState>(draft).currentState;
          if (chatIds.contains(id) && (draft.text.isNotEmpty || (composer?.hasPendingFiles ?? false))) continue;
          _drafts.remove(id);
          WidgetsBinding.instance.addPostFrameCallback((_) => draft.dispose());
        }
        _visibleChat = selected;
        _chatCount = chatIds.length;
      });
    }
    if (!_pinned || _scrollFitFrames > 0) return;
    _scrollFitFrames = 3;
    void fit() {
      _scrollFitFrames--;
      if (!mounted || !_scroll.hasClients || !_pinned) {
        _scrollFitFrames = 0;
        return;
      }
      final target = _scroll.position.maxScrollExtent;
      if ((_scroll.position.pixels - target).abs() > 1) _scroll.jumpTo(target);
      if (_scrollFitFrames > 0) WidgetsBinding.instance.addPostFrameCallback((_) => fit());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => fit());
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => Column(children: [
        _TopBar(controller: controller, showMenuButton: widget.showMenuButton),
        Expanded(child: AnimatedBuilder(animation: controller, builder: _buildMessagesArea)),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: AnimatedBuilder(animation: controller, builder: _buildErrorBar),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (constraints.maxHeight - 48).clamp(0.0, double.infinity) * 0.7),
          child: SingleChildScrollView(reverse: true, child: _buildDrafts()),
        ),
      ]),
    );

  Widget _buildDrafts() {
    _drafts.putIfAbsent(controller.activeConversationId, TextEditingController.new);
    return Stack(children: [
      for (final entry in _drafts.entries)
        Offstage(
          key: ObjectKey(entry.value),
          offstage: entry.key != controller.activeConversationId,
          child: TickerMode(
            enabled: entry.key == controller.activeConversationId,
            child: ExcludeFocus(
              excluding: entry.key != controller.activeConversationId,
              child: _Composer(key: GlobalObjectKey<_ComposerState>(entry.value),
                  controller: controller, input: entry.value, chatId: entry.key),
            ),
          ),
        ),
    ]);
  }

  Widget _buildMessagesArea(BuildContext context, _) {
    final conversation = controller.activeConversation;
    final messages = conversation?.messages ?? const <ChatMessage>[];
    if (messages.isEmpty) {
      return _EmptyState(
        onSuggestion: (text) {
          _input.text = text;
          _input.selection = TextSelection.fromPosition(TextPosition(offset: text.length));
          FocusScope.of(context).requestFocus();
        },
      );
    }
    return _MessageList(
      key: ValueKey(conversation!.id),
      conversation: conversation,
      controller: controller,
      scrollController: _scroll,
    );
  }

  Widget _buildErrorBar(BuildContext context, _) {
    if (controller.storageError case final String error) {
      return _ErrorBar(message: error, onDismiss: controller.clearStorageError,
          onRetry: controller.hasPendingSaves ? controller.retryStorage : null);
    }
    final error = controller.errorMessage;
    if (error == null) return const SizedBox(width: double.infinity);
    return _ErrorBar(message: error, onDismiss: controller.clearError, onRetry: controller.sending ? null : controller.retryLast);
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, required this.showMenuButton});

  final AppController controller;
  final bool showMenuButton;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
            child: Row(children: [
              if (showMenuButton)
                IconButton(
                  tooltip: 'Conversations',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu_rounded, size: 24),
                ),
              Expanded(
                child: Center(
                  child: _ModelPickerPill(controller: controller, enabled: !controller.sending),
                ),
              ),
              IconButton(
                tooltip: 'New conversation',
                onPressed: controller.sending ? null : () => controller.addConversation(),
                icon: const Icon(Icons.edit_square, size: 21),
              ),
              IconButton(
                tooltip: 'Conversation settings',
                onPressed: controller.sending || controller.activeConversation == null
                    ? null
                    : () => _showConversationSettings(context),
                icon: const Icon(Icons.tune_rounded, size: 22),
              ),
            ]),
          );
        },
      );

  Future<void> _showConversationSettings(BuildContext context) async {
    final conversation = controller.activeConversation;
    if (conversation == null) return;
    var prompt = conversation.systemPrompt;
    var temperature = conversation.temperature.clamp(0.0, 2.0);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Conversation settings'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: conversation.systemPrompt,
                  onChanged: (value) => prompt = value,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 4000,
                  decoration: const InputDecoration(
                    labelText: 'System prompt',
                    helperText: 'Instructions for replies in this chat.',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 12),
                Text('Temperature  ${temperature.toStringAsFixed(1)}'),
                Slider(
                  value: temperature,
                  min: 0,
                  max: 2,
                  divisions: 20,
                  label: temperature.toStringAsFixed(1),
                  onChanged: (value) => setDialogState(() => temperature = value),
                ),
                const Text('Lower values give more consistent replies. Higher values allow more variation.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved == true && controller.activeConversationId == conversation.id) {
      await controller.updateConversationSettings(systemPrompt: prompt, temperature: temperature);
    }
  }
}

class _ModelPickerPill extends StatelessWidget {
  const _ModelPickerPill({required this.controller, required this.enabled});

  final AppController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final provider = controller.activeProvider;
    final model = controller.activeModel;
    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(side: BorderSide(color: Colors.transparent)),
      child: InkWell(
        onTap: enabled ? () => _showPicker(context) : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text(
                provider == null
                    ? 'No provider'
                    : (model == null || model.isEmpty ? provider.name : model),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppPalette.of(context).muted),
          ]),
        ),
      ),
    );
  }

  Future<void> _showPicker(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ModelPickerSheet(controller: controller),
    );
  }
}

class _ModelPickerSheet extends StatelessWidget {
  const _ModelPickerSheet({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final provider = controller.activeProvider;
          final models = provider?.models ?? const <String>[];
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text('Provider', style: Theme.of(context).textTheme.labelMedium),
                ),
                for (final item in controller.providers)
                  _SheetRadioTile(
                    label: item.name,
                    selected: item.id == provider?.id,
                    onTap: () async {
                      if (controller.sending) return;
                      await controller.selectProvider(item.id);
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Text('Models', style: Theme.of(context).textTheme.labelMedium),
                ),
                for (final model in models)
                  _SheetRadioTile(
                    label: model,
                    selected: model == controller.activeModel,
                    onTap: () async {
                      Navigator.pop(context);
                      if (controller.sending) return;
                      await controller.selectModel(model);
                    },
                  ),
                if (models.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No models yet. Discover models or add them manually in Providers.',
                      style: TextStyle(color: AppPalette.of(context).muted, fontSize: 13.5),
                    ),
                  ),
                const SizedBox(height: 8),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.add_rounded),
                  title: const Text('Manage providers'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProviderScreen(controller: controller)));
                  },
                ),
              ],
            ),
          );
        },
      );
}

class _SheetRadioTile extends StatelessWidget {
  const _SheetRadioTile({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        selected: selected,
        leading: selected
            ? Icon(Icons.check_circle_rounded, size: 20, color: AppPalette.of(context).onSurface)
            : Icon(Icons.circle_outlined, size: 18, color: AppPalette.of(context).muted),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5)),
        onTap: onTap,
      );
}

class _MessageList extends StatelessWidget {
  const _MessageList({
    super.key,
    required this.conversation,
    required this.controller,
    required this.scrollController,
  });

  final Conversation conversation;
  final AppController controller;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) => ListView.builder(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
        itemCount: conversation.messages.length,
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        addAutomaticKeepAlives: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemBuilder: (context, index) {
          final message = conversation.messages[index];
          final isFirstOfRole =
              index == 0 || conversation.messages[index - 1].role != message.role;
          return _MessageBubble(
            key: ValueKey(message.id),
            message: message,
            isFirstOfRole: isFirstOfRole,
            busy: controller.sending,
            onEdit: (text) => controller.editUserMessage(message.id, text),
          );
        },
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.isFirstOfRole,
    required this.busy,
    required this.onEdit,
  });

  final ChatMessage message;
  final bool isFirstOfRole;
  final bool busy;
  final Future<bool> Function(String) onEdit;

  @override
  Widget build(BuildContext context) {
    final user = message.role == MessageRole.user;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showActions(context),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: EdgeInsets.only(top: isFirstOfRole ? 8 : 0, bottom: user ? 10 : 14),
          child: user ? _userBody(context) : _assistantBody(context),
        ),
      ),
    );
  }

  Widget _userBody(BuildContext context) {
    final attachments = message.attachments;
    return Container(
      constraints: const BoxConstraints(maxWidth: AppMetrics.userBubbleMaxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      margin: const EdgeInsets.only(left: 64),
      decoration: BoxDecoration(
        color: AppPalette.of(context).subtle,
        borderRadius: BorderRadius.circular(AppMetrics.bubbleRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (attachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [for (final attachment in attachments) _AttachmentView(attachment: attachment)],
              ),
            ),
          if (message.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Text(message.content, style: Theme.of(context).textTheme.bodyLarge),
            ),
        ],
      ),
    );
  }

  Iterable<Widget> _replyParts(String content) sync* {
    var offset = 0;
    for (final part in ReplyFile.find(content)) {
      final before = content.substring(offset, part.start).trim();
      if (before.isNotEmpty) yield _MarkdownView(data: before);
      yield ReplyFileButton(filename: part.file.name, content: part.file.content);
      offset = part.end;
    }
    final after = content.substring(offset).trim();
    if (after.isNotEmpty) yield _MarkdownView(data: after);
  }

  Widget _assistantBody(BuildContext context) {
    final streaming = message.status == MessageStatus.streaming;
    final content = message.content;
    final hasContent = content.isNotEmpty;
    return Container(
      constraints: const BoxConstraints(maxWidth: AppMetrics.assistantMaxWidth),
      margin: const EdgeInsets.only(right: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (streaming && !hasContent)
            const _ThinkingIndicator()
          else if (hasContent && streaming)
            Text(content, style: Theme.of(context).textTheme.bodyLarge)
          else if (hasContent && message.isComplete)
            ..._replyParts(content)
          else if (hasContent)
            _MarkdownView(data: content),
          if (!streaming && hasContent) _AssistantActions(message: message),
          if (message.status == MessageStatus.canceled)
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Generation canceled · partial text saved on this device',
                style: TextStyle(color: AppPalette.of(context).warning, fontSize: AppType.chatNote),
              ),
            ),
          if (message.status == MessageStatus.error)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                message.error ?? 'Generation failed',
                style: TextStyle(color: AppPalette.of(context).error, fontSize: AppType.chatNote),
              ),
            ),
          if (message.finishReason == 'length' || message.finishReason == 'max_tokens')
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Ended early: the model’s output limit was reached.',
                style: TextStyle(color: AppPalette.of(context).warning, fontSize: AppType.chatNote),
              ),
            ),
        ],
      ),
    );
  }

  void _showActions(BuildContext context) {
    if (message.content.isEmpty && message.attachments.isEmpty) return;
    final editable = message.role == MessageRole.user && message.isComplete && !busy;
    final hasText = message.content.isNotEmpty;
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (hasText)
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy'),
              onTap: () {
                Navigator.pop(sheetContext);
                _copy(context);
              },
            ),
          if (hasText)
            ListTile(
              leading: const Icon(Icons.select_all_rounded),
              title: const Text('Select text'),
              onTap: () {
                Navigator.pop(sheetContext);
                _selectText(context);
              },
            ),
          if (editable)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit & regenerate'),
              onTap: () {
                Navigator.pop(sheetContext);
                _editMessage(context);
              },
            ),
        ]),
      ),
    );
  }

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: message.content));
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      const SnackBar(content: Text('Copied to clipboard'), duration: Duration(seconds: 1)),
    );
  }

  void _selectText(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(message.role == MessageRole.user ? 'Your message' : 'Assistant message'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(message.content, style: const TextStyle(fontSize: 14, height: 1.5)),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: message.content)),
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy all'),
          ),
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        ],
      ),
    );
  }

  void _editMessage(BuildContext context) {
    final field = TextEditingController(text: message.content);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit message'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: field,
            maxLines: 8,
            minLines: 3,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Update your message and get a new response'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final text = field.text;
              Navigator.pop(dialogContext);
              onEdit(text);
            },
            child: const Text('Send'),
          ),
        ],
      ),
    ).whenComplete(field.dispose);
  }
}

class _AssistantActions extends StatelessWidget {
  const _AssistantActions({required this.message});

  final ChatMessage message;

  String get _tokenSummary {
    final prompt = message.promptTokens;
    final completion = message.completionTokens;
    if (prompt == null && completion == null) return '';
    String compact(int? value) => value == null ? '–' : _compactTokenCount(value);
    return '${compact(prompt)} in · ${compact(completion)} out';
  }

  static String _compactTokenCount(int value) {
    if (value >= 1000) {
      final thousands = value / 1000;
      return '${thousands >= 10 ? thousands.round() : thousands.toStringAsFixed(1)}k';
    }
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _tokenSummary;
    final showFinishNote =
        message.finishReason != null && message.finishReason != 'stop' && message.finishReason != 'end_turn';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        IconButton(
          tooltip: 'Copy',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: message.content));
            final messenger = ScaffoldMessenger.maybeOf(context);
            messenger?.hideCurrentSnackBar();
            messenger?.showSnackBar(
              const SnackBar(content: Text('Copied to clipboard'), duration: Duration(seconds: 1)),
            );
          },
          icon: const Icon(Icons.copy_rounded, size: 17),
          visualDensity: VisualDensity.compact,
        ),
        if (message.isComplete && ReplyFile.find(message.content).isEmpty) ReplyFileButton(content: message.content),
        if (summary.isNotEmpty) ...[
          const SizedBox(width: 2),
          Text(summary, style: TextStyle(color: AppPalette.of(context).muted, fontSize: AppType.chatNote)),
        ],
        if (showFinishNote) ...[
          const SizedBox(width: 10),
          Text(
            'stopped: ${message.finishReason}',
            style: TextStyle(color: AppPalette.of(context).warning, fontSize: AppType.chatNote),
          ),
        ],
      ]),
    );
  }
}

class _AttachmentView extends StatelessWidget {
  const _AttachmentView({required this.attachment});

  final MessageAttachment attachment;

  @override
  Widget build(BuildContext context) {
    if (attachment.isImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(attachment.path),
          width: 132,
          height: 132,
          fit: BoxFit.cover,
          cacheWidth: 264,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => Container(
            width: 132,
            height: 132,
            color: AppPalette.of(context).subtleStrong,
            child: Icon(Icons.broken_image_outlined, color: AppPalette.of(context).muted),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: AppPalette.of(context).subtleStrong, borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.insert_drive_file_rounded, size: 16, color: AppPalette.of(context).mutedStrong),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: Text(
            attachment.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: AppPalette.of(context).onSurface),
          ),
        ),
      ]),
    );
  }
}

class _ThinkingIndicator extends StatefulWidget {
  const _ThinkingIndicator();

  @override
  State<_ThinkingIndicator> createState() => _ThinkingIndicatorState();
}

class _ThinkingIndicatorState extends State<_ThinkingIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final Animation<double> _opacity = Tween<double>(begin: 0.25, end: 1).animate(
    CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
  );

  @override
  void initState() {
    super.initState();
    _pulse.repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: AppPalette.of(context).onSurface, shape: BoxShape.circle),
        ),
      );
}

class _MarkdownView extends StatefulWidget {
  const _MarkdownView({required this.data});

  final String data;

  @override
  State<_MarkdownView> createState() => _MarkdownViewState();
}

class _MarkdownViewState extends State<_MarkdownView> {
  Widget? _cached;
  String? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cached = null;
  }

  @override
  void didUpdateWidget(_MarkdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_last != widget.data) _cached = null;
  }

  @override
  Widget build(BuildContext context) {
    final cached = _cached;
    if (cached != null && _last == widget.data) return cached;
    final built = MarkdownBody(
      data: widget.data,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: TextStyle(fontSize: 15.5, height: 1.55, color: AppPalette.of(context).onSurface),
        listBullet: TextStyle(fontSize: 15.5, height: 1.55, color: AppPalette.of(context).onSurface),
        codeblockDecoration: BoxDecoration(
          color: AppPalette.of(context).codeBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        code: TextStyle(fontFamily: 'monospace', fontSize: 13, color: AppPalette.of(context).onSurface),
        blockquoteDecoration: BoxDecoration(
          color: AppPalette.of(context).subtle,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: AppPalette.of(context).borderStrong, width: 3)),
        ),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: AppPalette.of(context).border))),
      ),
    );
    _last = widget.data;
    _cached = built;
    return built;
  }
}

class _Composer extends StatefulWidget {
  const _Composer({super.key, required this.controller, required this.input, required this.chatId});

  final String? chatId;

  final AppController controller;
  final TextEditingController input;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  static const _maxAttachmentBytes = 20 * 1024 * 1024;
  static const _maxAttachments = 20;

  final List<MessageAttachment> _attachments = <MessageAttachment>[];
  final Map<String, Future<void>> _compressions = <String, Future<void>>{};
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _hasText = false;
  bool _picking = false;
  bool _listening = false;
  String _textBeforeListening = '';

  bool get hasPendingFiles => _picking || _attachments.isNotEmpty || _compressions.isNotEmpty;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    widget.input.addListener(_onInput);
  }

  @override
  void dispose() {
    for (final attachment in _attachments) {
      unawaited(_deleteQuietly(attachment.path));
    }
    widget.input.removeListener(_onInput);
    if (_listening) unawaited(_speech.stop());
    super.dispose();
  }

  void _onInput() {
    final hasText = widget.input.text.trim().isNotEmpty;
    if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
  }

  @override
  Widget build(BuildContext context) {
    final canSend = _hasText || _attachments.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_attachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
              child: SizedBox(
                height: 72,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _attachments.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, index) => _pendingPreview(_attachments[index]),
                ),
              ),
            ),
          _ComposerField(
            controller: controller,
            input: widget.input,
            canSend: canSend,
            picking: _picking,
            listening: _listening,
            attachmentsFull: _attachments.length >= _maxAttachments,
            onAttach: _showAttachSheet,
            onSend: _send,
            onMic: _toggleMic,
          ),
        ]),
      ),
    );
  }

  Future<void> _send() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
    }
    if (_compressions.isNotEmpty) {
      _notify('Preparing photos…');
      await Future.wait(_compressions.values);
    }
    if (!mounted) return;
    if (!controller.canAcceptMessage || _picking || widget.chatId != controller.activeConversationId) return;
    if (controller.activeProvider == null || (controller.activeModel?.trim().isEmpty ?? true)) {
      _notify('Choose a provider and model before sending.');
      return;
    }
    final text = widget.input.text;
    final attachments = List<MessageAttachment>.unmodifiable(_attachments);
    widget.input.clear();
    setState(() => _attachments.clear());
    _compressions.clear();
    FocusScope.of(context).unfocus();
    controller.sendMessage(text, attachments: attachments);
  }

  void _queueCompression(MessageAttachment attachment) {
    if (_compressions.containsKey(attachment.path)) return;
    final done = ImageCompressor.compressForChat(File(attachment.path)).then((compressed) async {
      if (compressed == null) return;
      final compressedPath = '${attachment.path}.compressed.jpg';
      await File(compressedPath).writeAsBytes(compressed, flush: true);
      if (!mounted) {
        await _deleteQuietly(compressedPath);
        return;
      }
      final index = _attachments.indexWhere((item) => item.path == attachment.path);
      if (index == -1) {
        await _deleteQuietly(compressedPath);
        return;
      }
      final original = _attachments[index];
      final dot = original.name.lastIndexOf('.');
      final displayName = dot > 0 ? '${original.name.substring(0, dot)}.jpg' : '${original.name}.jpg';
      setState(() {
        _attachments[index] = MessageAttachment(
          name: displayName,
          mimeType: 'image/jpeg',
          isImage: true,
          path: compressedPath,
        );
      });
      await _deleteQuietly(attachment.path);
    }).catchError((Object _) {
    }).whenComplete(() {
      if (mounted) setState(() => _compressions.remove(attachment.path));
    });
    _compressions[attachment.path] = done;
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if ((status == 'done' || status == 'notListening' || status == 'permanentError') && mounted) {
            setState(() => _listening = false);
          }
        },
        onError: (error) {
          if (mounted) {
            setState(() => _listening = false);
            _notify('Voice input error: ${error.errorMsg}');
          }
        },
      );
      if (!mounted || widget.chatId != controller.activeConversationId) return;
      if (!available) {
        _notify('Voice input is not available on this device.');
        return;
      }
      _textBeforeListening = widget.input.text;
      await _speech.listen(
        onResult: (result) {
          if (!mounted || widget.chatId != controller.activeConversationId) return;
          final base = _textBeforeListening.trim();
          final dictation = result.recognizedWords.trim();
          final combined = base.isEmpty ? dictation : (dictation.isEmpty ? base : '$base $dictation');
          widget.input.text = combined;
          widget.input.selection = TextSelection.collapsed(offset: combined.length);
          if (result.finalResult && mounted) setState(() => _listening = false);
        },
      );
      if (mounted) setState(() => _listening = true);
    } catch (error) {
      if (mounted) _notify('Could not start voice input: $error');
    }
  }

  void _showAttachSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Photos'),
            onTap: () {
              Navigator.pop(sheetContext);
              _pick(imagesOnly: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Files'),
            onTap: () {
              Navigator.pop(sheetContext);
              _pick(imagesOnly: false);
            },
          ),
          if (_attachments.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.clear_all_rounded),
              title: const Text('Remove all attachments'),
              onTap: () {
                Navigator.pop(sheetContext);
                for (final attachment in _attachments) {
                  unawaited(_deleteQuietly(attachment.path));
                }
                setState(_attachments.clear);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _pick({required bool imagesOnly}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final remaining = _maxAttachments - _attachments.length;
      const images = XTypeGroup(label: 'Photos', mimeTypes: ['image/*'],
          extensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic'], uniformTypeIdentifiers: ['public.image']);
      final picked = await openFiles(acceptedTypeGroups: imagesOnly ? [images] : []);
      for (final file in picked.take(remaining)) {
        final attachment = await _persistAttachment(file);
        if (attachment != null && mounted) {
          setState(() => _attachments.add(attachment));
          if (attachment.isImage) _queueCompression(attachment);
        } else if (attachment != null) {
          await _deleteQuietly(attachment.path);
        }
      }
    } catch (error) {
      _notify('Could not attach file: $error');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<MessageAttachment?> _persistAttachment(XFile picked) async {
    try {
      final source = File(picked.path);
      if (!await source.exists()) return null;
      final size = await source.length();
      if (size > _maxAttachmentBytes) {
        _notify('${picked.name} is larger than 20 MB.');
        return null;
      }
      if (size == 0) {
        _notify('${picked.name} is empty.');
        return null;
      }
      final supportDir = await getApplicationSupportDirectory();
      final attachmentsDir = Directory('${supportDir.path}${Platform.pathSeparator}attachments');
      if (!await attachmentsDir.exists()) await attachmentsDir.create(recursive: true);
      final safeName = picked.name.replaceAll(RegExp(r'[^\w.\- ()]'), '_');
      final destination = '${attachmentsDir.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_$safeName';
      await source.copy(destination);
      final mime = _mimeFor(picked.name);
      return MessageAttachment(
        name: picked.name,
        mimeType: mime,
        isImage: mime.startsWith('image/'),
        path: destination,
      );
    } catch (error) {
      _notify('Could not attach ${picked.name}: $error');
      return null;
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await File(path).delete();
    } catch (_) {
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _pendingPreview(MessageAttachment attachment) => Stack(children: [
        if (attachment.isImage)
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(attachment.path),
              width: 72,
              height: 72,
              fit: BoxFit.cover,
              cacheWidth: 144,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, __, ___) => Container(
                width: 72,
                height: 72,
                color: AppPalette.of(context).subtleStrong,
                child: Icon(Icons.broken_image_outlined, size: 18, color: AppPalette.of(context).muted),
              ),
            ),
          )
        else
          Container(
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppPalette.of(context).subtleStrong, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.insert_drive_file_rounded, size: 18, color: AppPalette.of(context).mutedStrong),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(attachment.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ),
            ]),
          ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            onTap: () {
              setState(() => _attachments.remove(attachment));
              unawaited(_deleteQuietly(attachment.path));
            },
            child: Container(
              decoration: const BoxDecoration(color: Color(0xdd202124), shape: BoxShape.circle),
              padding: const EdgeInsets.all(3),
              child: const Icon(Icons.close, size: 13, color: Colors.white),
            ),
          ),
        ),
        if (_compressions.containsKey(attachment.path))
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x55000000),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
              ),
            ),
          ),
      ]);

  String _mimeFor(String name) {
    final extension = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    const map = <String, String>{
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'gif': 'image/gif',
      'webp': 'image/webp',
      'bmp': 'image/bmp',
      'heic': 'image/heic',
      'pdf': 'application/pdf',
      'txt': 'text/plain',
      'md': 'text/markdown',
      'csv': 'text/csv',
      'json': 'application/json',
      'html': 'text/html',
      'xml': 'text/xml',
      'doc': 'application/msword',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls': 'application/vnd.ms-excel',
      'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'ppt': 'application/vnd.ms-powerpoint',
      'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    };
    return map[extension] ?? 'application/octet-stream';
  }
}

class _ComposerField extends StatelessWidget {
  const _ComposerField({
    required this.controller,
    required this.input,
    required this.canSend,
    required this.picking,
    required this.listening,
    required this.attachmentsFull,
    required this.onAttach,
    required this.onSend,
    required this.onMic,
  });

  final AppController controller;
  final TextEditingController input;
  final bool canSend;
  final bool picking;
  final bool listening;
  final bool attachmentsFull;
  final VoidCallback onAttach;
  final VoidCallback onSend;
  final VoidCallback onMic;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final sending = controller.sending;
        return Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          decoration: BoxDecoration(
            color: AppPalette.of(context).subtle,
            borderRadius: BorderRadius.circular(AppMetrics.composerRadius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Add photos or files',
                onPressed: picking || sending || attachmentsFull ? null : onAttach,
                icon: picking
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.add_circle_outline_rounded, size: 26, color: AppPalette.of(context).onSurface),
              ),
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: 8,
                  maxLength: 32000,
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                  textInputAction: TextInputAction.newline,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: listening ? 'Listening…' : 'Message…',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (listening || !canSend && !sending)
                IconButton.filled(
                  tooltip: listening ? 'Stop voice input' : 'Voice input',
                  style: IconButton.styleFrom(
                    backgroundColor: listening ? AppPalette.of(context).accent : AppPalette.of(context).subtleStrong,
                  ),
                  onPressed: onMic,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: Icon(
                      Icons.mic_rounded,
                      key: ValueKey(listening),
                      size: 21,
                      color: listening ? AppPalette.of(context).onAccent : AppPalette.of(context).muted,
                    ),
                  ),
                )
              else
                IconButton.filled(
                  tooltip: sending ? 'Cancel generation' : 'Send',
                  style: IconButton.styleFrom(
                    backgroundColor: sending || canSend ? AppPalette.of(context).accent : AppPalette.of(context).subtleStrong,
                  ),
                  onPressed: sending ? controller.cancelGeneration : (canSend && !picking ? onSend : null),
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: Icon(
                      sending ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                      key: ValueKey(sending),
                      size: 21,
                      color: sending || canSend ? AppPalette.of(context).onAccent : AppPalette.of(context).muted,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onSuggestion});

  final void Function(String) onSuggestion;

  static final _suggestions = <IconData, String>{
    Icons.psychology_alt_outlined: 'Explain a concept simply',
    Icons.code_rounded: 'Help me write or fix code',
    Icons.email_outlined: 'Draft an email or message',
  };

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: AppPalette.of(context).subtle, shape: BoxShape.circle),
                child: Icon(Icons.code_rounded, size: 34, color: AppPalette.of(context).onSurface),
              ),
              const SizedBox(height: 20),
              const Text('What can I help with?', style: TextStyle(fontSize: AppType.heading, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Text(
                'Pick a model in the top bar, then ask anything —\nselected attachments are sent with your message.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.of(context).muted, fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (final entry in _suggestions.entries)
                    _SuggestionChip(
                      icon: entry.key,
                      label: entry.value,
                      onTap: () => onSuggestion(entry.value),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppPalette.of(context).background,
        shape: StadiumBorder(side: BorderSide(color: AppPalette.of(context).border)),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: AppPalette.of(context).onSurface),
              const SizedBox(width: 8),
              Flexible(child: Text(label, style: TextStyle(fontSize: 14, color: AppPalette.of(context).onSurface))),
            ]),
          ),
        ),
      );
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.message, required this.onDismiss, required this.onRetry});

  final String message;
  final VoidCallback onDismiss;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) => Material(
        color: AppPalette.of(context).errorSurface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Expanded(
              child: Text(
                message,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: AppPalette.of(context).error),
              ),
            ),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
            IconButton(onPressed: onDismiss, icon: const Icon(Icons.close, size: 20), tooltip: 'Dismiss'),
          ]),
        ),
      );
}
