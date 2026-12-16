import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Salted SHA-256 hashing. Stored format: `base64(salt):base64(digest)`.
class PinHasher {
  PinHasher({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  String hash(String secret) {
    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    return '${base64.encode(salt)}:${base64.encode(_digest(salt, secret))}';
  }

  bool verify(String secret, String stored) {
    final parts = stored.split(':');
    if (parts.length != 2) return false;
    try {
      final salt = base64.decode(parts[0]);
      final expected = base64.decode(parts[1]);
      final actual = _digest(salt, secret);
      if (expected.length != actual.length) return false;
      var diff = 0;
      for (var i = 0; i < actual.length; i++) {
        diff |= expected[i] ^ actual[i];
      }
      return diff == 0;
    } on FormatException {
      return false;
    }
  }

  List<int> _digest(List<int> salt, String secret) =>
      sha256.convert([...salt, ...utf8.encode(secret)]).bytes;
}
