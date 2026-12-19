import 'dart:io';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:cashier_desktop/features/sales/cart.dart';
import 'package:cashier_desktop/features/sales/sale_repository.dart';
import 'package:cashier_desktop/features/settings/backup_service.dart';
import 'package:cashier_desktop/features/settings/pin_service.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tmp;
  late AppDatabase source; // has data
  late AppDatabase target; // the database being restored into

  Future<void> fill(AppDatabase db, String productName, {bool sale = true}) async {
    final repo = ProductRepository(db);
    final id = await repo.create(ProductInput(
        name: productName,
        barcode: '8991234567890',
        sellPrice: 5000,
        costPrice: 3000,
        trackStock: true,
        stockQty: 10));
    if (!sale) return;
    final p = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
    await SaleRepository(db)
        .checkout(const Cart().add(p), method: PaymentMethod.qris);
  }

  Future<List<String>> names(AppDatabase db) async =>
      [for (final p in await db.select(db.products).get()) p.name];

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('kasir_backup_test_');
    source = AppDatabase(NativeDatabase.memory());
    target = AppDatabase(NativeDatabase.memory());
    await fill(source, 'Dari Backup');
    await fill(target, 'Data Saat Ini', sale: false);
  });

  tearDown(() async {
    await source.close();
    await target.close();
    tmp.deleteSync(recursive: true);
  });

  String path(String name) => '${tmp.path}${Platform.pathSeparator}$name';

  Future<void> expectTargetUntouched() async {
    expect(await names(target), ['Data Saat Ini']);
    expect(await target.select(target.sales).get(), isEmpty);
  }

  test('export then restore into another database returns the same data',
      () async {
    final file = path('backup.db');
    await BackupService(source).exportTo(file);
    expect(File(file).existsSync(), isTrue);

    final result = await BackupService(target).restoreFrom(file);
    expect(result, RestoreResult.ok);
    expect(await names(target), ['Dari Backup']);
    final sales = await target.select(target.sales).get();
    expect(sales.length, 1);
    expect((await target.select(target.saleItems).get()).length, 1);
    // stock after the sale in the source was 9
    expect((await target.select(target.products).getSingle()).stockQty, 9);
  });

  test('restore replaces all data, including settings and PIN', () async {
    await PinService(source).setup('1234');
    await PinService(target).setup('9999');
    final file = path('backup.db');
    await BackupService(source).exportTo(file);
    await BackupService(target).restoreFrom(file);

    expect(await PinService(target).verify('1234'), isTrue);
    expect(await PinService(target).verify('9999'), isFalse);
    expect(await names(target), ['Dari Backup']);
  });

  test('restored database keeps working: new sale gets a fresh id', () async {
    final file = path('backup.db');
    await BackupService(source).exportTo(file);
    await BackupService(target).restoreFrom(file);
    final p = await target.select(target.products).getSingle();
    final sale = await SaleRepository(target).checkout(const Cart().add(p),
        method: PaymentMethod.qris, now: DateTime.now().add(const Duration(days: 1)));
    expect(sale.id, isNot(1));
    expect((await target.select(target.sales).get()).length, 2);
  });

  test('exporting while open leaves running data intact', () async {
    await BackupService(source).exportTo(path('b1.db'));
    await BackupService(source).exportTo(path('b2.db')); // second export works
    expect(await names(source), ['Dari Backup']);
    expect((await source.select(source.sales).get()).length, 1);
  });

  test('export overwrites an existing destination file', () async {
    final file = path('backup.db');
    File(file).writeAsStringSync('old content');
    await BackupService(source).exportTo(file);
    expect(await BackupService(target).restoreFrom(file), RestoreResult.ok);
  });

  test('plain text file is invalidFile and data is unchanged', () async {
    final file = path('notes.txt');
    File(file).writeAsStringSync('ini bukan database');
    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('empty file is invalidFile and data is unchanged', () async {
    final file = path('empty.db');
    File(file).writeAsBytesSync([]);
    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('missing file is invalidFile', () async {
    expect(await BackupService(target).restoreFrom(path('nope.db')),
        RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('SQLite database of another app is invalidFile', () async {
    final file = path('other.db');
    final other = sqlite.sqlite3.open(file);
    other.execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)');
    other.execute("INSERT INTO notes (body) VALUES ('halo')");
    other.close();

    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('backup from a newer schema version is invalidFile', () async {
    final file = path('future.db');
    await BackupService(source).exportTo(file);
    final raw = sqlite.sqlite3.open(file);
    raw.execute('PRAGMA user_version = 999');
    raw.close();

    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('corrupted backup (damaged pages) is invalidFile', () async {
    // Enough rows that the file spans several pages.
    for (var i = 0; i < 300; i++) {
      await source.into(source.products).insert(ProductsCompanion.insert(
          name: 'Produk nomor $i dengan nama panjang agar halaman terisi',
          sellPrice: 1000,
          costPrice: 500));
    }
    final file = path('corrupt.db');
    await BackupService(source).exportTo(file);
    final bytes = File(file).readAsBytesSync();
    expect(bytes.length, greaterThan(8192));
    for (var i = 4096; i < bytes.length - 100 && i < 4096 + 8192; i++) {
      bytes[i] = 0xFF;
    }
    File(file).writeAsBytesSync(bytes);

    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('truncated backup is invalidFile', () async {
    final file = path('cut.db');
    await BackupService(source).exportTo(file);
    final bytes = File(file).readAsBytesSync();
    File(file).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('backup that breaks a foreign key fails and rolls back', () async {
    final file = path('broken_fk.db');
    await BackupService(source).exportTo(file);
    final raw = sqlite.sqlite3.open(file);
    raw.execute('DELETE FROM sales'); // leaves sale_items orphaned
    raw.close();

    expect(await BackupService(target).restoreFrom(file), RestoreResult.invalidFile);
    await expectTargetUntouched();
  });

  test('onRestored runs after a successful restore only', () async {
    var calls = 0;
    final service = BackupService(target, onRestored: () => calls++);
    final good = path('backup.db');
    await BackupService(source).exportTo(good);
    final bad = path('bad.db');
    File(bad).writeAsStringSync('nope');

    expect(await service.restoreFrom(bad), RestoreResult.invalidFile);
    expect(calls, 0);
    expect(await service.restoreFrom(good), RestoreResult.ok);
    expect(calls, 1);
  });

  test('restore from the same data twice works (idempotent)', () async {
    final file = path('backup.db');
    await BackupService(source).exportTo(file);
    expect(await BackupService(target).restoreFrom(file), RestoreResult.ok);
    expect(await BackupService(target).restoreFrom(file), RestoreResult.ok);
    expect(await names(target), ['Dari Backup']);
  });

  test('source backup file is left unchanged by a restore', () async {
    final file = path('backup.db');
    await BackupService(source).exportTo(file);
    final before = File(file).readAsBytesSync();
    await BackupService(target).restoreFrom(file);
    expect(File(file).readAsBytesSync(), before);
    expect(Directory(tmp.path).listSync().map((e) => e.path.split(Platform.pathSeparator).last),
        ['backup.db']);
  });
}
