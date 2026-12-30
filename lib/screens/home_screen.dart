import 'dart:async';
import 'dart:typed_data' show BytesBuilder;

import 'package:http/http.dart' as http;
import 'package:markdown/markdown.dart' as md;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../models/provider_config.dart';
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
        onDrawerChanged: (open) {
          if (open) _ComposerState.stopVoice();
        },
        drawer: _ConversationDrawer(controller: controller),
        body: AppBackdrop(
          child: SafeArea(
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
        ),
      );
}

class _ConversationDrawer extends StatelessWidget {
  const _ConversationDrawer({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) => Drawer(
        width: 300,
        child: AppBackdrop(
            child: SafeArea(child: _ConversationPanel(controller: controller, closeOnTap: true, showHeader: true))),
      );
}

class _ConversationPanel extends StatefulWidget {
  const _ConversationPanel({
    required this.controller,
    this.closeOnTap = false,
    this.showHeader = true,
  });

  final AppController controller;
  final bool closeOnTap;
  final bool showHeader;
  @override
  State<_ConversationPanel> createState() => _ConversationPanelState();
}

class _ConversationPanelState extends State<_ConversationPanel> {
  String query = '';
  AppController get controller => widget.controller;
  bool get showHeader => widget.showHeader;
  bool get closeOnTap => widget.closeOnTap;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final chats = controller.conversations.where((c) => c.title.toLowerCase().contains(query)).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
                child: Row(children: [
                  Icon(Icons.code_rounded, size: 22, color: AppPalette.of(context).onSurface),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('PocketCode',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: AppType.title)),
                  ),
                  RoundControl(
                    tooltip: 'New conversation',
                    onPressed: controller.sending ? null : () => _newConversation(context),
                    icon: const Icon(Icons.edit_square, size: 18),
                  ),
                  const SizedBox(width: 6),
                  RoundControl(
                    tooltip: controller.darkMode ? 'Switch to light mode' : 'Switch to dark mode',
                    onPressed: controller.toggleTheme,
                    icon: Icon(controller.darkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20),
                  ),
                ]),
              ),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Divider(color: AppPalette.of(context).border)),
              if (controller.conversations.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: TextField(
                        decoration: const InputDecoration(hintText: 'Search chats', prefixIcon: Icon(Icons.search)),
                        onChanged: (v) => setState(() => query = v.trim().toLowerCase()))),
              Expanded(
                child: chats.isEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            query.isEmpty ? 'Start a conversation to see it here.' : 'No matching chats.',
                            style: TextStyle(color: AppPalette.of(context).muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        primary: false,
                        itemCount: chats.length,
                        padding: const EdgeInsets.all(12),
                        itemBuilder: (context, index) {
                          final conversation = chats[index];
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
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Divider(color: AppPalette.of(context).border)),
              Padding(
                padding: const EdgeInsets.all(12),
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
          );
        },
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
          color: selected ? AppPalette.of(context).panel : Colors.transparent,
          elevation: selected ? 3 : 0,
          shadowColor: const Color(0x55000000),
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
  TextEditingController get _input => _drafts.putIfAbsent(controller.activeConversationId, TextEditingController.new);
  String? _visibleChat;
  int _chatCount = 0;

  final _scroll = ScrollController();
  bool _pinned = true;
  int _scrollFitFrames = 0;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.confirmHistory = _confirm;
    _visibleChat = controller.activeConversationId;
    controller.addListener(_onControllerChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    if (controller.confirmHistory == _confirm) controller.confirmHistory = null;
    controller.removeListener(_onControllerChanged);
    _scroll.removeListener(_onScroll);
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _confirm(ProviderConfig p, bool files) async {
    final host = Uri.tryParse(p.baseUrl.contains('://') ? p.baseUrl : 'https://${p.baseUrl}')?.authority;
    final choice = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Share this conversation?'),
                content: Text(
                    '${p.name} ($host) may receive earlier messages, instructions${files ? ", and attachments" : ""}. Only continue if you trust this destination.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  TextButton(onPressed: () => Navigator.pop(ctx, 1), child: const Text('New chat')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, 2), child: const Text('Share'))
                ]));
    if (!mounted) return false;
    if (choice == 1) await controller.addConversation();
    return choice == 2;
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final atBottom = position.maxScrollExtent - position.pixels <= 80;
    if (_pinned != atBottom && mounted) setState(() => _pinned = atBottom);
  }

  void _onControllerChanged() {
    final selected = controller.activeConversationId;
    if (selected != _visibleChat) _ComposerState.stopVoice();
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
            constraints: BoxConstraints(maxHeight: (constraints.maxHeight - 68).clamp(0.0, double.infinity) * 0.7),
            child: SingleChildScrollView(reverse: true, child: _buildDrafts()),
          ),
        ]),
      );

  Widget _buildDrafts() {
    _drafts.putIfAbsent(controller.activeConversationId, TextEditingController.new);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AnimatedBuilder(
          animation: controller,
          builder: (_, __) =>
              controller.followingUp ? const Text('Sending an additional provider request…') : const SizedBox.shrink()),
      Stack(children: [
        for (final entry in _drafts.entries)
          Offstage(
            key: ObjectKey(entry.value),
            offstage: entry.key != controller.activeConversationId,
            child: TickerMode(
              enabled: entry.key == controller.activeConversationId,
              child: ExcludeFocus(
                excluding: entry.key != controller.activeConversationId,
                child: _Composer(
                    key: GlobalObjectKey<_ComposerState>(entry.value),
                    controller: controller,
                    input: entry.value,
                    chatId: entry.key),
              ),
            ),
          ),
      ])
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
      return _ErrorBar(
          message: error,
          onDismiss: controller.clearStorageError,
          onRetry: controller.hasPendingSaves ? controller.retryStorage : null);
    }
    final error = controller.errorMessage;
    if (error == null) return const SizedBox(width: double.infinity);
    return _ErrorBar(
        message: error, onDismiss: controller.clearError, onRetry: controller.sending ? null : controller.retryLast);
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
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(children: [
              if (showMenuButton)
                RoundControl(
                  tooltip: 'Conversations',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu_rounded, size: 21),
                ),
              Expanded(
                child: Center(
                  child: _ModelPickerPill(controller: controller, enabled: !controller.sending),
                ),
              ),
              RoundControl(
                tooltip: 'New conversation',
                onPressed: controller.sending ? null : () => controller.addConversation(),
                icon: const Icon(Icons.edit_square, size: 18),
              ),
              const SizedBox(width: 8),
              RoundControl(
                tooltip: 'Conversation settings',
                onPressed: controller.sending || controller.activeConversation == null
                    ? null
                    : () => _showConversationSettings(context),
                icon: const Icon(Icons.tune_rounded, size: 19),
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
                    : (model == null || model.isEmpty ? provider.name : '$model · ${provider.name}'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, letterSpacing: .2),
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
                    Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => ProviderScreen(controller: controller)));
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
          final isFirstOfRole = index == 0 || conversation.messages[index - 1].role != message.role;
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
      decoration: AppPalette.of(context).raised(radius: AppMetrics.bubbleRadius),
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
        child: _Photo(attachment.path, 132, key: ValueKey(attachment.path)),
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
      builders: {'pre': _CodeBlock()},
      imageBuilder: (uri, _, __) => _ExternalImage(key: ValueKey(uri), uri: uri),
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
  static const _maxAttachments = 20;

  final List<MessageAttachment> _attachments = <MessageAttachment>[];
  static final stt.SpeechToText _speech = stt.SpeechToText();
  static _ComposerState? _owner;
  static int _session = 0;
  late final AppLifecycleListener _listener;
  static void finishVoice({bool error = false}) {
    final owner = _owner;
    _owner = null;
    _session++;
    if (owner == null || !owner.mounted) return;
    owner.setState(() => owner._listening = false);
    if (error) owner._notify('Voice input unavailable. Check permissions and offline language settings.');
  }

  static void stopVoice() {
    if (_owner == null) return;
    finishVoice();
    unawaited(_speech.cancel().catchError((_) {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false && _owner == this && _speech.isListening) stopVoice();
  }

  bool _hasText = false;
  bool _picking = false;
  bool _listening = false;
  String _textBeforeListening = '';

  bool get hasPendingFiles => _picking || _attachments.isNotEmpty;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onHide: stopVoice, onPause: stopVoice);
    widget.input.addListener(_onInput);
  }

  @override
  void dispose() {
    for (final attachment in _attachments) {
      unawaited(_deleteQuietly(attachment.path));
    }
    widget.input.removeListener(_onInput);
    _listener.dispose();
    if (_owner == this) {
      _owner = null;
      _session++;
      unawaited(_speech.cancel().catchError((_) {}));
    }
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
      stopVoice();
    }
    if (!mounted) return;
    if (!controller.canAcceptMessage || _picking || widget.chatId != controller.activeConversationId) return;
    if (controller.activeProvider == null || (controller.activeModel?.trim().isEmpty ?? true)) {
      _notify('Choose a provider and model before sending.');
      return;
    }
    if (controller.needsConsent(controller.activeConversation, controller.activeProvider!) &&
        !await controller.approveHistory()) {
      return;
    }
    if (!mounted || !controller.canAcceptMessage || widget.chatId != controller.activeConversationId) return;
    final text = widget.input.text;
    final attachments = List<MessageAttachment>.unmodifiable(_attachments);
    widget.input.clear();
    setState(() => _attachments.clear());

    FocusScope.of(context).unfocus();
    controller.sendMessage(text, attachments: attachments);
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      stopVoice();
      return;
    }
    try {
      if (_owner != null) return;
      final token = ++_session;
      _owner = this;
      setState(() => _listening = true);
      final available = await _speech.initialize(
          onStatus: (s) {
            if (s == 'done' || s == 'permanentError') finishVoice();
          },
          onError: (_) => finishVoice(error: true));
      if (!mounted || token != _session || widget.chatId != controller.activeConversationId) return;
      if (!available) {
        finishVoice(error: true);
        return;
      }
      final local = await const MethodChannel('pocketcode/documents').invokeMethod<bool>('offline') ?? false;
      if (!mounted || token != _session) return;
      if (!local) {
        final agreed = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
                    title: const Text('Use system dictation?'),
                    content: const Text(
                        'On-device recognition is unavailable. Your speech service may send audio to its servers.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continue'))
                    ]));
        if (!mounted || token != _session) return;
        if (agreed != true) {
          finishVoice();
          return;
        }
      } else {
        _notify('Using on-device dictation.');
      }
      if (ModalRoute.of(context)?.isCurrent != true) {
        stopVoice();
        return;
      }
      _textBeforeListening = widget.input.text;
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(onDevice: local),
        onResult: (result) {
          if (!mounted || token != _session || widget.chatId != controller.activeConversationId) return;
          final base = _textBeforeListening.trim();
          final dictation = result.recognizedWords.trim();
          final combined = base.isEmpty ? dictation : (dictation.isEmpty ? base : '$base $dictation');
          widget.input.text = combined;
          widget.input.selection = TextSelection.collapsed(offset: combined.length);
          if (result.finalResult) finishVoice();
        },
      );
    } catch (_) {
      if (_owner == this) finishVoice(error: true);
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
            subtitle: const Text('Remove metadata and use the first frame'),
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
          ListTile(
              title: const Text('Original photos'),
              subtitle: const Text('May share location and camera metadata'),
              leading: const Icon(Icons.location_on_outlined),
              onTap: () {
                Navigator.pop(sheetContext);
                _pick(imagesOnly: true, original: true);
              }),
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

  Future<void> _pick({required bool imagesOnly, bool original = false}) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final remaining = _maxAttachments - _attachments.length;
      if (remaining < 1) return;
      const channel = MethodChannel('pocketcode/documents');
      final count = await channel.invokeMethod<int>('pick', {'photos': imagesOnly, 'limit': remaining}) ?? 0;
      for (int i = 0; i < count && mounted; i++) {
        final item = await channel.invokeMapMethod<String, dynamic>('next');
        if (item == null || !mounted) break;
        var name = (item['name'] as String).replaceAll(RegExp(r'[/\\\x00-\x1f\u202a-\u202e]'), '_');
        var mime = _mimeFor(name);
        var bytes = item['data'] as Uint8List;
        final photo = imagesOnly || mime.startsWith('image/') || item['mime']?.toString().startsWith('image/') == true;
        if (photo && !original) {
          bytes = await ImageCompressor.sanitize(bytes);
          final jpg = ImageCompressor.looksLikeJpeg(bytes);
          name = '${name.replaceFirst(RegExp(r"\.[^.]+$"), "")}.${jpg ? "jpg" : "png"}';
          mime = jpg ? 'image/jpeg' : 'image/png';
        } else if (photo && item['mime']?.toString().startsWith('image/') == true) {
          mime = item['mime'] as String;
        }
        if (!mounted) return;
        final vault = controller.storage.files;
        final path = await vault.store(bytes);
        if (!mounted) {
          await vault.owned(path).delete();
          return;
        }
        setState(() => _attachments
            .add(MessageAttachment(name: name, path: path, mimeType: mime, imagePrepared: photo, isImage: photo)));
      }
    } catch (_) {
      if (mounted) _notify('Could not import. Check the format, 20 MB per file and 32 MB per selection.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await controller.storage.files.owned(path).delete();
    } catch (_) {}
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
            child: _Photo(attachment.path, 72, key: ValueKey(attachment.path)),
          )
        else
          Container(
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration:
                BoxDecoration(color: AppPalette.of(context).subtleStrong, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.insert_drive_file_rounded, size: 18, color: AppPalette.of(context).mutedStrong),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(attachment.name,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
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
          padding: const EdgeInsets.fromLTRB(5, 6, 6, 6),
          decoration: AppPalette.of(context).raised(radius: AppMetrics.composerRadius),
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
                    : Icon(Icons.add_rounded, size: 26, color: AppPalette.of(context).onSurface),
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
                      Icons.mic_none_rounded,
                      key: ValueKey(listening),
                      size: 21,
                      color: listening ? AppPalette.of(context).onAccent : AppPalette.of(context).onSurface,
                    ),
                  ),
                )
              else
                IconButton.filled(
                  tooltip: sending ? 'Cancel generation' : 'Send',
                  style: IconButton.styleFrom(
                    backgroundColor:
                        sending || canSend ? AppPalette.of(context).accent : AppPalette.of(context).subtleStrong,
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
    Icons.lightbulb_outline_rounded: 'Explain a concept simply',
    Icons.code_rounded: 'Help me write or fix code',
    Icons.email_outlined: 'Draft an email or message',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppPalette.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _CodeEmblem(),
              const SizedBox(height: 26),
              Text('What can I help with?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 24,
                      height: 1.22,
                      letterSpacing: -.7,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface)),
              const SizedBox(height: 9),
              Text('Pick a model and ask anything.',
                  textAlign: TextAlign.center, style: TextStyle(color: colors.muted, fontSize: 14, height: 1.4)),
              const SizedBox(height: 30),
              SurfacePanel(
                child: Column(children: [
                  for (final entry in _suggestions.entries) ...[
                    if (entry.key != _suggestions.keys.first)
                      Divider(indent: 55, endIndent: 18, color: colors.border, thickness: .6),
                    InkWell(
                      onTap: () => onSuggestion(entry.value),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
                        child: Row(children: [
                          Icon(entry.key, size: 21, color: colors.mutedStrong),
                          const SizedBox(width: 15),
                          Expanded(
                              child: Text(entry.value,
                                  style:
                                      TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: colors.onSurface))),
                          const SizedBox(width: 6),
                          Icon(Icons.north_east_rounded, size: 16, color: colors.muted),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeEmblem extends StatelessWidget {
  const _CodeEmblem();

  @override
  Widget build(BuildContext context) {
    final dark = AppPalette.of(context).dark;
    return ExcludeSemantics(
      child: Container(
        width: 116,
        height: 116,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark ? const [Color(0xff101010), Color(0xff52514f)] : const [Color(0xffbcbab4), Color(0xffffffff)],
          ),
          boxShadow: [
            BoxShadow(
                color: dark ? const Color(0x85000000) : const Color(0x42878175),
                offset: const Offset(5, 10),
                blurRadius: 20),
            BoxShadow(
                color: dark ? const Color(0x1dffffff) : Colors.white, offset: const Offset(-5, -5), blurRadius: 16),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xff151515)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff444442), Color(0xff242423), Color(0xff171717)],
            ),
          ),
          child: const Center(
              child: Text('</>',
                  textDirection: TextDirection.ltr,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                      color: Color(0xffedeae3),
                      fontWeight: FontWeight.w500,
                      fontSize: 36,
                      height: 1,
                      letterSpacing: -2,
                      shadows: [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 2))]))),
        ),
      ),
    );
  }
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

