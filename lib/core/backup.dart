import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'crypto.dart';
import 'db.dart';

const backupFormat = 'WSB-BACKUP-1';

class BackupService {
  BackupService(this.db);
  final AppDb db;

  /// Full backup as text. With [password] the file is AES-256-GCM encrypted.
  Future<String> create({String? password, String? workspaceId}) async {
    var data = db.dumpAll();
    if (workspaceId != null) data = _onlyWorkspace(data, workspaceId);
    final plain = jsonEncode({
      'format': backupFormat,
      'schema': schemaVersion,
      'created_at': DateTime.now().toIso8601String(),
      'device': db.deviceId,
      'scope': workspaceId ?? 'all',
      'counts': {for (final e in data.entries) e.key: e.value.length},
      'data': data,
    });
    if (password == null || password.isEmpty) return plain;
    return SecretBox2.encryptString(plain, password);
  }

  Map<String, List<Rec>> _onlyWorkspace(Map<String, List<Rec>> all, String ws) {
    final out = <String, List<Rec>>{};
    final projectIds = all['projects']!.where((p) => p['workspace_id'] == ws).map((p) => p['id']).toSet();
    final strategyIds = all['marketing_strategies']!.where((p) => p['workspace_id'] == ws).map((p) => p['id']).toSet();
    final sessionIds = all['ai_sessions']!.where((p) => p['workspace_id'] == ws).map((p) => p['id']).toSet();
    final targetIds = all['income_targets']!.where((p) => p['workspace_id'] == ws).map((p) => p['id']).toSet();
    for (final e in all.entries) {
      out[e.key] = e.value.where((r) {
        switch (e.key) {
          case 'workspaces':
            return r['id'] == ws;
          case 'milestones':
            return projectIds.contains(r['project_id']);
          case 'tasks':
            return r['workspace_id'] == ws || projectIds.contains(r['project_id']);
          case 'campaigns':
            return strategyIds.contains(r['strategy_id']);
          case 'ai_messages':
            return sessionIds.contains(r['session_id']);
          case 'income_entries':
            return r['workspace_id'] == ws || targetIds.contains(r['target_id']);
          default:
            return r.containsKey('workspace_id') && r['workspace_id'] == ws;
        }
      }).toList();
    }
    return out;
  }

  /// Checks a backup file and returns its parsed content, or throws a
  /// readable error. Nothing is written.
  Future<Map<String, dynamic>> validate(String text, {String? password}) async {
    var plain = text;
    if (SecretBox2.looksEncrypted(text)) {
      if (password == null || password.isEmpty) throw const BackupNeedsPassword();
      try {
        plain = await SecretBox2.decryptString(text, password);
      } catch (_) {
        throw const FormatException('Password salah, atau file backup rusak.');
      }
    }
    final Object? m;
    try {
      m = jsonDecode(plain);
    } catch (_) {
      throw const FormatException('File ini bukan backup Widi Second Brain (bukan JSON yang valid).');
    }
    if (m is! Map<String, dynamic> || m['format'] != backupFormat || m['data'] is! Map) {
      throw const FormatException('File ini bukan backup Widi Second Brain.');
    }
    if ((m['schema'] as num? ?? 0) > schemaVersion) {
      throw const FormatException('Backup ini dibuat versi aplikasi yang lebih baru. Perbarui aplikasi dulu.');
    }
    final data = m['data'] as Map;
    for (final e in data.entries) {
      if (!syncedTables.containsKey(e.key)) continue;
      if (e.value is! List) throw FormatException('Bagian ${e.key} di backup rusak.');
      for (final r in e.value as List) {
        if (r is! Map || r['id'] is! String || r['updated_at'] is! num) {
          throw FormatException('Ada data rusak di bagian ${e.key}.');
        }
      }
    }
    return m;
  }

