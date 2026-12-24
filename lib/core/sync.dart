import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'crypto.dart';
import 'db.dart';

/// Manual sync between two devices on the same Wi-Fi.
///
/// One device "receives" (runs a small HTTP server and shows a 6-digit code),
/// the other "sends" (finds it by broadcast or by typed address and enters the
/// code). Every request and answer is AES-256-GCM encrypted with a key derived
/// from the code, so nothing readable travels over the network. Records are
/// merged by id; the newer change wins and the losing version is kept as a
/// conflict the user can review.
const syncPort = 47821;
const discoveryPort = 47822;
const _kdfIterations = 60000;

class SyncOffer {
  SyncOffer({required this.name, required this.host, required this.port, required this.salt, required this.deviceId});
  final String name, host, deviceId;
  final int port;
  final List<int> salt;
}

class SyncReport {
  SyncReport({required this.peerName, required this.received, required this.sent, required this.merge});
  final String peerName;
  final int received, sent;
  final MergeResult merge;
}

Future<List<String>> localIPv4() async {
  final out = <String>[];
  try {
    for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false)) {
      for (final a in ni.addresses) {
        final ip = a.address;
        if (ip.startsWith('10.') || ip.startsWith('192.168.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) {
          out.add(ip);
        }
      }
    }
  } catch (_) {}
  return out;
}

int _count(Map<String, List<Rec>> d) => d.values.fold(0, (a, b) => a + b.length);

String _lastKey(String peer) => 'last_sync_$peer';

class SyncServer {
  SyncServer(this.db, {required this.deviceName, this.onDone, this.onError});
  final AppDb db;
  final String deviceName;
  final void Function(SyncReport report)? onDone;
  final void Function(String message)? onError;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _beacon;
  late String code;
  late List<int> salt;
  SecretKey? _key;
  int _failures = 0;
  bool _busy = false;

  int get port => _http?.port ?? 0;
  bool get running => _http != null;

  Future<void> start() async {
    final r = Random.secure();
    code = List.generate(6, (_) => r.nextInt(10)).join();
    salt = SecretBox2.randomBytes(16);
    _key = await SecretBox2.deriveKey(code, salt, iterations: _kdfIterations);
    try {
      _http = await HttpServer.bind(InternetAddress.anyIPv4, syncPort);
    } on SocketException {
      _http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _http!.listen(_handle, onError: (_) {});
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _udp!.broadcastEnabled = true;
      final msg = utf8.encode(
        jsonEncode({'app': 'widi-second-brain', 'v': 1, 'name': deviceName, 'port': port, 'salt': base64Encode(salt), 'id': db.deviceId}),
      );
      _beacon = Timer.periodic(const Duration(milliseconds: 1500), (_) {
        try {
          _udp?.send(msg, InternetAddress('255.255.255.255'), discoveryPort);
        } catch (_) {}
      });
    } catch (_) {
      // Discovery is optional; typing the address still works.
    }
  }

  Future<void> stop() async {
    _beacon?.cancel();
    _udp?.close();
    _udp = null;
    await _http?.close(force: true);
    _http = null;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method == 'GET' && req.uri.path == '/hello') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'app': 'widi-second-brain', 'v': 1, 'name': deviceName, 'salt': base64Encode(salt), 'id': db.deviceId}));
      } else if (req.method == 'POST' && req.uri.path == '/sync') {
        if (_busy) {
          res.statusCode = HttpStatus.conflict;
        } else {
          _busy = true;
          try {
            await _sync(req, res);
          } finally {
            _busy = false;
          }
        }
      } else {
        res.statusCode = HttpStatus.notFound;
      }
    } catch (e) {
      res.statusCode = HttpStatus.internalServerError;
      onError?.call('Sinkron gagal: $e');
    } finally {
      await res.close();
    }
  }

  Future<void> _sync(HttpRequest req, HttpResponse res) async {
    final body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
    List<int> plain;
    try {
      plain = await SecretBox2.decryptWithKey(body, _key!);
    } catch (_) {
      _failures++;
      res.statusCode = HttpStatus.forbidden;
      if (_failures >= 5) {
        onError?.call('Kode salah 5 kali. Sinkron dihentikan demi keamanan. Mulai lagi untuk kode baru.');
        unawaited(stop());
      }
      return;
    }
    final msg = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final peer = msg['deviceId'] as String;
    final peerName = (msg['deviceName'] ?? 'perangkat lain').toString();
    final incoming = _decodeDump(msg['data']);
    final last = int.tryParse(db.getSetting(_lastKey(peer)) ?? '');
    final merge = db.mergeAll(incoming, lastSync: last, peer: peerName);
    final mine = db.dumpAll();
    final reply = utf8.encode(jsonEncode({'deviceId': db.deviceId, 'deviceName': deviceName, 'data': mine}));
    final enc = await SecretBox2.encryptWithKey(reply, _key!);
    res.headers.contentType = ContentType.binary;
    res.add(enc);
    db.setSetting(_lastKey(peer), '${nowMs()}');
    onDone?.call(SyncReport(peerName: peerName, received: _count(incoming), sent: _count(mine), merge: merge));
  }
}

