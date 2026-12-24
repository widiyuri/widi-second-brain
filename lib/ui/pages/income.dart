import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../ai/prompts.dart';
import '../../core/app_state.dart';
import '../../core/backup.dart';
import '../../core/db.dart';
import '../../core/metrics.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../shell.dart';
import '../widgets.dart';

String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String monthLabel(String key) {
  try {
    return DateFormat('MMMM yyyy', 'id_ID').format(DateTime(int.parse(key.substring(0, 4)), int.parse(key.substring(5, 7))));
  } catch (_) {
    return key;
  }
}

/// Entries that count toward a target: linked to it, or dated in its month
/// without a link to another target.
List<Rec> entriesFor(AppDb db, Rec target) {
  final p = IncomeProgress(target: 0, realized: 0, month: target.s('month'));
  return db.list(
    'income_entries',
    where: "target_id = ? OR ((target_id IS NULL OR target_id = '') AND date >= ? AND date < ?)",
    args: [target['id'], p.start.millisecondsSinceEpoch, DateTime(p.start.year, p.start.month + 1).millisecondsSinceEpoch],
    orderBy: 'date DESC, created_at DESC',
  );
}

IncomeProgress progressFor(AppDb db, Rec target, {DateTime? today}) {
  final sum = entriesFor(db, target).fold<double>(0, (a, e) => a + e.d('amount'));
  return IncomeProgress(target: target.d('target'), realized: sum, month: target.s('month'), today: today);
}

class IncomeView extends ConsumerWidget {
  const IncomeView({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watchDb();
    final targets = db.list(
      'income_targets',
      where: workspaceId == null ? null : 'workspace_id = ?',
      args: workspaceId == null ? const [] : [workspaceId],
      orderBy: 'month DESC',
    );
    final now = monthKey(DateTime.now());
    final hasCurrent = targets.any((t) => t.s('month') == now);
    return PageBody(
      children: [
        if (!hasCurrent)
          Card(
            child: ListTile(
              leading: const Icon(Icons.flag_rounded, color: Brand.rose),
              title: Text('Atur target ${monthLabel(now)}'),
              subtitle: const Text('Isi angka yang kamu butuhkan, AI bantu susun langkahnya.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openPage(context, IncomeTargetPage(workspaceId: workspaceId)),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text('Pemasukan dicatat manual. Semua angka dihitung aplikasi.', style: Theme.of(context).textTheme.bodySmall)),
            FilledButton.tonalIcon(onPressed: () => showIncomeEntryEditor(context, ref), icon: const Icon(Icons.add), label: const Text('Pemasukan')),
          ],
        ),
        const SizedBox(height: 10),
        for (final t in targets)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TargetCard(target: t),
          ),
        if (targets.isEmpty)
          const EmptyState(
            icon: Icons.savings_outlined,
            title: 'Belum ada target pendapatan',
            body: 'Contoh: butuh Rp50 juta bulan ini. Catat pemasukan dan lihat realisasinya.',
          ),
      ],
    );
  }
}

class TargetCard extends ConsumerWidget {
  const TargetCard({super.key, required this.target});
  final Rec target;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    final p = progressFor(db, target);
    final t = Theme.of(context);
    final current = target.s('month') == monthKey(DateTime.now());
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPage(context, IncomeTargetPage(id: target['id'] as String)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(target.s('title').isEmpty ? 'Target ${monthLabel(target.s('month'))}' : target.s('title'), style: t.textTheme.titleMedium),
                  ),
                  Text(pct(p.percent), style: t.textTheme.titleMedium?.copyWith(color: p.achieved ? Brand.emerald : t.colorScheme.primary)),
                ],
              ),
              Text('${rupiah(p.realized)} dari ${rupiah(p.target)}', style: t.textTheme.bodySmall),
              const SizedBox(height: 8),
              ProgressLine(p.percent),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Pill(monthLabel(target.s('month')), icon: Icons.calendar_month_outlined, color: Colors.blueGrey),
                  if (p.achieved) const Pill('Tercapai', color: Brand.emerald, icon: Icons.verified_rounded),
                  if (!p.achieved && current) Pill(p.onTrack ? 'Sesuai jalur' : 'Tertinggal', color: p.onTrack ? Brand.emerald : Brand.amber),
                  if (!p.achieved && current && p.daysLeft > 0) Pill('${rupiah(p.neededPerDay)}/hari, ${p.daysLeft} hari lagi', color: Brand.violet),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class IncomeTargetPage extends ConsumerStatefulWidget {
  const IncomeTargetPage({super.key, this.id, this.workspaceId});
  final String? id;
  final String? workspaceId;
  @override
  ConsumerState<IncomeTargetPage> createState() => _IncomeTargetPageState();
}

