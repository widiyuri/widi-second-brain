import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'db.dart';

final dbProvider = Provider<AppDb>((ref) => throw UnimplementedError('dbProvider must be overridden'));

/// Bumped after every write so screens re-read from SQLite.
class Revision extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final revisionProvider = NotifierProvider<Revision, int>(Revision.new);

extension DbRef on WidgetRef {
  /// Reads the database and rebuilds the widget after any change.
  AppDb watchDb() {
    watch(revisionProvider);
    return read(dbProvider);
  }

  AppDb get db => read(dbProvider);
  void changed() => read(revisionProvider.notifier).bump();
}

/// Credentials live in the OS keychain (Android Keystore / macOS Keychain).
class SecureStore {
  SecureStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  final FlutterSecureStorage _s;

  static const deepseekKey = 'deepseek_api_key';
  static const geminiKey = 'gemini_api_key';
  static String keyFor(String provider) => provider == 'gemini' ? geminiKey : deepseekKey;
  static const pinHash = 'app_pin_hash';

  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _s.delete(key: key);
    } else {
      await _s.write(key: key, value: value);
    }
  }
}

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore());

/// Small typed view over app_settings.
class Prefs {
  Prefs(this.db);
  final AppDb db;

  String str(String k, String def) => db.getSetting(k) ?? def;
  int integer(String k, int def) => int.tryParse(db.getSetting(k) ?? '') ?? def;
  double dbl(String k, double def) => double.tryParse(db.getSetting(k) ?? '') ?? def;
  bool flag(String k, bool def) => (db.getSetting(k) ?? (def ? '1' : '0')) == '1';
  void set(String k, Object v) => db.setSetting(k, v is bool ? (v ? '1' : '0') : v.toString());

  ThemeMode get themeMode => switch (str('theme', 'dark')) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };
  String get userName => str('user_name', 'Widi');
  String get deviceName => str('device_name', '');

  // AI
  String get provider => str('ai_provider', 'deepseek');
  String get baseUrl =>
      str('ai_base_url_$provider', provider == 'gemini' ? 'https://generativelanguage.googleapis.com/v1beta/openai' : 'https://api.deepseek.com');
  String get model => str('ai_model_$provider', provider == 'gemini' ? 'gemini-3.8-flash' : 'deepseek-flash');
  bool get thinking => flag('ai_thinking', false);
  double get temperature => dbl('ai_temperature', 0.7);
  int get maxTokens => integer('ai_max_tokens', 4096);
  int get contextNotes => integer('ai_context_notes', 6);
  int get timeoutSec => integer('ai_timeout', 120);
  double get dailyBudgetUsd => dbl('ai_daily_budget', 1.0);
  bool get useMemory => flag('ai_use_memory', true);
  bool get previewContext => flag('ai_preview_context', true);
  // prices per 1M tokens (USD), editable because they change
  // DeepSeek defaults: deepseek-flash peak price (api-docs.deepseek.com, Dec 2026).
  // Gemini has no default: its price depends on the model, so the user fills it in.
  double get priceHit => dbl('price_hit_$provider', provider == 'gemini' ? 0 : 0.006);
  double get priceMiss => dbl('price_miss_$provider', provider == 'gemini' ? 0 : 0.3);
  double get priceOut => dbl('price_out_$provider', provider == 'gemini' ? 0 : 1.2);

  // security
  bool get lockEnabled => flag('lock_enabled', false);
  bool get biometric => flag('lock_biometric', true);
  int get autoLockMinutes => integer('lock_after_min', 3);

  // dashboard sections
  bool section(String name) => flag('dash_$name', true);
}

final prefsProvider = Provider<Prefs>((ref) {
  ref.watch(revisionProvider);
  return Prefs(ref.read(dbProvider));
});
