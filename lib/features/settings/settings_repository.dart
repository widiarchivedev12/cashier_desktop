
import '../../data/app_database.dart';

class StoreSettings {
  const StoreSettings({
    this.name = '',
    this.address = '',
    this.phone = '',
    this.receiptFooter = '',
    this.receiptWidthMm = 58,
  });

  final String name;
  final String address;
  final String phone;
  final String receiptFooter;

  /// 58 or 80.
  final int receiptWidthMm;

  StoreSettings copyWith({
    String? name,
    String? address,
    String? phone,
    String? receiptFooter,
    int? receiptWidthMm,
  }) =>
      StoreSettings(
        name: name ?? this.name,
        address: address ?? this.address,
        phone: phone ?? this.phone,
        receiptFooter: receiptFooter ?? this.receiptFooter,
        receiptWidthMm: receiptWidthMm ?? this.receiptWidthMm,
      );
}

class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  static const _name = 'store_name';
  static const _address = 'store_address';
  static const _phone = 'store_phone';
  static const _footer = 'receipt_footer';
  static const _width = 'receipt_width_mm';

  Future<StoreSettings> load() async {
    final rows = await _db.select(_db.appSettings).get();
    final m = {for (final r in rows) r.key: r.value};
    final width = int.tryParse(m[_width] ?? '');
    return StoreSettings(
      name: m[_name] ?? '',
      address: m[_address] ?? '',
      phone: m[_phone] ?? '',
      receiptFooter: m[_footer] ?? '',
      receiptWidthMm: (width == 58 || width == 80) ? width! : 58,
    );
  }

  Future<void> save(StoreSettings s) => _db.transaction(() async {
        final values = {
          _name: s.name,
          _address: s.address,
          _phone: s.phone,
          _footer: s.receiptFooter,
          _width: '${s.receiptWidthMm == 80 ? 80 : 58}',
        };
        for (final e in values.entries) {
          await _db.into(_db.appSettings).insertOnConflictUpdate(
              AppSettingsCompanion.insert(key: e.key, value: e.value));
        }
      });
}