class _IncomeTargetPageState extends ConsumerState<IncomeTargetPage> {
  String? id;
  late Map<String, Object?> data;

  @override
  void initState() {
    super.initState();
    id = widget.id;
    final r = id == null ? null : ref.read(dbProvider).get('income_targets', id!);
    data = r == null ? {'month': monthKey(DateTime.now()), 'workspace_id': widget.workspaceId, 'target': 0.0} : Map<String, Object?>.from(r);
  }

  bool _save({bool quiet = false}) {
    if ((data['target'] as num? ?? 0) <= 0) {
      if (!quiet) toast(context, 'Isi angka target dulu');
      return false;
    }
    final db = ref.db;
    final dup = db.list(
      'income_targets',
      where: 'month = ? AND id != ? AND COALESCE(workspace_id, \'\') = ?',
      args: [data['month'], id ?? '', data['workspace_id'] ?? ''],
    );
    if (dup.isNotEmpty && id == null) {
      if (!quiet) toast(context, 'Target ${monthLabel('${data['month']}')} sudah ada. Buka yang itu.');
      return false;
    }
    id = db.upsert('income_targets', {...data, 'id': id});
    data['id'] = id;
    ref.changed();
    if (!quiet) toast(context, 'Target tersimpan');
    return true;
  }

  String _numbers(IncomeProgress p, List<Rec> entries) {
    final bySource = <String, double>{};
    for (final e in entries) {
      final k = e.s('source').isEmpty ? 'Lainnya' : e.s('source');
      bySource[k] = (bySource[k] ?? 0) + e.d('amount');
    }
    return [
      'Bulan: ${monthLabel(p.month)}',
      'Target: ${rupiah(p.target)}',
      'Realisasi sejauh ini: ${rupiah(p.realized)} (${pct(p.percent)})',
      'Sisa target: ${rupiah(p.remaining)}',
      'Sisa hari: ${p.daysLeft}',
      'Kebutuhan per hari: ${rupiah(p.neededPerDay)}',
      'Kebutuhan per minggu: ${rupiah(p.daysLeft == 0 ? p.remaining : p.neededPerDay * 7)}',
      'Posisi terhadap jalur lurus: ${p.onTrack ? 'sesuai/di atas jalur' : 'tertinggal'} (seharusnya ${rupiah(p.expectedByToday)} hari ini)',
      if (bySource.isNotEmpty) 'Pemasukan per sumber:\n${bySource.entries.map((e) => '- ${e.key}: ${rupiah(e.value)}').join('\n')}',
      if ('${data['situation'] ?? ''}'.trim().isNotEmpty) 'Kondisi dan sumber daya saya: ${data['situation']}',
    ].join('\n');
  }

