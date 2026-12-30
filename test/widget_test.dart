import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketcode/models/provider_config.dart';
import 'package:pocketcode/theme/app_theme.dart';
import 'package:pocketcode/models/conversation.dart';
import 'package:pocketcode/models/chat_message.dart';
import 'package:pocketcode/screens/home_screen.dart';
import 'package:pocketcode/services/storage_service.dart';
import 'package:pocketcode/state/app_controller.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

class _MemoryStorage extends Fake implements StorageService {
  @override
  Future<void> setActiveConversation(String id) async {}

  @override
  Future<void> saveConversation(Conversation conversation) async {}
}

void main() {
  testWidgets('Markdown images require consent and code has a copy action', (tester) async {
    final c = AppController(_MemoryStorage())
      ..ready = true
      ..activeConversationId = 'a'
      ..conversations = [
        Conversation(id: 'a', title: 'Chat', updatedAt: DateTime(2026), messages: [
          ChatMessage(
              id: 'reply',
              role: MessageRole.assistant,
              createdAt: DateTime(2026),
              content: '![image](https://example.org/a)\n\n![local](file:///private)\n\n~~~dart\nprint(1);\n~~~')
        ])
      ];
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(controller: c)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Load image from example.org'), findsOneWidget);
    expect(find.text('[Blocked image]'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('Material smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Center(child: Text('PocketCode'))),
      ),
    );
    expect(find.text('PocketCode'), findsOneWidget);
  });

  testWidgets('draft text stays with its chat and completed replies render Markdown', (tester) async {
    final first = Conversation(id: 'a', title: 'A', updatedAt: DateTime(2026), messages: [
      ChatMessage(id: 'reply', role: MessageRole.assistant, content: '**Hello**', createdAt: DateTime(2026)),
    ]);
    final controller = AppController(_MemoryStorage())
      ..ready = true
      ..conversations = [first, Conversation(id: 'b', title: 'B', updatedAt: DateTime(2026), messages: [])]
      ..activeConversationId = 'a';
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: HomeScreen(controller: controller)));
    expect(find.byType(MarkdownBody), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'draft A');
    await controller.selectConversation('b');
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'draft B');
    await controller.selectConversation('a');
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'draft A');
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('conversation settings save and cancel after editing a focused prompt and slider', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 750));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(_MemoryStorage())
      ..ready = true
      ..conversations = [Conversation(id: 'a', title: 'Chat', updatedAt: DateTime(2026), messages: [])]
      ..activeConversationId = 'a';
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: HomeScreen(controller: controller)));
    final prompt = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    Future<void> open() async {
      await tester.tap(find.byTooltip('Conversation settings'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(prompt, 'Explain in plain language.');
    tester.widget<Slider>(find.byType(Slider)).onChanged!(1.4);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(controller.activeConversation!.temperature, 1.4);
    await open();
    expect(tester.widget<TextField>(prompt).controller!.text, 'Explain in plain language.');
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1.4);
    await tester.enterText(prompt, 'discard');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.activeConversation!.systemPrompt, 'Explain in plain language.');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  test('the app theme is light and ChatGPT-style', () {
    final theme = AppTheme.light();
    expect(theme.brightness, Brightness.light);
    expect(theme.colorScheme.surface, AppColors.background);
    expect(theme.colorScheme.primary, AppColors.accent);
    expect(theme.useMaterial3, isTrue);
  });

  test('provider config round trips optional limits', () {
    const original = ProviderConfig(
      id: 'p',
      name: 'Local',
      baseUrl: 'http://localhost:8080/v1',
      protocol: ProviderProtocol.openAiCompatible,
      models: ['one', 'two'],
      allowInsecureHttp: true,
      activeModel: 'two',
      maxOutputTokens: 4096,
      contextWindow: 200000,
    );
    final restored = ProviderConfig.fromJson(original.toJson());
    expect(restored.maxOutputTokens, 4096);
    expect(restored.contextWindow, 200000);
  });
}
