import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../ai/ai_client.dart';
import '../../core/app_state.dart';
import '../../core/backup.dart';
import '../../core/crypto.dart';
import '../../core/db.dart';
import '../../core/notifications.dart';
import '../../core/theme.dart';
import '../shell.dart';
import '../widgets.dart';
import 'dashboard.dart';
import 'sync_page.dart';

const appVersion = '1.0.0';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final db = ref.read(dbProvider);
    Widget tile(IconData i, String title, String sub, Widget page) => Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(i, color: Brand.violetSoft),
        title: Text(title),
        subtitle: Text(sub),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => openPage(context, page),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: PageBody(
        children: [
          Card(
            child: ListTile(
              leading: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('assets/brand/logo.png', width: 44, height: 44)),
              title: Text(prefs.userName, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Perangkat: ${prefs.deviceName.isEmpty ? defaultDeviceName() : prefs.deviceName}'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final n = await promptText(context, 'Nama panggilan', initial: prefs.userName);
                if (n != null && n.trim().isNotEmpty) {
                  prefs.set('user_name', n.trim());
                  ref.changed();
                }
                if (!context.mounted) return;
                final d = await promptText(
                  context,
                  'Nama perangkat ini (tampil saat sinkron)',
                  initial: prefs.deviceName.isEmpty ? defaultDeviceName() : prefs.deviceName,
                );
                if (d != null && d.trim().isNotEmpty) {
                  prefs.set('device_name', d.trim());
                  ref.changed();
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.palette_outlined, color: Brand.violetSoft),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Tema')),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_outlined)),
                      ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_outlined)),
                      ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_outlined)),
                    ],
                    selected: {prefs.str('theme', 'dark')},
                    onSelectionChanged: (s) {
                      prefs.set('theme', s.first);
                      ref.changed();
                    },
                  ),
                ],
              ),
            ),
          ),
          tile(Icons.auto_awesome, 'AI', '${prefs.provider == 'gemini' ? 'Google Gemini' : 'DeepSeek'} • ${prefs.model}', const AiSettingsPage()),
          tile(Icons.psychology_outlined, 'Memori AI', '${db.count('ai_memories')} memori', const MemoryPage()),
          tile(Icons.wifi_rounded, 'Sinkron Wi-Fi', 'HP dan Mac di jaringan yang sama', const SyncPage()),
          tile(Icons.backup_outlined, 'Backup, restore, ekspor', 'File terenkripsi dengan password', const BackupPage()),
          tile(Icons.lock_outline_rounded, 'Keamanan', prefs.lockEnabled ? 'Kunci PIN aktif' : 'Kunci belum aktif', const SecurityPage()),
          tile(Icons.notifications_outlined, 'Pengingat', prefs.flag('reminders_on', true) ? 'Aktif' : 'Mati', const ReminderSettingsPage()),
          tile(Icons.dashboard_customize_outlined, 'Atur beranda', 'Pilih bagian yang tampil', const DashboardSettingsPage()),
          tile(Icons.info_outline_rounded, 'Tentang & privasi', 'Versi $appVersion', const AboutPage()),
        ],
      ),
    );
  }
}

String defaultDeviceName() => Platform.isMacOS ? 'Mac' : (Platform.isAndroid ? 'HP Android' : Platform.operatingSystem);

