import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/ai_client.dart';
import '../ai/ai_service.dart';
import '../ai/prompts.dart';
import '../core/app_state.dart';
import '../core/db.dart';
import '../core/theme.dart';
import 'widgets.dart';

final aiServiceProvider = Provider<AiService>((ref) => AiService(ref.read(dbProvider), ref.read(secureStoreProvider)));

/// Shows what will be sent to the AI and lets the user drop items.
/// Returns null when cancelled.
Future<List<ContextItem>?> reviewContext(BuildContext context, WidgetRef ref, List<ContextItem> items, {String? content}) async {
  final prefs = ref.read(prefsProvider);
  if (!prefs.previewContext) return items;
  return showDialog<List<ContextItem>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        return AlertDialog(
          title: const Text('Data yang akan dikirim ke AI'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  '${prefs.provider == 'gemini' ? 'Google Gemini' : 'DeepSeek'} akan menerima isi yang kamu minta${items.isEmpty ? '.' : ', ditambah konteks berikut. Hapus centang untuk tidak mengirimnya.'} Catatan privat dan workspace yang dikunci tidak pernah ikut.',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
                if (content != null && content.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Theme.of(c).colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(10)),
                    child: Text(content.length > 400 ? '${content.substring(0, 400)}…' : content, style: Theme.of(c).textTheme.bodySmall),
                  ),
                ],
                for (final i in items)
                  CheckboxListTile(
                    value: i.include,
                    onChanged: (v) => set(() => i.include = v ?? false),
                    title: Text(i.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(i.text.replaceAll('\n', ' '), maxLines: 2, overflow: TextOverflow.ellipsis),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
            FilledButton.icon(icon: const Icon(Icons.send_rounded, size: 18), onPressed: () => Navigator.pop(c, items), label: const Text('Kirim')),
          ],
        );
      },
    ),
  );
}

/// Makes sure an API key exists; otherwise explains where to set it.
Future<bool> ensureAiReady(BuildContext context, WidgetRef ref) async {
  final ok = await ref.read(aiServiceProvider).hasKey();
  if (!ok && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.key_rounded),
        title: const Text('API key belum diisi'),
        content: const Text(
          'Fitur AI butuh API key DeepSeek atau Gemini milikmu. Buka Pengaturan > AI, pilih penyedia, lalu tempel key-nya. Semua fitur lain tetap bisa dipakai tanpa internet.',
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Mengerti'))],
      ),
    );
  }
  return ok;
}

class SaveTarget {
  const SaveTarget(this.label, this.icon, this.onSave);
  final String label;
  final IconData icon;
  final FutureOr<void> Function(String text) onSave;
}

/// Bottom sheet that streams an AI answer with stop, copy and save actions.
Future<void> showAiStream(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required Stream<AiChunk> Function(CancelToken cancel) start,
  List<SaveTarget> extraTargets = const [],
  String? workspaceId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => FractionallySizedBox(
      heightFactor: 0.9,
      child: _AiStreamSheet(title: title, start: start, extraTargets: extraTargets, workspaceId: workspaceId),
    ),
  );
}

class _AiStreamSheet extends ConsumerStatefulWidget {
  const _AiStreamSheet({required this.title, required this.start, required this.extraTargets, this.workspaceId});
  final String title;
  final Stream<AiChunk> Function(CancelToken) start;
  final List<SaveTarget> extraTargets;
  final String? workspaceId;
  @override
  ConsumerState<_AiStreamSheet> createState() => _AiStreamSheetState();
}

class _AiStreamSheetState extends ConsumerState<_AiStreamSheet> {
  final buf = StringBuffer();
  final thinking = StringBuffer();
  CancelToken? cancel;
  StreamSubscription<AiChunk>? sub;
  String? error;
  bool done = false;
  AiUsage? usage;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _run() {
    buf.clear();
    thinking.clear();
    error = null;
    done = false;
    cancel = CancelToken();
    sub = widget
        .start(cancel!)
        .listen(
          (c) {
            setState(() {
              buf.write(c.content);
              thinking.write(c.reasoning);
              if (c.usage != null) usage = c.usage;
            });
          },
          onError: (Object e) {
            if (mounted) {
              setState(() {
                error = e.toString();
                done = true;
              });
            }
          },
          onDone: () {
            if (mounted) setState(() => done = true);
            ref.changed();
          },
        );
  }

