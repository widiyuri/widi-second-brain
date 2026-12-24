import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/app_state.dart';
import '../../core/backup.dart';
import '../../core/db.dart';
import '../../core/metrics.dart';
import '../../core/notifications.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../shell.dart';
import '../widgets.dart';

const projectStatuses = ['ide', 'riset', 'perencanaan', 'validasi', 'persiapan', 'berjalan', 'evaluasi', 'selesai', 'ditunda', 'dibatalkan'];
const projectStatusLabels = {
  'ide': 'Ide',
  'riset': 'Riset',
  'perencanaan': 'Perencanaan',
  'validasi': 'Validasi',
  'persiapan': 'Persiapan',
  'berjalan': 'Sedang berjalan',
  'evaluasi': 'Evaluasi',
  'selesai': 'Selesai',
  'ditunda': 'Ditunda',
  'dibatalkan': 'Dibatalkan',
};
const activeStatuses = ['riset', 'perencanaan', 'validasi', 'persiapan', 'berjalan', 'evaluasi'];

double progressOf(AppDb db, Rec p) {
  final tasks = db.list('tasks', where: 'project_id = ? AND parent_id IS NULL', args: [p['id']]);
  final ms = db.list('milestones', where: 'project_id = ?', args: [p['id']]);
  return projectProgress(
    mode: p.s('progress_mode'),
    tasks: tasks.map((t) => TaskProgressInput(done: t.s('status') == 'done', weight: t.d('weight'))).toList(),
    milestonesDone: ms.map((m) => m.b('done')).toList(),
    manual: p.d('manual_progress'),
  );
}

Color statusColor(String s) => switch (s) {
  'selesai' => Brand.emerald,
  'berjalan' => Brand.violet,
  'ditunda' => Brand.amber,
  'dibatalkan' => Brand.rose,
  'evaluasi' => const Color(0xFF0EA5E9),
  _ => Colors.blueGrey,
};

Future<void> createProject(
  BuildContext context,
  WidgetRef ref, {
  String? workspaceId,
  String title = '',
  String description = '',
  String sourceType = '',
  String sourceId = '',
}) async {
  final name = await promptText(context, 'Nama proyek', initial: title);
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final id = ref.db.upsert('projects', {
    'title': name.trim(),
    'description': description,
    'workspace_id': workspaceId,
    'start_date': DateTime.now().millisecondsSinceEpoch,
    'source_type': sourceType,
    'source_id': sourceId,
  });
  ref.changed();
  if (context.mounted) await openPage(context, ProjectPage(id: id));
}