// ------------------------------------------------------------------ AI settings
class AiSettingsPage extends ConsumerStatefulWidget {
  const AiSettingsPage({super.key});
  @override
  ConsumerState<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends ConsumerState<AiSettingsPage> {
  final key = TextEditingController();
  bool showKey = false;
  bool hasKey = false;
  List<String> models = [];
  String? status;
  bool testing = false;

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  Future<void> _loadKey() async {
    final p = ref.read(prefsProvider).provider;
    final k = await ref.read(secureStoreProvider).read(SecureStore.keyFor(p));
    if (!mounted) return;
    setState(() {
      key.text = k ?? '';
      hasKey = (k ?? '').isNotEmpty;
      models = [];
      status = null;
    });
  }

  Future<void> _saveKey() async {
    final p = ref.read(prefsProvider).provider;
    await ref.read(secureStoreProvider).write(SecureStore.keyFor(p), key.text.trim());
    setState(() => hasKey = key.text.trim().isNotEmpty);
    if (mounted) toast(context, 'API key disimpan di penyimpanan aman perangkat');
  }

  Future<void> _test() async {
    await _saveKey();
    setState(() {
      testing = true;
      status = null;
    });
    final prefs = ref.read(prefsProvider);
    final client = AiClient(
      AiConfig(provider: prefs.provider, apiKey: key.text.trim(), baseUrl: prefs.baseUrl, model: prefs.model, timeoutSec: prefs.timeoutSec),
    );
    try {
      final m = await client.listModels();
      String note = '';
      if (m.isNotEmpty && !m.contains(prefs.model)) {
        final pick = m.firstWhere((x) => x.contains('flash'), orElse: () => m.first);
        prefs.set('ai_model_${prefs.provider}', pick);
        note = '\nModel ${prefs.model} tidak tersedia untuk key ini, diganti ke $pick.';
        ref.changed();
      }
      setState(() {
        models = m;
        status = 'Terhubung. ${m.length} model tersedia.$note';
      });
    } catch (e) {
      setState(() => status = e.toString());
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsProvider);
    final db = ref.read(dbProvider);
    final t = Theme.of(context);
    final today = DateTime.now();
    final dayStart = DateTime(today.year, today.month, today.day).millisecondsSinceEpoch;
    final monthStart = DateTime(today.year, today.month).millisecondsSinceEpoch;
    Map<String, Object?> sum(int since) => db.raw.select(
      'SELECT COALESCE(SUM(tokens_cache_hit+tokens_cache_miss),0) AS i, COALESCE(SUM(tokens_out),0) AS o, COALESCE(SUM(cost_usd),0) AS c, COUNT(*) AS n FROM ai_usage WHERE deleted = 0 AND created_at >= ?',
      [since],
    ).first;
    final d = sum(dayStart), m = sum(monthStart);
    final byModel = db.raw.select(
      'SELECT model, COUNT(*) AS n, SUM(cost_usd) AS c FROM ai_usage WHERE deleted = 0 AND created_at >= ? GROUP BY model ORDER BY c DESC',
      [monthStart],
    );
    Widget numField(String k, String label, String value, {String? hint}) => TextFormField(
      initialValue: value,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, hintText: hint),
      onChanged: (v) {
        final n = double.tryParse(v.replaceAll(',', '.'));
        if (n != null) prefs.set(k, n);
      },
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan AI')),
      body: PageBody(
        children: [
          Card(
            color: Brand.violet.withValues(alpha: 0.1),
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Isi yang kamu minta dianalisis, beserta konteks yang kamu setujui, dikirim ke penyedia AI (DeepSeek atau Google). Catatan privat dan workspace yang dikunci tidak pernah dikirim. API key hanya disimpan di perangkat ini dan tidak ikut sinkron atau backup.',
              ),
            ),
          ),
          const SectionTitle('Penyedia AI'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'deepseek', label: Text('DeepSeek')),
              ButtonSegment(value: 'gemini', label: Text('Google Gemini')),
            ],
            selected: {prefs.provider},
            onSelectionChanged: (s) async {
              prefs.set('ai_provider', s.first);
              ref.changed();
              await _loadKey();
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: key,
            obscureText: !showKey,
            decoration: InputDecoration(
              labelText: 'API key ${prefs.provider == 'gemini' ? 'Gemini' : 'DeepSeek'}',
              hintText: prefs.provider == 'gemini' ? 'Dari aistudio.google.com' : 'Dari platform.deepseek.com',
              suffixIcon: IconButton(icon: Icon(showKey ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => showKey = !showKey)),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: testing ? null : _test,
                icon: testing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.wifi_tethering_rounded),
                label: const Text('Simpan & tes koneksi'),
              ),
              if (hasKey)
                OutlinedButton.icon(
                  onPressed: () async {
                    key.clear();
                    await _saveKey();
                  },
                  icon: const Icon(Icons.key_off_outlined),
                  label: const Text('Hapus key'),
                ),
            ],
          ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(status!, style: TextStyle(color: status!.startsWith('Terhubung') ? Brand.emerald : Brand.rose)),
            ),
          const SectionTitle('Model'),
          if (models.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: models.contains(prefs.model) ? prefs.model : null,
              decoration: const InputDecoration(labelText: 'Model'),
              items: [for (final m in models) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) {
                prefs.set('ai_model_${prefs.provider}', v!);
                ref.changed();
              },
            )
          else
            TextFormField(
              key: ValueKey('model${prefs.provider}'),
              initialValue: prefs.model,
              decoration: const InputDecoration(labelText: 'Model', helperText: 'Tekan "tes koneksi" untuk memilih dari daftar model key-mu'),
              onChanged: (v) => prefs.set('ai_model_${prefs.provider}', v.trim()),
            ),
          const FormGap(),
          TextFormField(
            key: ValueKey('base${prefs.provider}'),
            initialValue: prefs.baseUrl,
            decoration: const InputDecoration(labelText: 'Base URL'),
            onChanged: (v) => prefs.set('ai_base_url_${prefs.provider}', v.trim()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode berpikir (thinking)'),
            subtitle: Text(prefs.provider == 'gemini' ? 'Gemini 3 selalu berpikir; mati = berpikir singkat' : 'Lebih teliti, tapi lebih lama dan lebih mahal'),
            value: prefs.thinking,
            onChanged: (v) {
              prefs.set('ai_thinking', v);
              ref.changed();
            },
          ),
          Text('Temperature ${prefs.temperature.toStringAsFixed(1)} (tidak berlaku saat mode berpikir)', style: t.textTheme.bodySmall),
          Slider(
            value: prefs.temperature,
            max: 2,
            divisions: 20,
            onChanged: (v) {
              prefs.set('ai_temperature', v);
              ref.changed();
            },
          ),
          Row(
            children: [
              Expanded(child: numField('ai_max_tokens', 'Maks token jawaban', '${prefs.maxTokens}')),
              const SizedBox(width: 10),
              Expanded(child: numField('ai_timeout', 'Batas waktu (detik)', '${prefs.timeoutSec}')),
            ],
          ),
          const FormGap(),
          Row(
            children: [
              Expanded(child: numField('ai_context_notes', 'Jumlah konteks maksimal', '${prefs.contextNotes}')),
              const SizedBox(width: 10),
              Expanded(child: numField('ai_daily_budget', 'Batas biaya harian (USD, 0 = tanpa batas)', '${prefs.dailyBudgetUsd}')),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tampilkan data yang akan dikirim sebelum AI dipanggil'),
            value: prefs.previewContext,
            onChanged: (v) {
              prefs.set('ai_preview_context', v);
              ref.changed();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pakai memori AI'),
            value: prefs.useMemory,
            onChanged: (v) {
              prefs.set('ai_use_memory', v);
              ref.changed();
            },
          ),
          const SectionTitle('Harga per 1 juta token (USD)'),
          Text(
            prefs.provider == 'gemini'
                ? 'Harga Gemini berbeda per model. Isi dari halaman harga Google supaya estimasi biaya akurat.'
                : 'Bawaan: harga deepseek-flash jam sibuk dari dokumentasi DeepSeek (Des 2026). Ubah bila harga berubah.',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: numField('price_hit_${prefs.provider}', 'Input (cache hit)', '${prefs.priceHit}')),
              const SizedBox(width: 8),
              Expanded(child: numField('price_miss_${prefs.provider}', 'Input', '${prefs.priceMiss}')),
              const SizedBox(width: 8),
              Expanded(child: numField('price_out_${prefs.provider}', 'Output', '${prefs.priceOut}')),
            ],
          ),
          const SectionTitle('Pemakaian'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hari ini: ${d['n']} panggilan • ${number(d['i'] as num)} token masuk • ${number(d['o'] as num)} keluar • ±\$${(d['c'] as num).toStringAsFixed(4)}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Bulan ini: ${m['n']} panggilan • ${number(m['i'] as num)} masuk • ${number(m['o'] as num)} keluar • ±\$${(m['c'] as num).toStringAsFixed(3)}',
                  ),
                  for (final r in byModel)
                    Text('  • ${r['model']}: ${r['n']}x, ±\$${((r['c'] as num?) ?? 0).toStringAsFixed(3)}', style: t.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  Text('Estimasi dari harga di atas; tagihan sebenarnya ada di dashboard penyedia.', style: t.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ memories
class MemoryPage extends ConsumerWidget {
  const MemoryPage({super.key, this.workspaceId});
  final String? workspaceId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watchDb();
    final list = db.list(
      'ai_memories',
      where: workspaceId == null ? null : 'workspace_id = ?',
      args: workspaceId == null ? const [] : [workspaceId],
      orderBy: 'enabled DESC, updated_at DESC',
    );
    Future<void> edit([Rec? m]) async {
      final data = m == null ? <String, Object?>{'workspace_id': workspaceId, 'kind': 'umum', 'enabled': 1} : Map<String, Object?>.from(m);
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => StatefulBuilder(
          builder: (c, set) => Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(c).bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(m == null ? 'Memori baru' : 'Edit memori', style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in const ['umum', 'profil', 'preferensi', 'perusahaan', 'tujuan', 'keputusan', 'pelajaran sukses', 'pelajaran gagal'])
                      ChoiceChip(label: Text(k), selected: data['kind'] == k, onSelected: (_) => set(() => data['kind'] = k)),
                  ],
                ),
                const FormGap(),
                BoundField(data: data, field: 'content', label: 'Isi memori', lines: 3, hint: 'misal: Fokus 2027 adalah Uwais Legacy untuk klien pengusaha'),
                const FormGap(),
                WorkspacePicker(value: data['workspace_id'] as String?, onChanged: (v) => data['workspace_id'] = v, label: 'Berlaku untuk workspace'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    if ('${data['content'] ?? ''}'.trim().isEmpty) return;
                    db.upsert('ai_memories', data);
                    ref.changed();
                    Navigator.pop(c);
                  },
                  child: const Text('Simpan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Memori AI')),
      floatingActionButton: FloatingActionButton.extended(heroTag: 'mem', onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('Memori')),
      body: PageBody(
        children: [
          Text(
            'Memori adalah fakta yang selalu diingat AI: profil, tujuan, keputusan penting, pelajaran. Memori yang dimatikan tidak dikirim.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          if (list.isEmpty) const EmptyState(icon: Icons.psychology_outlined, title: 'Belum ada memori'),
          for (final m in list)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => edit(m),
                leading: Switch(
                  value: m.b('enabled'),
                  onChanged: (v) {
                    db.upsert('ai_memories', {'id': m['id'], 'enabled': v ? 1 : 0});
                    ref.changed();
                  },
                ),
                title: Text(m.s('content'), maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: Text(m.s('kind')),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    db.softDelete('ai_memories', m['id'] as String);
                    ref.changed();
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ security
class SecurityPage extends ConsumerStatefulWidget {
  const SecurityPage({super.key});
  @override
  ConsumerState<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends ConsumerState<SecurityPage> {
  bool bioAvailable = false;
  @override
  void initState() {
    super.initState();
    LocalAuthentication()
        .isDeviceSupported()
        .then((v) {
          if (mounted) setState(() => bioAvailable = v);
        })
        .catchError((_) {});
  }

  Future<void> _setPin() async {
    final a = await promptText(context, 'PIN baru (4-8 angka)', obscure: true);
    if (a == null || !mounted) return;
    if (!RegExp(r'^\d{4,8}$').hasMatch(a)) {
      toast(context, 'PIN harus 4 sampai 8 angka');
      return;
    }
    final b = await promptText(context, 'Ulangi PIN', obscure: true);
    if (b != a) {
      if (mounted) toast(context, 'PIN tidak sama');
      return;
    }
    await ref.read(secureStoreProvider).write(SecureStore.pinHash, await SecretBox2.hashPin(a));
    ref.read(prefsProvider).set('lock_enabled', true);
    ref.changed();
    if (mounted) toast(context, 'Kunci PIN aktif');
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Keamanan')),
      body: PageBody(
        children: [
          SwitchListTile(
            title: const Text('Kunci aplikasi dengan PIN'),
            subtitle: const Text('Diminta saat membuka aplikasi'),
            value: prefs.lockEnabled,
            onChanged: (v) async {
              if (v) {
                await _setPin();
              } else {
                await ref.read(secureStoreProvider).write(SecureStore.pinHash, null);
                prefs.set('lock_enabled', false);
                ref.changed();
              }
            },
          ),
          if (prefs.lockEnabled) ...[
            ListTile(leading: const Icon(Icons.password_rounded), title: const Text('Ganti PIN'), onTap: _setPin),
            SwitchListTile(
              title: const Text('Buka dengan sidik jari / Touch ID'),
              subtitle: Text(bioAvailable ? 'Tersedia di perangkat ini' : 'Tidak tersedia di perangkat ini, PIN tetap bisa dipakai'),
              value: prefs.biometric,
              onChanged: bioAvailable
                  ? (v) {
                      prefs.set('lock_biometric', v);
                      ref.changed();
                    }
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Kunci otomatis setelah di latar belakang'),
              trailing: DropdownButton<int>(
                value: prefs.autoLockMinutes,
                items: [
                  for (final m in const [0, 1, 3, 5, 15, 30]) DropdownMenuItem(value: m, child: Text(m == 0 ? 'Langsung' : '$m menit')),
                ],
                onChanged: (v) {
                  prefs.set('lock_after_min', v!);
                  ref.changed();
                },
              ),
            ),
          ],
          const Divider(height: 32),
          const ListTile(
            leading: Icon(Icons.shield_outlined),
            title: Text('Penyimpanan'),
            subtitle: Text(
              'Data tersimpan di folder aplikasi yang hanya bisa dibaca aplikasi ini. API key dan hash PIN disimpan di Keystore Android / Keychain Mac. Backup bisa dienkripsi dengan password. Tidak ada analytics pihak ketiga.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever_outlined, color: Brand.rose),
            title: const Text('Hapus semua data di perangkat ini', style: TextStyle(color: Brand.rose)),
            subtitle: const Text('Tidak bisa dibatalkan. Buat backup dulu. Data di perangkat lain tidak ikut terhapus dan bisa kembali saat sinkron.'),
            onTap: () async {
              final typed = await promptText(context, 'Ketik HAPUS untuk menghapus semua data');
              if (typed != 'HAPUS' || !context.mounted) return;
              final db = ref.read(dbProvider);
              db.transaction(() {
                for (final t in syncedTables.keys) {
                  db.raw.execute('DELETE FROM $t');
                }
                db.raw.execute('DELETE FROM search_index');
              });
              await ref.read(secureStoreProvider).write(SecureStore.deepseekKey, null);
              await ref.read(secureStoreProvider).write(SecureStore.geminiKey, null);
              ref.changed();
              if (context.mounted) toast(context, 'Semua data dihapus');
            },
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ reminders
class ReminderSettingsPage extends ConsumerWidget {
  const ReminderSettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(prefsProvider);
    void set(String k, Object v) {
      p.set(k, v);
      ref.changed();
      Reminders.instance.rescheduleAll(ref.read(dbProvider)).ignore();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pengingat')),
      body: PageBody(
        children: [
          Text(
            'Pengingat dijadwalkan di perangkat ini tanpa server. Android bisa menunda sedikit demi hemat baterai.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () async {
              final ok = await Reminders.instance.requestPermission();
              final n = await Reminders.instance.rescheduleAll(ref.read(dbProvider));
              if (context.mounted) toast(context, ok ? '$n pengingat dijadwalkan' : 'Izin notifikasi belum diberikan');
            },
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Izinkan notifikasi & jadwalkan ulang'),
          ),
          SwitchListTile(title: const Text('Pengingat aktif'), value: p.flag('reminders_on', true), onChanged: (v) => set('reminders_on', v)),
          SwitchListTile(
            title: const Text('Tenggat tugas & deadline proyek'),
            subtitle: const Text('Pagi di hari tenggat, dan 3 hari sebelum deadline proyek'),
            value: p.flag('reminders_on', true),
            onChanged: null,
          ),
          SwitchListTile(title: const Text('Rencana harian (07.30)'), value: p.flag('daily_plan', true), onChanged: (v) => set('daily_plan', v)),
          SwitchListTile(title: const Text('Weekly review (Minggu 19.00)'), value: p.flag('weekly_review', true), onChanged: (v) => set('weekly_review', v)),
          SwitchListTile(title: const Text('Ide yang belum disentuh 2 minggu'), value: p.flag('stale_ideas', true), onChanged: (v) => set('stale_ideas', v)),
          ListTile(
            title: const Text('Jam pengingat tenggat'),
            trailing: DropdownButton<int>(
              value: p.integer('reminder_hour', 8),
              items: [for (var h = 5; h <= 21; h++) DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}.00'))],
              onChanged: (v) => set('reminder_hour', v!),
            ),
          ),
        ],
      ),
    );
  }
}

class DashboardSettingsPage extends ConsumerWidget {
  const DashboardSettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(prefsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Atur beranda')),
      body: PageBody(
        children: [
          for (final s in dashboardSections.entries)
            SwitchListTile(
              title: Text(s.value),
              value: p.section(s.key),
              onChanged: (v) {
                p.set('dash_${s.key}', v);
                ref.changed();
              },
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ backup
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});
  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  String? ws;
  bool busy = false;

  String _stamp() {
    final n = DateTime.now();
    return '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}-${n.hour.toString().padLeft(2, '0')}${n.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _backup() async {
    final pw = await promptText(context, 'Password backup (kosongkan jika tanpa enkripsi)', obscure: true);
    if (pw == null || !mounted) return;
    if (pw.isNotEmpty) {
      final again = await promptText(context, 'Ulangi password', obscure: true);
      if (again != pw) {
        if (mounted) toast(context, 'Password tidak sama');
        return;
      }
    }
    setState(() => busy = true);
    try {
      final text = await BackupService(ref.read(dbProvider)).create(password: pw.isEmpty ? null : pw, workspaceId: ws);
      if (!mounted) return;
      await saveBytes(context, 'widi-second-brain-${ws == null ? 'semua' : 'workspace'}-${_stamp()}.wsb', Uint8List.fromList(utf8.encode(text)));
      ref.read(prefsProvider).set('last_backup', nowMs());
      ref.changed();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restore() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Pilih file backup (.wsb)');
    if (files.isEmpty || !mounted) return;
    final text = utf8.decode(await files.first.xFile.readAsBytes(), allowMalformed: true);
    final svc = BackupService(ref.read(dbProvider));
    Map<String, dynamic> parsed;
    try {
      String? pw;
      if (SecretBox2.looksEncrypted(text)) {
        if (!mounted) return;
        pw = await promptText(context, 'Password backup', obscure: true);
        if (pw == null) return;
      }
      parsed = await svc.validate(text, password: pw);
    } catch (e) {
      if (mounted) toast(context, e.toString().replaceFirst('FormatException: ', ''));
      return;
    }
    if (!mounted) return;
    final counts = (parsed['counts'] as Map?) ?? const {};
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Backup valid'),
        content: Text(
          'Dibuat ${parsed['created_at']}\n'
          'Isi: ${counts['notes'] ?? 0} catatan, ${counts['ideas'] ?? 0} ide, ${counts['projects'] ?? 0} proyek, ${counts['tasks'] ?? 0} tugas.\n\n'
          'Gabungkan: data yang lebih baru dipertahankan.\nGanti semua: data di perangkat ini dihapus lalu diisi dari backup.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(c, 'replace'),
            child: const Text('Ganti semua', style: TextStyle(color: Brand.rose)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, 'merge'), child: const Text('Gabungkan')),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    if (mode == 'replace' && !await confirm(context, 'Yakin ganti semua?', 'Semua data di perangkat ini akan diganti isi backup.', ok: 'Ganti', danger: true)) {
      return;
    }
    final r = svc.restore(parsed, replace: mode == 'replace');
    ref.changed();
    Reminders.instance.rescheduleAll(ref.read(dbProvider)).ignore();
    if (mounted) toast(context, 'Restore selesai: $r');
  }

  Future<void> _exportJson() async {
    final text = await BackupService(ref.read(dbProvider)).create(workspaceId: ws);
    if (mounted) await saveBytes(context, 'widi-second-brain-${_stamp()}.json', Uint8List.fromList(utf8.encode(text)), mime: 'application/json');
  }

  Future<void> _exportCsv(String table) async {
    final db = ref.read(dbProvider);
    final rows = db.list(table, where: ws == null ? null : 'workspace_id = ?', args: ws == null ? const [] : [ws], orderBy: 'created_at');
    final cols = db.columnsOf(table).where((c) => c != 'deleted').toList();
    final csv = toCsv(cols, [
      for (final r in rows) [for (final c in cols) c.endsWith('_at') || c.endsWith('date') || c == 'deadline' ? fmtDate(r.date(c)) : r[c]],
    ]);
    if (mounted) await saveBytes(context, '$table-${_stamp()}.csv', Uint8List.fromList(utf8.encode(csv)), mime: 'text/csv');
  }

  Future<void> _exportMarkdown() async {
    final db = ref.read(dbProvider);
    final notes = db.list('notes', where: ws == null ? null : 'workspace_id = ?', args: ws == null ? const [] : [ws], orderBy: 'created_at');
    final md = notes.map((n) => '# ${n.s('title')}\n\n_${dateLabel(n.date('updated_at'))} • ${n.s('tags')}_\n\n${n.s('body')}').join('\n\n---\n\n');
    if (mounted) await saveBytes(context, 'catatan-${_stamp()}.md', Uint8List.fromList(utf8.encode(md)), mime: 'text/markdown');
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsProvider);
    final last = prefs.integer('last_backup', 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & ekspor')),
      body: PageBody(
        children: [
          Text(
            last == 0 ? 'Belum pernah backup dari perangkat ini.' : 'Backup terakhir: ${timeAgo(DateTime.fromMillisecondsSinceEpoch(last))}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          WorkspacePicker(value: ws, onChanged: (v) => setState(() => ws = v), label: 'Cakupan (kosong = semua data)'),
          const SectionTitle('Backup'),
          FilledButton.icon(
            onPressed: busy ? null : _backup,
            icon: const Icon(Icons.backup_rounded),
            label: Text(ws == null ? 'Backup semua data' : 'Backup workspace ini'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _restore, icon: const Icon(Icons.restore_rounded), label: const Text('Restore dari file backup')),
          const SizedBox(height: 6),
          Text('File .wsb terenkripsi AES-256 jika diberi password. Lupa password = backup tidak bisa dibuka.', style: Theme.of(context).textTheme.bodySmall),
          const SectionTitle('Ekspor'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(onPressed: _exportJson, icon: const Icon(Icons.data_object_rounded), label: const Text('JSON')),
              OutlinedButton.icon(onPressed: _exportMarkdown, icon: const Icon(Icons.description_outlined), label: const Text('Catatan (Markdown)')),
              OutlinedButton.icon(onPressed: () => _exportCsv('tasks'), icon: const Icon(Icons.table_view_outlined), label: const Text('Tugas (CSV)')),
              OutlinedButton.icon(onPressed: () => _exportCsv('ideas'), icon: const Icon(Icons.table_view_outlined), label: const Text('Ide (CSV)')),
              OutlinedButton.icon(onPressed: () => _exportCsv('projects'), icon: const Icon(Icons.table_view_outlined), label: const Text('Proyek (CSV)')),
              OutlinedButton.icon(
                onPressed: () => _exportCsv('income_entries'),
                icon: const Icon(Icons.table_view_outlined),
                label: const Text('Pemasukan (CSV)'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Laporan PDF (proyek, analisis ide, marketing plan, target) ada di menu masing-masing halaman.', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Tentang')),
      body: PageBody(
        children: [
          Center(
            child: ClipRRect(borderRadius: BorderRadius.circular(26), child: Image.asset('assets/brand/logo.png', width: 110, height: 110)),
          ),
          const SizedBox(height: 12),
          Center(child: Text('Widi Second Brain', style: t.textTheme.headlineSmall)),
          Center(
            child: Text('Think. Connect. Plan. Execute.', style: t.textTheme.bodyMedium?.copyWith(color: Brand.emerald)),
          ),
          Center(child: Text('Versi $appVersion', style: t.textTheme.bodySmall)),
          const SizedBox(height: 20),
          const Text(
            'Privasi\n'
            '• Semua data disimpan di perangkat. Tidak ada server, akun online, atau analytics.\n'
            '• AI hanya dipanggil saat kamu menekan tombol AI. Isi yang dianalisis dan konteks yang kamu setujui dikirim ke DeepSeek atau Google sesuai pilihanmu.\n'
            '• Catatan privat dan workspace yang dikunci tidak pernah dikirim ke AI.\n'
            '• Sinkron Wi-Fi langsung antar perangkatmu, terenkripsi dengan kode 6 angka.\n'
            '• Riset internet memakai pencarian bawaan penyedia AI. Sumber yang dilaporkan ditampilkan apa adanya.',
          ),
        ],
      ),
    );
  }
}
