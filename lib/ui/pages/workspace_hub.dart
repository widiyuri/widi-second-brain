import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/theme.dart';
import '../shell.dart';
import '../widgets.dart';
import 'ideas.dart';
import 'income.dart';
import 'marketing.dart';
import 'notes.dart';
import 'projects.dart';
import 'search.dart';
import 'settings.dart';

const workspaceExamples = [
  'Penerbit Uwais Inspirasi Indonesia',
  'Uwais Digital Agency',
  'Uwais Academy',
  'Uwais Legacy',
  'Uwais Legal',
  'Ponorogo Berdaya',
  'Pengembangan Aplikasi',
  'Ide Bisnis Baru',
  'Pendidikan',
];

final selectedWorkspaceProvider = NotifierProvider<_SelWs, String?>(_SelWs.new);

class _SelWs extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? v) => state = v;
}

class WorkspaceHubPage extends ConsumerStatefulWidget {
  const WorkspaceHubPage({super.key});
  @override
  ConsumerState<WorkspaceHubPage> createState() => _WorkspaceHubPageState();
}

class _WorkspaceHubPageState extends ConsumerState<WorkspaceHubPage> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 6, vsync: this);

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final sel = ref.watch(selectedWorkspaceProvider);
    final list = db.list('workspaces', orderBy: 'sort, name');
    final current = sel == null ? null : db.get('workspaces', sel);
    final selId = current == null || current.b('deleted') ? null : sel;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workspace'),
        actions: [
          IconButton(tooltip: 'Cari', icon: const Icon(Icons.search_rounded), onPressed: () => openPage(context, const SearchPage())),
          if (selId != null)
            IconButton(
              tooltip: 'Edit workspace',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => showWorkspaceEditor(context, ref, id: selId),
            ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _WsChip(
                  label: 'Semua',
                  icon: Icons.all_inclusive_rounded,
                  color: Brand.violetSoft,
                  selected: selId == null,
                  onTap: () => ref.read(selectedWorkspaceProvider.notifier).set(null),
                ),
                for (final w in list)
                  _WsChip(
                    label: w.s('name'),
                    icon: workspaceIcon(w.s('icon')),
                    color: workspaceColor(w),
                    selected: selId == w['id'],
                    locked: w.b('is_private') || !w.b('ai_allowed'),
                    onTap: () => ref.read(selectedWorkspaceProvider.notifier).set(w['id'] as String),
                    onLongPress: () => showWorkspaceEditor(context, ref, id: w['id'] as String),
                  ),
                _WsChip(label: 'Tambah', icon: Icons.add_rounded, color: Colors.blueGrey, selected: false, onTap: () => showWorkspaceEditor(context, ref)),
              ],
            ),
          ),
          if (current != null && selId != null && (current.s('description').isNotEmpty || current.s('goal').isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  [current.s('description'), if (current.s('goal').isNotEmpty) 'Tujuan: ${current.s('goal')}'].where((e) => e.isNotEmpty).join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          TabBar(
            controller: tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              Tab(icon: Icon(Icons.lightbulb_outline, size: 20), text: 'Ide'),
              Tab(icon: Icon(Icons.campaign_outlined, size: 20), text: 'Marketing'),
              Tab(icon: Icon(Icons.rocket_launch_outlined, size: 20), text: 'Proyek'),
              Tab(icon: Icon(Icons.task_alt_rounded, size: 20), text: 'Tugas'),
              Tab(icon: Icon(Icons.savings_outlined, size: 20), text: 'Target'),
              Tab(icon: Icon(Icons.sticky_note_2_outlined, size: 20), text: 'Catatan'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: tabs,
              children: [
                IdeasView(key: ValueKey('i$selId'), workspaceId: selId),
                StrategiesView(key: ValueKey('m$selId'), workspaceId: selId),
                ProjectsView(key: ValueKey('p$selId'), workspaceId: selId),
                TasksView(key: ValueKey('t$selId'), workspaceId: selId),
                IncomeView(key: ValueKey('g$selId'), workspaceId: selId),
                NotesPage(key: ValueKey('n$selId'), workspaceId: selId, embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WsChip extends StatelessWidget {
  const _WsChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.locked = false,
  });
  final String label;
  final IconData icon;
  final Color color;
  final bool selected, locked;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 108,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.18) : t.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? color : t.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const Spacer(),
                  if (locked) const Icon(Icons.lock_rounded, size: 14),
                ],
              ),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TasksView extends ConsumerStatefulWidget {
  const TasksView({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  ConsumerState<TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends ConsumerState<TasksView> {
  String filter = 'terbuka';
  bool calendar = false;
  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final where = <String>[];
    final args = <Object?>[];
    if (widget.workspaceId != null) {
      where.add('(workspace_id = ? OR project_id IN (SELECT id FROM projects WHERE workspace_id = ? AND deleted = 0))');
      args.addAll([widget.workspaceId, widget.workspaceId]);
    }
    switch (filter) {
      case 'hari ini':
        where.add("status != 'done' AND due_date < ?");
        args.add(today.add(const Duration(days: 1)).millisecondsSinceEpoch);
      case 'minggu ini':
        where.add("status != 'done' AND due_date < ?");
        args.add(today.add(const Duration(days: 7)).millisecondsSinceEpoch);
      case 'terlambat':
        where.add("status != 'done' AND due_date < ?");
        args.add(today.millisecondsSinceEpoch);
      case 'selesai':
        where.add("status = 'done'");
      default:
        where.add("status != 'done'");
    }
    final tasks = db.list(
      'tasks',
      where: where.join(' AND '),
      args: args,
      orderBy: filter == 'selesai' ? 'done_at DESC' : 'due_date IS NULL, due_date, priority = \'tinggi\' DESC',
      limit: 300,
    );
    return PageBody(
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final f in const ['terbuka', 'hari ini', 'minggu ini', 'terlambat', 'selesai'])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(label: Text(capitalize(f)), selected: filter == f, onSelected: (_) => setState(() => filter = f)),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: calendar ? 'Daftar' : 'Kalender',
              icon: Icon(calendar ? Icons.view_list_rounded : Icons.calendar_month_rounded),
              onPressed: () => setState(() => calendar = !calendar),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (calendar)
          TaskCalendar(workspaceId: widget.workspaceId)
        else ...[
          if (tasks.isEmpty)
            EmptyState(
              icon: Icons.task_alt_rounded,
              title: 'Tidak ada tugas di sini',
              action: 'Tambah tugas',
              onAction: () => showTaskEditor(context, ref, workspaceId: widget.workspaceId),
            ),
          for (final t in tasks) TaskTile(task: t, showProject: true),
        ],
      ],
    );
  }
}

Future<void> showWorkspaceEditor(BuildContext context, WidgetRef ref, {String? id}) async {
  final db = ref.read(dbProvider);
  final ex = id == null ? null : db.get('workspaces', id);
  final data = ex == null
      ? <String, Object?>{'icon': 'work', 'color': Brand.workspaceColors.first.toARGB32(), 'ai_allowed': 1, 'is_private': 0, 'sort': db.count('workspaces')}
      : Map<String, Object?>.from(ex);
  final existing = db.list('workspaces').map((w) => w.s('name')).toSet();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(c).bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(id == null ? 'Workspace baru' : 'Edit workspace', style: Theme.of(c).textTheme.titleLarge),
              if (id == null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in workspaceExamples.where((e) => !existing.contains(e)))
                      ActionChip(label: Text(e), onPressed: () => set(() => data['name'] = e)),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              BoundField(key: ValueKey('wsname${data['name']}'), data: data, field: 'name', label: 'Nama'),
              const FormGap(),
              BoundField(data: data, field: 'description', label: 'Deskripsi'),
              const FormGap(),
              BoundField(
                data: data,
                field: 'profile',
                label: 'Profil bisnis (dibaca AI)',
                lines: 3,
                hint: 'Apa bisnisnya, produk, pelanggan, keunggulan, kondisi saat ini',
              ),
              const FormGap(),
              BoundField(data: data, field: 'goal', label: 'Tujuan', lines: 2),
              const FormGap(),
              const Text('Ikon'),
              Wrap(
                spacing: 4,
                children: [
                  for (final ic in workspaceIcons)
                    IconButton(
                      isSelected: data['icon'] == ic,
                      style: IconButton.styleFrom(backgroundColor: data['icon'] == ic ? Color(data['color'] as int).withValues(alpha: 0.2) : null),
                      icon: Icon(workspaceIcon(ic), color: data['icon'] == ic ? Color(data['color'] as int) : null),
                      onPressed: () => set(() => data['icon'] = ic),
                    ),
                ],
              ),
              const Text('Warna'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final col in Brand.workspaceColors)
                    GestureDetector(
                      onTap: () => set(() => data['color'] = col.toARGB32()),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: col,
                        child: data['color'] == col.toARGB32() ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                      ),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Boleh dibaca AI'),
                subtitle: const Text('Kalau mati, data workspace ini tidak pernah dikirim ke AI.'),
                value: data['ai_allowed'] == 1,
                onChanged: (v) => set(() => data['ai_allowed'] = v ? 1 : 0),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Workspace privat'),
                subtitle: const Text('Disembunyikan dari AI dan konteks gabungan.'),
                value: data['is_private'] == 1,
                onChanged: (v) => set(() => data['is_private'] = v ? 1 : 0),
              ),
              if (id != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.psychology_outlined),
                  title: const Text('Memori AI workspace ini'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => openPage(c, MemoryPage(workspaceId: id)),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (id != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Brand.rose),
                      onPressed: () async {
                        if (await confirm(
                          c,
                          'Hapus workspace?',
                          'Isinya (ide, catatan, proyek) tidak ikut terhapus, hanya jadi tanpa workspace.',
                          ok: 'Hapus',
                          danger: true,
                        )) {
                          db.softDelete('workspaces', id);
                          ref.read(selectedWorkspaceProvider.notifier).set(null);
                          ref.changed();
                          if (c.mounted) Navigator.pop(c);
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Hapus'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      if ('${data['name'] ?? ''}'.trim().isEmpty) return;
                      final newId = db.upsert('workspaces', data);
                      ref.read(selectedWorkspaceProvider.notifier).set(newId);
                      ref.changed();
                      Navigator.pop(c);
                    },
                    child: const Text('Simpan'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
