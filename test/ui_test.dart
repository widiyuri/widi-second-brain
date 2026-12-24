// UI smoke tests: every main screen opens, core flows save to the database,
// and screenshots are written to build/screens/ for visual review.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:widi_second_brain/app.dart';
import 'package:widi_second_brain/core/app_state.dart';
import 'package:widi_second_brain/core/db.dart';
import 'package:widi_second_brain/main.dart' show seedIfEmpty;
import 'package:widi_second_brain/ui/pages/ideas.dart';
import 'package:widi_second_brain/ui/pages/income.dart';
import 'package:widi_second_brain/ui/pages/marketing.dart';
import 'package:widi_second_brain/ui/pages/notes.dart';
import 'package:widi_second_brain/ui/pages/projects.dart';
import 'package:widi_second_brain/ui/pages/settings.dart';
import 'package:widi_second_brain/ui/shell.dart';

Future<void> _loadFonts() async {
  final dir = '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter'}/bin/cache/artifacts/material_fonts';
  if (!Directory(dir).existsSync()) return;
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']) {
    final file = File('$dir/$f');
    if (file.existsSync()) roboto.addFont(Future.value(file.readAsBytesSync().buffer.asByteData()));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(Future.value(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync().buffer.asByteData()));
  await icons.load();
}

AppDb _sampleDb() {
  final db = AppDb.open(':memory:');
  seedIfEmpty(db);
  final ws = db.upsert('workspaces', {'name': 'Uwais Legacy', 'icon': 'book', 'color': 0xFF7C3AED, 'profile': 'Penerbitan biografi premium untuk pengusaha'});
  db.upsert('workspaces', {'name': 'Ponorogo Berdaya', 'icon': 'groups', 'color': 0xFF10B981});
  db.upsert('ideas', {
    'title': 'Jasa ghostwriter biografi pengusaha',
    'description': 'Paket biografi premium 120 halaman',
    'workspace_id': ws,
    'priority': 'tinggi',
    'status': 'dikembangkan',
  });
  db.upsert('ideas', {'title': 'Kelas menulis memoar online', 'workspace_id': ws});
  final p = db.upsert('projects', {
    'title': 'Website uwaislegacy.com',
    'workspace_id': ws,
    'status': 'berjalan',
    'deadline': DateTime.now().add(const Duration(days: 9)).millisecondsSinceEpoch,
  });
  db.upsert('tasks', {'title': 'Tulis halaman layanan', 'project_id': p, 'status': 'done', 'done_at': nowMs()});
  db.upsert('tasks', {'title': 'Foto portofolio buku', 'project_id': p, 'due_date': DateTime.now().millisecondsSinceEpoch, 'priority': 'tinggi'});
  db.upsert('tasks', {'title': 'Pasang pixel Meta', 'project_id': p});
  db.upsert('milestones', {'project_id': p, 'title': 'Website live'});
  final s = db.upsert('marketing_strategies', {
    'title': 'Akuisisi klien pengusaha',
    'product': 'Biografi premium',
    'budget': 5000000,
    'target_revenue': 60000000,
    'workspace_id': ws,
  });
  db.upsert('campaigns', {
    'strategy_id': s,
    'name': 'Meta Ads Desember',
    'platform': 'Meta',
    'spend': 2000000,
    'impressions': 150000,
    'clicks': 3000,
    'leads': 120,
    'conversions': 4,
    'revenue': 48000000,
    'target_roas': 5,
  });
  final now = DateTime.now();
  final t = db.upsert('income_targets', {'month': monthKey(now), 'target': 50000000, 'title': 'Kebutuhan bulan ini'});
  db.upsert('income_entries', {'target_id': t, 'amount': 12000000, 'date': DateTime(now.year, now.month, 1).millisecondsSinceEpoch, 'source': 'Biografi'});
  db.upsert('income_entries', {'target_id': t, 'amount': 8500000, 'date': now.millisecondsSinceEpoch, 'source': 'Kelas menulis'});
  db.upsert('notes', {
    'title': 'Target pasar pengusaha',
    'body': '## Siapa\n- Pemilik usaha 45+\n- Ingin warisan cerita\n\nTerkait [[Strategi Uwais Legacy]]',
    'workspace_id': ws,
    'tags': 'pasar, legacy',
    'pinned': 1,
  });
  db.upsert('notes', {'title': 'Strategi Uwais Legacy', 'body': 'Fokus referral dan kemitraan.', 'workspace_id': ws});
  db.upsert('notes', {'title': 'Ide podcast bisnis Ponorogo', 'body': 'tangkapan cepat', 'kind': 'inbox'});
  return db;
}

