import 'package:flutter/material.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({required this.controller, super.key});

  final AppController controller;

  @override
  Widget build(BuildContext context) => AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _SectionHeader('Appearance'),
              const SizedBox(height: 8),
              _TextSizeCard(controller: controller),
              const SizedBox(height: 20),
              const _SectionHeader('Privacy and requests'),
              StatefulBuilder(
                  builder: (context, refresh) => Column(children: [
                        SwitchListTile(
                            title: const Text('App lock'),
                            subtitle: const Text('Use your screen lock or biometrics when returning to PocketCode.'),
                            value: controller.storage.locked,
                            onChanged: (value) async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                if (!await controller.storage.authenticate()) {
                                  throw StateError('Authentication required');
                                }
                                await controller.storage.setLock(value);
                                if (context.mounted) refresh(() {});
                              } catch (_) {
                                if (context.mounted) {
                                  messenger.showSnackBar(const SnackBar(
                                      content: Text('Could not change app lock. Check your device screen lock.')));
                                }
                              }
                            }),
                        SwitchListTile(
                            title: const Text('Automatic extra requests'),
                            subtitle: const Text(
                                'Retries, format conversions and follow-ups may cost more. Turn off to limit each send to one request.'),
                            value: controller.api.allowExtra,
                            onChanged: controller.sending
                                ? null
                                : (value) async {
                                    try {
                                      await controller.storage.setExtras(value);
                                      controller.api.allowExtra = value;
                                      if (context.mounted) refresh(() {});
                                    } catch (_) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Could not save request preference.')));
                                      }
                                    }
                                  })
                      ])),
              const _SectionHeader('About'),
              const SizedBox(height: 8),
              SurfacePanel(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.code_rounded, size: 20, color: AppPalette.of(context).onSurface),
                        SizedBox(width: 10),
                        Flexible(
                            child: Text('PocketCode', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15))),
                        SizedBox(width: 8),
                        Text('v0.3.6', style: TextStyle(color: AppPalette.of(context).muted, fontSize: 12.5)),
                      ]),
                      SizedBox(height: 8),
                      Text(
                        'A mobile chat client for any OpenAI-compatible or Anthropic-compatible '
                        'AI API. Conversations and provider settings stay on this device; API keys '
                        'are stored in encrypted device storage and used only to talk to the '
                        'endpoints you configure.',
                        style: TextStyle(color: AppPalette.of(context).muted, fontSize: 13, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: TextStyle(
          color: AppPalette.of(context).muted,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      );
}

class _TextSizeCard extends StatefulWidget {
  const _TextSizeCard({required this.controller});

  final AppController controller;

  @override
  State<_TextSizeCard> createState() => _TextSizeCardState();
}

class _TextSizeCardState extends State<_TextSizeCard> {
  late double _value = widget.controller.uiScale;

  int percentage(double value) => (value * 100).round();

  @override
  Widget build(BuildContext context) {
    final percent = percentage(_value);
    return SurfacePanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.text_fields_rounded, size: 20, color: AppPalette.of(context).onSurface),
              SizedBox(width: 10),
              Expanded(
                child: Text('Text size', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              ),
            ]),
            Slider(
              value: _value,
              min: AppTheme.minTextScale,
              max: AppTheme.maxTextScale,
              divisions: 10,
              label: '$percent%',
              onChanged: (value) {
                setState(() => _value = value);
                widget.controller.setUiScale(value);
              },
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppPalette.of(context).subtle,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Preview — chat text reads like this at $percent% size.',
                    style: TextStyle(fontSize: AppType.chat, height: 1.45, color: AppPalette.of(context).onSurface),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Secondary text, subtitles, and notes.',
                    style: TextStyle(fontSize: AppType.secondary, color: AppPalette.of(context).muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
