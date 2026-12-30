import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/reply_file.dart';

Future<Uint8List> _encode((ReplyFile, ByteData?) request) => request.$1.encode(font: request.$2);

class ReplyFileButton extends StatefulWidget {
  const ReplyFileButton({super.key, required this.content, this.filename});
  final String content;
  final String? filename;

  @override
  State<ReplyFileButton> createState() => _ReplyFileButtonState();
}

class _ReplyFileButtonState extends State<ReplyFileButton> {
  bool _saving = false;

  Future<void> _save(String name) async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final csv = name.toLowerCase().endsWith('.csv');
      final mode = await showDialog<bool>(
          context: context,
          builder: (ctx) =>
              AlertDialog(title: Text(name), scrollable: true, content: SelectableText(widget.content), actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                if (csv)
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Keep formulas (trusted data only)')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true), child: Text(csv ? 'Save as text cells' : 'Save'))
              ]));
      if (mode == null || !mounted) return;
      final content = csv && mode ? ReplyFile.safeCsv(widget.content) : widget.content;
      final font = name.endsWith('.pdf') ? await rootBundle.load('assets/fonts/GoogleSans-Regular.ttf') : null;
      final bytes = await compute(_encode, (ReplyFile(name, content), font));
      if (!mounted) return;
      final saved =
          await const MethodChannel('pocketcode/documents').invokeMethod<bool>('save', {'name': name, 'bytes': bytes});
      if (saved == true && mounted) {
        messenger.showSnackBar(SnackBar(content: Text('Saved $name')));
      }
    } catch (error) {
      if (mounted) {
        messenger
            .showSnackBar(SnackBar(content: Text('Could not save $name. Check the format and available storage.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.filename;
    if (_saving) {
      return const Padding(
          padding: EdgeInsets.all(8),
          child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (name != null) {
      return OutlinedButton.icon(
          onPressed: () => _save(name), icon: const Icon(Icons.download), label: Text('Save $name'));
    }
    return PopupMenuButton<String>(
      tooltip: 'Save reply as file',
      icon: const Icon(Icons.download_outlined, size: 18),
      onSelected: (ext) => _save('reply.$ext'),
      itemBuilder: (_) => [
        for (final ext in ['pdf', 'docx', 'txt', 'md'])
          PopupMenuItem(value: ext, child: Text('Save as ${ext.toUpperCase()}'))
      ],
    );
  }
}
