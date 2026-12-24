import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/backup.dart';
import '../../core/db.dart';
import '../../core/theme.dart';
import '../ai_widgets.dart';
import '../shell.dart';
import '../widgets.dart';
import 'capture.dart';
import 'search.dart';

class NotesPage extends ConsumerStatefulWidget {
  const NotesPage({super.key, this.workspaceId, this.embedded = false});
  final String? workspaceId;
  final bool embedded;
  @override
  ConsumerState<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends ConsumerState<NotesPage> {
  String filter = 'semua';
  String? tag;
  String? folder;

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final where = <String>[];
    final args = <Object?>[];
    if (widget.workspaceId != null) {
      where.add('workspace_id = ?');
      args.add(widget.workspaceId);
    }
    switch (filter) {
      case 'inbox':
        where.add("kind = 'inbox'");
      case 'pin':
        where.add('pinned = 1');
      case 'fav':
        where.add('favorite = 1');
      case 'privat':
        where.add('is_private = 1');
      default:
        where.add("kind = 'note'");
    }
    if (tag != null) {
      where.add("(',' || REPLACE(tags, ' ', '') || ',') LIKE ?");
      args.add('%,$tag,%');
    }
    if (folder != null) {
      where.add('folder = ?');
      args.add(folder);
    }
    final notes = db.list('notes', where: where.join(' AND '), args: args, orderBy: 'pinned DESC, updated_at DESC', limit: 400);
    final inbox = db.count('notes', where: "kind = 'inbox'");
    final allTags = <String>{};
    final folders = <String>{};
    for (final n in db.list('notes', orderBy: 'updated_at DESC', limit: 500)) {
      allTags.addAll(n.s('tags').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty));
      if (n.s('folder').isNotEmpty) folders.add(n.s('folder'));
    }
    final list = PageBody(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in const [('semua', 'Semua'), ('inbox', 'Inbox'), ('pin', 'Disematkan'), ('fav', 'Favorit'), ('privat', 'Privat')])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$1 == 'inbox' && inbox > 0 ? '${f.$2} ($inbox)' : f.$2),
                    selected: filter == f.$1,
                    onSelected: (_) => setState(() => filter = f.$1),
                  ),
                ),
              if (folders.isNotEmpty)
                PopupMenuButton<String?>(
                  onSelected: (v) => setState(() => folder = v == '' ? null : v),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: '', child: Text('Semua folder')),
                    for (final f in folders) PopupMenuItem(value: f, child: Text(f)),
                  ],
                  child: Chip(avatar: const Icon(Icons.folder_outlined, size: 16), label: Text(folder ?? 'Folder')),
                ),
            ],
          ),
        ),
        if (allTags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in allTags.take(30))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(label: Text('#$t'), selected: tag == t, onSelected: (s) => setState(() => tag = s ? t : null)),
                    ),
                ],
              ),
            ),
          ),
        if (filter == 'inbox' && notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Inbox menampung tangkapan cepat. Buka satu, lalu pakai AI Organize atau pindahkan jadi catatan.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        if (notes.isEmpty)
          EmptyState(
            icon: filter == 'inbox' ? Icons.inbox_outlined : Icons.sticky_note_2_outlined,
            title: filter == 'inbox' ? 'Inbox kosong' : 'Belum ada catatan',
            body: 'Tuang ide sekecil apa pun. Nanti bisa dirapikan dan dihubungkan.',
            action: filter == 'inbox' ? 'Quick Capture' : 'Tulis catatan',
            onAction: () => filter == 'inbox'
                ? showQuickCapture(context, ref, workspaceId: widget.workspaceId)
                : openPage(context, NoteEditor(workspaceId: widget.workspaceId)),
          ),
        for (final n in notes) NoteCard(note: n),
      ],
    );
    if (widget.embedded) return list;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Catatan'),
        actions: [IconButton(tooltip: 'Cari', icon: const Icon(Icons.search_rounded), onPressed: () => openPage(context, const SearchPage()))],
      ),
      body: list,
    );
  }
}

