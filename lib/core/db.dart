import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

/// One record from any synced table. Values are plain SQLite values.
typedef Rec = Map<String, Object?>;

const _uuid = Uuid();
String newId() => _uuid.v4();
int nowMs() => DateTime.now().millisecondsSinceEpoch;

/// Column definitions for every table that is synced between devices.
/// Every synced table also gets: id, created_at, updated_at, deleted.
const Map<String, Map<String, String>> syncedTables = {
  'workspaces': {
    'name': "TEXT NOT NULL DEFAULT ''",
    'description': "TEXT NOT NULL DEFAULT ''",
    'icon': "TEXT NOT NULL DEFAULT 'work'",
    'color': 'INTEGER NOT NULL DEFAULT 4286336511',
    'profile': "TEXT NOT NULL DEFAULT ''",
    'goal': "TEXT NOT NULL DEFAULT ''",
    'ai_allowed': 'INTEGER NOT NULL DEFAULT 1',
    'is_private': 'INTEGER NOT NULL DEFAULT 0',
    'sort': 'INTEGER NOT NULL DEFAULT 0',
  },
  'notes': {
    'workspace_id': 'TEXT',
    'title': "TEXT NOT NULL DEFAULT ''",
    'body': "TEXT NOT NULL DEFAULT ''",
    'kind': "TEXT NOT NULL DEFAULT 'note'", // note | inbox
    'capture_type': "TEXT NOT NULL DEFAULT 'text'", // text | link | checklist | question | plan
    'tags': "TEXT NOT NULL DEFAULT ''",
    'folder': "TEXT NOT NULL DEFAULT ''",
    'source_url': "TEXT NOT NULL DEFAULT ''",
    'pinned': 'INTEGER NOT NULL DEFAULT 0',
    'favorite': 'INTEGER NOT NULL DEFAULT 0',
    'is_private': 'INTEGER NOT NULL DEFAULT 0',
  },
  'version_history': {
    'entity': "TEXT NOT NULL DEFAULT ''",
    'entity_id': "TEXT NOT NULL DEFAULT ''",
    'title': "TEXT NOT NULL DEFAULT ''",
    'body': "TEXT NOT NULL DEFAULT ''",
    'reason': "TEXT NOT NULL DEFAULT ''",
  },
  'ideas': {
    'workspace_id': 'TEXT',
    'title': "TEXT NOT NULL DEFAULT ''",
    'description': "TEXT NOT NULL DEFAULT ''",
    'background': "TEXT NOT NULL DEFAULT ''",
    'problem': "TEXT NOT NULL DEFAULT ''",
    'target_customer': "TEXT NOT NULL DEFAULT ''",
    'product': "TEXT NOT NULL DEFAULT ''",
    'capital_estimate': "TEXT NOT NULL DEFAULT ''",
    'revenue_potential': "TEXT NOT NULL DEFAULT ''",
    'references_text': "TEXT NOT NULL DEFAULT ''",
    'reason': "TEXT NOT NULL DEFAULT ''",
    'priority': "TEXT NOT NULL DEFAULT 'sedang'",
    'status': "TEXT NOT NULL DEFAULT 'baru'",
    'target_date': 'INTEGER',
    'notes': "TEXT NOT NULL DEFAULT ''",
    'analysis': "TEXT NOT NULL DEFAULT ''",
    'analysis_at': 'INTEGER',
    'scores': "TEXT NOT NULL DEFAULT ''",
    'is_private': 'INTEGER NOT NULL DEFAULT 0',
  },
  'marketing_strategies': {
    'workspace_id': 'TEXT',
    'title': "TEXT NOT NULL DEFAULT ''",
    'business': "TEXT NOT NULL DEFAULT ''",
    'product': "TEXT NOT NULL DEFAULT ''",
    'goal': "TEXT NOT NULL DEFAULT ''",
    'target_market': "TEXT NOT NULL DEFAULT ''",
    'target_revenue': 'REAL NOT NULL DEFAULT 0',
    'budget': 'REAL NOT NULL DEFAULT 0',
    'period': "TEXT NOT NULL DEFAULT ''",
    'platforms': "TEXT NOT NULL DEFAULT ''",
    'current_state': "TEXT NOT NULL DEFAULT ''",
    'problems': "TEXT NOT NULL DEFAULT ''",
    'status': "TEXT NOT NULL DEFAULT 'aktif'",
    'plan': "TEXT NOT NULL DEFAULT ''",
    'plan_at': 'INTEGER',
    'is_private': 'INTEGER NOT NULL DEFAULT 0',
  },
  'campaigns': {
    'strategy_id': 'TEXT',
    'name': "TEXT NOT NULL DEFAULT ''",
    'platform': "TEXT NOT NULL DEFAULT ''",
    'start_date': 'INTEGER',
    'end_date': 'INTEGER',
    'spend': 'REAL NOT NULL DEFAULT 0',
    'tax_percent': 'REAL NOT NULL DEFAULT 11',
    'impressions': 'REAL NOT NULL DEFAULT 0',
    'clicks': 'REAL NOT NULL DEFAULT 0',
    'leads': 'REAL NOT NULL DEFAULT 0',
    'conversions': 'REAL NOT NULL DEFAULT 0',
    'revenue': 'REAL NOT NULL DEFAULT 0',
    'target_roas': 'REAL NOT NULL DEFAULT 0',
    'notes': "TEXT NOT NULL DEFAULT ''",
  },
  'projects': {
    'workspace_id': 'TEXT',
    'title': "TEXT NOT NULL DEFAULT ''",
    'description': "TEXT NOT NULL DEFAULT ''",
    'objective': "TEXT NOT NULL DEFAULT ''",
    'start_date': 'INTEGER',
    'deadline': 'INTEGER',
    'priority': "TEXT NOT NULL DEFAULT 'sedang'",
    'status': "TEXT NOT NULL DEFAULT 'perencanaan'",
    'budget': 'REAL NOT NULL DEFAULT 0',
    'pic': "TEXT NOT NULL DEFAULT ''",
    'progress_mode': "TEXT NOT NULL DEFAULT 'auto'", // auto | weighted | manual
    'manual_progress': 'REAL NOT NULL DEFAULT 0',
    'manual_note': "TEXT NOT NULL DEFAULT ''",
    'source_type': "TEXT NOT NULL DEFAULT ''",
    'source_id': "TEXT NOT NULL DEFAULT ''",
    'notes': "TEXT NOT NULL DEFAULT ''",
    'is_private': 'INTEGER NOT NULL DEFAULT 0',
  },
  'milestones': {
    'project_id': "TEXT NOT NULL DEFAULT ''",
    'title': "TEXT NOT NULL DEFAULT ''",
    'due_date': 'INTEGER',
    'done': 'INTEGER NOT NULL DEFAULT 0',
    'sort': 'INTEGER NOT NULL DEFAULT 0',
  },
  'tasks': {
    'project_id': 'TEXT',
    'workspace_id': 'TEXT',
    'milestone_id': 'TEXT',
    'parent_id': 'TEXT',
    'title': "TEXT NOT NULL DEFAULT ''",
    'notes': "TEXT NOT NULL DEFAULT ''",
    'status': "TEXT NOT NULL DEFAULT 'todo'", // todo | doing | done
    'priority': "TEXT NOT NULL DEFAULT 'sedang'",
    'due_date': 'INTEGER',
    'weight': 'REAL NOT NULL DEFAULT 1',
    'pic': "TEXT NOT NULL DEFAULT ''",
    'depends_on': "TEXT NOT NULL DEFAULT ''",
    'done_at': 'INTEGER',
    'remind': 'INTEGER NOT NULL DEFAULT 1',
    'sort': 'INTEGER NOT NULL DEFAULT 0',
  },
  'income_targets': {
    'workspace_id': 'TEXT',
    'month': "TEXT NOT NULL DEFAULT ''", // YYYY-MM
    'title': "TEXT NOT NULL DEFAULT ''",
    'target': 'REAL NOT NULL DEFAULT 0',
    'situation': "TEXT NOT NULL DEFAULT ''",
    'plan': "TEXT NOT NULL DEFAULT ''",
    'plan_at': 'INTEGER',
    'review': "TEXT NOT NULL DEFAULT ''",
    'closed': 'INTEGER NOT NULL DEFAULT 0',
  },
  'income_entries': {
    'target_id': 'TEXT',
    'workspace_id': 'TEXT',
    'date': 'INTEGER',
    'amount': 'REAL NOT NULL DEFAULT 0',
    'source': "TEXT NOT NULL DEFAULT ''",
    'notes': "TEXT NOT NULL DEFAULT ''",
  },
  'ai_sessions': {'workspace_id': 'TEXT', 'title': "TEXT NOT NULL DEFAULT ''"},
  'ai_messages': {
    'session_id': "TEXT NOT NULL DEFAULT ''",
    'role': "TEXT NOT NULL DEFAULT 'user'",
    'content': "TEXT NOT NULL DEFAULT ''",
    'reasoning': "TEXT NOT NULL DEFAULT ''",
    'model': "TEXT NOT NULL DEFAULT ''",
    'tokens_in': 'INTEGER NOT NULL DEFAULT 0',
    'tokens_out': 'INTEGER NOT NULL DEFAULT 0',
    'context_json': "TEXT NOT NULL DEFAULT ''",
  },
  'ai_memories': {
    'workspace_id': 'TEXT',
    'kind': "TEXT NOT NULL DEFAULT 'umum'",
    'content': "TEXT NOT NULL DEFAULT ''",
    'enabled': 'INTEGER NOT NULL DEFAULT 1',
  },
  'ai_usage': {
    'model': "TEXT NOT NULL DEFAULT ''",
    'feature': "TEXT NOT NULL DEFAULT ''",
    'tokens_cache_hit': 'INTEGER NOT NULL DEFAULT 0',
    'tokens_cache_miss': 'INTEGER NOT NULL DEFAULT 0',
    'tokens_out': 'INTEGER NOT NULL DEFAULT 0',
    'cost_usd': 'REAL NOT NULL DEFAULT 0',
    'device': "TEXT NOT NULL DEFAULT ''",
  },
  'activity_logs': {
    'entity': "TEXT NOT NULL DEFAULT ''",
    'entity_id': "TEXT NOT NULL DEFAULT ''",
    'action': "TEXT NOT NULL DEFAULT ''",
    'title': "TEXT NOT NULL DEFAULT ''",
    'workspace_id': 'TEXT',
  },
  'sync_conflicts': {
    'entity': "TEXT NOT NULL DEFAULT ''",
    'entity_id': "TEXT NOT NULL DEFAULT ''",
    'title': "TEXT NOT NULL DEFAULT ''",
    'kept': "TEXT NOT NULL DEFAULT ''",
    'discarded_json': "TEXT NOT NULL DEFAULT ''",
    'peer': "TEXT NOT NULL DEFAULT ''",
  },
};

