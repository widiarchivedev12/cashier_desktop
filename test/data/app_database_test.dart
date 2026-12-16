import 'package:cashier_desktop/data/app_database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

ProductsCompanion product(String name, {String? barcode, bool active = true}) =>
    ProductsCompanion.insert(
      name: name,
      barcode: Value(barcode),
      sellPrice: 5000,
      costPrice: 3000,
      isActive: Value(active),
    );

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('insert product and read it back', () async {
    final id = await db.into(db.products).insert(product('Mie', barcode: '899'));
    final row = await (db.select(db.products)..where((t) => t.id.equals(id)))
        .getSingle();
    expect(row.name, 'Mie');
    expect(row.barcode, '899');
    expect(row.sellPrice, 5000);
    expect(row.isActive, isTrue);
    expect(row.stockQty, 0);
  });

  test('two active products cannot share a barcode', () async {
    await db.into(db.products).insert(product('A', barcode: '899'));
    expect(
      db.into(db.products).insert(product('B', barcode: '899')),
      throwsA(isA<Exception>()),
    );
  });

  test('inactive product may share a barcode with an active one', () async {
    await db.into(db.products).insert(product('Old', barcode: '899', active: false));
    await db.into(db.products).insert(product('New', barcode: '899'));
    final all = await db.select(db.products).get();
    expect(all.length, 2);
  });

  test('products without barcode do not collide', () async {
    await db.into(db.products).insert(product('A'));
    await db.into(db.products).insert(product('B'));
    expect((await db.select(db.products).get()).length, 2);
  });
}