/// Screenshots only when asked: WSB_SCREENSHOTS=1 flutter test --update-goldens
Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  if (Platform.environment['WSB_SCREENSHOTS'] != '1') return;
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('../build/screens/$name.png'));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    await _loadFonts();
  });

  Future<AppDb> boot(WidgetTester tester, {Size size = const Size(412, 915), bool dark = true}) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = _sampleDb();
    db.setSetting('theme', dark ? 'dark' : 'light');
    await tester.pumpWidget(ProviderScope(overrides: [dbProvider.overrideWithValue(db)], child: const WidiApp()));
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('phone: all tabs render, screenshots', (tester) async {
    await boot(tester);
    expect(find.textContaining('Widi'), findsWidgets);
    expect(find.text('Proyek aktif'), findsWidgets);
    await _shot(tester, 'phone-01-beranda');
    await tester.tap(find.text('Workspace').last);
    await _shot(tester, 'phone-02-workspace-ide');
    expect(find.text('Jasa ghostwriter biografi pengusaha'), findsOneWidget);
    await tester.tap(find.text('Catatan').last);
    await tester.pumpAndSettle();
    expect(find.text('Target pasar pengusaha'), findsOneWidget);
    await _shot(tester, 'phone-03-catatan');
    await tester.tap(find.text('AI').last);
    await _shot(tester, 'phone-04-ai');
    await tester.tap(find.text('Pengaturan').last);
    await _shot(tester, 'phone-05-pengaturan');
  });

  testWidgets('create menu, quick capture lands in inbox', (tester) async {
    final db = await boot(tester);
    await tester.tap(find.text('Buat'));
    await tester.pumpAndSettle();
    await _shot(tester, 'phone-06-menu-buat');
    await tester.tap(find.text('Quick Capture').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Buka kelas menulis di Madiun bulan depan');
    await tester.tap(find.text('Simpan ke Inbox'));
    await tester.pumpAndSettle();
    expect(db.count('notes', where: "kind = 'inbox'"), 2);
  });

  testWidgets('note editor autosaves, links and backlinks', (tester) async {
    final db = await boot(tester);
    final ctx = tester.element(find.byType(Shell));
    openPage(
      ctx,
      NoteEditor(
        id: db.list('notes', where: 'title = ?', args: ['Strategi Uwais Legacy']).first['id'] as String,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Backlink'), findsOneWidget);
    await _shot(tester, 'phone-07-catatan-editor');
    await tester.tap(find.byIcon(Icons.edit_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Fokus referral, kemitraan, dan seminar.');
    await tester.pump(const Duration(seconds: 2));
    expect(db.list('notes', where: 'title = ?', args: ['Strategi Uwais Legacy']).first.s('body'), contains('seminar'));
  });

  testWidgets('idea page tabs and save', (tester) async {
    final db = await boot(tester);
    openPage(tester.element(find.byType(Shell)), const IdeaPage());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Aplikasi kasir untuk penerbit');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(db.count('ideas', where: 'title = ?', args: ['Aplikasi kasir untuk penerbit']), 1);
    await tester.tap(find.text('Analisis AI'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada analisis'), findsOneWidget);
  });

  testWidgets('project page: progress, kanban, calendar, task toggle', (tester) async {
    final db = await boot(tester);
    final p = db.list('projects').first;
    openPage(tester.element(find.byType(Shell)), ProjectPage(id: p['id'] as String));
    await tester.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget); // 1 of 3 tasks + 0 of 1 milestone
    await _shot(tester, 'phone-08-proyek');
    await tester.tap(find.text('Kanban'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kalender'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tugas').first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(TaskTile).first, matching: find.byType(Checkbox)));
    await tester.pumpAndSettle();
    expect(db.count('tasks', where: "status = 'done'"), 2);
  });

  testWidgets('marketing campaign shows deterministic metrics', (tester) async {
    final db = await boot(tester);
    openPage(tester.element(find.byType(Shell)), StrategyPage(id: db.list('marketing_strategies').first['id'] as String));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kampanye'));
    await tester.pumpAndSettle();
    // spend 2.000.000 + 11% tax = 2.220.000; revenue 48.000.000
    expect(find.textContaining('2.220.000'), findsWidgets);
    expect(find.textContaining('Untung'), findsWidgets);
    await _shot(tester, 'phone-09-marketing');
  });

  testWidgets('income target page and new entry', (tester) async {
    final db = await boot(tester);
    openPage(tester.element(find.byType(Shell)), IncomeTargetPage(id: db.list('income_targets').first['id'] as String));
    await tester.pumpAndSettle();
    expect(find.textContaining('20.500.000'), findsWidgets);
    await _shot(tester, 'phone-10-target');
    await tester.tap(find.text('Pemasukan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Jumlah (Rp)'), '1500000');
    await tester.tap(find.text('Simpan').last);
    await tester.pumpAndSettle();
    expect(db.count('income_entries'), 3);
  });

  testWidgets('settings pages open', (tester) async {
    await boot(tester);
    final ctx = tester.element(find.byType(Shell));
    for (final page in const [AiSettingsPage(), MemoryPage(), BackupPage(), SecurityPage(), ReminderSettingsPage(), DashboardSettingsPage(), AboutPage()]) {
      openPage(ctx, page);
      await tester.pumpAndSettle();
      if (page is AiSettingsPage) await _shot(tester, 'phone-11-pengaturan-ai');
      Navigator.of(tester.element(find.byWidget(page))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('mac window layout with navigation rail, light theme', (tester) async {
    await boot(tester, size: const Size(1280, 800), dark: false);
    expect(find.byType(NavigationRail), findsOneWidget);
    await _shot(tester, 'mac-01-beranda-terang');
    await tester.tap(find.text('Workspace').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proyek').first);
    await _shot(tester, 'mac-02-proyek');
  });
}