class ProjectCard extends ConsumerWidget {
  const ProjectCard({super.key, required this.project, this.compact = false});
  final Rec project;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    final t = Theme.of(context);
    final prog = progressOf(db, project);
    final open = db.count('tasks', where: "project_id = ? AND status != 'done'", args: [project['id']]);
    final dl = project.date('deadline');
    final late = dl != null && dl.isBefore(DateTime.now()) && project.s('status') != 'selesai';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPage(context, ProjectPage(id: project['id'] as String)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(project.s('title'), style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  Text('${prog.round()}%', style: t.textTheme.titleMedium?.copyWith(color: prog >= 100 ? Brand.emerald : t.colorScheme.primary)),
                ],
              ),
              const SizedBox(height: 8),
              ProgressLine(prog),
              if (!compact) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(projectStatusLabels[project.s('status')] ?? project.s('status'), color: statusColor(project.s('status'))),
                    Pill('$open tugas terbuka', color: Colors.blueGrey, icon: Icons.checklist_rounded),
                    if (dl != null)
                      Pill(late ? 'Lewat ${shortDate(dl)}' : 'Deadline ${shortDate(dl)}', color: late ? Brand.rose : Brand.amber, icon: Icons.flag_outlined),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// List and Kanban views of projects.
class ProjectsView extends ConsumerStatefulWidget {
  const ProjectsView({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  ConsumerState<ProjectsView> createState() => _ProjectsViewState();
}

class _ProjectsViewState extends ConsumerState<ProjectsView> {
  String view = 'list';
  String filter = 'aktif';
  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final ws = widget.workspaceId;
    final all = db.list(
      'projects',
      where: ws == null ? null : 'workspace_id = ?',
      args: ws == null ? const [] : [ws],
      orderBy: 'deadline IS NULL, deadline, updated_at DESC',
    );
    final shown = switch (filter) {
      'aktif' => all.where((p) => activeStatuses.contains(p.s('status')) || p.s('status') == 'ide').toList(),
      'selesai' => all.where((p) => p.s('status') == 'selesai').toList(),
      _ => all,
    };
    return PageBody(
      children: [
        Row(
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'list', icon: Icon(Icons.view_list_rounded), label: Text('List')),
                ButtonSegment(value: 'kanban', icon: Icon(Icons.view_kanban_rounded), label: Text('Kanban')),
              ],
              selected: {view},
              onSelectionChanged: (s) => setState(() => view = s.first),
            ),
            const Spacer(),
            DropdownButton<String>(
              value: filter,
              underline: const SizedBox(),
              items: const [
                DropdownMenuItem(value: 'aktif', child: Text('Aktif')),
                DropdownMenuItem(value: 'selesai', child: Text('Selesai')),
                DropdownMenuItem(value: 'semua', child: Text('Semua')),
              ],
              onChanged: (v) => setState(() => filter = v!),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (all.isEmpty)
          EmptyState(
            icon: Icons.rocket_launch_outlined,
            title: 'Belum ada proyek',
            body: 'Ubah ide atau strategi jadi proyek, atau buat langsung.',
            action: 'Buat proyek',
            onAction: () => createProject(context, ref, workspaceId: ws),
          )
        else if (view == 'list')
          for (final p in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ProjectCard(project: p),
            )
        else
          SizedBox(
            height: 520,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in projectStatuses)
                  Container(
                    width: 260,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
                    child: DragTarget<String>(
                      onAcceptWithDetails: (d) {
                        db.upsert('projects', {'id': d.data, 'status': s});
                        ref.changed();
                      },
                      builder: (c, cand, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(color: statusColor(s), shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 6),
                              Text(projectStatusLabels[s]!, style: const TextStyle(fontWeight: FontWeight.w700)),
                              const Spacer(),
                              Text('${all.where((p) => p.s('status') == s).length}'),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final p in all.where((p) => p.s('status') == s))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: LongPressDraggable<String>(
                                      data: p['id'] as String,
                                      feedback: SizedBox(
                                        width: 240,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: ProjectCard(project: p, compact: true),
                                        ),
                                      ),
                                      child: ProjectCard(project: p, compact: true),
                                    ),
                                  ),
                                if (cand.isNotEmpty)
                                  Container(
                                    height: 60,
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Brand.violet),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (view == 'kanban' && all.isNotEmpty) Text('Tekan lama lalu geser kartu untuk mengubah status.', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class ProjectPage extends ConsumerStatefulWidget {
  const ProjectPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends ConsumerState<ProjectPage> {
  int tab = 0;

  void _set(Map<String, Object?> v) {
    ref.db.upsert('projects', {'id': widget.id, ...v});
    ref.changed();
    if (v.containsKey('deadline')) Reminders.instance.rescheduleAll(ref.db).ignore();
  }

  String _projectText(AppDb db, Rec p) {
    final tasks = db.list('tasks', where: 'project_id = ?', args: [widget.id], orderBy: 'sort, created_at');
    final ms = db.list('milestones', where: 'project_id = ?', args: [widget.id], orderBy: 'sort');
    return [
      'Proyek: ${p.s('title')}',
      'Tujuan: ${p.s('objective')}',
      'Deskripsi: ${p.s('description')}',
      'Status: ${projectStatusLabels[p.s('status')]}',
      'Mulai: ${dateLabel(p.date('start_date'))}, deadline: ${dateLabel(p.date('deadline'))}',
      'Progress (dihitung aplikasi): ${progressOf(db, p).round()}%',
      if (ms.isNotEmpty) 'Milestone:\n${ms.map((m) => '- [${m.b('done') ? 'x' : ' '}] ${m.s('title')} (${dateLabel(m.date('due_date'))})').join('\n')}',
      if (tasks.isNotEmpty)
        'Tugas:\n${tasks.map((t) => '- [${t.s('status') == 'done' ? 'x' : ' '}] ${t.s('title')} • ${t.s('status')} • tenggat ${dateLabel(t.date('due_date'))}${t.s('pic').isEmpty ? '' : ' • PIC ${t.s('pic')}'}').join('\n')}',
    ].join('\n');
  }

  Future<void> _aiTasks(AppDb db, Rec p) async {
    if (!await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final text = _projectText(db, p);
    final ctx = await reviewContext(context, ref, svc.buildContext(text, workspaceId: p.s('workspace_id')), content: text);
    if (ctx == null || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final plan = await svc.planTasks(text, ctx);
      if (!mounted) return;
      Navigator.pop(context);
      final n = await previewAndAddTasks(context, ref, plan, projectId: widget.id, workspaceId: p.s('workspace_id').isEmpty ? null : p.s('workspace_id'));
      if (n > 0 && mounted) {
        toast(context, '$n tugas ditambahkan');
        Reminders.instance.rescheduleAll(db).ignore();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        toast(context, e.toString());
      }
    }
  }

  Future<void> _report(AppDb db, Rec p) async {
    final md = '${_projectText(db, p)}\n\nDicetak ${dateLabel(DateTime.now())}';
    final pdf = await markdownToPdf(
      'Laporan proyek: ${p.s('title')}',
      md.split('\n').map((l) => l.startsWith('-') ? l : (l.endsWith(':') ? '## $l' : l)).join('\n'),
    );
    if (mounted) await saveBytes(context, '${safeFileName(p.s('title'))}-laporan.pdf', pdf, mime: 'application/pdf');
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final p = db.get('projects', widget.id);
    if (p == null || p.b('deleted')) {
      return const Scaffold(body: EmptyState(icon: Icons.delete_outline, title: 'Proyek sudah dihapus'));
    }
    final t = Theme.of(context);
    final prog = progressOf(db, p);
    final ws = p.s('workspace_id').isEmpty ? null : p.s('workspace_id');
    return Scaffold(
      appBar: AppBar(
        title: Text(p.s('title'), overflow: TextOverflow.ellipsis),
        actions: [
          AiActionButton(title: p.s('title'), content: () => _projectText(db, p), workspaceId: ws),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'ai':
                  _aiTasks(db, p);
                case 'eval':
                  runAiAction(context, ref, 'Evaluate Progress', title: p.s('title'), content: _projectText(db, p), workspaceId: ws);
                case 'report':
                  _report(db, p);
                case 'rename':
                  final n = await promptText(context, 'Nama proyek', initial: p.s('title'));
                  if (n != null && n.trim().isNotEmpty) _set({'title': n.trim()});
                case 'delete':
                  if (await confirm(context, 'Hapus proyek?', 'Semua tugas dan milestone proyek ini ikut dihapus.', ok: 'Hapus', danger: true)) {
                    db.transaction(() {
                      for (final x in db.list('tasks', where: 'project_id = ?', args: [widget.id])) {
                        db.softDelete('tasks', x['id'] as String);
                      }
                      for (final x in db.list('milestones', where: 'project_id = ?', args: [widget.id])) {
                        db.softDelete('milestones', x['id'] as String);
                      }
                      db.softDelete('projects', widget.id);
                    });
                    ref.changed();
                    if (context.mounted) Navigator.pop(context);
                  }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'ai',
                child: ListTile(leading: Icon(Icons.auto_awesome), title: Text('Pecah jadi tugas dengan AI'), dense: true),
              ),
              PopupMenuItem(
                value: 'eval',
                child: ListTile(leading: Icon(Icons.insights_rounded), title: Text('Evaluasi progress dengan AI'), dense: true),
              ),
              PopupMenuItem(
                value: 'report',
                child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Ekspor laporan PDF'), dense: true),
              ),
              PopupMenuItem(
                value: 'rename',
                child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Ganti nama'), dense: true),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  leading: Icon(Icons.delete_outline, color: Brand.rose),
                  title: Text('Hapus proyek'),
                  dense: true,
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'task',
        onPressed: () => showTaskEditor(context, ref, projectId: widget.id, workspaceId: ws),
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('Tugas'),
      ),
      body: PageBody(
        children: [
          GradientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(projectStatusLabels[p.s('status')] ?? '', style: const TextStyle(color: Colors.white70)),
                    ),
                    Text('${prog.round()}%', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 8),
                ProgressLine(prog, color: Brand.emerald, height: 10),
                const SizedBox(height: 8),
                Text(
                  p.s('progress_mode') == 'manual'
                      ? 'Progress manual${p.s('manual_note').isEmpty ? '' : ': ${p.s('manual_note')}'}'
                      : (p.s('progress_mode') == 'weighted' ? 'Dihitung dari bobot tugas dan milestone' : 'Dihitung dari tugas dan milestone selesai'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Tugas')),
              ButtonSegment(value: 1, label: Text('Kanban')),
              ButtonSegment(value: 2, label: Text('Kalender')),
              ButtonSegment(value: 3, label: Text('Detail')),
            ],
            selected: {tab},
            onSelectionChanged: (s) => setState(() => tab = s.first),
          ),
          const SizedBox(height: 12),
          if (tab == 0) ..._tasksTab(db, p, t),
          if (tab == 1) TaskKanban(projectId: widget.id),
          if (tab == 2) TaskCalendar(projectId: widget.id),
          if (tab == 3) _ProjectDetail(project: p, onSet: _set),
        ],
      ),
    );
  }

  List<Widget> _tasksTab(AppDb db, Rec p, ThemeData t) {
    final ms = db.list('milestones', where: 'project_id = ?', args: [widget.id], orderBy: 'sort, due_date');
    final tasks = db.list('tasks', where: 'project_id = ?', args: [widget.id], orderBy: "status = 'done', sort, due_date IS NULL, due_date");
    return [
      SectionTitle(
        'Milestone',
        icon: Icons.flag_rounded,
        action: 'Tambah',
        onAction: () async {
          final n = await promptText(context, 'Milestone baru');
          if (n != null && n.trim().isNotEmpty) {
            db.upsert('milestones', {'project_id': widget.id, 'title': n.trim(), 'sort': ms.length});
            ref.changed();
          }
        },
      ),
      if (ms.isEmpty) Text('Belum ada milestone.', style: t.textTheme.bodySmall),
      for (final m in ms)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: m.b('done'),
          onChanged: (v) {
            db.upsert('milestones', {'id': m['id'], 'done': v == true ? 1 : 0});
            ref.changed();
          },
          title: Text(m.s('title'), style: m.b('done') ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
          subtitle: Text(m.date('due_date') == null ? 'Tanpa tanggal' : dateLabel(m.date('due_date'))),
          secondary: PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'date') {
                final d = await showDatePicker(
                  context: context,
                  initialDate: m.date('due_date') ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2040),
                );
                if (d != null) db.upsert('milestones', {'id': m['id'], 'due_date': d.millisecondsSinceEpoch});
              } else if (v == 'del') {
                db.softDelete('milestones', m['id'] as String);
              }
              ref.changed();
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'date', child: Text('Atur tanggal')), PopupMenuItem(value: 'del', child: Text('Hapus'))],
          ),
        ),
      SectionTitle(
        'Tugas (${tasks.where((x) => x.s('status') != 'done').length} terbuka)',
        icon: Icons.checklist_rounded,
        action: 'AI',
        onAction: () => _aiTasks(db, p),
      ),
      if (tasks.isEmpty)
        EmptyState(
          icon: Icons.task_alt_rounded,
          title: 'Belum ada tugas',
          body: 'Tambah manual, atau biarkan AI memecah proyek jadi langkah-langkah.',
          action: 'Pecah dengan AI',
          onAction: () => _aiTasks(db, p),
        ),
      for (final x in tasks) TaskTile(task: x),
    ];
  }
}

class _ProjectDetail extends ConsumerWidget {
  const _ProjectDetail({required this.project, required this.onSet});
  final Rec project;
  final void Function(Map<String, Object?>) onSet;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = project;
    final edit = Map<String, Object?>.from(p);
    void save() => onSet({
      for (final k in ['objective', 'description', 'pic', 'budget', 'notes', 'manual_note']) k: edit[k],
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkspacePicker(value: p.s('workspace_id').isEmpty ? null : p.s('workspace_id'), onChanged: (v) => onSet({'workspace_id': v})),
        const FormGap(),
        const Text('Status'),
        const SizedBox(height: 6),
        ChoiceRow(options: projectStatuses, value: p.s('status'), labels: projectStatusLabels, onChanged: (v) => onSet({'status': v})),
        const FormGap(),
        const Text('Prioritas'),
        const SizedBox(height: 6),
        ChoiceRow(options: const ['rendah', 'sedang', 'tinggi'], value: p.s('priority'), onChanged: (v) => onSet({'priority': v})),
        const FormGap(),
        Row(
          children: [
            Expanded(
              child: DateField(label: 'Mulai', value: p.date('start_date'), onChanged: (d) => onSet({'start_date': d?.millisecondsSinceEpoch})),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DateField(label: 'Deadline', value: p.date('deadline'), onChanged: (d) => onSet({'deadline': d?.millisecondsSinceEpoch})),
            ),
          ],
        ),
        const FormGap(),
        BoundField(key: ValueKey('obj${p['id']}'), data: edit, field: 'objective', label: 'Tujuan', lines: 2, onChanged: save),
        const FormGap(),
        BoundField(key: ValueKey('desc${p['id']}'), data: edit, field: 'description', label: 'Deskripsi', lines: 4, onChanged: save),
        const FormGap(),
        Row(
          children: [
            Expanded(
              child: BoundField(key: ValueKey('pic${p['id']}'), data: edit, field: 'pic', label: 'PIC', onChanged: save),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BoundField(key: ValueKey('bud${p['id']}'), data: edit, field: 'budget', label: 'Anggaran (Rp)', number: true, onChanged: save),
            ),
          ],
        ),
        const FormGap(),
        const Text('Cara menghitung progress'),
        const SizedBox(height: 6),
        ChoiceRow(
          options: const ['auto', 'weighted', 'manual'],
          labels: const {'auto': 'Otomatis', 'weighted': 'Berbobot', 'manual': 'Manual'},
          value: p.s('progress_mode'),
          onChanged: (v) => onSet({'progress_mode': v}),
        ),
        if (p.s('progress_mode') == 'manual') ...[
          Slider(
            value: p.d('manual_progress').clamp(0, 100),
            max: 100,
            divisions: 20,
            label: '${p.d('manual_progress').round()}%',
            onChanged: (v) => onSet({'manual_progress': v}),
          ),
          BoundField(key: ValueKey('mn${p['id']}'), data: edit, field: 'manual_note', label: 'Keterangan progress manual', onChanged: save),
        ],
        const FormGap(),
        BoundField(key: ValueKey('notes${p['id']}'), data: edit, field: 'notes', label: 'Catatan', lines: 3, onChanged: save),
        const SectionTitle('Riwayat aktivitas', icon: Icons.timeline_rounded),
        for (final a in ref.read(dbProvider).list('activity_logs', where: 'entity_id = ?', args: [p['id']], orderBy: 'created_at DESC', limit: 15))
          Text('• ${dateLabel(a.date('created_at'))}: ${a.s('action')}', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class TaskTile extends ConsumerWidget {
  const TaskTile({super.key, required this.task, this.showProject = false});
  final Rec task;
  final bool showProject;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    final done = task.s('status') == 'done';
    final due = task.date('due_date');
    final now = DateTime.now();
    final overdue = !done && due != null && due.isBefore(DateTime(now.year, now.month, now.day));
    final dep = task.s('depends_on').isEmpty ? null : db.get('tasks', task.s('depends_on'));
    final blocked = dep != null && !dep.b('deleted') && dep.s('status') != 'done';
    final project = showProject && task.s('project_id').isNotEmpty ? db.get('projects', task.s('project_id')) : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => showTaskEditor(context, ref, id: task['id'] as String),
        leading: Checkbox(
          value: done,
          shape: const CircleBorder(),
          onChanged: (v) async {
            if (v == true && blocked) {
              final go = await confirm(
                context,
                'Tugas ini menunggu tugas lain',
                '"${dep.s('title')}" belum selesai. Tetap tandai selesai?',
                ok: 'Tetap selesai',
              );
              if (!go) return;
            }
            db.upsert('tasks', {'id': task['id'], 'status': v == true ? 'done' : 'todo', 'done_at': v == true ? nowMs() : null});
            ref.changed();
          },
        ),
        title: Text(
          task.s('title'),
          style: done ? const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey) : null,
        ),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            if (task.s('status') == 'doing') const Pill('Dikerjakan', color: Brand.violet),
            if (due != null)
              Pill(overdue ? 'Terlambat ${shortDate(due)}' : shortDate(due), color: overdue ? Brand.rose : Colors.blueGrey, icon: Icons.event_outlined),
            if (!done) Pill(task.s('priority'), color: priorityColor(task.s('priority'))),
            if (task.s('pic').isNotEmpty) Pill(task.s('pic'), icon: Icons.person_outline, color: Colors.teal),
            if (blocked) Pill('Menunggu: ${dep.s('title')}', icon: Icons.link_rounded, color: Brand.amber),
            if (project != null) Pill(project.s('title'), icon: Icons.rocket_launch_outlined),
          ],
        ),
      ),
    );
  }
}

class TaskKanban extends ConsumerWidget {
  const TaskKanban({super.key, required this.projectId});
  final String projectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watchDb();
    final tasks = db.list('tasks', where: 'project_id = ?', args: [projectId], orderBy: 'sort, due_date');
    const cols = {'todo': 'Belum', 'doing': 'Dikerjakan', 'done': 'Selesai'};
    return SizedBox(
      height: 480,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in cols.entries)
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
                child: DragTarget<String>(
                  onAcceptWithDetails: (d) {
                    db.upsert('tasks', {'id': d.data, 'status': c.key, 'done_at': c.key == 'done' ? nowMs() : null});
                    ref.changed();
                  },
                  builder: (ctx, cand, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${c.value} (${tasks.where((t) => t.s('status') == c.key).length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final t in tasks.where((t) => t.s('status') == c.key))
                              LongPressDraggable<String>(
                                data: t['id'] as String,
                                feedback: Material(
                                  color: Colors.transparent,
                                  child: SizedBox(
                                    width: 200,
                                    child: Card(
                                      child: Padding(padding: const EdgeInsets.all(10), child: Text(t.s('title'))),
                                    ),
                                  ),
                                ),
                                child: Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  child: InkWell(
                                    onTap: () => showTaskEditor(ctx, ref, id: t['id'] as String),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(t.s('title'), maxLines: 3, overflow: TextOverflow.ellipsis),
                                          if (t.date('due_date') != null) Text(shortDate(t.date('due_date')), style: Theme.of(ctx).textTheme.bodySmall),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (cand.isNotEmpty)
                              Container(
                                height: 50,
                                decoration: BoxDecoration(
                                  border: Border.all(color: Brand.violet),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class TaskCalendar extends ConsumerStatefulWidget {
  const TaskCalendar({super.key, this.projectId, this.workspaceId});
  final String? projectId, workspaceId;
  @override
  ConsumerState<TaskCalendar> createState() => _TaskCalendarState();
}

class _TaskCalendarState extends ConsumerState<TaskCalendar> {
  DateTime focused = DateTime.now();
  DateTime? selected;
  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final where = <String>['due_date IS NOT NULL'];
    final args = <Object?>[];
    if (widget.projectId != null) {
      where.add('project_id = ?');
      args.add(widget.projectId);
    } else if (widget.workspaceId != null) {
      where.add('workspace_id = ?');
      args.add(widget.workspaceId);
    }
    final tasks = db.list('tasks', where: where.join(' AND '), args: args, orderBy: 'due_date');
    List<Rec> on(DateTime d) => tasks.where((t) => isSameDay(t.date('due_date'), d)).toList();
    final day = selected ?? DateTime.now();
    return Column(
      children: [
        TableCalendar<Rec>(
          locale: 'id_ID',
          firstDay: DateTime(2020),
          lastDay: DateTime(2040),
          focusedDay: focused,
          selectedDayPredicate: (d) => isSameDay(d, selected),
          eventLoader: on,
          startingDayOfWeek: StartingDayOfWeek.monday,
          availableCalendarFormats: const {CalendarFormat.month: 'Bulan'},
          calendarStyle: CalendarStyle(
            markerDecoration: const BoxDecoration(color: Brand.emerald, shape: BoxShape.circle),
            selectedDecoration: const BoxDecoration(color: Brand.violet, shape: BoxShape.circle),
            todayDecoration: BoxDecoration(color: Brand.violet.withValues(alpha: 0.3), shape: BoxShape.circle),
          ),
          onDaySelected: (s, f) => setState(() {
            selected = s;
            focused = f;
          }),
          onPageChanged: (f) => focused = f,
        ),
        const SizedBox(height: 8),
        for (final t in on(day)) TaskTile(task: t, showProject: widget.projectId == null),
        if (on(day).isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('Tidak ada tugas pada ${dateLabel(day)}')),
      ],
    );
  }
}

/// Add or edit a task (standalone or inside a project).
Future<void> showTaskEditor(BuildContext context, WidgetRef ref, {String? id, String? projectId, String? workspaceId}) async {
  final db = ref.read(dbProvider);
  final existing = id == null ? null : db.get('tasks', id);
  final data = <String, Object?>{
    'id': id,
    'title': existing?.s('title') ?? '',
    'notes': existing?.s('notes') ?? '',
    'status': existing?.s('status') ?? 'todo',
    'priority': existing?.s('priority') ?? 'sedang',
    'due_date': existing?['due_date'],
    'weight': existing?.d('weight') ?? 1,
    'pic': existing?.s('pic') ?? '',
    'project_id': existing?['project_id'] ?? projectId,
    'workspace_id': existing?['workspace_id'] ?? workspaceId,
    'milestone_id': existing?['milestone_id'],
    'depends_on': existing?.s('depends_on') ?? '',
    'remind': existing?.i('remind') ?? 1,
  };
  final siblings = data['project_id'] == null ? <Rec>[] : db.list('tasks', where: 'project_id = ? AND id != ?', args: [data['project_id'], id ?? '']);
  final milestones = data['project_id'] == null ? <Rec>[] : db.list('milestones', where: 'project_id = ?', args: [data['project_id']], orderBy: 'sort');
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(c).bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(id == null ? 'Tugas baru' : 'Edit tugas', style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 12),
                BoundField(data: data, field: 'title', label: 'Judul tugas'),
                const FormGap(),
                BoundField(data: data, field: 'notes', label: 'Catatan', lines: 2),
                const FormGap(),
                ChoiceRow(
                  options: const ['todo', 'doing', 'done'],
                  labels: const {'todo': 'Belum', 'doing': 'Dikerjakan', 'done': 'Selesai'},
                  value: data['status'] as String,
                  onChanged: (v) => set(() => data['status'] = v),
                ),
                const FormGap(),
                ChoiceRow(options: const ['rendah', 'sedang', 'tinggi'], value: data['priority'] as String, onChanged: (v) => set(() => data['priority'] = v)),
                const FormGap(),
                DateField(
                  label: 'Tenggat',
                  value: data['due_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch(data['due_date'] as int),
                  onChanged: (d) => set(() => data['due_date'] = d?.millisecondsSinceEpoch),
                ),
                const FormGap(),
                Row(
                  children: [
                    Expanded(
                      child: BoundField(data: data, field: 'pic', label: 'PIC'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BoundField(data: data, field: 'weight', label: 'Bobot', number: true),
                    ),
                  ],
                ),
                if (data['project_id'] == null) ...[
                  const FormGap(),
                  WorkspacePicker(value: data['workspace_id'] as String?, onChanged: (v) => set(() => data['workspace_id'] = v)),
                ],
                if (milestones.isNotEmpty) ...[
                  const FormGap(),
                  DropdownButtonFormField<String?>(
                    initialValue: milestones.any((m) => m['id'] == data['milestone_id']) ? data['milestone_id'] as String? : null,
                    decoration: const InputDecoration(labelText: 'Milestone'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Tanpa milestone')),
                      for (final m in milestones) DropdownMenuItem(value: m['id'] as String, child: Text(m.s('title'))),
                    ],
                    onChanged: (v) => data['milestone_id'] = v,
                  ),
                ],
                if (siblings.isNotEmpty) ...[
                  const FormGap(),
                  DropdownButtonFormField<String>(
                    initialValue: siblings.any((s) => s['id'] == data['depends_on']) ? data['depends_on'] as String : '',
                    decoration: const InputDecoration(labelText: 'Bergantung pada'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Tidak ada')),
                      for (final s in siblings)
                        DropdownMenuItem(
                          value: s['id'] as String,
                          child: Text(s.s('title'), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => data['depends_on'] = v ?? '',
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ingatkan di hari tenggat'),
                  value: data['remind'] == 1,
                  onChanged: (v) => set(() => data['remind'] = v ? 1 : 0),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (id != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Brand.rose),
                        onPressed: () {
                          db.softDelete('tasks', id);
                          ref.changed();
                          Navigator.pop(c);
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Hapus'),
                      ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () {
                        if ((data['title'] as String).trim().isEmpty) return;
                        if (data['status'] == 'done' && existing?.s('status') != 'done') data['done_at'] = nowMs();
                        if (data['status'] != 'done') data['done_at'] = null;
                        db.upsert('tasks', data);
                        ref.changed();
                        Reminders.instance.rescheduleAll(db).ignore();
                        Navigator.pop(c);
                      },
                      child: const Text('Simpan'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
