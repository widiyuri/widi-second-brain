import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/metrics.dart';
import 'ai_client.dart';
import 'prompts.dart';

/// One piece of local data that may be sent to the AI as context.
class ContextItem {
  ContextItem({required this.label, required this.text, this.entity = '', this.id = '', this.include = true});
  final String label, text, entity, id;
  bool include;
  Map<String, String> toJson() => {'label': label, 'entity': entity, 'id': id};
}

class AiService {
  AiService(this.db, this.secure);
  final AppDb db;
  final SecureStore secure;

  Prefs get prefs => Prefs(db);

  Future<AiConfig> config() async => AiConfig(
    provider: prefs.provider,
    apiKey: (await secure.read(SecureStore.keyFor(prefs.provider))) ?? '',
    baseUrl: prefs.baseUrl,
    model: prefs.model,
    thinking: prefs.thinking,
    temperature: prefs.temperature,
    maxTokens: prefs.maxTokens,
    timeoutSec: prefs.timeoutSec,
  );

  Future<AiClient> client() async => AiClient(await config());

  Future<bool> hasKey() async => ((await secure.read(SecureStore.keyFor(prefs.provider))) ?? '').trim().isNotEmpty;

  /// Saves a model the client switched to after the chosen one was refused.
  void rememberModel(AiClient c) {
    if (c.model != prefs.model) db.setSetting('ai_model_${prefs.provider}', c.model);
  }

  // ------------------------------------------------------------ privacy rules
  /// Workspaces whose data the AI must never see.
  Set<String> blockedWorkspaces() => db.list('workspaces', where: 'ai_allowed = 0 OR is_private = 1').map((w) => w['id'] as String).toSet();

  bool _allowed(Rec r, Set<String> blocked) {
    if (r.i('is_private') == 1) return false;
    final ws = r['workspace_id'] as String?;
    return ws == null || ws.isEmpty || !blocked.contains(ws);
  }

  /// Retrieval-augmented context: workspace profile, enabled memories, and
  /// the most relevant local records found with full-text search.
  List<ContextItem> buildContext(String query, {String? workspaceId, int? maxItems}) {
    final blocked = blockedWorkspaces();
    final items = <ContextItem>[];
    if (workspaceId != null && workspaceId.isNotEmpty && !blocked.contains(workspaceId)) {
      final ws = db.get('workspaces', workspaceId);
      if (ws != null) {
        items.add(
          ContextItem(
            label: 'Workspace: ${ws.s('name')}',
            entity: 'workspaces',
            id: workspaceId,
            text: 'Nama: ${ws.s('name')}\nDeskripsi: ${ws.s('description')}\nProfil bisnis: ${ws.s('profile')}\nTujuan: ${ws.s('goal')}',
          ),
        );
      }
    }
    if (prefs.useMemory) {
      final mems = db.list('ai_memories', where: 'enabled = 1', orderBy: 'updated_at DESC', limit: 40).where((m) {
        final ws = m.s('workspace_id');
        if (ws.isEmpty) return true;
        if (blocked.contains(ws)) return false;
        return workspaceId == null || workspaceId.isEmpty || ws == workspaceId;
      }).toList();
      if (mems.isNotEmpty) {
        items.add(
          ContextItem(label: 'Memori AI (${mems.length})', entity: 'ai_memories', text: mems.map((m) => '- [${m.s('kind')}] ${m.s('content')}').join('\n')),
        );
      }
    }
    final limit = maxItems ?? prefs.contextNotes;
    final hits = db.search(query, any: true, limit: 60);
    final seen = <String>{};
    for (final h in hits) {
      if (items.length >= limit + 2) break;
      if (h.entity == 'ai_messages' || h.entity == 'ai_memories') continue;
      if (!seen.add('${h.entity}:${h.id}')) continue;
      final row = db.get(h.entity, h.id);
      if (row == null || row.i('deleted') == 1 || !_allowed(row, blocked)) continue;
      if (workspaceId != null && workspaceId.isNotEmpty && row.s('workspace_id').isNotEmpty && row.s('workspace_id') != workspaceId) {
        continue; // keep workspaces separate unless the chat is global
      }
      items.add(ContextItem(label: '${entityLabel(h.entity)}: ${h.title}', entity: h.entity, id: h.id, text: recordText(h.entity, row)));
    }
    return items;
  }

