import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:file_picker/file_picker.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/theme.dart';

final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0);
final _num = NumberFormat.decimalPattern('id_ID');
String rupiah(num? v) => v == null ? '-' : _rp.format(v);
String number(num? v, {int digits = 0}) => v == null ? '-' : (digits == 0 ? _num.format(v.round()) : v.toStringAsFixed(digits).replaceAll('.', ','));
String pct(num? v) => v == null ? '-' : '${v.toStringAsFixed(1).replaceAll('.', ',')}%';
String dateLabel(DateTime? d) => d == null ? '-' : DateFormat('d MMM yyyy', 'id_ID').format(d);
String shortDate(DateTime? d) => d == null ? '' : DateFormat('d MMM', 'id_ID').format(d);
String timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'baru saja';
  if (diff.inHours < 1) return '${diff.inMinutes} menit lalu';
  if (diff.inDays < 1) return '${diff.inHours} jam lalu';
  if (diff.inDays < 7) return '${diff.inDays} hari lalu';
  return dateLabel(d);
}

double? parseNum(String s) {
  final t = s.trim().replaceAll('Rp', '').replaceAll(' ', '').replaceAll('.', '').replaceAll(',', '.');
  return t.isEmpty ? null : double.tryParse(t);
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'Ya', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Brand.rose) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> promptText(BuildContext context, String title, {String initial = '', String hint = '', bool obscure = false, int lines = 1}) async {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: obscure,
          minLines: lines,
          maxLines: obscure ? 1 : lines + 4,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: lines == 1 ? (v) => Navigator.pop(c, v) : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Simpan')),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction, this.icon});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 18, color: t.colorScheme.primary), const SizedBox(width: 8)],
          Expanded(child: Text(title, style: t.textTheme.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body = '', this.action, this.onAction});
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 34, color: t.colorScheme.primary),
            ),
            const SizedBox(height: 16),
            Text(title, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                body,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), FilledButton.tonal(onPressed: onAction, child: Text(action!))],
          ],
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 4)],
          Text(
            text,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c),
          ),
        ],
      ),
    );
  }
}

class ProgressLine extends StatelessWidget {
  const ProgressLine(this.value, {super.key, this.height = 8, this.color});
  final double value; // 0..100
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: (value / 100).clamp(0, 1)),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => LinearProgressIndicator(
          value: v,
          minHeight: height,
          backgroundColor: t.colorScheme.surfaceContainerHigh,
          color: color ?? (value >= 100 ? Brand.emerald : t.colorScheme.primary),
        ),
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, required this.icon, this.color, this.onTap});
  final String label, value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = color ?? t.colorScheme.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: c),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(value, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.1)),
                      Text(
                        label,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Renders markdown and opens links in the browser.
class Md extends StatelessWidget {
  const Md(this.text, {super.key, this.selectable = true, this.onInternalLink});
  final String text;
  final bool selectable;

  /// Called for [[Note title]] links.
  final ValueChanged<String>? onInternalLink;
  @override
  Widget build(BuildContext context) {
    final src = text.replaceAllMapped(RegExp(r'\[\[([^\]\n]{1,120})\]\]'), (m) => '[${m[1]}](wsb-note:${Uri.encodeComponent(m[1]!)})');
    final w = GptMarkdown(
      src,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
      onLinkTap: (url, title) {
        if (url.startsWith('wsb-note:')) {
          onInternalLink?.call(Uri.decodeComponent(url.substring(9)));
          return;
        }
        final u = Uri.tryParse(url);
        if (u != null && (u.scheme == 'http' || u.scheme == 'https')) launchUrl(u, mode: LaunchMode.externalApplication);
      },
    );
    return selectable ? SelectionArea(child: w) : w;
  }
}

Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) toast(context, 'Disalin');
}

/// Dropdown for choosing a workspace (or none).
class WorkspacePicker extends ConsumerWidget {
  const WorkspacePicker({super.key, required this.value, required this.onChanged, this.allowNone = true, this.label = 'Workspace'});
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowNone;
  final String label;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ws = ref.watchDb().list('workspaces', orderBy: 'sort, name');
    final ids = ws.map((w) => w['id'] as String).toSet();
    return DropdownButtonFormField<String?>(
      initialValue: value != null && ids.contains(value) ? value : null,
      decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.workspaces_outline)),
      items: [
        if (allowNone) const DropdownMenuItem<String?>(value: null, child: Text('Tanpa workspace')),
        for (final w in ws)
          DropdownMenuItem<String?>(
            value: w['id'] as String,
            child: Text(w.s('name'), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final now = DateTime.now();
        final d = await showDatePicker(context: context, initialDate: value ?? now, firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 10));
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.event_outlined),
          suffixIcon: value == null ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => onChanged(null)),
        ),
        child: Text(value == null ? 'Belum diatur' : dateLabel(value)),
      ),
    );
  }
}

