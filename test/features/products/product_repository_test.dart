import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

ProductInput input(String name,
        {String? barcode,
        int sell = 5000,
        int cost = 3000,
        bool track = false,
        int stock = 0}) =>
    ProductInput(
      name: name,
      barcode: barcode,
      sellPrice: sell,
      costPrice: cost,
      trackStock: track,
      stockQty: stock,
    );

void main() {
  late AppDatabase db;
  late ProductRepository repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ProductRepository(db);
  });
  tearDown(() => db.close());

  test('create then findByBarcode', () async {
    final id = await repo.create(input('Mie', barcode: '899'));
    final p = await repo.findByBarcode('899');
    expect(p?.id, id);
    expect(p?.name, 'Mie');
  });

  test('duplicate active barcode throws DuplicateBarcodeException', () async {
    await repo.create(input('A', barcode: '899'));
    expect(() => repo.create(input('B', barcode: '899')),
        throwsA(isA<DuplicateBarcodeException>()));
  });

  test('barcode reusable after deactivate', () async {
    final id = await repo.create(input('A', barcode: '899'));
    await repo.deactivate(id);
    final id2 = await repo.create(input('B', barcode: '899'));
    expect((await repo.findByBarcode('899'))?.id, id2);
  });

  test('update to a barcode used by another active product throws', () async {
    await repo.create(input('A', barcode: '111'));
    final id = await repo.create(input('B', barcode: '222'));
    expect(() => repo.update(id, input('B', barcode: '111')),
        throwsA(isA<DuplicateBarcodeException>()));
  });

  test('update keeps own barcode and changes fields', () async {
    final id = await repo.create(input('A', barcode: '111'));
    await repo.update(id, input('A2', barcode: '111', sell: 7000));
    final p = await repo.findByBarcode('111');
    expect(p?.name, 'A2');
    expect(p?.sellPrice, 7000);
  });

  test('search is case-insensitive and matches barcode', () async {
    await repo.create(input('Mie Goreng', barcode: '899123'));
    await repo.create(input('Teh'));
    expect((await repo.search('mie')).map((p) => p.name), ['Mie Goreng']);
    expect((await repo.search('MIE')).length, 1);
    expect((await repo.search('8991')).length, 1);
    expect((await repo.search('')).length, 2);
  });

  test('inactive products hidden from search, watchActive, findByBarcode',
      () async {
    final id = await repo.create(input('Mie', barcode: '899'));
    await repo.deactivate(id);
    expect(await repo.search('mie'), isEmpty);
    expect(await repo.watchActive().first, isEmpty);
    expect(await repo.findByBarcode('899'), isNull);
  });

  test('stockQty ignored when trackStock is false', () async {
    final id = await repo.create(input('A', stock: 10));
    final p = await (db.select(db.products)..where((t) => t.id.equals(id)))
        .getSingle();
    expect(p.stockQty, 0);
    final id2 = await repo.create(input('B', track: true, stock: 10));
    final p2 = await (db.select(db.products)..where((t) => t.id.equals(id2)))
        .getSingle();
    expect(p2.stockQty, 10);
  });

  test('negative prices rejected', () async {
    expect(() => repo.create(input('A', sell: -1)), throwsArgumentError);
    expect(() => repo.create(input('A', cost: -1)), throwsArgumentError);
    final id = await repo.create(input('A'));
    expect(() => repo.update(id, input('A', sell: -1)), throwsArgumentError);
  });

  test('blank barcode is stored as null', () async {
    await repo.create(input('A', barcode: '  '));
    await repo.create(input('B', barcode: ''));
    expect((await repo.search('')).length, 2);
  });
}