  @override
  void dispose() {
    cancel?.cancel();
    sub?.cancel();
    super.dispose();
  }

  void _stop() {
    cancel?.cancel();
    sub?.cancel();
    setState(() => done = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final text = buf.toString();
    final db = ref.read(dbProvider);
    final targets = <SaveTarget>[
      ...widget.extraTargets,
      SaveTarget('Simpan jadi catatan', Icons.note_add_outlined, (s) {
        db.upsert('notes', {'title': widget.title, 'body': s, 'workspace_id': widget.workspaceId, 'tags': 'ai'});
      }),
      SaveTarget('Jadikan ide', Icons.lightbulb_outline, (s) {
        db.upsert('ideas', {'title': widget.title, 'description': s, 'workspace_id': widget.workspaceId});
      }),
      SaveTarget('Jadikan tugas', Icons.check_circle_outline, (s) {
        db.upsert('tasks', {'title': widget.title, 'notes': s, 'workspace_id': widget.workspaceId});
      }),
      SaveTarget('Jadikan proyek', Icons.rocket_launch_outlined, (s) {
        db.upsert('projects', {'title': widget.title, 'description': s, 'workspace_id': widget.workspaceId});
      }),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, color: Brand.violetSoft),
              const SizedBox(width: 10),
              Expanded(
                child: Text(widget.title, style: t.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              if (!done) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
              child: ListView(
                children: [
                  if (thinking.isNotEmpty)
                    ExpansionTile(
                      title: Text('Proses berpikir AI', style: t.textTheme.labelLarge),
                      tilePadding: EdgeInsets.zero,
                      children: [Text(thinking.toString(), style: t.textTheme.bodySmall)],
                    ),
                  if (text.isEmpty && error == null && !done) Text('Menunggu jawaban…', style: t.textTheme.bodyMedium),
                  if (text.isNotEmpty) Md(text),
                  if (error != null)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Brand.rose.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                      child: Text(error!, style: const TextStyle(color: Brand.rose)),
                    ),
                ],
              ),
            ),
          ),
          if (usage != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Token: ${usage!.input} masuk, ${usage!.output} keluar',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!done) FilledButton.tonalIcon(onPressed: _stop, icon: const Icon(Icons.stop_rounded), label: const Text('Stop')),
              if (done) OutlinedButton.icon(onPressed: () => setState(_run), icon: const Icon(Icons.refresh_rounded), label: const Text('Ulangi')),
              if (text.isNotEmpty)
                OutlinedButton.icon(onPressed: () => copyText(context, text), icon: const Icon(Icons.copy_rounded), label: const Text('Salin')),
              if (done && text.isNotEmpty)
                PopupMenuButton<SaveTarget>(
                  itemBuilder: (_) => [
                    for (final s in targets)
                      PopupMenuItem(
                        value: s,
                        child: ListTile(leading: Icon(s.icon), title: Text(s.label), dense: true),
                      ),
                  ],
                  onSelected: (s) async {
                    await s.onSave(text);
                    ref.changed();
                    if (context.mounted) toast(context, '${s.label}: tersimpan');
                  },
                  child: const Chip(avatar: Icon(Icons.save_alt_rounded, size: 18), label: Text('Simpan…')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// AI action menu used on notes, ideas, projects and strategies.
class AiActionButton extends ConsumerWidget {
  const AiActionButton({super.key, required this.title, required this.content, this.workspaceId, this.extraTargets = const []});
  final String title;
  final String Function() content;
  final String? workspaceId;
  final List<SaveTarget> extraTargets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Aksi AI',
      icon: const Icon(Icons.auto_awesome, color: Brand.violetSoft),
      itemBuilder: (_) => [
        for (final a in aiActions.keys) PopupMenuItem(value: a, child: Text(a)),
        const PopupMenuItem(value: 'Find Related Notes', child: Text('Find Related Notes')),
        const PopupMenuItem(value: 'Research', child: Text('Research (internet)')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: '__custom', child: Text('Perintah sendiri…')),
      ],
      onSelected: (a) => runAiAction(context, ref, a, title: title, content: content(), workspaceId: workspaceId, extraTargets: extraTargets),
    );
  }
}

Future<void> runAiAction(
  BuildContext context,
  WidgetRef ref,
  String action, {
  required String title,
  required String content,
  String? workspaceId,
  List<SaveTarget> extraTargets = const [],
  String? instruction,
}) async {
  final svc = ref.read(aiServiceProvider);
  if (action == 'Find Related Notes') {
    await showRelated(context, ref, '$title $content', exclude: title);
    return;
  }
  if (!await ensureAiReady(context, ref) || !context.mounted) return;
  String? custom = instruction;
  if (action == '__custom') {
    custom = await promptText(context, 'Perintah untuk AI', hint: 'Misal: buat 5 judul iklan dari ide ini', lines: 3);
    if (custom == null || custom.trim().isEmpty || !context.mounted) return;
  }
  final ctx = svc.buildContext('$title $content', workspaceId: workspaceId);
  final chosen = await reviewContext(context, ref, ctx, content: content);
  if (chosen == null || !context.mounted) return;
  if (action == 'Research') {
    await runResearch(context, ref, '$title\n$content', workspaceId: workspaceId, ctx: chosen);
    return;
  }
  await showAiStream(
    context,
    ref,
    title: action == '__custom' ? 'Perintah: $title' : '$action: $title',
    workspaceId: workspaceId,
    extraTargets: extraTargets,
    start: (cancel) => svc.runAction(action, content, workspaceId: workspaceId, custom: custom, ctx: chosen, cancel: cancel),
  );
}

/// Web research; the result is kept as a research note with its sources.
Future<void> runResearch(BuildContext context, WidgetRef ref, String question, {String? workspaceId, List<ContextItem> ctx = const []}) async {
  if (!await ensureAiReady(context, ref) || !context.mounted) return;
  final svc = ref.read(aiServiceProvider);
  final cancel = CancelToken();
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      content: const Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('AI sedang mencari dan membaca sumber di internet…')),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            cancel.cancel();
            Navigator.pop(c);
          },
          child: const Text('Batal'),
        ),
      ],
    ),
  );
  try {
    final r = await svc.research(question, ctx: ctx, cancel: cancel);
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    final now = DateTime.now();
    final sources = r.sources.isEmpty
        ? '\n\n## Sumber\nPenyedia AI tidak melaporkan sumber untuk jawaban ini, jadi anggap isinya belum terverifikasi.'
        : '\n\n## Sumber (diakses ${dateLabel(now)})\n${r.sources.map((s) => '- [${s.title.isEmpty ? s.url : s.title}](${s.url})').join('\n')}';
    final firstLine = question.split('\n').first;
    final body = '${r.content}$sources';
    final id = ref.read(dbProvider).upsert('notes', {
      'title': 'Riset: ${firstLine.length > 70 ? firstLine.substring(0, 70) : firstLine}',
      'body': body,
      'folder': 'Riset',
      'tags': 'riset',
      'workspace_id': workspaceId,
    });
    ref.changed();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.9,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Hasil riset (tersimpan di folder Riset)', style: Theme.of(c).textTheme.titleMedium),
              Text('${r.sources.length} sumber, ${r.searches} pencarian/pembacaan', style: Theme.of(c).textTheme.bodySmall),
              const SizedBox(height: 8),
              Expanded(child: SingleChildScrollView(child: Md(body))),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(onPressed: () => copyText(c, body), icon: const Icon(Icons.copy_rounded), label: const Text('Salin')),
                  const Spacer(),
                  Text('ID catatan: ${id.substring(0, 8)}', style: Theme.of(c).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  } catch (e) {
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).maybePop();
    if (!cancel.isCancelled) toast(context, e.toString());
  }
}

