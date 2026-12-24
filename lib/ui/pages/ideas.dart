import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/prompts.dart';
import '../../core/app_state.dart';
import '../../core/backup.dart';
import '../../core/db.dart';
import '../../core/metrics.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../shell.dart';
import '../widgets.dart';
import 'projects.dart';

const ideaStatuses = ['baru', 'dikembangkan', 'divalidasi', 'dieksekusi', 'diarsipkan'];
const ideaStatusLabels = {'baru': 'Baru', 'dikembangkan': 'Dikembangkan', 'divalidasi': 'Divalidasi', 'dieksekusi': 'Dieksekusi', 'diarsipkan': 'Diarsipkan'};

String ideaText(Rec i) {
  final b = StringBuffer();
  for (final k in const {
    'title': 'Nama ide',
    'description': 'Deskripsi awal',
    'background': 'Latar belakang',
    'problem': 'Masalah yang ingin diselesaikan',
    'target_customer': 'Target pelanggan',
    'product': 'Produk atau layanan',
    'capital_estimate': 'Perkiraan modal',
    'revenue_potential': 'Potensi pendapatan',
    'references_text': 'Referensi',
    'reason': 'Alasan pengembangan',
    'priority': 'Prioritas',
    'notes': 'Catatan tambahan',
  }.entries) {
    final v = i.s(k.key).trim();
    if (v.isNotEmpty) b.writeln('${k.value}: $v');
  }
  final td = i.date('target_date');
  if (td != null) b.writeln('Target waktu: ${dateLabel(td)}');
  return b.toString();
}

double? ideaScore(Rec i) {
  if (i.s('scores').isEmpty) return null;
  try {
    final s = AiScores.parse(i.s('scores'));
    return s.isEmpty ? null : ideaTotalScore(s);
  } catch (_) {
    return null;
  }
}

class AiScores {
  static Map<String, num> parse(String json) {
    final obj = jsonDecode(json) as Map<String, dynamic>;
    final s = obj['skor'] as Map? ?? const {};
    final out = <String, num>{};
    for (final k in ideaCriteria.keys) {
      final v = s[k];
      final n = v is Map ? v['nilai'] : v;
      final val = n is num ? n : num.tryParse('$n');
      if (val != null && val >= 1 && val <= 10) out[k] = val;
    }
    return out;
  }
}

class IdeasView extends ConsumerStatefulWidget {
  const IdeasView({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  ConsumerState<IdeasView> createState() => _IdeasViewState();
}

class _IdeasViewState extends ConsumerState<IdeasView> {
  String status = 'aktif';
  String sort = 'baru';
  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final ws = widget.workspaceId;
    var ideas = db.list('ideas', where: ws == null ? null : 'workspace_id = ?', args: ws == null ? const [] : [ws]);
    if (status == 'aktif') ideas = ideas.where((i) => i.s('status') != 'diarsipkan').toList();
    if (ideaStatuses.contains(status)) ideas = ideas.where((i) => i.s('status') == status).toList();
    if (sort == 'skor') ideas.sort((a, b) => (ideaScore(b) ?? -1).compareTo(ideaScore(a) ?? -1));
    if (sort == 'prioritas') {
      const order = {'tinggi': 0, 'sedang': 1, 'rendah': 2};
      ideas.sort((a, b) => (order[a.s('priority')] ?? 1).compareTo(order[b.s('priority')] ?? 1));
    }
    return PageBody(
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final s in ['aktif', ...ideaStatuses])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(s == 'aktif' ? 'Aktif' : ideaStatusLabels[s]!),
                          selected: status == s,
                          onSelected: (_) => setState(() => status = s),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.sort_rounded),
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'baru', child: Text('Terbaru')),
                PopupMenuItem(value: 'skor', child: Text('Skor AI tertinggi')),
                PopupMenuItem(value: 'prioritas', child: Text('Prioritas')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (ideas.length >= 2)
          Card(
            child: ListTile(
              leading: const Icon(Icons.compare_arrows_rounded, color: Brand.violetSoft),
              title: const Text('Bandingkan ide dengan AI'),
              subtitle: Text('Analisis ${ideas.length > 5 ? 5 : ideas.length} ide teratas di daftar ini'),
              onTap: () =>
                  runAiAction(context, ref, 'Compare', title: 'Perbandingan ide', content: ideas.take(5).map(ideaText).join('\n---\n'), workspaceId: ws),
            ),
          ),
        const SizedBox(height: 10),
        if (ideas.isEmpty)
          EmptyState(
            icon: Icons.lightbulb_outline,
            title: 'Idea Lab masih kosong',
            body: 'Simpan ide mentah, lalu kembangkan dan nilai bersama AI.',
            action: 'Tambah ide',
            onAction: () => openPage(context, IdeaPage(workspaceId: ws)),
          ),
        for (final i in ideas)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IdeaCard(idea: i),
          ),
      ],
    );
  }
}