  static String entityLabel(String e) => switch (e) {
    'notes' => 'Catatan',
    'ideas' => 'Ide',
    'marketing_strategies' => 'Strategi',
    'projects' => 'Proyek',
    'tasks' => 'Tugas',
    'workspaces' => 'Workspace',
    'ai_memories' => 'Memori',
    _ => e,
  };

  /// Plain text for one record, trimmed to keep requests small.
  String recordText(String entity, Rec r, {int max = 1800}) {
    final buf = StringBuffer();
    void add(String label, String key) {
      final v = r.s(key).trim();
      if (v.isNotEmpty) buf.writeln('$label: $v');
    }

    switch (entity) {
      case 'notes':
        add('Judul', 'title');
        add('Tag', 'tags');
        add('Isi', 'body');
      case 'ideas':
        for (final k in const {
          'title': 'Nama ide',
          'description': 'Deskripsi',
          'background': 'Latar belakang',
          'problem': 'Masalah',
          'target_customer': 'Target pelanggan',
          'product': 'Produk/layanan',
          'capital_estimate': 'Perkiraan modal',
          'revenue_potential': 'Potensi pendapatan',
          'reason': 'Alasan',
          'priority': 'Prioritas',
          'status': 'Status',
          'notes': 'Catatan',
        }.entries) {
          add(k.value, k.key);
        }
      case 'marketing_strategies':
        for (final k in const {
          'title': 'Judul',
          'business': 'Bisnis',
          'product': 'Produk',
          'goal': 'Tujuan',
          'target_market': 'Target pasar',
          'target_revenue': 'Target omzet',
          'budget': 'Budget',
          'period': 'Periode',
          'platforms': 'Platform',
          'current_state': 'Kondisi saat ini',
          'problems': 'Masalah',
        }.entries) {
          add(k.value, k.key);
        }
      case 'projects':
        add('Proyek', 'title');
        add('Tujuan', 'objective');
        add('Deskripsi', 'description');
        add('Status', 'status');
        final tasks = db.list('tasks', where: 'project_id = ?', args: [r['id']], orderBy: 'sort, created_at', limit: 40);
        if (tasks.isNotEmpty) {
          buf.writeln('Tugas:');
          for (final t in tasks) {
            buf.writeln(
              '- [${t.s('status') == 'done' ? 'x' : ' '}] ${t.s('title')}${t.date('due_date') == null ? '' : ' (tenggat ${t.date('due_date')!.toIso8601String().substring(0, 10)})'}',
            );
          }
        }
      default:
        add('Judul', 'title');
        add('Catatan', 'notes');
    }
    final s = buf.toString();
    return s.length > max ? '${s.substring(0, max)}…' : s;
  }

  String contextBlock(List<ContextItem> items) {
    final chosen = items.where((i) => i.include).toList();
    if (chosen.isEmpty) return '';
    final b = StringBuffer('$contextRules\n\n');
    for (final i in chosen) {
      b.writeln('### ${i.label}\n${i.text}\n');
    }
    return b.toString();
  }

  // ------------------------------------------------------------ usage + budget
  double spentTodayUsd() {
    final start = DateTime.now();
    final day = DateTime(start.year, start.month, start.day).millisecondsSinceEpoch;
    final r = db.raw.select('SELECT COALESCE(SUM(cost_usd),0) AS c FROM ai_usage WHERE deleted = 0 AND created_at >= ?', [day]);
    return (r.first['c'] as num).toDouble();
  }

  void checkBudget() {
    final limit = prefs.dailyBudgetUsd;
    if (limit > 0 && spentTodayUsd() >= limit) {
      throw AiException('Batas pemakaian AI harian (\$${limit.toStringAsFixed(2)}) sudah tercapai. Ubah batasnya di Pengaturan > AI.');
    }
  }

  void recordUsage(AiUsage u, String feature, {String? model}) {
    final p = prefs;
    final cost = estimateCostUsd(
      cacheHit: u.cacheHit,
      cacheMiss: u.cacheMiss,
      output: u.output,
      pricePerMHit: p.priceHit,
      pricePerMMiss: p.priceMiss,
      pricePerMOut: p.priceOut,
    );
    db.upsert('ai_usage', {
      'model': model ?? p.model,
      'feature': feature,
      'tokens_cache_hit': u.cacheHit,
      'tokens_cache_miss': u.cacheMiss,
      'tokens_out': u.output,
      'cost_usd': cost,
      'device': db.deviceId,
    }, log: false);
  }

