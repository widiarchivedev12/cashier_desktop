import 'dart:math';


import '../../core/pin_hasher.dart';
import '../../data/app_database.dart';

class PinService {
  PinService(this._db, {PinHasher? hasher, Random? random})
      : _hasher = hasher ?? PinHasher(),
        _random = random ?? Random.secure();

  final AppDatabase _db;
  final PinHasher _hasher;
  final Random _random;

  static const _pinKey = 'owner_pin_hash';
  static const _recoveryKey = 'owner_recovery_hash';
  // No 0/O/1/I/L to avoid misreading a handwritten code.
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  Future<bool> get isConfigured async => (await _read(_pinKey)) != null;

  /// Sets the PIN and returns the recovery code. The code is shown once;
  /// only its hash is stored.
  Future<String> setup(String pin) async {
    _checkPin(pin);
    final code = String.fromCharCodes(List.generate(
        10, (_) => _alphabet.codeUnitAt(_random.nextInt(_alphabet.length))));
    await _db.transaction(() async {
      await _write(_pinKey, _hasher.hash(pin));
      await _write(_recoveryKey, _hasher.hash(code));
    });
    return code;
  }

  Future<bool> verify(String pin) async {
    final stored = await _read(_pinKey);
    return stored != null && _hasher.verify(pin, stored);
  }

  Future<bool> resetWithRecoveryCode(String code, String newPin) async {
    _checkPin(newPin);
    final stored = await _read(_recoveryKey);
    if (stored == null || !_hasher.verify(code.trim().toUpperCase(), stored)) {
      return false;
    }
    await _write(_pinKey, _hasher.hash(newPin));
    return true;
  }

  void _checkPin(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError.value(pin, 'pin', 'PIN harus 4-6 digit angka');
    }
  }

  Future<String?> _read(String key) async {
    final row = await (_db.select(_db.appSettings)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _write(String key, String value) => _db
      .into(_db.appSettings)
      .insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));
}
