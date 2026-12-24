import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Password-based AES-256-GCM used for encrypted backups and Wi-Fi sync.
class SecretBox2 {
  static final _aes = AesGcm.with256bits();

  static Uint8List randomBytes(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  static Future<SecretKey> deriveKey(String password, List<int> salt, {int iterations = 150000}) {
    final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    return pbkdf2.deriveKeyFromPassword(password: password, nonce: salt);
  }

  /// Encrypts [plain] with an already derived [key]. Output: nonce(12) + mac(16) + cipher.
  static Future<Uint8List> encryptWithKey(List<int> plain, SecretKey key) async {
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(plain, secretKey: key, nonce: nonce);
    return Uint8List.fromList([...box.nonce, ...box.mac.bytes, ...box.cipherText]);
  }

  /// Throws [SecretBoxAuthenticationError] when the key is wrong or data was altered.
  static Future<List<int>> decryptWithKey(List<int> data, SecretKey key) async {
    if (data.length < 28) throw const FormatException('Data terenkripsi terlalu pendek');
    final box = SecretBox(data.sublist(28), nonce: data.sublist(0, 12), mac: Mac(data.sublist(12, 28)));
    return _aes.decrypt(box, secretKey: key);
  }

  static const _magic = 'WSB-ENC-1';

  /// Self-contained encrypted file: header JSON line + base64 payload.
  static Future<String> encryptString(String plain, String password, {int iterations = 150000}) async {
    final salt = randomBytes(16);
    final key = await deriveKey(password, salt, iterations: iterations);
    final data = await encryptWithKey(utf8.encode(plain), key);
    return jsonEncode({'format': _magic, 'kdf': 'pbkdf2-sha256', 'iter': iterations, 'salt': base64Encode(salt), 'data': base64Encode(data)});
  }

  static bool looksEncrypted(String text) {
    try {
      final m = jsonDecode(text);
      return m is Map && m['format'] == _magic;
    } catch (_) {
      return false;
    }
  }

  static Future<String> decryptString(String envelope, String password) async {
    final m = jsonDecode(envelope) as Map<String, dynamic>;
    if (m['format'] != _magic) throw const FormatException('Bukan file terenkripsi Widi Second Brain');
    final key = await deriveKey(password, base64Decode(m['salt'] as String), iterations: (m['iter'] as num).toInt());
    final plain = await decryptWithKey(base64Decode(m['data'] as String), key);
    return utf8.decode(plain);
  }

  /// PIN hashing for the app lock.
  static Future<String> hashPin(String pin, {List<int>? salt}) async {
    final s = salt ?? randomBytes(16);
    final key = await deriveKey(pin, s, iterations: 60000);
    final bytes = await key.extractBytes();
    return '${base64Encode(s)}:${base64Encode(bytes)}';
  }

  static Future<bool> verifyPin(String pin, String stored) async {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    final again = await hashPin(pin, salt: base64Decode(parts[0]));
    return again == stored;
  }
}
