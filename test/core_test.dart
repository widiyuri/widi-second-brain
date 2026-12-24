import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:widi_second_brain/ai/ai_client.dart';
import 'package:widi_second_brain/ai/ai_service.dart';
import 'package:widi_second_brain/core/app_state.dart';
import 'package:widi_second_brain/core/backup.dart';
import 'package:widi_second_brain/core/crypto.dart';
import 'package:widi_second_brain/core/db.dart';
import 'package:widi_second_brain/core/metrics.dart';
import 'package:widi_second_brain/core/sync.dart';

void main() {
  group('database', () {
    late AppDb db;
    setUp(() => db = AppDb.open(':memory:'));
    tearDown(() => db.dispose());

    test('creates schema and version', () {
      expect(db.userVersion, schemaVersion);
      for (final t in syncedTables.keys) {
        expect(db.count(t), 0, reason: t);
      }
    });

    test('upsert, update, soft delete', () async {
      final id = db.upsert('notes', {'title': 'Strategi Uwais Legacy', 'body': 'Target pengusaha'});
      final first = db.get('notes', id)!;
      await Future<void>.delayed(const Duration(milliseconds: 3));
      db.upsert('notes', {'id': id, 'body': 'Target pengusaha dan tokoh'});
      final second = db.get('notes', id)!;
      expect(second.s('title'), 'Strategi Uwais Legacy');
      expect(second.s('body'), contains('tokoh'));
      expect(second.i('updated_at'), greaterThan(first.i('updated_at')));
      db.softDelete('notes', id);
      expect(db.list('notes'), isEmpty);
      expect(db.get('notes', id)!.i('deleted'), 1);
      expect(db.search('tokoh'), isEmpty);
      expect(db.count('activity_logs'), greaterThanOrEqualTo(3));
    });

    test('data survives closing and reopening', () {
      final path = '${Directory.systemTemp.createTempSync('wsb').path}/t.db';
      final a = AppDb.open(path);
      a.upsert('workspaces', {'name': 'Uwais Legacy'});
      a.dispose();
      final b = AppDb.open(path);
      expect(b.list('workspaces').single.s('name'), 'Uwais Legacy');
      b.dispose();
    });

    test('full-text search across entities, prefix and accents', () {
      db.upsert('notes', {'title': 'Jasa ghostwriter', 'body': 'Untuk biografi pengusaha Ponorogo'});
      db.upsert('ideas', {'title': 'Penerbitan biografi', 'problem': 'Pengusaha ingin warisan cerita'});
      db.upsert('tasks', {'title': 'Telepon klien'});
      final hits = db.search('biograf');
      expect(hits.map((h) => h.entity).toSet(), {'notes', 'ideas'});
      expect(db.search('pengusaha', entity: 'ideas').single.title, 'Penerbitan biografi');
      expect(db.search('"; DROP TABLE notes; --'), isA<List<SearchHit>>());
      expect(AppDb.ftsQuery('Café ide'), '"café"* "ide"*');
    });

    test('settings are local', () {
      db.setSetting('theme', 'light');
      db.setSetting('theme', 'dark');
      expect(db.getSetting('theme'), 'dark');
      expect(db.deviceId, db.deviceId);
    });

    test('merge: new rows inserted, newer wins, conflicts kept', () {
      final other = AppDb.open(':memory:');
      final id = db.upsert('notes', {'title': 'Asli', 'body': 'v1'});
      other.mergeAll(db.dumpAll());
      expect(other.get('notes', id)!.s('title'), 'Asli');
      final syncedAt = nowMs();
      // both change the same note after the last sync
      db.raw.execute('UPDATE notes SET body = ?, updated_at = ? WHERE id = ?', ['dari mac', syncedAt + 10, id]);
      other.raw.execute('UPDATE notes SET body = ?, updated_at = ? WHERE id = ?', ['dari hp', syncedAt + 20, id]);
      final r = db.mergeAll(other.dumpAll(), lastSync: syncedAt, peer: 'HP');
      expect(db.get('notes', id)!.s('body'), 'dari hp');
      expect(r.conflicts, 1);
      final c = db.list('sync_conflicts').single;
      expect(jsonDecode(c.s('discarded_json'))['body'], 'dari mac');
      // deletion travels
      other.softDelete('notes', id);
      db.mergeAll(other.dumpAll());
      expect(db.list('notes'), isEmpty);
      other.dispose();
    });
  });

  group('metrics', () {
    test('campaign metrics with 11% ad tax', () {
      final m = CampaignMetrics(
        spend: 1000000,
        taxPercent: 11,
        impressions: 100000,
        clicks: 2000,
        leads: 200,
        conversions: 40,
        revenue: 4440000,
        targetRoas: 3,
      );
      expect(m.tax, 110000);
      expect(m.totalCost, 1110000);
      expect(m.profit, 3330000);
      expect(m.ctr, closeTo(2, 1e-9));
      expect(m.cpc, 555);
      expect(m.cpl, 5550);
      expect(m.cac, 27750);
      expect(m.roas, closeTo(4, 1e-9));
      expect(m.roi, closeTo(300, 1e-9));
      expect(m.meetsTarget, isTrue);
      final empty = CampaignMetrics(spend: 0, taxPercent: 11, impressions: 0, clicks: 0, leads: 0, conversions: 0, revenue: 0);
      expect(empty.roas, isNull);
      expect(empty.ctr, isNull);
    });

    test('project progress modes', () {
      final tasks = [const TaskProgressInput(done: true, weight: 3), const TaskProgressInput(done: false, weight: 1)];
      expect(projectProgress(mode: 'auto', tasks: tasks, milestonesDone: [true, false]), 50);
      expect(projectProgress(mode: 'weighted', tasks: tasks, milestonesDone: []), 75);
      expect(projectProgress(mode: 'manual', tasks: tasks, milestonesDone: [], manual: 130), 100);
      expect(projectProgress(mode: 'auto', tasks: const [], milestonesDone: const []), 0);
    });

    test('idea score inverts risk, capital and competition', () {
      expect(ideaTotalScore({'potensi_pasar': 10, 'risiko': 10}), 5.5);
      expect(ideaTotalScore({}), 0);
    });

    test('income target progress', () {
      final p = IncomeProgress(target: 50000000, realized: 20000000, month: '2026-12', today: DateTime(2026, 12, 21));
      expect(p.percent, 40);
      expect(p.remaining, 30000000);
      expect(p.daysLeft, 11);
      expect(p.neededPerDay, closeTo(30000000 / 11, 1e-6));
      expect(p.onTrack, isFalse);
      final done = IncomeProgress(target: 50000000, realized: 52000000, month: '2026-11', today: DateTime(2026, 12, 1));
      expect(done.achieved, isTrue);
      expect(done.daysLeft, 0);
      expect(done.remaining, 0);
    });

    test('cost estimate', () {
      expect(
        estimateCostUsd(cacheHit: 1000000, cacheMiss: 1000000, output: 1000000, pricePerMHit: 0.006, pricePerMMiss: 0.3, pricePerMOut: 1.2),
        closeTo(1.506, 1e-9),
      );
    });
  });

  group('crypto and backup', () {
    test('encrypt/decrypt and wrong password', () async {
      final enc = await SecretBox2.encryptString('rahasia bisnis', 'pw123', iterations: 1000);
      expect(SecretBox2.looksEncrypted(enc), isTrue);
      expect(enc.contains('rahasia'), isFalse);
      expect(await SecretBox2.decryptString(enc, 'pw123'), 'rahasia bisnis');
      expect(() => SecretBox2.decryptString(enc, 'salah'), throwsA(anything));
    });

    test('pin hash', () async {
      final h = await SecretBox2.hashPin('2468');
      expect(await SecretBox2.verifyPin('2468', h), isTrue);
      expect(await SecretBox2.verifyPin('1357', h), isFalse);
    });

    test('backup round trip, encrypted, per workspace, invalid files', () async {
      final a = AppDb.open(':memory:');
      final ws = a.upsert('workspaces', {'name': 'Uwais Legacy'});
      final ws2 = a.upsert('workspaces', {'name': 'Personal'});
      final p = a.upsert('projects', {'title': 'Website', 'workspace_id': ws});
      a.upsert('tasks', {'title': 'Desain', 'project_id': p});
      a.upsert('notes', {'title': 'Catatan pribadi', 'workspace_id': ws2});
      final svc = BackupService(a);
      final text = await svc.create(password: 'kunci');
      expect(() => svc.validate(text), throwsA(isA<BackupNeedsPassword>()));
      await expectLater(svc.validate(text, password: 'x'), throwsA(isA<FormatException>()));
      final parsed = await svc.validate(text, password: 'kunci');
      final b = AppDb.open(':memory:');
      final r = BackupService(b).restore(parsed);
      expect(r.inserted, greaterThanOrEqualTo(5));
      expect(b.list('tasks').single.s('title'), 'Desain');
      expect(b.search('desain').length, 1);

      final part = await BackupService(a).validate(await svc.create(workspaceId: ws));
      final c = AppDb.open(':memory:');
      BackupService(c).restore(part);
      expect(c.list('workspaces').single.s('name'), 'Uwais Legacy');
      expect(c.list('notes'), isEmpty);
      expect(c.list('tasks').length, 1);

      await expectLater(svc.validate('{"halo":1}'), throwsA(isA<FormatException>()));
      await expectLater(svc.validate('bukan json'), throwsA(isA<FormatException>()));
      for (final d in [a, b, c]) {
        d.dispose();
      }
    });

    test('csv escaping', () {
      expect(
        toCsv(
          ['a', 'b'],
          [
            ['x,y', 'say "hi"'],
          ],
        ),
        'a,b\n"x,y","say ""hi"""',
      );
    });

    test('pdf export builds', () async {
      final bytes = await markdownToPdf('Rencana', '# Judul\n- poin “satu” — dua\n| a | b |\n|---|---|\n| 1 | 2 |\nTeks biasa 😀');
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });

  group('wifi sync', () {
    test('two devices sync over localhost with code, wrong code refused', () async {
      final mac = AppDb.open(':memory:');
      final phone = AppDb.open(':memory:');
      mac.upsert('notes', {'title': 'Dari Mac', 'body': 'ide di laptop'});
      final shared = mac.upsert('ideas', {'title': 'Ide bersama'});
      phone.upsert('notes', {'title': 'Dari HP', 'body': 'tulis di jalan'});
      SyncReport? serverReport;
      final server = SyncServer(mac, deviceName: 'Mac mini', onDone: (r) => serverReport = r);
      await server.start();
      final client = SyncClient(phone, deviceName: 'HP Widi');
      final offer = await client.hello('127.0.0.1', port: server.port);
      expect(offer.name, 'Mac mini');
      final wrong = server.code == '000000' ? '111111' : '000000';
      await expectLater(client.syncWith(offer, wrong), throwsA(isA<SyncCodeException>()));
      final report = await client.syncWith(offer, server.code);
      expect(report.peerName, 'Mac mini');
      expect(phone.list('notes').map((n) => n.s('title')).toSet(), {'Dari Mac', 'Dari HP'});
      expect(mac.list('notes').map((n) => n.s('title')).toSet(), {'Dari Mac', 'Dari HP'});
      expect(phone.get('ideas', shared)!.s('title'), 'Ide bersama');
      expect(serverReport, isNotNull);
      expect(phone.search('jalan').length, 1);
      expect(mac.search('jalan').length, 1);
      // second round: an edit on the phone reaches the Mac
      await Future<void>.delayed(const Duration(milliseconds: 5));
      phone.upsert('ideas', {'id': shared, 'title': 'Ide bersama v2'});
      await client.syncWith(offer, server.code);
      expect(mac.get('ideas', shared)!.s('title'), 'Ide bersama v2');
      await server.stop();
      mac.dispose();
      phone.dispose();
    });
  });

  group('ai helpers', () {
    test('json extraction tolerates fences and noise', () {
      expect(extractJsonObject('```json\n{"a": 1}\n```')!['a'], 1);
      expect(extractJsonObject('Berikut: {"judul": "x", "tag": []} semoga membantu')!['judul'], 'x');
      expect(extractJsonObject('tidak ada json'), isNull);
      expect(extractJsonObject('{rusak'), isNull);
    });

    test('score parsing ignores invalid values', () {
      final s = AiService.parseScores({
        'skor': {
          'potensi_pasar': {'nilai': 8},
          'risiko': {'nilai': '6'},
          'skalabilitas': {'nilai': 42},
          'asing': {'nilai': 5},
        },
      });
      expect(s, {'potensi_pasar': 8, 'risiko': 6});
    });

    test('citation collection', () {
      final src = collectSources([
        {
          'type': 'url_citation',
          'url_citation': {'url': 'https://a.id/x', 'title': 'A'},
        },
        {'url': 'https://a.id/x'},
        {
          'nested': [
            {'uri': 'https://b.id', 'title': 'B'},
          ],
        },
        {'url': 'ftp://no'},
      ]);
      expect(src.map((s) => s.url), ['https://a.id/x', 'https://b.id']);
    });

    test('context respects private notes and blocked workspaces', () {
      final db = AppDb.open(':memory:');
      final open = db.upsert('workspaces', {'name': 'Bisnis', 'profile': 'penerbitan'});
      final closed = db.upsert('workspaces', {'name': 'Rahasia', 'ai_allowed': 0});
      db.upsert('notes', {'title': 'Strategi harga buku', 'body': 'harga premium', 'workspace_id': open});
      db.upsert('notes', {'title': 'Harga rahasia', 'body': 'harga diskon', 'workspace_id': closed});
      db.upsert('notes', {'title': 'Harga pribadi', 'body': 'harga gaji', 'is_private': 1});
      db.upsert('ai_memories', {'content': 'Widi suka jawaban ringkas'});
      final svc = AiService(db, SecureStore());
      final ctx = svc.buildContext('harga');
      final labels = ctx.map((c) => c.label).join('|');
      expect(labels, contains('Strategi harga buku'));
      expect(labels, isNot(contains('rahasia')));
      expect(labels, isNot(contains('pribadi')));
      expect(labels, contains('Memori AI'));
      final scoped = svc.buildContext('harga', workspaceId: open);
      expect(scoped.first.label, 'Workspace: Bisnis');
      db.dispose();
    });
  });
}