Map<String, List<Rec>> _decodeDump(Object? data) {
  final out = <String, List<Rec>>{};
  if (data is! Map) return out;
  for (final e in data.entries) {
    final t = e.key.toString();
    if (!syncedTables.containsKey(t) || e.value is! List) continue;
    out[t] = (e.value as List).whereType<Map>().map((m) => m.cast<String, Object?>()).toList();
  }
  return out;
}

class SyncClient {
  SyncClient(this.db, {required this.deviceName, HttpClient? http}) : _http = http ?? HttpClient();
  final AppDb db;
  final String deviceName;
  final HttpClient _http;

  /// Listens for receivers announcing themselves on the local network.
  static Stream<SyncOffer> discover() {
    late StreamController<SyncOffer> ctrl;
    RawDatagramSocket? sock;
    ctrl = StreamController<SyncOffer>(
      onListen: () async {
        try {
          sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
          sock!.listen((ev) {
            if (ev != RawSocketEvent.read) return;
            final d = sock!.receive();
            if (d == null) return;
            try {
              final m = jsonDecode(utf8.decode(d.data)) as Map<String, dynamic>;
              if (m['app'] != 'widi-second-brain') return;
              ctrl.add(
                SyncOffer(
                  name: m['name'].toString(),
                  host: d.address.address,
                  port: (m['port'] as num).toInt(),
                  salt: base64Decode(m['salt'] as String),
                  deviceId: m['id'].toString(),
                ),
              );
            } catch (_) {}
          });
        } catch (e) {
          ctrl.addError(e);
        }
      },
      onCancel: () => sock?.close(),
    );
    return ctrl.stream;
  }

  /// Asks a typed address for its details.
  Future<SyncOffer> hello(String host, {int port = syncPort}) async {
    final req = await _http.getUrl(Uri(scheme: 'http', host: host, port: port, path: '/hello')).timeout(const Duration(seconds: 6));
    final res = await req.close().timeout(const Duration(seconds: 6));
    final text = await res.transform(utf8.decoder).join();
    final m = jsonDecode(text) as Map<String, dynamic>;
    if (m['app'] != 'widi-second-brain') throw const SocketException('Alamat itu bukan Widi Second Brain');
    return SyncOffer(name: m['name'].toString(), host: host, port: port, salt: base64Decode(m['salt'] as String), deviceId: m['id'].toString());
  }

  Future<SyncReport> syncWith(SyncOffer offer, String code) async {
    final key = await SecretBox2.deriveKey(code.trim(), offer.salt, iterations: _kdfIterations);
    final mine = db.dumpAll();
    final payload = utf8.encode(jsonEncode({'deviceId': db.deviceId, 'deviceName': deviceName, 'data': mine}));
    final enc = await SecretBox2.encryptWithKey(payload, key);
    final req = await _http.postUrl(Uri(scheme: 'http', host: offer.host, port: offer.port, path: '/sync')).timeout(const Duration(seconds: 10));
    req.headers.contentType = ContentType.binary;
    req.add(enc);
    final res = await req.close().timeout(const Duration(minutes: 3));
    final body = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    if (res.statusCode == HttpStatus.forbidden) throw const SyncCodeException();
    if (res.statusCode == HttpStatus.conflict) throw const SocketException('Perangkat penerima sedang sinkron dengan perangkat lain. Coba lagi sebentar.');
    if (res.statusCode != HttpStatus.ok) throw SocketException('Penerima menjawab kode ${res.statusCode}');
    final plain = await SecretBox2.decryptWithKey(body, key);
    final msg = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final peer = msg['deviceId'] as String;
    final peerName = (msg['deviceName'] ?? offer.name).toString();
    final incoming = _decodeDump(msg['data']);
    final last = int.tryParse(db.getSetting(_lastKey(peer)) ?? '');
    final merge = db.mergeAll(incoming, lastSync: last, peer: peerName);
    db.setSetting(_lastKey(peer), '${nowMs()}');
    return SyncReport(peerName: peerName, received: _count(incoming), sent: _count(mine), merge: merge);
  }
}

class SyncCodeException implements Exception {
  const SyncCodeException();
  @override
  String toString() => 'Kode sinkron salah. Cek 6 angka yang tampil di perangkat penerima.';
}
