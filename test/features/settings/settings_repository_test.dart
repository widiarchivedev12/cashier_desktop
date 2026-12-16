import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/settings/settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late SettingsRepository repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = SettingsRepository(db);
  });
  tearDown(() => db.close());

  test('load returns defaults when nothing saved', () async {
    final s = await repo.load();
    expect(s.name, '');
    expect(s.receiptWidthMm, 58);
  });

  test('save then load round-trips and overwrites', () async {
    await repo.save(const StoreSettings(
      name: 'Toko A',
      address: 'Jl. Mawar 1',
      phone: '0812',
      receiptFooter: 'Terima kasih',
      receiptWidthMm: 80,
    ));
    var s = await repo.load();
    expect(s.name, 'Toko A');
    expect(s.receiptWidthMm, 80);
    await repo.save(s.copyWith(name: 'Toko B'));
    s = await repo.load();
    expect(s.name, 'Toko B');
    expect(s.address, 'Jl. Mawar 1');
  });

  test('invalid width falls back to 58', () async {
    await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: 'receipt_width_mm', value: '99'));
    expect((await repo.load()).receiptWidthMm, 58);
  });
}