  /// Restores a validated backup. [replace] wipes local data first;
  /// otherwise records are merged (newer change wins).
  MergeResult restore(Map<String, dynamic> backup, {bool replace = false}) {
    final data = <String, List<Rec>>{};
    for (final e in (backup['data'] as Map).entries) {
      if (!syncedTables.containsKey(e.key)) continue;
      data[e.key as String] = (e.value as List).map((r) => (r as Map).cast<String, Object?>()).toList();
    }
    if (replace) {
      db.transaction(() {
        for (final t in syncedTables.keys) {
          db.raw.execute('DELETE FROM $t');
        }
      });
    }
    return db.mergeAll(data);
  }
}

class BackupNeedsPassword implements Exception {
  const BackupNeedsPassword();
  @override
  String toString() => 'Backup ini terenkripsi. Masukkan password-nya.';
}

// ------------------------------------------------------------------ exports

String csvEscape(Object? v) {
  final s = (v ?? '').toString();
  return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

String toCsv(List<String> headers, List<List<Object?>> rows) => [headers.map(csvEscape).join(','), ...rows.map((r) => r.map(csvEscape).join(','))].join('\n');

String fmtDate(DateTime? d) => d == null ? '' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The built-in PDF fonts only cover Latin-1; replace what they cannot draw.
String _pdfSafe(String s) => s
    .replaceAll(RegExp('[\u2018\u2019]'), "'")
    .replaceAll(RegExp('[\u201C\u201D]'), '"')
    .replaceAll(RegExp('[\u2013\u2014]'), '-')
    .replaceAll('\u2026', '...')
    .replaceAll('\u2022', '-')
    .replaceAll(RegExp(r'[^\x00-\xFF]'), '');

/// Renders simple markdown (headings, bullets, numbered lines, tables as text)
/// into a clean A4 PDF.
Future<Uint8List> markdownToPdf(String title, String markdown, {String subtitle = ''}) async {
  final doc = pw.Document(title: title, author: 'Widi Second Brain');
  const violet = PdfColor.fromInt(0xFF7C3AED);
  final blocks = <pw.Widget>[];
  for (final raw in markdown.split('\n')) {
    final line = _pdfSafe(raw.trimRight());
    if (line.trim().isEmpty) {
      blocks.add(pw.SizedBox(height: 6));
      continue;
    }
    final clean = line.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
    final h = RegExp(r'^(#{1,6})\s+(.*)').firstMatch(clean);
    if (h != null) {
      final level = h.group(1)!.length;
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
          child: pw.Text(
            h.group(2)!,
            style: pw.TextStyle(fontSize: level == 1 ? 18 : (level == 2 ? 15 : 13), fontWeight: pw.FontWeight.bold, color: level <= 2 ? violet : null),
          ),
        ),
      );
    } else if (RegExp(r'^\s*[-*]\s+').hasMatch(clean)) {
      final indent = RegExp(r'^\s*').firstMatch(clean)!.group(0)!.length;
      blocks.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(left: 8.0 + indent * 4, bottom: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('-  '),
              pw.Expanded(child: pw.Text(clean.replaceFirst(RegExp(r'^\s*[-*]\s+'), ''))),
            ],
          ),
        ),
      );
    } else if (RegExp(r'^\|?\s*:?-{3,}').hasMatch(clean)) {
      continue; // table separator row
    } else if (clean.trim().startsWith('|')) {
      final cells = clean.trim().split('|').where((c) => c.trim().isNotEmpty).map((c) => c.trim()).toList();
      blocks.add(
        pw.Container(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
          ),
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(
            children: cells.map((c) => pw.Expanded(child: pw.Text(c, style: const pw.TextStyle(fontSize: 9)))).toList(),
          ),
        ),
      );
    } else {
      blocks.add(pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: pw.Text(clean)));
    }
  }
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      header: (c) => c.pageNumber == 1
          ? pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  _pdfSafe(title),
                  style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: const PdfColor.fromInt(0xFF0B1033)),
                ),
                if (subtitle.isNotEmpty) pw.Text(_pdfSafe(subtitle), style: const pw.TextStyle(color: PdfColors.grey600)),
                pw.Divider(color: violet, thickness: 1.2),
              ],
            )
          : pw.SizedBox(),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Widi Second Brain  |  ${c.pageNumber}/${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
      build: (c) => blocks,
    ),
  );
  return doc.save();
}
