import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/settings/pin_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PinService service;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = PinService(db);
  });
  tearDown(() => db.close());

  test('not configured until setup', () async {
    expect(await service.isConfigured, isFalse);
    await service.setup('123456');
    expect(await service.isConfigured, isTrue);
  });

  test('setup returns recovery code; verify checks PIN', () async {
    final code = await service.setup('123456');
    expect(code, isNotEmpty);
    expect(code.length, 10);
    expect(await service.verify('123456'), isTrue);
    expect(await service.verify('000000'), isFalse);
  });

  test('PIN and recovery code are not stored in plain text', () async {
    final code = await service.setup('123456');
    final rows = await db.select(db.appSettings).get();
    expect(rows, isNotEmpty);
    for (final r in rows) {
      expect(r.value, isNot('123456'));
      expect(r.value, isNot(code));
      expect(r.value.contains(code), isFalse);
    }
  });

  test('setup rejects invalid PINs', () async {
    for (final bad in ['123', '1234567', 'abcd', '12 34', '']) {
      expect(() => service.setup(bad), throwsArgumentError, reason: bad);
    }
  });

  test('verify is false before setup', () async {
    expect(await service.verify('123456'), isFalse);
  });

  test('reset with recovery code works and code stays valid', () async {
    final code = await service.setup('123456');
    expect(await service.resetWithRecoveryCode(code, '654321'), isTrue);
    expect(await service.verify('654321'), isTrue);
    expect(await service.verify('123456'), isFalse);
    expect(await service.resetWithRecoveryCode(code, '111111'), isTrue);
    expect(await service.verify('111111'), isTrue);
  });

  test('wrong recovery code keeps old PIN', () async {
    await service.setup('123456');
    expect(await service.resetWithRecoveryCode('WRONGCODE1', '654321'), isFalse);
    expect(await service.verify('123456'), isTrue);
  });

  test('reset rejects invalid new PIN', () async {
    final code = await service.setup('123456');
    expect(() => service.resetWithRecoveryCode(code, 'abc'), throwsArgumentError);
    expect(await service.verify('123456'), isTrue);
  });
}
