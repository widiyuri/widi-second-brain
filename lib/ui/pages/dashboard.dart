import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../shell.dart';
import '../widgets.dart';
import 'capture.dart';
import 'ideas.dart';
import 'income.dart';
import 'notes.dart';
import 'projects.dart';
import 'search.dart';
import 'workspace_hub.dart';

const dashboardSections = {
  'stats': 'Ringkasan statistik',
  'target': 'Target pendapatan bulan ini',
  'today': 'Tugas hari ini & follow-up',
  'deadlines': 'Deadline terdekat',
  'projects': 'Proyek aktif',
  'chart': 'Grafik tugas selesai',
  'ideas': 'Ide belum ditindaklanjuti',
  'notes': 'Catatan terbaru',
  'workspaces': 'Workspace yang sering dipakai',
};

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 11) return 'Selamat pagi';
    if (h < 15) return 'Selamat siang';
    if (h < 18) return 'Selamat sore';
    return 'Selamat malam';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watchDb();
    final prefs = ref.watch(prefsProvider);
    final t = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1)).millisecondsSinceEpoch;
    final ideas = db.count('ideas', where: "status != 'diarsipkan'");
    final developing = db.count('ideas', where: "status IN ('dikembangkan','divalidasi')");
    final projects = db.list(
      'projects',
      where: "status IN ('riset','perencanaan','validasi','persiapan','berjalan','evaluasi')",
      orderBy: 'deadline IS NULL, deadline',
    );
    final strategies = db.count('marketing_strategies', where: "status = 'aktif'");
    final openTasks = db.count('tasks', where: "status != 'done'");
    final dueToday = db.list('tasks', where: "status != 'done' AND due_date IS NOT NULL AND due_date < ?", args: [tomorrow], orderBy: 'due_date', limit: 8);
    final doneToday = db.count('tasks', where: "status = 'done' AND done_at >= ?", args: [today.millisecondsSinceEpoch]);
    final newNotesToday = db.count('notes', where: 'created_at >= ?', args: [today.millisecondsSinceEpoch]);
    final inbox = db.count('notes', where: "kind = 'inbox'");
    final upcoming = <(String, DateTime, String, VoidCallback)>[
      for (final p in db.list(
        'projects',
        where: "deadline IS NOT NULL AND deadline >= ? AND status NOT IN ('selesai','dibatalkan')",
        args: [today.millisecondsSinceEpoch],
        orderBy: 'deadline',
        limit: 5,
      ))
        ('Proyek', p.date('deadline')!, p.s('title'), () => openPage(context, ProjectPage(id: p['id'] as String))),
      for (final x in db.list('tasks', where: "status != 'done' AND due_date >= ?", args: [tomorrow], orderBy: 'due_date', limit: 5))
        ('Tugas', x.date('due_date')!, x.s('title'), () => showTaskEditor(context, ref, id: x['id'] as String)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final staleIdeas = db.list(
      'ideas',
      where: "status = 'baru' AND updated_at < ?",
      args: [now.subtract(const Duration(days: 7)).millisecondsSinceEpoch],
      orderBy: 'updated_at',
      limit: 4,
    );
    final notes = db.list('notes', where: "kind = 'note'", orderBy: 'updated_at DESC', limit: 4);
    final target = db.list('income_targets', where: 'month = ?', args: [monthKey(now)], limit: 1);
    final allProgress = projects.isEmpty ? 0.0 : projects.map((p) => progressOf(db, p)).reduce((a, b) => a + b) / projects.length;
    final wsActivity = db.raw.select(
      'SELECT w.id, w.name, w.icon, w.color, COUNT(a.id) AS c FROM workspaces w LEFT JOIN activity_logs a ON a.workspace_id = w.id AND a.created_at > ? WHERE w.deleted = 0 GROUP BY w.id ORDER BY c DESC, w.sort LIMIT 4',
      [now.subtract(const Duration(days: 30)).millisecondsSinceEpoch],
    );
    final wide = MediaQuery.sizeOf(context).width > 700;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/brand/logo.png', width: 32, height: 32)),
            const SizedBox(width: 10),
            const Text('Widi Second Brain'),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Cari', icon: const Icon(Icons.search_rounded), onPressed: () => openPage(context, const SearchPage())),
          if (inbox > 0)
            IconButton(
              tooltip: 'Inbox',
              icon: Badge(label: Text('$inbox'), child: const Icon(Icons.inbox_rounded)),
              onPressed: () => onNavigate(2),
            ),
        ],
      ),
      body: PageBody(
        children: [
          GradientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(now), style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 4),
                Text('${_greeting()}, ${prefs.userName}', style: t.textTheme.headlineSmall?.copyWith(color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                  'Hari ini: $doneToday tugas selesai, ${dueToday.length} perlu perhatian, $newNotesToday catatan baru.',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Brand.navy),
                      onPressed: () => showQuickCapture(context, ref),
                      icon: const Icon(Icons.bolt_rounded),
                      label: const Text('Quick Capture'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                      onPressed: () => _whatToday(context, ref, db),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Apa yang dikerjakan hari ini?'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (prefs.section('stats')) ...[
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: wide ? 5 : 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: wide ? 1.7 : 0.98,
              children: [
                StatTile(label: 'Ide tersimpan', value: '$ideas', icon: Icons.lightbulb_rounded, color: Brand.violet, onTap: () => onNavigate(1)),
                StatTile(
                  label: 'Ide dikembangkan',
                  value: '$developing',
                  icon: Icons.science_rounded,
                  color: const Color(0xFF6366F1),
                  onTap: () => onNavigate(1),
                ),
                StatTile(
                  label: 'Proyek aktif',
                  value: '${projects.length}',
                  icon: Icons.rocket_launch_rounded,
                  color: Brand.emerald,
                  onTap: () => onNavigate(1),
                ),
                StatTile(
                  label: 'Strategi aktif',
                  value: '$strategies',
                  icon: Icons.campaign_rounded,
                  color: const Color(0xFFEC4899),
                  onTap: () => onNavigate(1),
                ),
                StatTile(label: 'Tugas terbuka', value: '$openTasks', icon: Icons.checklist_rounded, color: Brand.amber, onTap: () => onNavigate(1)),
              ],
            ),
            if (projects.isNotEmpty) ...[
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.donut_large_rounded, color: Brand.emerald),
                      const SizedBox(width: 10),
                      const Text('Progress rata-rata proyek aktif'),
                      const SizedBox(width: 12),
                      Expanded(child: ProgressLine(allProgress)),
                      const SizedBox(width: 10),
                      Text('${allProgress.round()}%', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ],
          ],
          if (prefs.section('target')) ...[
            SectionTitle(
              'Target pendapatan bulan ini',
              icon: Icons.savings_rounded,
              action: target.isEmpty ? 'Atur' : 'Buka',
              onAction: () => openPage(context, IncomeTargetPage(id: target.isEmpty ? null : target.first['id'] as String)),
            ),
            if (target.isNotEmpty)
              TargetCard(target: target.first)
            else
              Text('Belum ada target untuk ${monthLabel(monthKey(now))}.', style: t.textTheme.bodySmall),
          ],
          if (prefs.section('today')) ...[
            SectionTitle('Perlu perhatian hari ini', icon: Icons.notifications_active_outlined, action: 'Semua tugas', onAction: () => onNavigate(1)),
            if (dueToday.isEmpty) Text('Tidak ada tugas yang jatuh tempo. Bagus.', style: t.textTheme.bodySmall),
            for (final x in dueToday) TaskTile(task: x, showProject: true),
          ],
          if (prefs.section('deadlines') && upcoming.isNotEmpty) ...[
            const SectionTitle('Deadline terdekat', icon: Icons.flag_outlined),
            for (final u in upcoming.take(6))
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: u.$4,
                leading: CircleAvatar(
                  backgroundColor: t.colorScheme.surfaceContainerHigh,
                  child: Text('${u.$2.day}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                title: Text(u.$3, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${u.$1} • ${dateLabel(u.$2)} • ${u.$2.difference(today).inDays} hari lagi'),
              ),
          ],
          if (prefs.section('projects') && projects.isNotEmpty) ...[
            SectionTitle('Proyek aktif', icon: Icons.rocket_launch_outlined, action: 'Lihat', onAction: () => onNavigate(1)),
            for (final p in projects.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ProjectCard(project: p),
              ),
          ],
          if (prefs.section('chart')) ...[
            const SectionTitle('Tugas selesai 7 hari terakhir', icon: Icons.bar_chart_rounded),
            SizedBox(height: 150, child: _DoneChart(db: db)),
          ],
          if (prefs.section('ideas') && staleIdeas.isNotEmpty) ...[
            const SectionTitle('Ide belum ditindaklanjuti', icon: Icons.hourglass_bottom_rounded),
            for (final i in staleIdeas)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: IdeaCard(idea: i),
              ),
          ],
          if (prefs.section('notes') && notes.isNotEmpty) ...[
            SectionTitle('Catatan terbaru', icon: Icons.sticky_note_2_outlined, action: 'Semua', onAction: () => onNavigate(2)),
            for (final n in notes) NoteCard(note: n),
          ],
          if (prefs.section('workspaces') && wsActivity.isNotEmpty) ...[
            const SectionTitle('Workspace yang sering dipakai', icon: Icons.workspaces_outline),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final w in wsActivity)
                  ActionChip(
                    avatar: Icon(workspaceIcon(w['icon'] as String), size: 18, color: Color(w['color'] as int)),
                    label: Text('${w['name']}'),
                    onPressed: () {
                      ref.read(selectedWorkspaceProvider.notifier).set(w['id'] as String);
                      onNavigate(1);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _whatToday(BuildContext context, WidgetRef ref, AppDb db) async {
    if (!await ensureAiReady(context, ref) || !context.mounted) return;
    final svc = ref.read(aiServiceProvider);
    final blocked = svc.blockedWorkspaces();
    bool ok(Rec r) => r.i('is_private') == 0 && !blocked.contains(r.s('workspace_id'));
    final now = DateTime.now();
    final tasks = db.list('tasks', where: "status != 'done'", orderBy: 'due_date IS NULL, due_date', limit: 40).where(ok);
    final projects = db.list('projects', where: "status NOT IN ('selesai','dibatalkan')", limit: 15).where(ok);
    final staleProjects = projects.where((p) => p.date('updated_at')!.isBefore(now.subtract(const Duration(days: 14))));
    final target = db.list('income_targets', where: 'month = ?', args: [monthKey(now)], limit: 1);
    final b = StringBuffer('Hari ini ${dateLabel(now)}.\n');
    if (target.isNotEmpty) {
      final p = progressFor(db, target.first);
      b.writeln(
        'Target pendapatan bulan ini ${rupiah(p.target)}, realisasi ${rupiah(p.realized)} (${pct(p.percent)}), butuh ${rupiah(p.neededPerDay)}/hari, ${p.daysLeft} hari lagi.',
      );
    }
    b.writeln('Tugas terbuka:');
    for (final x in tasks) {
      b.writeln('- ${x.s('title')} • prioritas ${x.s('priority')} • tenggat ${dateLabel(x.date('due_date'))}');
    }
    b.writeln('Proyek berjalan:');
    for (final p in projects) {
      b.writeln(
        '- ${p.s('title')} • ${projectStatusLabels[p.s('status')]} • progress ${progressOf(db, p).round()}% • deadline ${dateLabel(p.date('deadline'))}',
      );
    }
    if (staleProjects.isNotEmpty) b.writeln('Proyek tidak ada perkembangan 2 minggu: ${staleProjects.map((p) => p.s('title')).join(', ')}');
    final text = b.toString();
    final ctx = await reviewContext(context, ref, const [], content: text);
    if (ctx == null || !context.mounted) return;
    await showAiStream(
      context,
      ref,
      title: 'Prioritas hari ini',
      start: (cancel) => svc.runAction(
        'today',
        text,
        custom: 'Berdasarkan data berikut, tentukan 3-5 hal paling penting yang sebaiknya saya kerjakan hari ini, urut prioritas, dengan alasan singkat. Sebutkan juga proyek yang terlalu lama tertunda dan satu langkah kecil untuk menggerakkannya.',
        ctx: ctx,
        cancel: cancel,
      ),
    );
  }
}

class _DoneChart extends StatelessWidget {
  const _DoneChart({required this.db});
  final AppDb db;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = List.generate(7, (i) => DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i)));
    final counts = [
      for (final d in days)
        db.count(
          'tasks',
          where: "status = 'done' AND done_at >= ? AND done_at < ?",
          args: [d.millisecondsSinceEpoch, d.add(const Duration(days: 1)).millisecondsSinceEpoch],
        ),
    ];
    final maxY = (counts.fold<int>(0, (a, b) => a > b ? a : b) + 1).toDouble();
    return BarChart(
      BarChartData(
        maxY: maxY,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, m) => Text(DateFormat('E', 'id_ID').format(days[v.toInt()]), style: const TextStyle(fontSize: 11)),
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < 7; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: counts[i].toDouble(),
                  width: 18,
                  borderRadius: BorderRadius.circular(6),
                  gradient: const LinearGradient(colors: [Brand.violet, Brand.emerald], begin: Alignment.bottomCenter, end: Alignment.topCenter),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