class _Photo extends StatefulWidget {
  const _Photo(this.path, this.size, {super.key});
  final String path;
  final double size;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  late final Future<Uint8List> bytes = context
      .findAncestorWidgetOfExactType<HomeScreen>()!
      .controller
      .storage
      .files
      .attachment(widget.path)
      .then((b) => ImageCompressor.sanitize(b, edge: 264));
  @override
  Widget build(BuildContext context) => SizedBox.square(
      dimension: widget.size,
      child: FutureBuilder<Uint8List>(
          future: bytes,
          builder: (_, snap) => snap.hasData
              ? Image.memory(snap.data!, fit: BoxFit.cover)
              : Icon(snap.hasError ? Icons.broken_image : Icons.photo)));
}

class _ExternalImage extends StatefulWidget {
  const _ExternalImage({required this.uri, super.key});
  final Uri uri;
  @override
  State<_ExternalImage> createState() => _ExternalImageState();
}

class _ExternalImageState extends State<_ExternalImage> {
  http.Client? client;
  Uint8List? image;
  bool failed = false;
  Future<void> load() async {
    final c = http.Client();
    setState(() => client = c);
    final timer = Timer(const Duration(seconds: 15), c.close);
    try {
      final response = await c.send(http.Request('GET', widget.uri)..followRedirects = false);
      if (response.statusCode != 200 || response.headers['content-type']?.startsWith('image/') != true) {
        throw const FormatException();
      }
      final data = BytesBuilder();
      await for (final chunk in response.stream) {
        if (data.length + chunk.length > 4 * 1024 * 1024) throw const FormatException();
        data.add(chunk);
      }
      image = await ImageCompressor.sanitize(data.takeBytes(), edge: 1024);
    } catch (_) {
      failed = true;
    } finally {
      timer.cancel();
      c.close();
      if (mounted) setState(() => client = null);
    }
  }

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.uri;
    if (u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty) return const Text('[Blocked image]');
    if (image != null) return Image.memory(image!);
    return TextButton.icon(
        onPressed: client == null ? load : null,
        icon: const Icon(Icons.image_outlined),
        label: Text('${failed ? "Retry" : "Load image from"} ${u.authority}', overflow: TextOverflow.ellipsis));
  }
}

class _CodeBlock extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;
  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final code = element.textContent;
    final language =
        element.children?.whereType<md.Element>().firstOrNull?.attributes['class']?.replaceFirst('language-', '') ??
            'Code';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(language, overflow: TextOverflow.ellipsis)),
        IconButton(
            tooltip: 'Copy code',
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            icon: const Icon(Icons.copy, size: 17))
      ]),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(code, style: const TextStyle(fontFamily: 'monospace')))
    ]);
  }
}