  Future<void> _plan(IncomeProgress p, List<Rec> entries, {bool review = false}) async {
    if (!_save(quiet: true)) {
      toast(context, 'Isi angka target dulu');
      return;
    }
    if (!await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final text = _numbers(p, entries);
    // Pull in businesses, ideas and strategies the user allowed the AI to see.
    final ctx = svc.buildContext(
      'pendapatan penjualan produk layanan klien strategi marketing ${data['situation'] ?? ''}',
      workspaceId: data['workspace_id'] as String?,
      maxItems: 8,
    );
    final chosen = await reviewContext(context, ref, ctx, content: text);
    if (chosen == null || !mounted) return;
    await showAiStream(
      context,
      ref,
      title: review ? 'Evaluasi ${monthLabel(p.month)}' : 'Rencana capai ${rupiah(p.target)}',
      workspaceId: data['workspace_id'] as String?,
      extraTargets: [
        SaveTarget(review ? 'Simpan sebagai evaluasi target' : 'Simpan sebagai rencana target', Icons.save_rounded, (s) {
          ref.db.upsert('income_targets', review ? {'id': id, 'review': s} : {'id': id, 'plan': s, 'plan_at': nowMs()});
        }),
      ],
      start: (cancel) => svc.runAction('target', text, custom: review ? incomeReviewPrompt : incomePlanPrompt, ctx: chosen, cancel: cancel),
    );
    if (mounted) setState(() => data = Map.of(ref.read(dbProvider).get('income_targets', id!)!));
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final t = Theme.of(context);
    final row = id == null ? null : db.get('income_targets', id!);
    final entries = row == null ? <Rec>[] : entriesFor(db, row);
    final p = IncomeProgress(
      target: (data['target'] as num? ?? 0).toDouble(),
      realized: entries.fold<double>(0, (a, e) => a + e.d('amount')),
      month: '${data['month']}',
    );
    final ended = p.daysLeft == 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(id == null ? 'Target baru' : 'Target pendapatan'),
        actions: [
          if (id != null)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'csv') {
                  final csv = toCsv(
                    ['tanggal', 'jumlah', 'sumber', 'catatan'],
                    [
                      for (final e in entries) [fmtDate(e.date('date')), e.d('amount'), e.s('source'), e.s('notes')],
                    ],
                  );
                  await saveBytes(context, 'pemasukan-${data['month']}.csv', Uint8List.fromList(utf8.encode(csv)), mime: 'text/csv');
                } else if (v == 'pdf') {
                  final md =
                      '${_numbers(p, entries)}\n\n${'${data['plan'] ?? ''}'.isEmpty ? '' : '# Rencana\n${data['plan']}'}\n\n${'${data['review'] ?? ''}'.isEmpty ? '' : '# Evaluasi\n${data['review']}'}';
                  final pdf = await markdownToPdf('Target pendapatan ${monthLabel('${data['month']}')}', md);
                  if (context.mounted) await saveBytes(context, 'target-${data['month']}.pdf', pdf, mime: 'application/pdf');
                } else if (v == 'delete') {
                  if (await confirm(context, 'Hapus target?', 'Catatan pemasukan tetap ada.', ok: 'Hapus', danger: true)) {
                    db.softDelete('income_targets', id!);
                    ref.changed();
                    if (context.mounted) Navigator.pop(context);
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'csv',
                  child: ListTile(leading: Icon(Icons.table_view_outlined), title: Text('Ekspor pemasukan CSV'), dense: true),
                ),
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Ekspor laporan PDF'), dense: true),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline, color: Brand.rose),
                    title: Text('Hapus target'),
                    dense: true,
                  ),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: id == null
          ? FloatingActionButton.extended(heroTag: 'tg-save', onPressed: _save, icon: const Icon(Icons.save_rounded), label: const Text('Simpan target'))
          : FloatingActionButton.extended(
              heroTag: 'tg-add',
              onPressed: () => showIncomeEntryEditor(context, ref, targetId: id),
              icon: const Icon(Icons.add),
              label: const Text('Pemasukan'),
            ),
      body: PageBody(
        children: [
          GradientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(monthLabel('${data['month']}'), style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 4),
                Text(rupiah(p.realized), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                Text('dari target ${rupiah(p.target)}', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 10),
                ProgressLine(p.percent, color: Brand.emerald, height: 10),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text('Tercapai ${pct(p.percent)}'),
                    Text('Sisa ${rupiah(p.remaining)}'),
                    if (!ended && !p.achieved) Text('Butuh ${rupiah(p.neededPerDay)}/hari (${p.daysLeft} hari)'),
                    if (ended) Text(p.achieved ? 'Bulan selesai: target tercapai' : 'Bulan selesai: kurang ${rupiah(p.remaining)}'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: '${data['month']}',
                  decoration: const InputDecoration(labelText: 'Bulan'),
                  items: [
                    for (var i = -6; i <= 6; i++)
                      () {
                        final now = DateTime.now();
                        final k = monthKey(DateTime(now.year, now.month + i));
                        return DropdownMenuItem(value: k, child: Text(monthLabel(k)));
                      }(),
                    if (!List.generate(13, (i) => monthKey(DateTime(DateTime.now().year, DateTime.now().month + i - 6))).contains('${data['month']}'))
                      DropdownMenuItem(value: '${data['month']}', child: Text(monthLabel('${data['month']}'))),
                  ],
                  onChanged: (v) => setState(() => data['month'] = v),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BoundField(data: data, field: 'target', label: 'Target (Rp)', number: true, onChanged: () => setState(() {})),
              ),
            ],
          ),
          const FormGap(),
          BoundField(data: data, field: 'title', label: 'Nama target (opsional)', hint: 'misal Kebutuhan Januari'),
          const FormGap(),
          BoundField(
            data: data,
            field: 'situation',
            label: 'Kondisi & sumber daya',
            hint: 'Produk yang bisa dijual, klien, tim, budget iklan, waktu luang…',
            lines: 3,
          ),
          const FormGap(),
          WorkspacePicker(value: data['workspace_id'] as String?, onChanged: (v) => setState(() => data['workspace_id'] = v)),
          if (id != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined), label: const Text('Simpan perubahan')),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _plan(p, entries),
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Apa yang bisa aku lakukan?'),
                ),
              ),
              if (id != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _plan(p, entries, review: true),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: Text(ended ? 'Evaluasi akhir' : 'Evaluasi sementara'),
                  ),
                ),
              ],
            ],
          ),
          if (id != null && entries.isNotEmpty) ...[
            const SectionTitle('Realisasi vs target', icon: Icons.show_chart_rounded),
            SizedBox(
              height: 200,
              child: _CumulativeChart(progress: p, entries: entries),
            ),
          ],
          if ('${data['plan'] ?? ''}'.isNotEmpty) ...[
            SectionTitle(
              'Rencana AI',
              icon: Icons.auto_awesome,
              action: 'Jadikan tugas',
              onAction: () async {
                final svc = ref.read(aiServiceProvider);
                if (!await ensureAiReady(context, ref) || !context.mounted) return;
                showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => const Center(child: CircularProgressIndicator()),
                );
                try {
                  final plan = await svc.planTasks('Ubah rencana pencapaian target pendapatan berikut menjadi tugas:\n${data['plan']}', const []);
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  final pid = db.upsert('projects', {
                    'title': 'Target ${monthLabel('${data['month']}')}: ${rupiah(p.target)}',
                    'workspace_id': data['workspace_id'],
                    'status': 'berjalan',
                    'start_date': p.start.millisecondsSinceEpoch,
                    'deadline': p.end.millisecondsSinceEpoch,
                    'source_type': 'income_targets',
                    'source_id': id ?? '',
                  });
                  final n = await previewAndAddTasks(context, ref, plan, projectId: pid, workspaceId: data['workspace_id'] as String?);
                  if (n == 0) db.softDelete('projects', pid);
                  ref.changed();
                  if (context.mounted && n > 0) toast(context, 'Proyek dan $n tugas dibuat');
                } catch (e) {
                  if (context.mounted) {
                    Navigator.pop(context);
                    toast(context, e.toString());
                  }
                }
              },
            ),
            Card(
              child: Padding(padding: const EdgeInsets.all(14), child: Md('${data['plan']}')),
            ),
          ],
          if ('${data['review'] ?? ''}'.isNotEmpty) ...[
            const SectionTitle('Evaluasi', icon: Icons.fact_check_outlined),
            Card(
              child: Padding(padding: const EdgeInsets.all(14), child: Md('${data['review']}')),
            ),
          ],
          if (id != null) ...[
            SectionTitle('Catatan pemasukan (${entries.length})', icon: Icons.payments_outlined),
            if (entries.isEmpty) Text('Belum ada pemasukan bulan ini.', style: t.textTheme.bodySmall),
            for (final e in entries)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => showIncomeEntryEditor(context, ref, id: e['id'] as String),
                  leading: const CircleAvatar(
                    backgroundColor: Color(0x2214B8A6),
                    child: Icon(Icons.south_west_rounded, color: Color(0xFF14B8A6)),
                  ),
                  title: Text(rupiah(e.d('amount')), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [dateLabel(e.date('date')), if (e.s('source').isNotEmpty) e.s('source'), if (e.s('notes').isNotEmpty) e.s('notes')].join(' • '),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _CumulativeChart extends StatelessWidget {
  const _CumulativeChart({required this.progress, required this.entries});
  final IncomeProgress progress;
  final List<Rec> entries;
  @override
  Widget build(BuildContext context) {
    final days = progress.daysInMonth;
    final perDay = List<double>.filled(days + 1, 0);
    for (final e in entries) {
      final d = e.date('date');
      if (d == null || d.month != progress.start.month || d.year != progress.start.year) continue;
      perDay[d.day] += e.d('amount');
    }
    final today = DateTime.now();
    final lastDay = (today.year == progress.start.year && today.month == progress.start.month) ? today.day : days;
    var run = 0.0;
    final spots = <FlSpot>[];
    for (var d = 1; d <= lastDay; d++) {
      run += perDay[d];
      spots.add(FlSpot(d.toDouble(), run / 1e6));
    }
    final targetM = progress.target / 1e6;
    return LineChart(
      LineChartData(
        minX: 1,
        maxX: days.toDouble(),
        minY: 0,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, m) => Text('${v.toStringAsFixed(0)} jt', style: const TextStyle(fontSize: 10)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(showTitles: true, interval: 7, getTitlesWidget: (v, m) => Text('${v.toInt()}', style: const TextStyle(fontSize: 10))),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [const FlSpot(1, 0), FlSpot(days.toDouble(), targetM)],
            color: Brand.amber,
            dashArray: [6, 4],
            dotData: const FlDotData(show: false),
            barWidth: 2,
          ),
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: Brand.emerald,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: Brand.emerald.withValues(alpha: 0.15)),
          ),
        ],
      ),
    );
  }
}

