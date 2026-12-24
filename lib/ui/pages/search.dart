import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../core/app_state.dart';
import '../../core/db.dart';
import '../shell.dart';
import '../widgets.dart';
import 'ideas.dart';
import 'marketing.dart';
import 'notes.dart';
import 'projects.dart';

/// Global search over notes, ideas, strategies, projects, tasks, memories,
/// AI chats and income targets (SQLite FTS5, works offline).
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final q = TextEditingController();
  String? entity;
  String? ws;

  static const kinds = {
    'notes': 'Catatan',
    'ideas': 'Ide',
    'marketing_strategies': 'Strategi',
    'projects': 'Proyek',
    'tasks': 'Tugas',
    'income_targets': 'Target',
    'ai_memories': 'Memori',
    'ai_messages': 'Riwayat AI',
  };

  void _open(SearchHit h) {
    final db = ref.read(dbProvider);
    switch (h.entity) {
      case 'notes':
        openPage(context, NoteEditor(id: h.id));
      case 'ideas':
        openPage(context, IdeaPage(id: h.id));
      case 'marketing_strategies':
        openPage(context, StrategyPage(id: h.id));
      case 'projects':
        openPage(context, ProjectPage(id: h.id));
      case 'tasks':
        final t = db.get('tasks', h.id);
        if (t != null && t.s('project_id').isNotEmpty) {
          openPage(context, ProjectPage(id: t.s('project_id')));
        } else {
          showTaskEditor(context, ref, id: h.id);
        }
      default:
        toast(context, h.snippet.replaceAll('[', '').replaceAll(']', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final recent = (db.getSetting('recent_searches') ?? '').split('\n').where((e) => e.isNotEmpty).toList();
    final hits = q.text.trim().isEmpty ? <SearchHit>[] : db.search(q.text, entity: entity, workspaceId: ws, limit: 80);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: q,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Cari semua catatan, ide, proyek…', prefixIcon: Icon(Icons.search_rounded)),
          onChanged: (_) => setState(() {}),
          onSubmitted: (v) {
            if (v.trim().isEmpty) return;
            final list = [v.trim(), ...recent.where((r) => r != v.trim())].take(8).join('\n');
            db.setSetting('recent_searches', list);
          },
        ),
      ),
      body: PageBody(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: const Text('Semua'), selected: entity == null, onSelected: (_) => setState(() => entity = null)),
                ),
                for (final k in kinds.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(k.value), selected: entity == k.key, onSelected: (_) => setState(() => entity = k.key)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 320,
            child: WorkspacePicker(value: ws, onChanged: (v) => setState(() => ws = v), label: 'Filter workspace'),
          ),
          if (q.text.trim().isEmpty && recent.isNotEmpty) ...[
            const SectionTitle('Pencarian terakhir', icon: Icons.history_rounded),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final r in recent) ActionChip(label: Text(r), onPressed: () => setState(() => q.text = r))],
            ),
          ],
          if (q.text.trim().isNotEmpty && hits.isEmpty)
            const EmptyState(icon: Icons.search_off_rounded, title: 'Tidak ditemukan', body: 'Coba kata lain atau hapus filter.'),
          for (final h in hits)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text(AiService.entityLabel(h.entity).substring(0, 1))),
              title: Text(h.title.isEmpty ? 'Tanpa judul' : h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${kinds[h.entity] ?? h.entity} • ${h.snippet.replaceAll('[', '').replaceAll(']', '')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _open(h),
            ),
        ],
      ),
    );
  }
}
