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

CampaignMetrics metricsOf(Rec c) => CampaignMetrics(
  spend: c.d('spend'),
  taxPercent: c.d('tax_percent'),
  impressions: c.d('impressions'),
  clicks: c.d('clicks'),
  leads: c.d('leads'),
  conversions: c.d('conversions'),
  revenue: c.d('revenue'),
  targetRoas: c.d('target_roas'),
);

String strategyText(Rec s) {
  final b = StringBuffer();
  for (final k in const {
    'title': 'Nama strategi',
    'business': 'Nama bisnis',
    'product': 'Produk atau layanan',
    'goal': 'Tujuan marketing',
    'target_market': 'Target pasar',
    'period': 'Periode kampanye',
    'platforms': 'Platform marketing',
    'current_state': 'Kondisi bisnis saat ini',
    'problems': 'Masalah pemasaran',
  }.entries) {
    final v = s.s(k.key).trim();
    if (v.isNotEmpty) b.writeln('${k.value}: $v');
  }
  if (s.d('target_revenue') > 0) b.writeln('Target omzet: ${rupiah(s.d('target_revenue'))}');
  if (s.d('budget') > 0) b.writeln('Budget marketing: ${rupiah(s.d('budget'))}');
  return b.toString();
}

class StrategiesView extends ConsumerWidget {
  const StrategiesView({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watchDb();
    final ws = workspaceId;
    final list = db.list('marketing_strategies', where: ws == null ? null : 'workspace_id = ?', args: ws == null ? const [] : [ws]);
    final t = Theme.of(context);
    return PageBody(
      children: [
        if (list.isEmpty)
          EmptyState(
            icon: Icons.campaign_outlined,
            title: 'Marketing Lab kosong',
            body: 'Rancang strategi, catat hasil kampanye, lalu biarkan AI memberi rekomendasi optimasi.',
            action: 'Buat strategi',
            onAction: () => openPage(context, StrategyPage(workspaceId: ws)),
          ),
        for (final s in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openPage(context, StrategyPage(id: s['id'] as String)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Builder(
                    builder: (context) {
                      final camps = db.list('campaigns', where: 'strategy_id = ?', args: [s['id']]);
                      final spend = camps.fold<double>(0, (a, c) => a + metricsOf(c).totalCost);
                      final rev = camps.fold<double>(0, (a, c) => a + c.d('revenue'));
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.campaign_rounded, color: Color(0xFFEC4899)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.s('title').isEmpty ? s.s('product') : s.s('title'),
                                  style: t.textTheme.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Pill(s.s('status'), color: s.s('status') == 'aktif' ? Brand.emerald : Colors.blueGrey),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (s.d('budget') > 0) Pill('Budget ${rupiah(s.d('budget'))}', color: Brand.amber),
                              if (s.d('target_revenue') > 0) Pill('Target ${rupiah(s.d('target_revenue'))}'),
                              if (camps.isNotEmpty)
                                Pill('${camps.length} kampanye • ROAS ${spend == 0 ? '-' : number(rev / spend, digits: 2)}', color: Brand.emerald),
                              if (s.s('plan').isNotEmpty) const Pill('Rencana AI siap', icon: Icons.auto_awesome, color: Brand.violet),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class StrategyPage extends ConsumerStatefulWidget {
  const StrategyPage({super.key, this.id, this.workspaceId});
  final String? id;
  final String? workspaceId;
  @override
  ConsumerState<StrategyPage> createState() => _StrategyPageState();
}

class _StrategyPageState extends ConsumerState<StrategyPage> with SingleTickerProviderStateMixin {
  String? id;
  late Map<String, Object?> data;
  late final TabController tabs = TabController(length: 3, vsync: this);
  bool dirty = false;

  @override
  void initState() {
    super.initState();
    id = widget.id;
    final r = id == null ? null : ref.read(dbProvider).get('marketing_strategies', id!);
    data = r == null ? {'workspace_id': widget.workspaceId, 'status': 'aktif'} : Map<String, Object?>.from(r);
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  bool _save({bool quiet = false}) {
    final name = '${data['title'] ?? ''}${data['product'] ?? ''}'.trim();
    if (name.isEmpty) {
      if (!quiet) toast(context, 'Isi nama strategi atau produk dulu');
      return false;
    }
    id = ref.db.upsert('marketing_strategies', {...data, 'id': id});
    data['id'] = id;
    dirty = false;
    ref.changed();
    if (!quiet) toast(context, 'Strategi tersimpan');
    return true;
  }

  Rec get _row => ref.read(dbProvider).get('marketing_strategies', id!)!;

  Future<void> _generate() async {
    if (!_save(quiet: true) || !await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final text = strategyText(_row);
    final ctx = await reviewContext(context, ref, svc.buildContext(text, workspaceId: data['workspace_id'] as String?), content: text);
    if (ctx == null || !mounted) return;
    await showAiStream(
      context,
      ref,
      title: 'Strategi marketing: ${data['title'] ?? data['product']}',
      workspaceId: data['workspace_id'] as String?,
      extraTargets: [
        SaveTarget('Simpan sebagai rencana strategi ini', Icons.save_rounded, (s) {
          ref.db.upsert('marketing_strategies', {'id': id, 'plan': s, 'plan_at': nowMs()});
        }),
      ],
      start: (cancel) => svc.runAction('marketing', text, custom: marketingPlanPrompt, ctx: ctx, cancel: cancel),
    );
    if (mounted) setState(() => data = Map.of(_row));
  }

  Future<void> _evaluate(List<Rec> camps) async {
    final payload = StringBuffer(strategyText(_row));
    for (final c in camps) {
      payload.writeln('\nKampanye: ${c.s('name')} (${c.s('platform')}), ${dateLabel(c.date('start_date'))} s/d ${dateLabel(c.date('end_date'))}');
      payload.writeln(jsonEncode(metricsOf(c).toMap()));
    }
    await runAiAction(
      context,
      ref,
      'Evaluasi kampanye',
      title: '${data['title'] ?? data['product']}',
      content: payload.toString(),
      workspaceId: data['workspace_id'] as String?,
      instruction: marketingEvalPrompt,
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    void ch() => dirty = true;
    final camps = id == null ? <Rec>[] : db.list('campaigns', where: 'strategy_id = ?', args: [id], orderBy: 'start_date DESC, created_at DESC');
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && dirty && id != null) ref.db.upsert('marketing_strategies', {...data, 'id': id});
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(id == null ? 'Strategi baru' : 'Marketing Lab'),
          actions: [
            if (id != null)
              AiActionButton(
                title: '${data['title'] ?? 'Strategi'}',
                content: () => '${strategyText(_row)}\n${_row.s('plan')}',
                workspaceId: data['workspace_id'] as String?,
              ),
            if (id != null)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'project':
                      await createProject(
                        context,
                        ref,
                        workspaceId: data['workspace_id'] as String?,
                        title: 'Eksekusi: ${data['title'] ?? data['product']}',
                        description: _row.s('plan').isEmpty ? strategyText(_row) : _row.s('plan'),
                        sourceType: 'marketing_strategies',
                        sourceId: id!,
                      );
                    case 'pdf':
                      final r = _row;
                      final pdf = await markdownToPdf(
                        'Marketing plan: ${r.s('title').isEmpty ? r.s('product') : r.s('title')}',
                        '${strategyText(r)}\n${r.s('plan')}',
                      );
                      if (context.mounted) await saveBytes(context, '${safeFileName(r.s('title'))}-marketing-plan.pdf', pdf, mime: 'application/pdf');
                    case 'delete':
                      if (await confirm(context, 'Hapus strategi?', 'Strategi dan semua data kampanyenya ikut dihapus.', ok: 'Hapus', danger: true)) {
                        for (final c in camps) {
                          db.softDelete('campaigns', c['id'] as String);
                        }
                        db.softDelete('marketing_strategies', id!);
                        dirty = false;
                        ref.changed();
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
                    value: 'pdf',
                    child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Ekspor marketing plan PDF'), dense: true),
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
              Tab(text: 'Data'),
              Tab(text: 'Rencana AI'),
              Tab(text: 'Kampanye'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'strat-save',
          onPressed: _save,
          icon: const Icon(Icons.save_rounded),
          label: const Text('Simpan'),
        ),
        body: TabBarView(
          controller: tabs,
          children: [
            PageBody(
              children: [
                BoundField(data: data, field: 'title', label: 'Nama strategi', onChanged: ch),
                const FormGap(),
                Row(
                  children: [
                    Expanded(
                      child: BoundField(data: data, field: 'business', label: 'Nama bisnis', onChanged: ch),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BoundField(data: data, field: 'product', label: 'Produk / layanan', onChanged: ch),
                    ),
                  ],
                ),
                const FormGap(),
                BoundField(data: data, field: 'goal', label: 'Tujuan marketing', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'target_market', label: 'Target pasar', lines: 2, onChanged: ch),
                const FormGap(),
                Row(
                  children: [
                    Expanded(
                      child: BoundField(data: data, field: 'target_revenue', label: 'Target omzet (Rp)', number: true, onChanged: ch),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BoundField(data: data, field: 'budget', label: 'Budget marketing (Rp)', number: true, onChanged: ch),
                    ),
                  ],
                ),
                const FormGap(),
                Row(
                  children: [
                    Expanded(
                      child: BoundField(data: data, field: 'period', label: 'Periode kampanye', hint: 'misal Jan-Mar 2027', onChanged: ch),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BoundField(data: data, field: 'platforms', label: 'Platform', hint: 'Meta Ads, TikTok, WA', onChanged: ch),
                    ),
                  ],
                ),
                const FormGap(),
                BoundField(data: data, field: 'current_state', label: 'Kondisi bisnis saat ini', lines: 2, onChanged: ch),
                const FormGap(),
                BoundField(data: data, field: 'problems', label: 'Masalah pemasaran', lines: 2, onChanged: ch),
                const FormGap(),
                WorkspacePicker(
                  value: data['workspace_id'] as String?,
                  onChanged: (v) => setState(() {
                    data['workspace_id'] = v;
                    dirty = true;
                  }),
                ),
                const FormGap(),
                ChoiceRow(
                  options: const ['aktif', 'selesai', 'arsip'],
                  value: data['status'] as String? ?? 'aktif',
                  onChanged: (v) => setState(() {
                    data['status'] = v;
                    dirty = true;
                  }),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: _generate, icon: const Icon(Icons.auto_awesome), label: const Text('Susun strategi dengan AI')),
              ],
            ),
            PageBody(
              children: [
                if ((data['plan'] as String? ?? '').isEmpty)
                  EmptyState(
                    icon: Icons.auto_awesome,
                    title: 'Belum ada rencana',
                    body: 'AI menyusun persona, funnel, strategi organik dan iklan, copywriting, kalender konten 30/60/90 hari, alokasi budget, KPI, dan action plan.',
                    action: 'Susun dengan AI',
                    onAction: _generate,
                  )
                else ...[
                  Md(data['plan'] as String),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(onPressed: _generate, icon: const Icon(Icons.refresh_rounded), label: const Text('Susun ulang')),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await createProject(
                            context,
                            ref,
                            workspaceId: data['workspace_id'] as String?,
                            title: 'Eksekusi: ${data['title'] ?? data['product']}',
                            description: data['plan'] as String,
                            sourceType: 'marketing_strategies',
                            sourceId: id!,
                          );
                        },
                        icon: const Icon(Icons.rocket_launch_outlined),
                        label: const Text('Jadikan proyek'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            PageBody(
              children: [
                if (id == null)
                  const EmptyState(
                    icon: Icons.save_outlined,
                    title: 'Simpan strategi dulu',
                    body: 'Setelah tersimpan, kamu bisa mencatat hasil kampanye di sini.',
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Angka dihitung aplikasi, termasuk pajak iklan. AI hanya membantu menafsirkan.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => showCampaignEditor(context, ref, strategyId: id!),
                        icon: const Icon(Icons.add),
                        label: const Text('Kampanye'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (camps.isNotEmpty) _CampaignSummary(camps: camps, onEvaluate: () => _evaluate(camps)),
                  for (final c in camps) _CampaignCard(c: c),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CampaignSummary extends StatelessWidget {
  const _CampaignSummary({required this.camps, required this.onEvaluate});
  final List<Rec> camps;
  final VoidCallback onEvaluate;
  @override
  Widget build(BuildContext context) {
    final cost = camps.fold<double>(0, (a, c) => a + metricsOf(c).totalCost);
    final tax = camps.fold<double>(0, (a, c) => a + metricsOf(c).tax);
    final rev = camps.fold<double>(0, (a, c) => a + c.d('revenue'));
    final profit = rev - cost;
    return GradientCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(profit >= 0 ? 'Untung ${rupiah(profit)}' : 'Rugi ${rupiah(-profit)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            'Omzet ${rupiah(rev)} • Biaya ${rupiah(cost)} (pajak ${rupiah(tax)}) • ROAS ${cost == 0 ? '-' : number(rev / cost, digits: 2)}',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Brand.navy),
            onPressed: onEvaluate,
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Evaluasi & rekomendasi AI'),
          ),
        ],
      ),
    );
  }
}

class _CampaignCard extends ConsumerWidget {
  const _CampaignCard({required this.c});
  final Rec c;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = metricsOf(c);
    final t = Theme.of(context);
    Widget cell(String l, String v) => SizedBox(
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: InkWell(
        onTap: () => showCampaignEditor(context, ref, strategyId: c.s('strategy_id'), id: c['id'] as String),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(c.s('name').isEmpty ? 'Kampanye' : c.s('name'), style: t.textTheme.titleMedium)),
                  Pill(m.profit >= 0 ? 'Untung' : 'Rugi', color: m.profit >= 0 ? Brand.emerald : Brand.rose),
                  if (m.meetsTarget != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Pill(m.meetsTarget! ? 'Target ROAS tercapai' : 'Di bawah target', color: m.meetsTarget! ? Brand.emerald : Brand.amber),
                    ),
                ],
              ),
              Text(
                [
                  if (c.s('platform').isNotEmpty) c.s('platform'),
                  if (c.date('start_date') != null || c.date('end_date') != null) '${dateLabel(c.date('start_date'))} - ${dateLabel(c.date('end_date'))}',
                ].join(' • '),
                style: t.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  cell('Biaya iklan', rupiah(m.spend)),
                  cell('Pajak ${number(m.taxPercent)}%', rupiah(m.tax)),
                  cell('Total biaya', rupiah(m.totalCost)),
                  cell('Omzet', rupiah(m.revenue)),
                  cell('Laba/rugi', rupiah(m.profit)),
                  cell('ROAS', m.roas == null ? '-' : number(m.roas, digits: 2)),
                  cell('ROI', pct(m.roi)),
                  cell('CTR', pct(m.ctr)),
                  cell('CPC', rupiah(m.cpc)),
                  cell('CPM', rupiah(m.cpm)),
                  cell('CPL', rupiah(m.cpl)),
                  cell('Conversion rate', pct(m.conversionRate)),
                  cell('CAC', rupiah(m.cac)),
                  cell('Rata-rata order', rupiah(m.aov)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showCampaignEditor(BuildContext context, WidgetRef ref, {required String strategyId, String? id}) async {
  final db = ref.read(dbProvider);
  final ex = id == null ? null : db.get('campaigns', id);
  final data = ex == null ? <String, Object?>{'strategy_id': strategyId, 'tax_percent': 11.0} : Map<String, Object?>.from(ex);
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
              Text(id == null ? 'Hasil kampanye' : 'Edit kampanye', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: BoundField(data: data, field: 'name', label: 'Nama kampanye'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BoundField(data: data, field: 'platform', label: 'Platform'),
                  ),
                ],
              ),
              const FormGap(),
              Row(
                children: [
                  Expanded(
                    child: DateField(
                      label: 'Mulai',
                      value: data['start_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch((data['start_date'] as num).toInt()),
                      onChanged: (d) => set(() => data['start_date'] = d?.millisecondsSinceEpoch),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DateField(
                      label: 'Selesai',
                      value: data['end_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch((data['end_date'] as num).toInt()),
                      onChanged: (d) => set(() => data['end_date'] = d?.millisecondsSinceEpoch),
                    ),
                  ),
                ],
              ),
              const FormGap(),
              Row(
                children: [
                  Expanded(
                    child: BoundField(data: data, field: 'spend', label: 'Biaya iklan (Rp)', number: true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BoundField(data: data, field: 'tax_percent', label: 'Pajak iklan (%)', number: true),
                  ),
                ],
              ),
              const FormGap(),
              Row(
                children: [
                  Expanded(
                    child: BoundField(data: data, field: 'impressions', label: 'Impression', number: true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BoundField(data: data, field: 'clicks', label: 'Klik', number: true),
                  ),
                ],
              ),
              const FormGap(),
              Row(
                children: [
                  Expanded(
                    child: BoundField(data: data, field: 'leads', label: 'Lead', number: true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BoundField(data: data, field: 'conversions', label: 'Konversi / penjualan', number: true),
                  ),
                ],
              ),
              const FormGap(),
              Row(
                children: [
                  Expanded(
                    child: BoundField(data: data, field: 'revenue', label: 'Omzet (Rp)', number: true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BoundField(data: data, field: 'target_roas', label: 'Target ROAS', number: true),
                  ),
                ],
              ),
              const FormGap(),
              BoundField(data: data, field: 'notes', label: 'Catatan', lines: 2),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (id != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Brand.rose),
                      onPressed: () {
                        db.softDelete('campaigns', id);
                        ref.changed();
                        Navigator.pop(c);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Hapus'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      db.upsert('campaigns', data);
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