Future<void> showIncomeEntryEditor(BuildContext context, WidgetRef ref, {String? id, String? targetId}) async {
  final db = ref.read(dbProvider);
  final ex = id == null ? null : db.get('income_entries', id);
  final data = ex == null ? <String, Object?>{'date': DateTime.now().millisecondsSinceEpoch, 'target_id': targetId} : Map<String, Object?>.from(ex);
  final sources = db.raw
      .select("SELECT DISTINCT source FROM income_entries WHERE deleted = 0 AND source != '' ORDER BY updated_at DESC LIMIT 12")
      .map((r) => r['source'] as String)
      .toList();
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
              Text(id == null ? 'Catat pemasukan' : 'Edit pemasukan', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              BoundField(data: data, field: 'amount', label: 'Jumlah (Rp)', number: true),
              const FormGap(),
              DateField(
                label: 'Tanggal',
                value: DateTime.fromMillisecondsSinceEpoch(((data['date'] as num?) ?? nowMs()).toInt()),
                onChanged: (d) => set(() => data['date'] = (d ?? DateTime.now()).millisecondsSinceEpoch),
              ),
              const FormGap(),
              BoundField(key: ValueKey('src${data['source']}'), data: data, field: 'source', label: 'Sumber', hint: 'misal Penjualan buku, Jasa ghostwriter'),
              if (sources.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final s in sources) ActionChip(label: Text(s), onPressed: () => set(() => data['source'] = s))],
                ),
              ],
              const FormGap(),
              WorkspacePicker(value: data['workspace_id'] as String?, onChanged: (v) => set(() => data['workspace_id'] = v)),
              const FormGap(),
              BoundField(data: data, field: 'notes', label: 'Catatan'),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (id != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Brand.rose),
                      onPressed: () {
                        db.softDelete('income_entries', id);
                        ref.changed();
                        Navigator.pop(c);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Hapus'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      if ((data['amount'] as num? ?? 0) <= 0) return;
                      db.upsert('income_entries', data);
                      ref.changed();
                      Navigator.pop(c);
                      toast(context, 'Pemasukan ${rupiah(data['amount'] as num)} dicatat');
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
