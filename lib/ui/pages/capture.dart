import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../widgets.dart';

/// Brain dump: write fast, sort later. Everything lands in the Inbox.
Future<void> showQuickCapture(BuildContext context, WidgetRef ref, {String? workspaceId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: _CaptureSheet(workspaceId: workspaceId),
    ),
  );
}

class _CaptureSheet extends ConsumerStatefulWidget {
  const _CaptureSheet({this.workspaceId});
  final String? workspaceId;
  @override
  ConsumerState<_CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends ConsumerState<_CaptureSheet> {
  static const types = {
    'text': (Icons.notes_rounded, 'Teks'),
    'idea': (Icons.lightbulb_outline, 'Ide mentah'),
    'link': (Icons.link_rounded, 'Link'),
    'checklist': (Icons.checklist_rounded, 'Checklist'),
    'question': (Icons.help_outline_rounded, 'Pertanyaan'),
    'plan': (Icons.event_note_rounded, 'Rencana'),
  };
  String type = 'text';
  final text = TextEditingController();
  final url = TextEditingController();
  String? ws;

  @override
  void initState() {
    super.initState();
    ws = widget.workspaceId;
  }

  void _save() {
    final body = text.text.trim();
    if (body.isEmpty && url.text.trim().isEmpty) return;
    var content = body;
    if (type == 'checklist') {
      content = body.split('\n').where((l) => l.trim().isNotEmpty).map((l) => l.startsWith('- [') ? l : '- [ ] ${l.trim()}').join('\n');
    }
    final firstLine = (body.isEmpty ? url.text.trim() : body).split('\n').first;
    ref.db.upsert('notes', {
      'title': firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine,
      'body': type == 'link' ? '${url.text.trim()}\n\n$content'.trim() : content,
      'source_url': type == 'link' ? url.text.trim() : '',
      'kind': 'inbox',
      'capture_type': type,
      'workspace_id': ws,
      'tags': type == 'idea' ? 'ide' : (type == 'question' ? 'pertanyaan' : ''),
    });
    ref.changed();
    Navigator.pop(context);
    toast(context, 'Masuk ke Inbox');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, color: Brand.amber),
              const SizedBox(width: 8),
              Text('Quick Capture', style: t.textTheme.titleLarge),
              const Spacer(),
              Text('ke Inbox', style: t.textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in types.entries)
                ChoiceChip(
                  avatar: Icon(e.value.$1, size: 16),
                  label: Text(e.value.$2),
                  selected: type == e.key,
                  onSelected: (_) => setState(() => type = e.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (type == 'link') ...[
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Alamat link', prefixIcon: Icon(Icons.link_rounded)),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: text,
            autofocus: true,
            minLines: 4,
            maxLines: 12,
            decoration: InputDecoration(
              hintText: switch (type) {
                'checklist' => 'Satu item per baris',
                'question' => 'Pertanyaan yang ingin dijawab nanti',
                'plan' => 'Rencana kegiatan, kapan, dengan siapa',
                'link' => 'Kenapa link ini penting?',
                'idea' => 'Tulis idenya apa adanya, nanti dirapikan AI',
                _ => 'Apa yang sedang kamu pikirkan?',
              },
            ),
          ),
          const SizedBox(height: 10),
          WorkspacePicker(value: ws, onChanged: (v) => setState(() => ws = v)),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.inbox_rounded), label: const Text('Simpan ke Inbox')),
        ],
      ),
    );
  }
}
