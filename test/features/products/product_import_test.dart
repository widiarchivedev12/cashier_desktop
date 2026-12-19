import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/products/product_import.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List csv(String text, {bool bom = false}) =>
    Uint8List.fromList([if (bom) ...[0xEF, 0xBB, 0xBF], ...utf8.encode(text)]);

const header = 'name,barcode,sell_price,cost_price,track_stock,stock_qty\n';

void main() {
  late AppDatabase db;
  late ProductRepository repo;
  late ProductImporter importer;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ProductRepository(db);
    importer = ProductImporter(repo, db);
  });
  tearDown(() => db.close());

  test('clean fixture: 3 valid rows, commit creates 3', () async {
    final bytes = File('test/fixtures/products_sample.csv').readAsBytesSync();
    final preview = importer.parse(bytes, fileName: 'products_sample.csv');
    expect(preview.errors, isEmpty);
    expect(preview.valid.length, 3);
    final result = await importer.commit(preview);
    expect(result.created, 3);
    expect(result.updated, 0);
    expect((await repo.findByBarcode('8991234567890'))?.stockQty, 24);
  });

  test('existing barcode is updated, not duplicated', () async {
    await repo.create(const ProductInput(
        name: 'Lama', barcode: '8991234567890', sellPrice: 1000, costPrice: 500));
    final preview = importer.parse(
        csv('${header}Baru,8991234567890,3500,2800,0,0'),
        fileName: 'a.csv');
    final result = await importer.commit(preview);
    expect(result.created, 0);
    expect(result.updated, 1);
    expect((await repo.search('')).length, 1);
    expect((await repo.findByBarcode('8991234567890'))?.name, 'Baru');
  });

  test('UTF-8 BOM and semicolon separator are read correctly', () {
    final preview = importer.parse(
        csv('name;barcode;sell_price;cost_price;track_stock;stock_qty\n'
            'Mie;8991234567890;3500;2800;1;5\n',
            bom: true),
        fileName: 'a.csv');
    expect(preview.errors, isEmpty);
    expect(preview.valid.single.input.name, 'Mie');
    expect(preview.valid.single.input.sellPrice, 3500);
    expect(preview.valid.single.input.stockQty, 5);
  });

  test('scientific-notation barcode is an error naming the barcode', () {
    final preview = importer.parse(
        csv('${header}A,8.99E+12,1000,500,0,0\nB,8991234567890,1000,500,0,0'),
        fileName: 'a.csv');
    expect(preview.valid.length, 1);
    expect(preview.errors.single.rowNumber, 2);
    expect(preview.errors.single.message.toLowerCase(), contains('barcode'));
  });

  test('barcode with a lost leading zero (impossible length) is an error', () {
    final preview = importer.parse(
        csv('${header}A,8991234,1000,500,0,0'),
        fileName: 'a.csv');
    expect(preview.valid, isEmpty);
    expect(preview.errors.single.message.toLowerCase(), contains('barcode'));
  });

  test('duplicate barcode inside file: first valid, second errors with row',
      () {
    final preview = importer.parse(
        csv('${header}A,8991234567890,1000,500,0,0\n'
            'B,8991234567890,2000,500,0,0'),
        fileName: 'a.csv');
    expect(preview.valid.single.input.name, 'A');
    expect(preview.errors.single.rowNumber, 3);
    expect(preview.errors.single.message.toLowerCase(), contains('barcode'));
  });

  test('empty or negative price is a row error; other rows still import',
      () async {
    final preview = importer.parse(
        csv('${header}A,,,500,0,0\nB,,-100,500,0,0\nC,,1000,500,0,0'),
        fileName: 'a.csv');
    expect(preview.valid.single.input.name, 'C');
    expect(preview.errors.map((e) => e.rowNumber), [2, 3]);
    final result = await importer.commit(preview);
    expect(result.created, 1);
    expect(result.skipped, 2);
  });

  test('prices: thousand dots and decimal zeros are understood', () {
    final preview = importer.parse(
        csv('${header}A,,"12.500",0,0,0\nB,,12500.00,0,0,0\nC,,12.5,0,0,0'),
        fileName: 'a.csv');
    expect(preview.valid.map((r) => r.input.sellPrice), [12500, 12500]);
    expect(preview.errors.single.rowNumber, 4);
  });

  test('quoted fields with commas and blank lines', () {
    final preview = importer.parse(
        csv('$header\n"Mie, Pedas",,1000,500,0,0\n\n'),
        fileName: 'a.csv');
    expect(preview.errors, isEmpty);
    expect(preview.valid.single.input.name, 'Mie, Pedas');
  });

  test('missing required columns gives a clear error', () {
    final preview = importer.parse(csv('foo,bar\n1,2'), fileName: 'a.csv');
    expect(preview.valid, isEmpty);
    expect(preview.errors, isNotEmpty);
  });

  test('invalid track_stock value is a row error', () {
    final preview = importer.parse(
        csv('${header}A,,1000,500,maybe,0'),
        fileName: 'a.csv');
    expect(preview.valid, isEmpty);
    expect(preview.errors.single.rowNumber, 2);
  });

  test('xlsx: numeric barcode cell is read as plain digits', () async {
    final excel = Excel.createExcel();
    final sheet = excel[excel.getDefaultSheet()!];
    sheet.appendRow([
      TextCellValue('name'),
      TextCellValue('barcode'),
      TextCellValue('sell_price'),
      TextCellValue('cost_price'),
      TextCellValue('track_stock'),
      TextCellValue('stock_qty'),
    ]);
    sheet.appendRow([
      TextCellValue('Mie'),
      IntCellValue(8991234567890),
      IntCellValue(3500),
      DoubleCellValue(2800),
      IntCellValue(1),
      IntCellValue(7),
    ]);
    final bytes = Uint8List.fromList(excel.encode()!);
    final preview = importer.parse(bytes, fileName: 'a.xlsx');
    expect(preview.errors, isEmpty);
    final input = preview.valid.single.input;
    expect(input.barcode, '8991234567890');
    expect(input.sellPrice, 3500);
    expect(input.costPrice, 2800);
    expect(input.trackStock, isTrue);
    expect(input.stockQty, 7);
  });

  test('corrupt xlsx and unsupported extension do not throw', () {
    final bad = importer.parse(csv('not a zip'), fileName: 'a.xlsx');
    expect(bad.valid, isEmpty);
    expect(bad.errors, isNotEmpty);
    final unsupported = importer.parse(csv('x'), fileName: 'a.pdf');
    expect(unsupported.errors, isNotEmpty);
  });

  group('willChangePrices (decides whether the owner PIN is needed)', () {
    setUp(() async {
      await repo.create(const ProductInput(
          name: 'Lama', barcode: '8991234567890', sellPrice: 1000, costPrice: 500));
    });

    test('true when an existing product gets a different sell price', () async {
      final p = importer.parse(csv('${header}Lama,8991234567890,2000,500,0,0'),
          fileName: 'a.csv');
      expect(await importer.willChangePrices(p), isTrue);
    });

    test('true when only the cost price differs', () async {
      final p = importer.parse(csv('${header}Lama,8991234567890,1000,900,0,0'),
          fileName: 'a.csv');
      expect(await importer.willChangePrices(p), isTrue);
    });

    test('false when prices are unchanged or the products are new', () async {
      final same = importer.parse(csv('${header}Lama,8991234567890,1000,500,0,0'),
          fileName: 'a.csv');
      expect(await importer.willChangePrices(same), isFalse);
      final fresh = importer.parse(csv('${header}Baru,8992345678901,9999,500,0,0'),
          fileName: 'a.csv');
      expect(await importer.willChangePrices(fresh), isFalse);
    });
  });

  test('commit is atomic: nothing saved if a write fails midway', () async {
    final preview = importer.parse(
        csv('${header}A,8991234567890,1000,500,0,0\nB,8992345678901,1000,500,0,0'),
        fileName: 'a.csv');
    final broken = ProductImporter(_FailingRepo(db), db);
    await expectLater(broken.commit(preview), throwsA(isA<StateError>()));
    expect(await repo.search(''), isEmpty);
  });
}

class _FailingRepo extends ProductRepository {
  _FailingRepo(super.db);
  int calls = 0;

  @override
  Future<int> create(ProductInput p) async {
    if (++calls == 2) throw StateError('boom');
    return super.create(p);
  }
}