class NoteCard extends ConsumerWidget {
  const NoteCard({super.key, required this.note});
  final Rec note;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final ws = note.s('workspace_id').isEmpty ? null : ref.read(dbProvider).get('workspaces', note.s('workspace_id'));
    final body = note.s('body').replaceAll(RegExp(r'[#*_>`\[\]]'), '').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPage(context, NoteEditor(id: note['id'] as String)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (note.s('kind') == 'inbox')
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.inbox_rounded, size: 16, color: Brand.amber),
                      ),
                    if (note.b('pinned')) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.push_pin_rounded, size: 16)),
                    if (note.b('is_private'))
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.lock_rounded, size: 16, color: Brand.rose),
                      ),
                    Expanded(
                      child: Text(
                        note.s('title').isEmpty ? 'Tanpa judul' : note.s('title'),
                        style: t.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (note.b('favorite')) const Icon(Icons.star_rounded, size: 18, color: Brand.amber),
                  ],
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (ws != null) Pill(ws.s('name'), color: workspaceColor(ws)),
                    if (note.s('folder').isNotEmpty) Pill(note.s('folder'), icon: Icons.folder_outlined, color: Colors.blueGrey),
                    for (final tg in note.s('tags').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).take(4)) Pill('#$tg', color: Brand.emerald),
                    Text(timeAgo(note.date('updated_at')!), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.id, this.workspaceId});
  final String? id;
  final String? workspaceId;
  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<NoteEditor> {
  String? id;
  late final TextEditingController title;
  late final TextEditingController body;
  late final TextEditingController tags;
  late final TextEditingController folder;
  String? ws;
  bool pinned = false, favorite = false, private = false;
  String kind = 'note';
  bool preview = false;
  Timer? _debounce;
  String _savedTitle = '', _savedBody = '', _openBody = '', _openTitle = '';
  late final AppDb _db;
  late final Revision _rev;

  @override
  void initState() {
    super.initState();
    _db = ref.read(dbProvider);
    _rev = ref.read(revisionProvider.notifier);
    id = widget.id;
    final n = id == null ? null : ref.read(dbProvider).get('notes', id!);
    title = TextEditingController(text: n?.s('title') ?? '');
    body = TextEditingController(text: n?.s('body') ?? '');
    tags = TextEditingController(text: n?.s('tags') ?? '');
    folder = TextEditingController(text: n?.s('folder') ?? '');
    ws = n == null ? widget.workspaceId : (n.s('workspace_id').isEmpty ? null : n.s('workspace_id'));
    pinned = n?.b('pinned') ?? false;
    favorite = n?.b('favorite') ?? false;
    private = n?.b('is_private') ?? false;
    kind = n?.s('kind') ?? 'note';
    preview = n != null && n.s('body').isNotEmpty;
    _savedTitle = _openTitle = title.text;
    _savedBody = _openBody = body.text;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _save(final_: true);
    title.dispose();
    body.dispose();
    tags.dispose();
    folder.dispose();
    super.dispose();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), _save);
  }

  void _save({bool final_ = false}) {
    final db = _db;
    if (id == null && title.text.trim().isEmpty && body.text.trim().isEmpty) return;
    final data = {
      'id': id,
      'title': title.text.trim(),
      'body': body.text,
      'tags': tags.text.split(',').map((e) => e.trim().replaceAll('#', '').toLowerCase()).where((e) => e.isNotEmpty).join(', '),
      'folder': folder.text.trim(),
      'workspace_id': ws,
      'pinned': pinned ? 1 : 0,
      'favorite': favorite ? 1 : 0,
      'is_private': private ? 1 : 0,
      'kind': kind,
    };
    id = db.upsert('notes', data, log: id == null || final_);
    if (final_ && id != null && (_openBody != body.text || _openTitle != title.text) && _openBody.isNotEmpty) {
      db.saveVersion('notes', id!, _openTitle, _openBody, 'diedit');
    }
    _savedTitle = title.text;
    _savedBody = body.text;
    if (!final_ && mounted) {
      setState(() {});
      _rev.bump();
    }
    if (final_) {
      // notify after the route is gone; the app may be shutting down
      Future.microtask(() {
        try {
          _rev.bump();
        } catch (_) {}
      });
    }
  }

  void _wrap(String before, [String after = '']) {
    final sel = body.selection;
    final txt = body.text;
    if (!sel.isValid) {
      body.text = '$txt$before$after';
    } else {
      final inner = txt.substring(sel.start, sel.end);
      body.value = TextEditingValue(
        text: txt.replaceRange(sel.start, sel.end, '$before$inner$after'),
        selection: TextSelection.collapsed(offset: sel.start + before.length + inner.length),
      );
    }
    _changed();
  }

  void _linePrefix(String prefix) {
    final sel = body.selection;
    final txt = body.text;
    final pos = sel.isValid ? sel.start : txt.length;
    final lineStart = txt.lastIndexOf('\n', pos == 0 ? 0 : pos - 1) + 1;
    body.value = TextEditingValue(
      text: txt.replaceRange(lineStart, lineStart, prefix),
      selection: TextSelection.collapsed(offset: pos + prefix.length),
    );
    _changed();
  }

  Future<void> _insertLink() async {
    final db = ref.read(dbProvider);
    final notes = db.list('notes', where: 'id != ?', args: [id ?? ''], orderBy: 'updated_at DESC', limit: 300);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Hubungkan ke catatan')),
          for (final n in notes)
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: Text(n.s('title').isEmpty ? 'Tanpa judul' : n.s('title')),
              onTap: () => Navigator.pop(c, n.s('title')),
            ),
        ],
      ),
    );
    if (picked != null && picked.isNotEmpty) _wrap('[[$picked]]');
  }

  void _openByTitle(String t) {
    final db = ref.read(dbProvider);
    final hit = db.list('notes', where: 'title = ?', args: [t], limit: 1);
    if (hit.isEmpty) {
      toast(context, 'Catatan "$t" belum ada');
      return;
    }
    openPage(context, NoteEditor(id: hit.first['id'] as String));
  }

  Future<void> _organize() async {
    if (!await ensureAiReady(context, ref) || !mounted) return;
    final svc = ref.read(aiServiceProvider);
    final db = ref.read(dbProvider);
    final raw = '${title.text}\n${body.text}';
    final names = db.list('workspaces').map((w) => w.s('name')).toList();
    final ok = await reviewContext(context, ref, const [], content: raw);
    if (ok == null || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    Map<String, dynamic> r;
    try {
      r = await svc.organizeNote(raw, names);
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        toast(context, e.toString());
      }
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
    final actions = ((r['tindakan_lanjutan'] as List?) ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
    final keep = List<bool>.filled(actions.length, false);
    final suggestedWs = db.list('workspaces').where((w) => w.s('name') == '${r['workspace_disarankan'] ?? ''}').toList();
    var applyWs = suggestedWs.isNotEmpty;
    final apply = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Hasil AI Organize'),
          content: SizedBox(
            width: 560,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('Judul: ${r['judul']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('Kategori: ${r['kategori'] ?? '-'}'),
                Text('Tag: ${((r['tag'] as List?) ?? []).join(', ')}'),
                if ('${r['ringkasan'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Ringkasan: ${r['ringkasan']}')),
                if (suggestedWs.isNotEmpty)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: applyWs,
                    onChanged: (v) => set(() => applyWs = v ?? false),
                    title: Text('Pindahkan ke workspace ${suggestedWs.first.s('name')}'),
                  ),
                const Divider(),
                Md('${r['rapi'] ?? ''}', selectable: false),
                if (actions.isNotEmpty) ...[
                  const Divider(),
                  const Text('Tindakan lanjutan (centang untuk dijadikan tugas):', style: TextStyle(fontWeight: FontWeight.w700)),
                  for (var i = 0; i < actions.length; i++)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: keep[i],
                      onChanged: (v) => set(() => keep[i] = v ?? false),
                      title: Text(actions[i]),
                    ),
                ],
                const SizedBox(height: 8),
                Text('Versi asli tetap tersimpan di riwayat versi.', style: Theme.of(c).textTheme.bodySmall),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Jangan ubah')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Terapkan')),
          ],
        ),
      ),
    );
    if (apply != true || !mounted) return;
    _save();
    db.saveVersion('notes', id!, title.text, body.text, 'sebelum AI Organize');
    setState(() {
      title.text = '${r['judul'] ?? title.text}';
      body.text = '${r['rapi'] ?? body.text}';
      tags.text = ((r['tag'] as List?) ?? const []).join(', ');
      if (applyWs) ws = suggestedWs.first['id'] as String;
      kind = 'note';
      preview = true;
    });
    for (var i = 0; i < actions.length; i++) {
      if (keep[i]) db.upsert('tasks', {'title': actions[i], 'workspace_id': ws, 'notes': 'Dari catatan: ${title.text}'});
    }
    _save();
    toast(context, 'Catatan dirapikan${keep.contains(true) ? ' dan tugas ditambahkan' : ''}');
  }

  Future<void> _history() async {
    if (id == null) return;
    final db = ref.read(dbProvider);
    final vs = db.list('version_history', where: 'entity_id = ?', args: [id], orderBy: 'created_at DESC', limit: 50);
    final pick = await showModalBottomSheet<Rec>(
      context: context,
      showDragHandle: true,
      builder: (c) => vs.isEmpty
          ? const SizedBox(
              height: 200,
              child: EmptyState(icon: Icons.history_rounded, title: 'Belum ada riwayat versi'),
            )
          : ListView(
              children: [
                for (final v in vs)
                  ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: Text(v.s('title').isEmpty ? 'Tanpa judul' : v.s('title')),
                    subtitle: Text(
                      '${dateLabel(v.date('created_at'))} ${v.date('created_at')!.hour.toString().padLeft(2, '0')}:${v.date('created_at')!.minute.toString().padLeft(2, '0')} • ${v.s('reason')}',
                    ),
                    onTap: () => Navigator.pop(c, v),
                  ),
              ],
            ),
    );
    if (pick == null || !mounted) return;
    if (await confirm(context, 'Pulihkan versi ini?', 'Isi sekarang akan disimpan dulu sebagai versi di riwayat.', ok: 'Pulihkan')) {
      db.saveVersion('notes', id!, title.text, body.text, 'sebelum dipulihkan');
      setState(() {
        title.text = pick.s('title');
        body.text = pick.s('body');
      });
      _save();
    }
  }

  Future<void> _export(String kindOf) async {
    _save();
    final name = safeFileName(title.text);
    if (kindOf == 'md') {
      await saveBytes(context, '$name.md', utf8.encode('# ${title.text}\n\n${body.text}'), mime: 'text/markdown');
    } else {
      final pdf = await markdownToPdf(title.text.isEmpty ? 'Catatan' : title.text, body.text, subtitle: dateLabel(DateTime.now()));
      if (mounted) await saveBytes(context, '$name.pdf', pdf, mime: 'application/pdf');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final t = Theme.of(context);
    final backlinks = title.text.trim().isEmpty
        ? <Rec>[]
        : db.list('notes', where: 'body LIKE ? AND id != ?', args: ['%[[${title.text.trim()}]]%', id ?? ''], limit: 30);
    final outgoing = RegExp(r'\[\[([^\]\n]{1,120})\]\]').allMatches(body.text).map((m) => m[1]!).toSet();
    return Scaffold(
      appBar: AppBar(
        title: Text(kind == 'inbox' ? 'Inbox' : 'Catatan'),
        actions: [
          IconButton(
            tooltip: preview ? 'Edit' : 'Pratinjau',
            icon: Icon(preview ? Icons.edit_rounded : Icons.visibility_rounded),
            onPressed: () => setState(() => preview = !preview),
          ),
          IconButton(
            tooltip: 'Sematkan',
            icon: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined),
            onPressed: () => setState(() {
              pinned = !pinned;
              _changed();
            }),
          ),
          IconButton(
            tooltip: 'Favorit',
            icon: Icon(favorite ? Icons.star_rounded : Icons.star_outline_rounded, color: favorite ? Brand.amber : null),
            onPressed: () => setState(() {
              favorite = !favorite;
              _changed();
            }),
          ),
          AiActionButton(title: title.text.isEmpty ? 'Catatan' : title.text, content: () => body.text, workspaceId: ws),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'organize':
                  _organize();
                case 'tonote':
                  setState(() => kind = 'note');
                  _save();
                case 'idea':
                  _save();
                  db.upsert('ideas', {'title': title.text, 'description': body.text, 'workspace_id': ws});
                  ref.changed();
                  toast(context, 'Dijadikan ide di Idea Lab');
                case 'project':
                  _save();
                  db.upsert('projects', {'title': title.text, 'description': body.text, 'workspace_id': ws, 'source_type': 'notes', 'source_id': id ?? ''});
                  ref.changed();
                  toast(context, 'Proyek dibuat');
                case 'history':
                  _history();
                case 'md':
                case 'pdf':
                  _export(v);
                case 'private':
                  setState(() => private = !private);
                  _changed();
                case 'delete':
                  if (id != null &&
                      await confirm(context, 'Hapus catatan?', 'Catatan akan dihapus dari semua perangkat setelah sinkron.', ok: 'Hapus', danger: true)) {
                    db.softDelete('notes', id!);
                    id = null;
                    title.clear();
                    body.clear();
                    ref.changed();
                    if (context.mounted) Navigator.pop(context);
                  }
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'organize',
                child: ListTile(leading: Icon(Icons.auto_fix_high_rounded), title: Text('AI Organize'), dense: true),
              ),
              if (kind == 'inbox')
                const PopupMenuItem(
                  value: 'tonote',
                  child: ListTile(leading: Icon(Icons.move_to_inbox_rounded), title: Text('Pindahkan dari Inbox'), dense: true),
                ),
              const PopupMenuItem(
                value: 'idea',
                child: ListTile(leading: Icon(Icons.lightbulb_outline), title: Text('Jadikan ide'), dense: true),
              ),
              const PopupMenuItem(
                value: 'project',
                child: ListTile(leading: Icon(Icons.rocket_launch_outlined), title: Text('Jadikan proyek'), dense: true),
              ),
              PopupMenuItem(
                value: 'private',
                child: ListTile(
                  leading: Icon(private ? Icons.lock_open_rounded : Icons.lock_rounded),
                  title: Text(private ? 'Jangan privat' : 'Tandai privat'),
                  dense: true,
                ),
              ),
              const PopupMenuItem(
                value: 'history',
                child: ListTile(leading: Icon(Icons.history_rounded), title: Text('Riwayat versi'), dense: true),
              ),
              const PopupMenuItem(
                value: 'md',
                child: ListTile(leading: Icon(Icons.description_outlined), title: Text('Ekspor Markdown'), dense: true),
              ),
              const PopupMenuItem(
                value: 'pdf',
                child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Ekspor PDF'), dense: true),
              ),
              const PopupMenuItem(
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
      ),
      body: PageBody(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          if (kind == 'inbox')
            Card(
              color: Brand.amber.withValues(alpha: 0.12),
              child: ListTile(
                leading: const Icon(Icons.inbox_rounded, color: Brand.amber),
                title: const Text('Masih di Inbox'),
                subtitle: const Text('Rapikan dengan AI, atau pindahkan jadi catatan biasa.'),
                trailing: FilledButton.tonal(onPressed: _organize, child: const Text('AI Organize')),
              ),
            ),
          if (private)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Pill('Privat: tidak pernah dikirim ke AI', icon: Icons.lock_rounded, color: Brand.rose),
            ),
          TextField(
            controller: title,
            style: t.textTheme.headlineSmall,
            decoration: const InputDecoration(
              hintText: 'Judul',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
            onChanged: (_) => _changed(),
          ),
          if (!preview)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final b in [
                    (Icons.title_rounded, 'Heading', () => _linePrefix('## ')),
                    (Icons.format_bold_rounded, 'Tebal', () => _wrap('**', '**')),
                    (Icons.format_italic_rounded, 'Miring', () => _wrap('_', '_')),
                    (Icons.format_underline_rounded, 'Garis bawah', () => _wrap('<u>', '</u>')),
                    (Icons.format_list_bulleted_rounded, 'Daftar', () => _linePrefix('- ')),
                    (Icons.format_list_numbered_rounded, 'Daftar nomor', () => _linePrefix('1. ')),
                    (Icons.check_box_outlined, 'Checklist', () => _linePrefix('- [ ] ')),
                    (Icons.format_quote_rounded, 'Kutipan', () => _linePrefix('> ')),
                    (Icons.code_rounded, 'Kode', () => _wrap('\n```\n', '\n```\n')),
                    (Icons.table_chart_outlined, 'Tabel', () => _wrap('\n| Kolom 1 | Kolom 2 |\n|---|---|\n| isi | isi |\n')),
                    (Icons.link_rounded, 'Link web', () => _wrap('[', '](https://)')),
                    (Icons.hub_outlined, 'Hubungkan catatan', _insertLink),
                  ])
                    IconButton(tooltip: b.$2, icon: Icon(b.$1, size: 20), onPressed: b.$3),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (preview)
            GestureDetector(
              onDoubleTap: () => setState(() => preview = false),
              child: Container(
                constraints: const BoxConstraints(minHeight: 200),
                padding: const EdgeInsets.all(4),
                child: body.text.trim().isEmpty
                    ? Text('Kosong. Ketuk ikon pensil untuk menulis.', style: t.textTheme.bodyMedium)
                    : Md(body.text, onInternalLink: _openByTitle),
              ),
            )
          else
            TextField(
              controller: body,
              minLines: 12,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(hintText: 'Tulis dengan Markdown. Pakai [[Judul catatan]] untuk menghubungkan catatan.'),
              onChanged: (_) => _changed(),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: tags,
                  decoration: const InputDecoration(labelText: 'Tag (pisahkan koma)', prefixIcon: Icon(Icons.tag_rounded)),
                  onChanged: (_) => _changed(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: folder,
                  decoration: const InputDecoration(labelText: 'Folder', prefixIcon: Icon(Icons.folder_outlined)),
                  onChanged: (_) => _changed(),
                ),
              ),
            ],
          ),
          const FormGap(),
          WorkspacePicker(
            value: ws,
            onChanged: (v) {
              setState(() => ws = v);
              _changed();
            },
          ),
          if (outgoing.isNotEmpty) ...[
            const SectionTitle('Terhubung ke', icon: Icons.hub_outlined),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in outgoing) ActionChip(avatar: const Icon(Icons.north_east_rounded, size: 14), label: Text(o), onPressed: () => _openByTitle(o)),
              ],
            ),
          ],
          if (backlinks.isNotEmpty) ...[
            const SectionTitle('Backlink', icon: Icons.call_received_rounded),
            for (final b in backlinks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.subdirectory_arrow_left_rounded),
                title: Text(b.s('title')),
                onTap: () => openPage(context, NoteEditor(id: b['id'] as String)),
              ),
          ],
          if (_savedBody != body.text || _savedTitle != title.text)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Menyimpan…', style: t.textTheme.bodySmall),
            )
          else if (id != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Tersimpan otomatis', style: t.textTheme.bodySmall?.copyWith(color: Brand.emerald)),
            ),
        ],
      ),
    );
  }
}
