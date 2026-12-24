import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/db.dart';
import '../../core/notifications.dart';
import '../../core/sync.dart';
import '../../core/theme.dart';
import '../widgets.dart';
import 'settings.dart';

class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key});
  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  String mode = 'kirim';
  SyncServer? server;
  List<String> ips = [];
  String? serverMsg;
  final offers = <String, SyncOffer>{};
  StreamSubscription<SyncOffer>? discovery;
  String? discoveryError;
  final host = TextEditingController();
  final code = TextEditingController();
  bool busy = false;
  String? result;

  String get _deviceName {
    final n = ref.read(prefsProvider).deviceName;
    return n.isEmpty ? defaultDeviceName() : n;
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    discovery?.cancel();
    server?.stop();
    host.dispose();
    code.dispose();
    super.dispose();
  }

  void _listen() {
    discovery?.cancel();
    discovery = SyncClient.discover().listen(
      (o) => setState(() => offers[o.deviceId] = o),
      onError: (Object e) => setState(() => discoveryError = 'Pencarian otomatis tidak jalan di jaringan ini. Ketik alamat secara manual.'),
    );
  }

  Future<void> _startServer() async {
    await discovery?.cancel();
    discovery = null;
    final db = ref.read(dbProvider);
    final s = SyncServer(
      db,
      deviceName: _deviceName,
      onDone: (r) {
        if (!mounted) return;
        ref.changed();
        Reminders.instance.rescheduleAll(db).ignore();
        setState(() => serverMsg = 'Sinkron dengan ${r.peerName} selesai: ${r.merge}.');
      },
      onError: (m) {
        if (mounted) setState(() => serverMsg = m);
      },
    );
    try {
      await s.start();
    } catch (e) {
      setState(() => serverMsg = 'Tidak bisa membuka koneksi: $e');
      return;
    }
    final list = await localIPv4();
    setState(() {
      server = s;
      ips = list;
      serverMsg = null;
    });
  }

  Future<void> _stopServer() async {
    await server?.stop();
    setState(() => server = null);
  }

  Future<void> _sync(SyncOffer? offer) async {
    if (code.text.trim().length != 6) {
      toast(context, 'Masukkan 6 angka kode dari perangkat penerima');
      return;
    }
    setState(() {
      busy = true;
      result = null;
    });
    final db = ref.read(dbProvider);
    final client = SyncClient(db, deviceName: _deviceName);
    try {
      var o = offer;
      if (o == null) {
        final parts = host.text.trim().split(':');
        o = await client.hello(parts.first, port: parts.length > 1 ? int.tryParse(parts[1]) ?? syncPort : syncPort);
      }
      final r = await client.syncWith(o, code.text.trim());
      ref.changed();
      Reminders.instance.rescheduleAll(db).ignore();
      setState(() => result = 'Berhasil sinkron dengan ${r.peerName}. Diterima ${r.received} data, dikirim ${r.sent}. ${r.merge}.');
    } on SocketException catch (e) {
      setState(
        () => result =
            'Tidak tersambung: ${e.message.isEmpty ? 'perangkat penerima tidak ditemukan. Pastikan satu Wi-Fi dan halaman "Terima" terbuka.' : e.message}',
      );
    } on TimeoutException {
      setState(() => result = 'Waktu habis. Pastikan kedua perangkat di Wi-Fi yang sama dan halaman "Terima" masih terbuka.');
    } catch (e) {
      setState(() => result = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watchDb();
    final t = Theme.of(context);
    final conflicts = db.list('sync_conflicts', orderBy: 'created_at DESC', limit: 30);
    return Scaffold(
      appBar: AppBar(title: const Text('Sinkron Wi-Fi')),
      body: PageBody(
        children: [
          Text(
            'Sambungkan HP dan Mac ke Wi-Fi yang sama. Satu perangkat membuka "Terima" untuk memunculkan kode, perangkat lain memilih "Kirim" dan memasukkan kodenya. Data dua arah digabung, yang terbaru menang.',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'kirim', icon: Icon(Icons.upload_rounded), label: Text('Kirim / sambungkan')),
              ButtonSegment(value: 'terima', icon: Icon(Icons.download_rounded), label: Text('Terima')),
            ],
            selected: {mode},
            onSelectionChanged: (s) {
              setState(() => mode = s.first);
              if (s.first == 'kirim') {
                _stopServer();
                _listen();
              }
            },
          ),
          const SizedBox(height: 16),
          if (mode == 'terima') ...[
            if (server == null)
              FilledButton.icon(onPressed: _startServer, icon: const Icon(Icons.wifi_tethering_rounded), label: const Text('Mulai menerima'))
            else
              GradientCard(
                child: Column(
                  children: [
                    const Text('Kode sinkron', style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 4),
                    SelectableText(
                      server!.code,
                      style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: 8, color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      ips.isEmpty ? 'Alamat perangkat tidak terbaca. Cek koneksi Wi-Fi.' : 'Alamat: ${ips.map((i) => '$i:${server!.port}').join('  atau  ')}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text('Perangkat: $_deviceName', style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 12),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                        SizedBox(width: 8),
                        Text('Menunggu perangkat lain… biarkan halaman ini terbuka'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                      onPressed: _stopServer,
                      child: const Text('Berhenti'),
                    ),
                  ],
                ),
              ),
            if (serverMsg != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(serverMsg!, style: TextStyle(color: serverMsg!.startsWith('Sinkron dengan') ? Brand.emerald : Brand.rose)),
              ),
            if (Platform.isMacOS)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Jika macOS bertanya izin koneksi jaringan, pilih Izinkan.', style: t.textTheme.bodySmall),
              ),
          ],
          if (mode == 'kirim') ...[
            TextField(
              controller: code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, letterSpacing: 8, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(labelText: 'Kode 6 angka dari perangkat penerima', counterText: ''),
            ),
            const SectionTitle('Perangkat ditemukan', icon: Icons.devices_rounded),
            if (offers.isEmpty) Text(discoveryError ?? 'Mencari perangkat yang membuka "Terima"…', style: t.textTheme.bodySmall),
            for (final o in offers.values)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.computer_rounded),
                  title: Text(o.name),
                  subtitle: Text('${o.host}:${o.port}'),
                  trailing: FilledButton(onPressed: busy ? null : () => _sync(o), child: const Text('Sinkron')),
                ),
              ),
            const SectionTitle('Atau ketik alamat', icon: Icons.keyboard_rounded),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: host,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(hintText: 'misal 192.168.1.10:47821'),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: busy ? null : () => _sync(null), child: const Text('Sinkron')),
              ],
            ),
            if (busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
            if (result != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(result!, style: TextStyle(color: result!.startsWith('Berhasil') ? Brand.emerald : Brand.rose)),
              ),
          ],
          if (conflicts.isNotEmpty) ...[
            const SectionTitle('Riwayat bentrok', icon: Icons.merge_type_rounded),
            Text(
              'Data yang diubah di dua perangkat sejak sinkron terakhir. Versi terbaru dipakai, versi lainnya disimpan di sini.',
              style: t.textTheme.bodySmall,
            ),
            for (final c in conflicts)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  title: Text(c.s('title').isEmpty ? c.s('entity') : c.s('title'), maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${timeAgo(c.date('created_at')!)} • dipakai versi ${c.s('kept')} • dengan ${c.s('peer')}'),
                  trailing: TextButton(
                    onPressed: () async {
                      final row = (jsonDecode(c.s('discarded_json')) as Map).cast<String, Object?>();
                      final ok = await confirm(
                        context,
                        'Pakai versi yang tersimpan?',
                        'Versi ini akan menggantikan versi sekarang dan ikut tersinkron berikutnya.',
                        ok: 'Pakai',
                      );
                      if (!ok) return;
                      final table = c.s('entity');
                      if (!syncedTables.containsKey(table)) return;
                      final data = {
                        for (final k in syncedTables[table]!.keys)
                          if (row.containsKey(k)) k: row[k],
                        'id': row['id'],
                      };
                      db.upsert(table, data);
                      db.softDelete('sync_conflicts', c['id'] as String);
                      ref.changed();
                    },
                    child: const Text('Pulihkan'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