class IdeaCard extends ConsumerWidget {
  const IdeaCard({super.key, required this.idea});
  final Rec idea;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final score = ideaScore(idea);
    final ws = idea.s('workspace_id').isEmpty ? null : ref.read(dbProvider).get('workspaces', idea.s('workspace_id'));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPage(context, IdeaPage(id: idea['id'] as String)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: score == null ? null : Brand.gradient,
                  color: score == null ? t.colorScheme.surfaceContainerHigh : null,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: score == null
                    ? Icon(Icons.lightbulb_outline, color: t.colorScheme.primary)
                    : Text(
                        score.toStringAsFixed(1).replaceAll('.', ','),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      idea.s('title').isEmpty ? 'Ide tanpa nama' : idea.s('title'),
                      style: t.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (idea.s('description').isNotEmpty)
                      Text(idea.s('description'), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pill(ideaStatusLabels[idea.s('status')] ?? idea.s('status')),
                        Pill(idea.s('priority'), color: priorityColor(idea.s('priority'))),
                        if (idea.s('analysis').isNotEmpty) const Pill('Sudah dianalisis', icon: Icons.auto_awesome, color: Brand.emerald),
                        if (ws != null) Pill(ws.s('name'), color: workspaceColor(ws)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class IdeaPage extends ConsumerStatefulWidget {
  const IdeaPage({super.key, this.id, this.workspaceId});
  final String? id;
  final String? workspaceId;
  @override
  ConsumerState<IdeaPage> createState() => _IdeaPageState();
}

class _IdeaPageState extends ConsumerState<IdeaPage> with SingleTickerProviderStateMixin {
  String? id;
  late Map<String, Object?> data;
  late final TabController tabs;
  bool dirty = false;

  @override
  void initState() {
    super.initState();
    id = widget.id;
    final r = id == null ? null : ref.read(dbProvider).get('ideas', id!);
    data = r == null ? {'workspace_id': widget.workspaceId, 'priority': 'sedang', 'status': 'baru'} : Map<String, Object?>.from(r);
    tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  void _save({bool quiet = false}) {
    if ((data['title'] as String? ?? '').trim().isEmpty && id == null) {
      if (!quiet) toast(context, 'Isi nama ide dulu');
      return;
    }
    id = ref.db.upsert('ideas', {...data, 'id': id});
    data['id'] = id;
    dirty = false;
    ref.changed();
    if (!quiet) toast(context, 'Ide tersimpan');
  }

  Rec get _row => ref.read(dbProvider).get('ideas', id!) ?? data;

  Future<void> _develop() async {
    _save(quiet: true);
    if (id == null || !await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final text = ideaText(_row);
    final ctx = await reviewContext(context, ref, svc.buildContext(text, workspaceId: data['workspace_id'] as String?), content: text);
    if (ctx == null || !mounted) return;
    await showAiStream(
      context,
      ref,
      title: 'Develop with AI: ${data['title']}',
      workspaceId: data['workspace_id'] as String?,
      extraTargets: [
        SaveTarget('Simpan ke analisis ide ini', Icons.save_rounded, (s) {
          ref.db.upsert('ideas', {'id': id, 'analysis': s, 'analysis_at': nowMs(), 'status': data['status'] == 'baru' ? 'dikembangkan' : data['status']});
        }),
      ],
      start: (cancel) => svc.runAction('develop', text, custom: developIdeaPrompt, ctx: ctx, cancel: cancel),
    );
    if (mounted) setState(() => data = Map.of(_row));
  }

  Future<void> _score() async {
    _save(quiet: true);
    if (id == null || !await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final text = ideaText(_row);
    final ctx = await reviewContext(context, ref, svc.buildContext(text, workspaceId: data['workspace_id'] as String?), content: text);
    if (ctx == null || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final r = await svc.scoreIdea(text, ctx);
      if (!mounted) return;
      Navigator.pop(context);
      ref.db.upsert('ideas', {'id': id, 'scores': jsonEncode(r)});
      ref.changed();
      setState(() => data = Map.of(_row));
      tabs.animateTo(2);
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        toast(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(revisionProvider);
    final t = Theme.of(context);
    void ch() => dirty = true;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && dirty && id != null) {
          ref.db.upsert('ideas', {...data, 'id': id});
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(id == null ? 'Ide baru' : 'Idea Lab'),
          actions: [
            if (id != null)
              AiActionButton(title: data['title'] as String? ?? 'Ide', content: () => ideaText(_row), workspaceId: data['workspace_id'] as String?),
            if (id != null)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'project':
                      _save(quiet: true);
                      await createProject(
                        context,
                        ref,
                        workspaceId: data['workspace_id'] as String?,
                        title: data['title'] as String? ?? '',
                        description: ideaText(_row),
                        sourceType: 'ideas',
                        sourceId: id!,
                      );
                      ref.db.upsert('ideas', {'id': id, 'status': 'dieksekusi'});
                      ref.changed();
                    case 'research':
                      runResearch(
                        context,
                        ref,
                        'Riset pasar dan kompetitor untuk ide bisnis berikut:\n${ideaText(_row)}',
                        workspaceId: data['workspace_id'] as String?,
                      );
                    case 'pdf':
                      final row = _row;
                      final md = '${ideaText(row)}\n${row.s('analysis').isEmpty ? '' : '\n# Analisis AI\n${row.s('analysis')}'}';
                      final pdf = await markdownToPdf('Analisis ide: ${row.s('title')}', md);
                      if (context.mounted) await saveBytes(context, '${safeFileName(row.s('title'))}-analisis.pdf', pdf, mime: 'application/pdf');
                    case 'delete':
                      if (await confirm(context, 'Hapus ide?', 'Ide dan analisisnya akan dihapus.', ok: 'Hapus', danger: true)) {
                        ref.db.softDelete('ideas', id!);
                        ref.changed();
                        dirty = false;
                        if (context.mounted) Navigator.pop(context);
                      }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'project',
                    child: ListTile(leading: Icon(Icons.rocket_launch_outlined), title: Text('Jadikan proyek'), dense: true),
                  ),
                  PopupMenuItem(
                    value: 'research',
                    child: ListTile(leading: Icon(Icons.travel_explore_rounded), title: Text('Riset internet'), dense: true),
                  ),
                  PopupMenuItem(
                    value: 'pdf',
                    child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Ekspor analisis PDF'), dense: true),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline, color: Brand.rose),
                      title: Text('Hapus'),
                      dense: true,
                    ),
                  ),
                ],
              ),
          ],
          bottom: TabBar(
            controller: tabs,
            tabs: const [
              Tab(text: 'Detail'),
              Tab(text: 'Analisis AI'),
              Tab(text: 'Skor'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'idea-save',
          onPressed: _save,
          icon: const Icon(Icons.save_rounded),
          label: const Text('Simpan'),
        ),
        body: TabBarView(
          controller: tabs,
          children: [
            PageBody(
              children: [
                BoundField(data: data, field: 'title', label: 'Nama ide', onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'description', label: 'Deskripsi awal', lines: 3, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'background', label: 'Latar belakang', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'problem', label: 'Masalah yang ingin diselesaikan', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'target_customer', label: 'Target pelanggan', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'product', label: 'Produk atau layanan', lines: 2, onChanged: ch),
                const FormGap(),
                Row(
                  children: [
                    Expanded(
                      child: BoundField(data: data, field: 'capital_estimate', label: 'Perkiraan modal', onChanged: ch),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BoundField(data: data, field: 'revenue_potential', label: 'Potensi pendapatan', onChanged: ch),
                    ),
                  ],
                ),
                const FormGap(),
                BoundField(data: data, field: 'references_text', label: 'Referensi (link, contoh, kompetitor)', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'reason', label: 'Alasan pengembangan', lines: 2, onChanged: ch),
                const FormGap(),
                WorkspacePicker(
                  value: data['workspace_id'] as String?,
                  onChanged: (v) => setState(() {
                    data['workspace_id'] = v;
                    dirty = true;
                  }),
                ),
                const FormGap(),
                const Text('Prioritas'),
                const SizedBox(height: 6),
                ChoiceRow(
                  options: const ['rendah', 'sedang', 'tinggi'],
                  value: data['priority'] as String? ?? 'sedang',
                  onChanged: (v) => setState(() {
                    data['priority'] = v;
                    dirty = true;
                  }),
                ),
                const FormGap(),
                const Text('Status'),
                const SizedBox(height: 6),
                ChoiceRow(
                  options: ideaStatuses,
                  labels: ideaStatusLabels,
                  value: data['status'] as String? ?? 'baru',
                  onChanged: (v) => setState(() {
                    data['status'] = v;
                    dirty = true;
                  }),
                ),
                const FormGap(),
                DateField(
                  label: 'Target waktu',
                  value: data['target_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch((data['target_date'] as num).toInt()),
                  onChanged: (d) => setState(() {
                    data['target_date'] = d?.millisecondsSinceEpoch;
                    dirty = true;
                  }),
                ),
                const FormGap(),
                BoundField(data: data, field: 'notes', label: 'Catatan tambahan', lines: 3, onChanged: ch),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(onPressed: _develop, icon: const Icon(Icons.auto_awesome), label: const Text('Develop with AI')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(onPressed: _score, icon: const Icon(Icons.speed_rounded), label: const Text('Nilai ide')),
                    ),
                  ],
                ),
              ],
            ),
            PageBody(
              children: [
                if ((data['analysis'] as String? ?? '').isEmpty)
                  EmptyState(
                    icon: Icons.auto_awesome,
                    title: 'Belum ada analisis',
                    body: 'AI akan membedah idemu: SWOT, Business Model Canvas, target pasar, harga, modal, risiko, validasi, roadmap, action plan, dan KPI. AI diminta kritis, tidak sekadar setuju.',
                    action: 'Develop with AI',
                    onAction: _develop,
                  )
                else ...[
                  Text(
                    'Dianalisis ${dateLabel(DateTime.fromMillisecondsSinceEpoch(((data['analysis_at'] as num?) ?? 0).toInt()))}',
                    style: t.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Md(data['analysis'] as String),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: _develop, icon: const Icon(Icons.refresh_rounded), label: const Text('Analisis ulang')),
                ],
              ],
            ),
            _ScoreTab(scoresJson: data['scores'] as String? ?? '', onScore: _score),
          ],
        ),
      ),
    );
  }
}

class _ScoreTab extends StatelessWidget {
  const _ScoreTab({required this.scoresJson, required this.onScore});
  final String scoresJson;
  final VoidCallback onScore;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (scoresJson.isEmpty) {
      return EmptyState(
        icon: Icons.speed_rounded,
        title: 'Belum dinilai',
        body: 'AI menilai 8 kriteria dengan alasan, asumsi, dan tingkat ketidakpastian.',
        action: 'Nilai ide',
        onAction: onScore,
      );
    }
    Map<String, dynamic> obj;
    try {
      obj = jsonDecode(scoresJson) as Map<String, dynamic>;
    } catch (_) {
      return EmptyState(icon: Icons.error_outline, title: 'Data skor rusak', action: 'Nilai ulang', onAction: onScore);
    }
    final scores = AiScores.parse(scoresJson);
    final total = ideaTotalScore(scores);
    final detail = obj['skor'] as Map? ?? const {};
    return PageBody(
      children: [
        GradientCard(
          child: Row(
            children: [
              Text(total.toStringAsFixed(1).replaceAll('.', ','), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800)),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Skor gabungan dari 10. Modal, persaingan, dan risiko dibalik: makin rendah makin baik. Dihitung oleh aplikasi dari nilai AI.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final k in ideaCriteria.entries)
          if (scores.containsKey(k.key))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(k.value, style: t.textTheme.titleSmall)),
                        Text('${scores[k.key]}/10', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ProgressLine(
                      scores[k.key]! * 10.0,
                      color: const {'kebutuhan_modal', 'tingkat_persaingan', 'risiko'}.contains(k.key) ? Brand.amber : Brand.emerald,
                    ),
                    if (detail[k.key] is Map) ...[
                      const SizedBox(height: 6),
                      Text('${detail[k.key]['alasan'] ?? ''}'),
                      if ('${detail[k.key]['asumsi'] ?? ''}'.isNotEmpty) Text('Asumsi: ${detail[k.key]['asumsi']}', style: t.textTheme.bodySmall),
                      if ('${detail[k.key]['ketidakpastian'] ?? ''}'.isNotEmpty)
                        Text('Ketidakpastian: ${detail[k.key]['ketidakpastian']}', style: t.textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
            ),
        if ('${obj['kesimpulan'] ?? ''}'.isNotEmpty) ...[const SectionTitle('Kesimpulan'), Text('${obj['kesimpulan']}')],
        if (obj['pertanyaan_kritis'] is List) ...[
          const SectionTitle('Pertanyaan kritis untukmu'),
          for (final q in obj['pertanyaan_kritis'] as List) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $q')),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: onScore, icon: const Icon(Icons.refresh_rounded), label: const Text('Nilai ulang')),
      ],
    );
  }
}