/// Tables whose rows feed the global search index.
const searchableTables = {
  'notes': ['title', 'body', 'tags'],
  'ideas': ['title', 'description', 'problem', 'target_customer', 'product', 'notes', 'analysis'],
  'marketing_strategies': ['title', 'business', 'product', 'goal', 'target_market', 'plan'],
  'projects': ['title', 'description', 'objective', 'notes'],
  'tasks': ['title', 'notes'],
  'ai_memories': ['content'],
  'income_targets': ['title', 'situation', 'plan'],
  'ai_messages': ['content'],
};

const int schemaVersion = 1;

class AppDb {
  AppDb._(this.raw);
  final Database raw;

  /// Opens (and migrates) the database at [path]. Use ':memory:' in tests.
  static AppDb open(String path) {
    final db = path == ':memory:' ? sqlite3.openInMemory() : sqlite3.open(path);
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA journal_mode = WAL');
    final app = AppDb._(db);
    app._migrate();
    return app;
  }

  void dispose() => raw.close();

  int get userVersion => raw.select('PRAGMA user_version').first.values.first as int;

  void _migrate() {
    final current = userVersion;
    if (current >= schemaVersion) {
      _ensureColumns();
      return;
    }
    raw.execute('BEGIN');
    try {
      for (final e in syncedTables.entries) {
        final cols = e.value.entries.map((c) => '${c.key} ${c.value}').join(',\n  ');
        raw.execute('''CREATE TABLE IF NOT EXISTS ${e.key} (
  id TEXT PRIMARY KEY NOT NULL,
  $cols,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
)''');
        raw.execute('CREATE INDEX IF NOT EXISTS idx_${e.key}_updated ON ${e.key}(updated_at)');
        if (e.value.containsKey('workspace_id')) {
          raw.execute('CREATE INDEX IF NOT EXISTS idx_${e.key}_ws ON ${e.key}(workspace_id)');
        }
      }
      raw.execute('CREATE INDEX IF NOT EXISTS idx_tasks_project ON tasks(project_id)');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_milestones_project ON milestones(project_id)');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_msgs_session ON ai_messages(session_id)');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_campaigns_strategy ON campaigns(strategy_id)');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_income_target ON income_entries(target_id)');
      raw.execute('CREATE INDEX IF NOT EXISTS idx_history_entity ON version_history(entity_id)');
      // Device-local settings (never synced).
      raw.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');
      // Full-text search index over all searchable records.
      raw.execute(
        "CREATE VIRTUAL TABLE IF NOT EXISTS search_index USING fts5(entity UNINDEXED, entity_id UNINDEXED, workspace_id UNINDEXED, title, body, tokenize='unicode61 remove_diacritics 2')",
      );
      raw.execute('PRAGMA user_version = $schemaVersion');
      raw.execute('COMMIT');
    } catch (_) {
      raw.execute('ROLLBACK');
      rethrow;
    }
    _ensureColumns();
  }

  /// Adds any column defined in [syncedTables] that an older database lacks.
  /// This keeps later app versions safe to open old data (additive migrations).
  void _ensureColumns() {
    for (final e in syncedTables.entries) {
      final existing = raw.select('PRAGMA table_info(${e.key})').map((r) => r['name'] as String).toSet();
      for (final c in e.value.entries) {
        if (!existing.contains(c.key)) {
          raw.execute('ALTER TABLE ${e.key} ADD COLUMN ${c.key} ${c.value}');
        }
      }
    }
  }

  // ---------------------------------------------------------------- settings
  String? getSetting(String key) {
    final r = raw.select('SELECT value FROM app_settings WHERE key = ?', [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  void setSetting(String key, String value) {
    raw.execute('INSERT INTO app_settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value', [key, value]);
  }

  String get deviceId {
    var id = getSetting('device_id');
    if (id == null) {
      id = newId();
      setSetting('device_id', id);
    }
    return id;
  }

  // ---------------------------------------------------------------- generic CRUD
  void _checkTable(String table) {
    if (!syncedTables.containsKey(table)) throw ArgumentError('Unknown table $table');
  }

  List<String> columnsOf(String table) => ['id', ...syncedTables[table]!.keys, 'created_at', 'updated_at', 'deleted'];

  /// Inserts or updates [values] in [table]. Missing id creates a new record.
  /// Returns the stored id. updated_at is always bumped.
  String upsert(String table, Rec values, {bool log = true}) {
    _checkTable(table);
    final cols = syncedTables[table]!;
    final id = (values['id'] as String?) ?? newId();
    final now = nowMs();
    final existing = get(table, id);
    final data = <String, Object?>{};
    for (final k in values.keys) {
      if (cols.containsKey(k)) data[k] = values[k];
    }
    if (existing == null) {
      data['id'] = id;
      data['created_at'] = values['created_at'] ?? now;
      data['updated_at'] = now;
      data['deleted'] = 0;
      final keys = data.keys.toList();
      raw.execute('INSERT INTO $table (${keys.join(',')}) VALUES (${List.filled(keys.length, '?').join(',')})', keys.map((k) => data[k]).toList());
      if (log) _log(table, id, 'buat', values);
    } else {
      data['updated_at'] = now > (existing['updated_at'] as int) ? now : (existing['updated_at'] as int) + 1;
      final keys = data.keys.toList();
      raw.execute('UPDATE $table SET ${keys.map((k) => '$k = ?').join(',')} WHERE id = ?', [...keys.map((k) => data[k]), id]);
      if (log) _log(table, id, 'ubah', values);
    }
    indexRecord(table, id);
    return id;
  }

  Rec? get(String table, String id) {
    _checkTable(table);
    final r = raw.select('SELECT * FROM $table WHERE id = ?', [id]);
    return r.isEmpty ? null : Map<String, Object?>.from(r.first);
  }

  /// Rows that are not deleted. [where] uses ? placeholders.
  List<Rec> list(String table, {String? where, List<Object?> args = const [], String orderBy = 'updated_at DESC', int? limit}) {
    _checkTable(table);
    final w = where == null ? 'deleted = 0' : 'deleted = 0 AND ($where)';
    final l = limit == null ? '' : ' LIMIT $limit';
    return raw.select('SELECT * FROM $table WHERE $w ORDER BY $orderBy$l', args).map((r) => Map<String, Object?>.from(r)).toList();
  }

  int count(String table, {String? where, List<Object?> args = const []}) {
    _checkTable(table);
    final w = where == null ? 'deleted = 0' : 'deleted = 0 AND ($where)';
    return raw.select('SELECT COUNT(*) AS c FROM $table WHERE $w', args).first['c'] as int;
  }

  /// Soft delete so the deletion can travel to the other device during sync.
  void softDelete(String table, String id) {
    _checkTable(table);
    final row = get(table, id);
    if (row == null) return;
    final prev = row['updated_at'] as int;
    final now = nowMs();
    raw.execute('UPDATE $table SET deleted = 1, updated_at = ? WHERE id = ?', [now > prev ? now : prev + 1, id]);
    raw.execute('DELETE FROM search_index WHERE entity = ? AND entity_id = ?', [table, id]);
    _log(table, id, 'hapus', row);
  }

  void transaction(void Function() body) {
    raw.execute('BEGIN');
    try {
      body();
      raw.execute('COMMIT');
    } catch (_) {
      raw.execute('ROLLBACK');
      rethrow;
    }
  }

  void _log(String table, String id, String action, Rec values) {
    if (table == 'activity_logs' || table == 'ai_usage' || table == 'version_history' || table == 'ai_messages') return;
    final title = (values['title'] ?? values['name'] ?? values['content'] ?? '').toString();
    final now = nowMs();
    raw.execute('INSERT INTO activity_logs (id, entity, entity_id, action, title, workspace_id, created_at, updated_at, deleted) VALUES (?,?,?,?,?,?,?,?,0)', [
      newId(),
      table,
      id,
      action,
      title.length > 120 ? title.substring(0, 120) : title,
      values['workspace_id'],
      now,
      now,
    ]);
  }

  // ---------------------------------------------------------------- versions
  void saveVersion(String entity, String entityId, String title, String body, String reason) {
    upsert('version_history', {'entity': entity, 'entity_id': entityId, 'title': title, 'body': body, 'reason': reason}, log: false);
  }

  // ---------------------------------------------------------------- search
  void indexRecord(String table, String id) {
    final fields = searchableTables[table];
    if (fields == null) return;
    raw.execute('DELETE FROM search_index WHERE entity = ? AND entity_id = ?', [table, id]);
    final row = get(table, id);
    if (row == null || row['deleted'] == 1) return;
    final title = (row['title'] ?? row['content'] ?? '').toString();
    final body = fields.where((f) => f != 'title').map((f) => (row[f] ?? '').toString()).join('\n');
    raw.execute('INSERT INTO search_index (entity, entity_id, workspace_id, title, body) VALUES (?,?,?,?,?)', [
      table,
      id,
      row['workspace_id'] ?? '',
      title,
      body,
    ]);
  }

  void rebuildSearchIndex() {
    raw.execute('DELETE FROM search_index');
    for (final t in searchableTables.keys) {
      for (final r in raw.select('SELECT id FROM $t WHERE deleted = 0')) {
        indexRecord(t, r['id'] as String);
      }
    }
  }

  /// Builds a safe FTS5 query: each word becomes a quoted prefix term.
  static String ftsQuery(String input, {bool any = false}) {
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(input.toLowerCase()).map((m) => m.group(0)!).where((w) => w.length > 1).toList();
    if (words.isEmpty) return '';
    return words.map((w) => '"$w"*').join(any ? ' OR ' : ' ');
  }

  List<SearchHit> search(String query, {String? entity, String? workspaceId, int limit = 50, bool any = false}) {
    final q = ftsQuery(query, any: any);
    if (q.isEmpty) return [];
    final where = <String>['search_index MATCH ?'];
    final args = <Object?>[q];
    if (entity != null) {
      where.add('entity = ?');
      args.add(entity);
    }
    if (workspaceId != null) {
      where.add('workspace_id = ?');
      args.add(workspaceId);
    }
    final rows = raw.select(
      "SELECT entity, entity_id, workspace_id, title, snippet(search_index, 4, '[', ']', '…', 18) AS snip, bm25(search_index) AS score FROM search_index WHERE ${where.join(' AND ')} ORDER BY score LIMIT $limit",
      args,
    );
    return rows
        .map(
          (r) => SearchHit(
            r['entity'] as String,
            r['entity_id'] as String,
            (r['workspace_id'] as String?) ?? '',
            r['title'] as String,
            r['snip'] as String,
            (r['score'] as num).toDouble(),
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------- dump / merge (sync + backup)
  /// Every row of every synced table, deleted ones included.
  Map<String, List<Rec>> dumpAll({Set<String>? onlyWorkspaces}) {
    final out = <String, List<Rec>>{};
    for (final t in syncedTables.keys) {
      out[t] = raw.select('SELECT * FROM $t').map((r) => Map<String, Object?>.from(r)).toList();
    }
    return out;
  }

  /// Merges rows from another device or a backup. Newer updated_at wins.
  /// When [lastSync] is given, rows changed on both sides since then are
  /// recorded as conflicts (the losing version is kept in sync_conflicts).
  MergeResult mergeAll(Map<String, List<Rec>> incoming, {int? lastSync, String peer = ''}) {
    final result = MergeResult();
    transaction(() {
      for (final t in syncedTables.keys) {
        final rows = incoming[t];
        if (rows == null) continue;
        final cols = columnsOf(t);
        for (final inc in rows) {
          final id = inc['id'];
          if (id is! String || id.isEmpty) continue;
          final incUpdated = (inc['updated_at'] as num?)?.toInt() ?? 0;
          final local = get(t, id);
          final data = {
            for (final c in cols)
              if (inc.containsKey(c)) c: inc[c],
          };
          if (local == null) {
            data.putIfAbsent('created_at', () => incUpdated);
            data['updated_at'] = incUpdated;
            final keys = data.keys.toList();
            raw.execute('INSERT INTO $t (${keys.join(',')}) VALUES (${List.filled(keys.length, '?').join(',')})', keys.map((k) => data[k]).toList());
            result.inserted++;
          } else {
            final localUpdated = local['updated_at'] as int;
            if (incUpdated == localUpdated) continue;
            final bothChanged = lastSync != null && incUpdated > lastSync && localUpdated > lastSync && t != 'sync_conflicts';
            final differs = cols.any((c) => c != 'updated_at' && data.containsKey(c) && '${data[c]}' != '${local[c]}');
            if (incUpdated > localUpdated) {
              if (bothChanged && differs) _recordConflict(t, local, keptIncoming: true, peer: peer, result: result);
              final keys = data.keys.where((k) => k != 'id').toList();
              raw.execute('UPDATE $t SET ${keys.map((k) => '$k = ?').join(',')} WHERE id = ?', [...keys.map((k) => data[k]), id]);
              result.updated++;
            } else if (bothChanged && differs) {
              _recordConflict(t, data, keptIncoming: false, peer: peer, result: result);
            }
          }
        }
      }
    });
    rebuildSearchIndex();
    return result;
  }

  void _recordConflict(String table, Rec discarded, {required bool keptIncoming, required String peer, required MergeResult result}) {
    final title = (discarded['title'] ?? discarded['name'] ?? discarded['content'] ?? '').toString();
    final now = nowMs();
    raw.execute(
      'INSERT INTO sync_conflicts (id, entity, entity_id, title, kept, discarded_json, peer, created_at, updated_at, deleted) VALUES (?,?,?,?,?,?,?,?,?,0)',
      [newId(), table, discarded['id'], title, keptIncoming ? 'perangkat lain' : 'perangkat ini', jsonEncode(discarded), peer, now, now],
    );
    result.conflicts++;
  }
}

class SearchHit {
  SearchHit(this.entity, this.id, this.workspaceId, this.title, this.snippet, this.score);
  final String entity, id, workspaceId, title, snippet;
  final double score;
}

class MergeResult {
  int inserted = 0, updated = 0, conflicts = 0;
  @override
  String toString() => '$inserted baru, $updated diperbarui, $conflicts bentrok';
}

// Small typed readers for row maps.
extension RecX on Rec {
  String s(String k) => (this[k] ?? '').toString();
  int i(String k) => (this[k] as num?)?.toInt() ?? 0;
  double d(String k) => (this[k] as num?)?.toDouble() ?? 0;
  bool b(String k) => i(k) == 1;
  DateTime? date(String k) {
    final v = this[k];
    return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
  }
}
