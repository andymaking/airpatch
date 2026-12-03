import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

final Random _random = Random.secure();

List<int> _randomBytes(int count) =>
    List.generate(count, (_) => _random.nextInt(256));

String randomToken([int bytes = 32]) =>
    base64Url.encode(_randomBytes(bytes)).replaceAll('=', '');

/// For high-entropy secrets (API keys, session tokens), not passwords.
String digest(String value) =>
    crypto.sha256.convert(utf8.encode(value)).toString();

/// Comparison that does not stop at the first difference.
bool sameText(String a, String b) {
  var difference = a.length ^ b.length;
  for (var i = 0; i < a.length && i < b.length; i++) {
    difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return difference == 0;
}

/// Runs on another isolate: hashing is slow by design.
Future<List<int>> _derive(String password, List<int> salt, int rounds) =>
    Isolate.run(() => _pbkdf2(password, salt, rounds));

Future<List<int>> _pbkdf2(String password, List<int> salt, int rounds) async {
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: rounds,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);
  return key.extractBytes();
}

/// Returns `rounds:salt:hash`.
Future<String> hashPassword(String password, int rounds) async {
  final salt = _randomBytes(16);
  final hash = await _derive(password, salt, rounds);
  return '$rounds:${base64Encode(salt)}:${base64Encode(hash)}';
}

Future<bool> checkPassword(String password, String stored) async {
  final parts = stored.split(':');
  final hash = await _derive(
    password,
    base64Decode(parts[1]),
    int.parse(parts[0]),
  );
  return sameText(base64Encode(hash), parts[2]);
}

/// Counts attempts per key in a sliding window. In memory, per process.
class RateLimiter {
  RateLimiter(this.limit, this.window);
  final int limit;
  final Duration window;
  final Map<String, List<DateTime>> _hits = {};

  bool allow(String key) {
    final now = DateTime.now();
    bool expired(DateTime hit) => now.difference(hit) > window;
    if (_hits.length > 10000) {
      _hits.removeWhere((_, hits) => hits.every(expired));
    }
    final recent = [...?_hits[key]?.where((h) => !expired(h))];
    if (recent.length >= limit) return false;
    _hits[key] = [...recent, now];
    return true;
  }
}