  // ------------------------------------------------------------ high level calls
  List<AiMessage> _messages(String instruction, String content, List<ContextItem> ctx, {String? extraSystem}) => [
    AiMessage('system', [baseSystemPrompt, ?extraSystem].join('\n\n')),
    if (contextBlock(ctx).isNotEmpty) AiMessage('system', contextBlock(ctx)),
    AiMessage('user', '$instruction\n\n---\n$content'),
  ];

  /// Streams a free-form answer and records its usage when it ends.
  Stream<AiChunk> streamAnswer(List<AiMessage> messages, {required String feature, CancelToken? cancel}) async* {
    checkBudget();
    final c = await client();
    await for (final chunk in c.stream(messages, cancel: cancel)) {
      if (chunk.usage != null) recordUsage(chunk.usage!, feature, model: c.model);
      yield chunk;
    }
    rememberModel(c);
  }

  Stream<AiChunk> runAction(String action, String content, {String? workspaceId, String? custom, List<ContextItem>? ctx, CancelToken? cancel}) {
    final instruction = custom ?? aiActions[action] ?? action;
    return streamAnswer(_messages(instruction, content, ctx ?? const []), feature: 'aksi:$action', cancel: cancel);
  }

  Future<Map<String, dynamic>> structured(
    String instruction,
    String content, {
    List<ContextItem> ctx = const [],
    required String feature,
    required List<String> requiredKeys,
    CancelToken? cancel,
  }) async {
    checkBudget();
    final c = await client();
    final r = await c.complete(_messages('$instruction\n\nJawab dalam format json.', content, ctx), json: true, cancel: cancel, maxTokens: 8000);
    recordUsage(r.usage, feature, model: c.model);
    rememberModel(c);
    final obj = extractJsonObject(r.content);
    if (obj == null) {
      throw AiException(
        r.finishReason == 'length'
            ? 'Jawaban AI terpotong karena terlalu panjang. Coba lagi atau naikkan batas token.'
            : 'Jawaban AI bukan JSON yang valid, jadi tidak disimpan. Coba lagi.',
      );
    }
    final missing = requiredKeys.where((k) => !obj.containsKey(k)).toList();
    if (missing.isNotEmpty) throw AiException('Jawaban AI tidak lengkap (tidak ada: ${missing.join(', ')}). Tidak ada yang disimpan.');
    return obj;
  }

  Future<Map<String, dynamic>> organizeNote(String raw, List<String> workspaceNames) => structured(
    organizePrompt,
    'Daftar workspace: ${workspaceNames.join(', ')}\n\nCatatan mentah:\n$raw',
    feature: 'ai_organize',
    requiredKeys: ['judul', 'rapi', 'tag'],
  );

  Future<Map<String, dynamic>> scoreIdea(String ideaText, List<ContextItem> ctx) =>
      structured(ideaScorePrompt, ideaText, ctx: ctx, feature: 'skor_ide', requiredKeys: ['skor', 'kesimpulan']);

  Future<Map<String, dynamic>> planTasks(String text, List<ContextItem> ctx) =>
      structured(tasksPrompt, text, ctx: ctx, feature: 'rencana_tugas', requiredKeys: ['tasks']);

  /// Web research on a question, with the sources the provider reports.
  Future<ResearchResult> research(String question, {List<ContextItem> ctx = const [], CancelToken? cancel}) async {
    checkBudget();
    final c = await client();
    final r = await c.research(_messages(researchPrompt, question, ctx), cancel: cancel);
    recordUsage(r.usage, 'riset_web', model: c.model);
    rememberModel(c);
    return r;
  }

  /// Parses AI idea scores into criterion -> value (1..10), dropping invalid ones.
  static Map<String, num> parseScores(Map<String, dynamic> obj) {
    final s = obj['skor'];
    final out = <String, num>{};
    if (s is! Map) return out;
    for (final k in ideaCriteria.keys) {
      final v = s[k];
      final n = v is Map ? v['nilai'] : v;
      final val = n is num ? n : num.tryParse('$n');
      if (val != null && val >= 1 && val <= 10) out[k] = val;
    }
    return out;
  }

  static String encodeScores(Map<String, dynamic> obj) => jsonEncode(obj);
}