/// Related records found with local full-text search (no AI cost).
Future<void> showRelated(BuildContext context, WidgetRef ref, String text, {String? exclude}) async {
  final db = ref.read(dbProvider);
  final hits = db.search(text, any: true, limit: 20).where((h) => h.title != exclude && h.entity != 'ai_messages').toList();
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => hits.isEmpty
        ? const SizedBox(
            height: 200,
            child: EmptyState(icon: Icons.hub_outlined, title: 'Belum ada catatan terkait'),
          )
        : ListView(
            children: [
              const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Terkait berdasarkan kata yang sama')),
              for (final h in hits)
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(h.title),
                  subtitle: Text('${AiService.entityLabel(h.entity)} • ${h.snippet}', maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
  );
}

/// Shows proposed tasks from the AI and adds only the ones the user keeps.
Future<int> previewAndAddTasks(BuildContext context, WidgetRef ref, Map<String, dynamic> plan, {required String projectId, String? workspaceId}) async {
  final db = ref.read(dbProvider);
  final ms = ((plan['milestones'] as List?) ?? const []).whereType<Map>().toList();
  final tasks = ((plan['tasks'] as List?) ?? const []).whereType<Map>().toList();
  final keepM = List<bool>.filled(ms.length, true);
  final keepT = List<bool>.filled(tasks.length, true);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Usulan AI, cek dulu sebelum ditambahkan'),
        content: SizedBox(
          width: 560,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (ms.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Milestone', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              for (var i = 0; i < ms.length; i++)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: keepM[i],
                  onChanged: (v) => set(() => keepM[i] = v ?? false),
                  title: Text('${ms[i]['judul'] ?? ''}'),
                  subtitle: ms[i]['hari_dari_mulai'] == null ? null : Text('Hari ke-${ms[i]['hari_dari_mulai']}'),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Tugas', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              for (var i = 0; i < tasks.length; i++)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: keepT[i],
                  onChanged: (v) => set(() => keepT[i] = v ?? false),
                  title: Text('${tasks[i]['judul'] ?? ''}'),
                  subtitle: Text(
                    [
                      '${tasks[i]['prioritas'] ?? 'sedang'}',
                      if (tasks[i]['durasi_hari'] != null) '${tasks[i]['durasi_hari']} hari',
                      if ('${tasks[i]['bergantung_pada'] ?? ''}'.isNotEmpty) 'setelah: ${tasks[i]['bergantung_pada']}',
                    ].join(' • '),
                  ),
                ),
              if ((plan['risiko'] as List?)?.isNotEmpty ?? false) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Risiko', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final r in plan['risiko'] as List) Text('• $r'),
              ],
              if ((plan['kpi'] as List?)?.isNotEmpty ?? false) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('KPI', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final k in plan['kpi'] as List) Text('• $k'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Tambahkan ${keepT.where((k) => k).length} tugas')),
        ],
      ),
    ),
  );
  if (ok != true) return 0;
  final project = db.get('projects', projectId);
  final start = project?.date('start_date') ?? DateTime.now();
  final msIds = <String, String>{};
  final taskIds = <String, String>{};
  var added = 0;
  db.transaction(() {
    for (var i = 0; i < ms.length; i++) {
      if (!keepM[i]) continue;
      final d = (ms[i]['hari_dari_mulai'] as num?)?.toInt();
      msIds['${ms[i]['judul']}'] = db.upsert('milestones', {
        'project_id': projectId,
        'title': '${ms[i]['judul'] ?? ''}',
        'due_date': d == null ? null : start.add(Duration(days: d)).millisecondsSinceEpoch,
        'sort': i,
      });
    }
    var cursor = start;
    for (var i = 0; i < tasks.length; i++) {
      final dur = (tasks[i]['durasi_hari'] as num?)?.toInt() ?? 1;
      cursor = cursor.add(Duration(days: dur));
      if (!keepT[i]) continue;
      final p = '${tasks[i]['prioritas'] ?? 'sedang'}';
      final dep = taskIds['${tasks[i]['bergantung_pada'] ?? ''}'];
      taskIds['${tasks[i]['judul']}'] = db.upsert('tasks', {
        'project_id': projectId,
        'workspace_id': workspaceId,
        'milestone_id': msIds['${tasks[i]['milestone'] ?? ''}'],
        'title': '${tasks[i]['judul'] ?? ''}',
        'notes': '${tasks[i]['catatan'] ?? ''}',
        'priority': const {'rendah', 'sedang', 'tinggi'}.contains(p) ? p : 'sedang',
        'due_date': cursor.millisecondsSinceEpoch,
        'depends_on': dep ?? '',
        'sort': i,
      });
      added++;
    }
  });
  ref.changed();
  return added;
}