class ChoiceRow extends StatelessWidget {
  const ChoiceRow({super.key, required this.options, required this.value, required this.onChanged, this.labels});
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, String>? labels;
  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final o in options) ChoiceChip(label: Text(labels?[o] ?? _cap(o)), selected: o == value, onSelected: (_) => onChanged(o))],
    );
  }
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String capitalize(String s) => _cap(s);

Color priorityColor(String p) => switch (p) {
  'tinggi' => Brand.rose,
  'rendah' => Colors.blueGrey,
  _ => Brand.amber,
};

Color workspaceColor(Rec? w) => w == null ? Brand.violetSoft : Color(w.i('color'));

IconData workspaceIcon(String name) => switch (name) {
  'book' => Icons.menu_book_rounded,
  'rocket' => Icons.rocket_launch_rounded,
  'school' => Icons.school_rounded,
  'gavel' => Icons.gavel_rounded,
  'groups' => Icons.groups_rounded,
  'code' => Icons.code_rounded,
  'idea' => Icons.lightbulb_rounded,
  'person' => Icons.person_rounded,
  'store' => Icons.storefront_rounded,
  'campaign' => Icons.campaign_rounded,
  'heart' => Icons.favorite_rounded,
  _ => Icons.work_rounded,
};

const workspaceIcons = ['work', 'book', 'rocket', 'school', 'gavel', 'groups', 'code', 'idea', 'person', 'store', 'campaign', 'heart'];

/// Hero header with the brand gradient.
class GradientCard extends StatelessWidget {
  const GradientCard({super.key, required this.child, this.padding = const EdgeInsets.all(20)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: Brand.gradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: Brand.violet.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      padding: padding,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: IconTheme.merge(
          data: const IconThemeData(color: Colors.white),
          child: child,
        ),
      ),
    );
  }
}

/// A max-width column used by every page so the Mac window looks right.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 100), this.maxWidth = 980});
  final List<Widget> children;
  final EdgeInsets padding;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(padding: padding, children: children),
      ),
    );
  }
}

class FormGap extends StatelessWidget {
  const FormGap({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(height: 12);
}

/// Text field bound to a map key, for simple record forms.
class BoundField extends StatefulWidget {
  const BoundField({super.key, required this.data, required this.field, required this.label, this.lines = 1, this.hint, this.number = false, this.onChanged});
  final Map<String, Object?> data;
  final String field, label;
  final int lines;
  final String? hint;
  final bool number;
  final VoidCallback? onChanged;
  @override
  State<BoundField> createState() => _BoundFieldState();
}

class _BoundFieldState extends State<BoundField> {
  late final TextEditingController c;
  @override
  void initState() {
    super.initState();
    final v = widget.data[widget.field];
    c = TextEditingController(
      text: v == null ? '' : (widget.number && v is num ? (v == v.roundToDouble() ? v.toInt().toString() : v.toString()) : v.toString()),
    );
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: c,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : widget.lines + 6,
      keyboardType: widget.number ? const TextInputType.numberWithOptions(decimal: true) : (widget.lines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, alignLabelWithHint: widget.lines > 1),
      onChanged: (v) {
        widget.data[widget.field] = widget.number ? (parseNum(v) ?? 0) : v;
        widget.onChanged?.call();
      },
    );
  }
}

/// Save dialog for exports. Returns true when written.
Future<bool> saveBytes(BuildContext context, String fileName, Uint8List bytes, {String mime = 'application/octet-stream'}) async {
  try {
    final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mime, dialogTitle: 'Simpan $fileName');
    if (uri == null) return false;
    if (context.mounted) toast(context, 'Tersimpan: $fileName');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, 'Gagal menyimpan: $e');
    return false;
  }
}

String safeFileName(String s) {
  final t = s.replaceAll(RegExp(r'[^\w\s-]', unicode: true), '').trim().replaceAll(RegExp(r'\s+'), '-');
  return t.isEmpty ? 'widi-second-brain' : (t.length > 60 ? t.substring(0, 60) : t);
}
