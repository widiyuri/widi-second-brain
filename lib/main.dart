import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/app_state.dart';
import 'core/db.dart';
import 'core/notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID');
  final dir = await getApplicationSupportDirectory();
  await Directory(dir.path).create(recursive: true);
  final db = AppDb.open(p.join(dir.path, 'widi_second_brain.db'));
  seedIfEmpty(db);
  Reminders.instance.rescheduleAll(db).ignore();
  runApp(ProviderScope(overrides: [dbProvider.overrideWithValue(db)], child: const WidiApp()));
}

/// First run: one Personal workspace so the app is usable immediately.
void seedIfEmpty(AppDb db) {
  if (db.getSetting('seeded') != null) return;
  if (db.count('workspaces') == 0) {
    db.upsert('workspaces', {'name': 'Personal', 'description': 'Catatan dan target pribadi', 'icon': 'person', 'color': 0xFF6366F1, 'sort': 0}, log: false);
  }
  db.setSetting('seeded', '1');
}
