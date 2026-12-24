import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_service.dart';
import '../../ai/prompts.dart';
import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../widgets.dart';

const chatExamples = [
  'Analisis semua ide bisnis yang pernah saya buat',
  'Bandingkan tiga ide bisnis dengan potensi terbaik',
  'Apa yang sebaiknya saya kerjakan hari ini?',
  'Proyek apa yang sudah terlalu lama tertunda?',
  'Buat strategi untuk mendapatkan klien baru',
  'Buat roadmap pengembangan bisnis selama tiga bulan',
  'Buat ringkasan perkembangan semua workspace',
];

class AiChatPage extends ConsumerStatefulWidget {
  const AiChatPage({super.key});
  @override
  ConsumerState<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends ConsumerState<AiChatPage> {
  String? session;
  String? ws;
  bool web = false;
  final input = TextEditingController();
  final scroll = ScrollController();
  CancelToken? cancel;
  StreamSubscription<AiChunk>? sub;
  String streaming = '';
  String streamingThinking = '';
  bool busy = false;
  String? error;

  @override
  void dispose() {
    cancel?.cancel();
    sub?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  /// Builds an overview of the user's data for questions that span everything.
  String _overview(AppDb db, AiService svc) {
    final blocked = svc.blockedWorkspaces();
    bool ok(Rec r) => r.i('is_private') == 0 && !blocked.contains(r.s('workspace_id')) && (ws == null || r.s('workspace_id') == ws);
    final b = StringBuffer('Ringkasan data lokal (otomatis):\n');
    final wss = db.list('workspaces').where((w) => !blocked.contains(w['id']) && (ws == null || w['id'] == ws));
    b.writeln('Workspace: ${wss.map((w) => w.s('name')).join(', ')}');
    final ideas = db.list('ideas', limit: 30).where(ok);
    if (ideas.isNotEmpty) b.writeln('Ide: ${ideas.map((i) => '${i.s('title')} (${i.s('status')}, prioritas ${i.s('priority')})').join('; ')}');
    final projects = db.list('projects', limit: 30).where(ok);
    if (projects.isNotEmpty) {
      b.writeln(
        'Proyek: ${projects.map((p) => '${p.s('title')} (${p.s('status')}, diubah ${dateLabel(p.date('updated_at'))}, deadline ${dateLabel(p.date('deadline'))})').join('; ')}',
      );
    }
    final strat = db.list('marketing_strategies', limit: 20).where(ok);
    if (strat.isNotEmpty) b.writeln('Strategi marketing: ${strat.map((s) => s.s('title').isEmpty ? s.s('product') : s.s('title')).join('; ')}');
    final open = db.count('tasks', where: "status != 'done'");
    b.writeln('Tugas terbuka: $open');
    return b.toString();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? input.text).trim();
    if (text.isEmpty || busy) return;
    if (!await ensureAiReady(context, ref) || !mounted) return;
    final db = ref.read(dbProvider);
    final svc = ref.read(aiServiceProvider);
    final ctx = [ContextItem(label: 'Ringkasan data', text: _overview(db, svc), entity: 'overview'), ...svc.buildContext(text, workspaceId: ws)];
    final chosen = await reviewContext(context, ref, ctx, content: text);
    if (chosen == null || !mounted) return;
    session ??= db.upsert('ai_sessions', {'title': text.length > 60 ? '${text.substring(0, 60)}…' : text, 'workspace_id': ws}, log: false);
    db.upsert('ai_messages', {
      'session_id': session,
      'role': 'user',
      'content': text,
      'context_json': jsonEncode(chosen.where((c) => c.include).map((c) => c.toJson()).toList()),
    }, log: false);
    db.upsert('ai_sessions', {'id': session}, log: false);
    input.clear();
    ref.changed();
    await _answer(chosen);
  }

  List<AiMessage> _history(AppDb db, List<ContextItem> ctx) {
    final msgs = db.list('ai_messages', where: 'session_id = ?', args: [session], orderBy: 'created_at');
    final recent = msgs.length > 14 ? msgs.sublist(msgs.length - 14) : msgs;
    final svc = ref.read(aiServiceProvider);
    return [
      const AiMessage('system', baseSystemPrompt),
      if (svc.contextBlock(ctx).isNotEmpty) AiMessage('system', svc.contextBlock(ctx)),
      for (final m in recent) AiMessage(m.s('role'), m.s('content').length > 6000 ? '${m.s('content').substring(0, 6000)}…' : m.s('content')),
    ];
  }

  Future<void> _answer(List<ContextItem> ctx) async {
    final db = ref.read(dbProvider);
    final svc = ref.read(aiServiceProvider);
    setState(() {
      busy = true;
      streaming = '';
      streamingThinking = '';
      error = null;
    });
    _toEnd();
    if (web) {
      final last = db.list('ai_messages', where: "session_id = ? AND role = 'user'", args: [session], orderBy: 'created_at DESC', limit: 1);
      cancel = CancelToken();
      try {
        final r = await svc.research(last.first.s('content'), ctx: ctx, cancel: cancel);
        final src = r.sources.isEmpty
            ? '\n\n_Penyedia AI tidak melaporkan sumber; anggap belum terverifikasi._'
            : '\n\n**Sumber:**\n${r.sources.map((s) => '- [${s.title.isEmpty ? s.url : s.title}](${s.url})').join('\n')}';
        db.upsert('ai_messages', {
          'session_id': session,
          'role': 'assistant',
          'content': '${r.content}$src',
          'model': ref.read(prefsProvider).model,
          'tokens_in': r.usage.input,
          'tokens_out': r.usage.output,
        }, log: false);
      } catch (e) {
        if (!(cancel?.isCancelled ?? false)) error = e.toString();
      }
      if (mounted) {
        setState(() => busy = false);
        ref.changed();
        _toEnd();
      }
      return;
    }
    cancel = CancelToken();
    AiUsage? usage;
    final completer = Completer<void>();
    sub = svc
        .streamAnswer(_history(db, ctx), feature: 'chat', cancel: cancel)
        .listen(
          (c) {
            streaming += c.content;
            streamingThinking += c.reasoning;
            if (c.usage != null) usage = c.usage;
            if (mounted) setState(() {});
            _toEnd();
          },
          onError: (Object e) {
            error = e.toString();
            completer.complete();
          },
          onDone: completer.complete,
        );
    await completer.future;
    _finish(usage);
  }

  void _finish(AiUsage? usage) {
    final db = ref.read(dbProvider);
    if (streaming.trim().isNotEmpty) {
      db.upsert('ai_messages', {
        'session_id': session,
        'role': 'assistant',
        'content': streaming,
        'reasoning': streamingThinking,
        'model': ref.read(prefsProvider).model,
        'tokens_in': usage?.input ?? 0,
        'tokens_out': usage?.output ?? 0,
      }, log: false);
    }
    streaming = '';
    streamingThinking = '';
    if (mounted) {
      setState(() => busy = false);
      ref.changed();
    }
  }

  void _stop() {
    cancel?.cancel();
    sub?.cancel();
    _finish(null);
  }

  Future<void> _regenerate() async {
    final db = ref.read(dbProvider);
    final msgs = db.list('ai_messages', where: 'session_id = ?', args: [session], orderBy: 'created_at DESC', limit: 1);
    if (msgs.isNotEmpty && msgs.first.s('role') == 'assistant') db.softDelete('ai_messages', msgs.first['id'] as String);
    final lastUser = db.list('ai_messages', where: "session_id = ? AND role = 'user'", args: [session], orderBy: 'created_at DESC', limit: 1);
    if (lastUser.isEmpty) return;
    final svc = ref.read(aiServiceProvider);
    final ctx = svc.buildContext(lastUser.first.s('content'), workspaceId: ws);
    ref.changed();
    await _answer(ctx);
  }

  Future<void> _sessions() async {
    final db = ref.read(dbProvider);
    final list = db.list('ai_sessions', orderBy: 'updated_at DESC', limit: 100);
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(
        children: [
          ListTile(leading: const Icon(Icons.add_comment_outlined), title: const Text('Percakapan baru'), onTap: () => Navigator.pop(c, '')),
          const Divider(),
          for (final s in list)
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: Text(s.s('title'), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(timeAgo(s.date('updated_at')!)),
              selected: s['id'] == session,
              onTap: () => Navigator.pop(c, s['id'] as String),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  for (final m in db.list('ai_messages', where: 'session_id = ?', args: [s['id']])) {
                    db.softDelete('ai_messages', m['id'] as String);
                  }
                  db.softDelete('ai_sessions', s['id'] as String);
                  Navigator.pop(c, s['id'] == session ? '' : null);
                },
              ),
            ),
        ],
      ),
    );
    if (pick == null) return;
    setState(() {
      session = pick.isEmpty ? null : pick;
      if (session != null) {
        final s = db.get('ai_sessions', session!);
        ws = s == null || s.s('workspace_id').isEmpty ? null : s.s('workspace_id');
      }
    });
    ref.changed();
  }

  Future<void> _export() async {
    final db = ref.read(dbProvider);
    final s = db.get('ai_sessions', session!);
    final msgs = db.list('ai_messages', where: 'session_id = ?', args: [session], orderBy: 'created_at');
    final md =
        '# ${s?.s('title') ?? 'Percakapan AI'}\n\n${msgs.map((m) => '**${m.s('role') == 'user' ? 'Saya' : 'AI'}:**\n\n${m.s('content')}').join('\n\n---\n\n')}';
    await saveBytes(context, '${safeFileName(s?.s('title') ?? 'percakapan')}.md', utf8.encode(md), mime: 'text/markdown');
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final prefs = ref.watch(prefsProvider);
    final t = Theme.of(context);
    final msgs = session == null ? <Rec>[] : db.list('ai_messages', where: 'session_id = ?', args: [session], orderBy: 'created_at');
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('AI Assistant'),
            Text('${prefs.provider == 'gemini' ? 'Gemini' : 'DeepSeek'} • ${prefs.model}', style: t.textTheme.bodySmall),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Riwayat percakapan', icon: const Icon(Icons.history_rounded), onPressed: _sessions),
          IconButton(tooltip: 'Percakapan baru', icon: const Icon(Icons.add_comment_outlined), onPressed: () => setState(() => session = null)),
          if (session != null) IconButton(tooltip: 'Ekspor', icon: const Icon(Icons.ios_share_rounded), onPressed: _export),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: WorkspacePicker(value: ws, label: 'Konteks workspace', onChanged: (v) => setState(() => ws = v)),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: const Icon(Icons.travel_explore_rounded, size: 18),
                  label: const Text('Riset web'),
                  selected: web,
                  onSelected: (v) => setState(() => web = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: msgs.isEmpty && !busy
                    ? ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          const SizedBox(height: 20),
                          Center(
                            child: ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset('assets/brand/logo.png', width: 80, height: 80)),
                          ),
                          const SizedBox(height: 14),
                          Center(child: Text('Partner berpikirmu', style: t.textTheme.titleLarge)),
                          const SizedBox(height: 4),
                          Center(
                            child: Text(
                              'AI membaca catatan, ide, dan proyek yang relevan (kecuali yang privat), lalu menjawab dengan kritis.',
                              textAlign: TextAlign.center,
                              style: t.textTheme.bodySmall,
                            ),
                          ),
                          const SizedBox(height: 20),
                          for (final e in chatExamples)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
                                onPressed: () => _send(e),
                                child: Text(e),
                              ),
                            ),
                        ],
                      )
                    : ListView(
                        controller: scroll,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        children: [
                          for (var i = 0; i < msgs.length; i++)
                            _Bubble(msg: msgs[i], last: i == msgs.length - 1 && !busy, onRegenerate: _regenerate, workspaceId: ws),
                          if (busy) _LiveBubble(text: streaming, thinking: streamingThinking, web: web),
                          if (error != null)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(top: 6),
                              decoration: BoxDecoration(color: Brand.rose.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(error!, style: const TextStyle(color: Brand.rose)),
                                  ),
                                  TextButton(onPressed: _regenerate, child: const Text('Coba lagi')),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        minLines: 1,
                        maxLines: 6,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: web ? 'Pertanyaan riset (AI akan mencari di internet)…' : 'Tanya, minta analisis, atau beri perintah…',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    busy
                        ? IconButton.filledTonal(tooltip: 'Stop', onPressed: _stop, icon: const Icon(Icons.stop_rounded))
                        : IconButton.filled(tooltip: 'Kirim', onPressed: () => _send(), icon: const Icon(Icons.arrow_upward_rounded)),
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

class _LiveBubble extends StatelessWidget {
  const _LiveBubble({required this.text, required this.thinking, required this.web});
  final String text, thinking;
  final bool web;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(18)),
      child: text.isEmpty
          ? Row(
              children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text(web ? 'Mencari dan membaca sumber…' : (thinking.isNotEmpty ? 'Berpikir…' : 'Menyusun jawaban…')),
              ],
            )
          : Md(text, selectable: false),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({required this.msg, required this.last, required this.onRegenerate, this.workspaceId});
  final Rec msg;
  final bool last;
  final VoidCallback onRegenerate;
  final String? workspaceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final user = msg.s('role') == 'user';
    final db = ref.read(dbProvider);
    final title = msg.s('content').split('\n').first.replaceAll(RegExp(r'[#*]'), '').trim();
    final short = title.length > 60 ? title.substring(0, 60) : title;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: user ? 560 : 860),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: user ? Brand.gradient : null,
          color: user ? null : t.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18)
              .copyWith(bottomRight: user ? const Radius.circular(4) : null, bottomLeft: user ? null : const Radius.circular(4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (user) SelectableText(msg.s('content'), style: const TextStyle(color: Colors.white)) else Md(msg.s('content')),
            if (!user) ...[
              if (msg.s('reasoning').isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Proses berpikir', style: t.textTheme.labelMedium),
                  children: [Text(msg.s('reasoning'), style: t.textTheme.bodySmall)],
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Salin',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () => copyText(context, msg.s('content')),
                  ),
                  if (last)
                    IconButton(
                      tooltip: 'Jawab ulang',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      onPressed: onRegenerate,
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Simpan sebagai',
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    onSelected: (v) {
                      final c = msg.s('content');
                      switch (v) {
                        case 'note':
                          db.upsert('notes', {'title': short, 'body': c, 'workspace_id': workspaceId, 'tags': 'ai'});
                        case 'idea':
                          db.upsert('ideas', {'title': short, 'description': c, 'workspace_id': workspaceId});
                        case 'task':
                          db.upsert('tasks', {'title': short, 'notes': c, 'workspace_id': workspaceId});
                        case 'project':
                          db.upsert('projects', {'title': short, 'description': c, 'workspace_id': workspaceId});
                        case 'memory':
                          db.upsert('ai_memories', {
                            'content': c.length > 800 ? c.substring(0, 800) : c,
                            'workspace_id': workspaceId,
                            'kind': 'dari percakapan',
                          });
                      }
                      ref.changed();
                      toast(context, 'Tersimpan');
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'note', child: Text('Simpan jadi catatan')),
                      PopupMenuItem(value: 'idea', child: Text('Jadikan ide')),
                      PopupMenuItem(value: 'task', child: Text('Jadikan tugas')),
                      PopupMenuItem(value: 'project', child: Text('Jadikan proyek')),
                      PopupMenuItem(value: 'memory', child: Text('Simpan ke memori AI')),
                    ],
                  ),
                  if (msg.i('tokens_out') > 0)
                    Text('${msg.i('tokens_in')}+${msg.i('tokens_out')} token', style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
