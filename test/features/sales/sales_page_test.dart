import 'dart:async';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/data/providers.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:cashier_desktop/features/sales/cart_controller.dart';
import 'package:cashier_desktop/features/sales/sales_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      final repo = ProductRepository(db);
      await repo.create(const ProductInput(
          name: 'Mie Goreng',
          barcode: '8991234567890',
          sellPrice: 3500,
          costPrice: 2800));
      await repo.create(const ProductInput(
          name: 'Mie Kuah', sellPrice: 3000, costPrice: 2000));
    });
  }

  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesPage()),
    ));
    return container;
  }

  /// Types into [field] and presses Enter, letting the real async DB finish.
  Future<void> submit(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  final searchField = find.byKey(const Key('search-field'));

  testWidgets('registered barcode + Enter adds a line, clears and keeps focus',
      (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890');

    expect(container.read(cartControllerProvider).lines.single.name, 'Mie Goreng');
    expect(find.text('Mie Goreng'), findsOneWidget);
    expect(tester.widget<TextField>(searchField).controller!.text, isEmpty);
    expect(tester.widget<TextField>(searchField).focusNode!.hasFocus, isTrue);
  });

  testWidgets('field is cleared immediately so a fast second scan cannot append',
      (tester) async {
    await seed(tester);
    final gate = Completer<void>();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      productRepositoryProvider.overrideWithValue(_SlowRepo(db, gate.future)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SalesPage()),
    ));

    await tester.enterText(searchField, '8991234567890');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // The lookup is still pending, yet the field must already be empty.
    expect(tester.widget<TextField>(searchField).controller!.text, isEmpty);

    gate.complete();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(container.read(cartControllerProvider).lines.length, 1);
  });

  testWidgets('scanning the same barcode twice increments qty', (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890');
    await submit(tester, searchField, '8991234567890');
    expect(container.read(cartControllerProvider).lines.single.qty, 2);
  });

  testWidgets('unknown barcode offers to add product with barcode prefilled',
      (tester) async {
    await seed(tester);
    await pump(tester);
    await submit(tester, searchField, '8999999999999');

    expect(find.text('Barcode belum terdaftar. Tambah produk?\n8999999999999'),
        findsOneWidget);
    await tester.tap(find.text('Tambah produk'));
    await tester.pumpAndSettle();
    final barcodeField = find.widgetWithText(TextFormField, '8999999999999');
    expect(barcodeField, findsOneWidget);
  });

  testWidgets('unknown short text just says not found (no add dialog)',
      (tester) async {
    await seed(tester);
    await pump(tester);
    await submit(tester, searchField, 'zzz');
    expect(find.textContaining('Tambah produk?'), findsNothing);
    expect(find.textContaining('tidak ditemukan'), findsOneWidget);
  });

  testWidgets('name text lists results to choose from', (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, 'mie');

    expect(find.text('Pilih produk'), findsOneWidget);
    expect(find.text('Mie Goreng'), findsOneWidget);
    expect(find.text('Mie Kuah'), findsOneWidget);
    await tester.tap(find.text('Mie Kuah'));
    await tester.pumpAndSettle();
    expect(container.read(cartControllerProvider).lines.single.name, 'Mie Kuah');
  });

  testWidgets('Bayar is disabled while the cart is empty', (tester) async {
    await seed(tester);
    await pump(tester);
    final button = tester.widget<FilledButton>(find.byKey(const Key('pay-button')));
    expect(button.onPressed, isNull);
    final hold = tester.widget<OutlinedButton>(find.byKey(const Key('hold-button')));
    expect(hold.onPressed, isNull);
  });

  testWidgets('discount box accepts rupiah or percent', (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890'); // 3500
    final discount = find.byKey(const Key('discount-field'));

    await tester.enterText(discount, '500');
    await tester.pump();
    expect(container.read(cartControllerProvider).total, 3000);

    await tester.enterText(discount, '10%');
    await tester.pump();
    expect(container.read(cartControllerProvider).discountAmount, 350);

    await tester.enterText(discount, '999999');
    await tester.pump();
    expect(container.read(cartControllerProvider).total, 0);

    await tester.enterText(discount, 'abc');
    await tester.pump();
    expect(find.text('Isi nominal atau persen'), findsOneWidget);
    expect(container.read(cartControllerProvider).discountAmount, 0);
  });

  testWidgets('Tahan moves the cart to the held list and empties the screen',
      (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890');

    await tester.tap(find.byKey(const Key('hold-button')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(container.read(cartControllerProvider).isEmpty, isTrue);
    expect(find.text('Keranjang kosong'), findsOneWidget);
    final held = await tester.runAsync(
        () => container.read(saleRepositoryProvider).listHeld());
    expect(held!.length, 1);
  });

  testWidgets('change is shown when cash received is entered', (tester) async {
    await seed(tester);
    await pump(tester);
    await submit(tester, searchField, '8991234567890'); // 3500
    await tester.tap(find.byKey(const Key('pay-button')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('cash-field')), '5000');
    await tester.pump();
    expect(find.text('Kembalian: Rp 1.500'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('cash-field')), '1000');
    await tester.pump();
    expect(find.byKey(const Key('shortfall-text')), findsOneWidget);
  });

  testWidgets('paying completes the sale and clears the cart', (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890');
    await tester.tap(find.byKey(const Key('pay-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('cash-field')), '5000');
    await tester.tap(find.byKey(const Key('confirm-payment')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(find.text('Transaksi berhasil'), findsOneWidget);
    expect(find.text('Kembalian Rp 1.500'), findsOneWidget);
    expect(container.read(cartControllerProvider).isEmpty, isTrue);
  });

  testWidgets('insufficient cash shows an error and keeps the dialog',
      (tester) async {
    await seed(tester);
    final container = await pump(tester);
    await submit(tester, searchField, '8991234567890');
    await tester.tap(find.byKey(const Key('pay-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('cash-field')), '1000');
    await tester.tap(find.byKey(const Key('confirm-payment')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(find.text('Uang diterima kurang dari total'), findsOneWidget);
    expect(find.text('Pembayaran'), findsOneWidget);
    expect(container.read(cartControllerProvider).isEmpty, isFalse);
  });
}

class _SlowRepo extends ProductRepository {
  _SlowRepo(super.db, this._gate);
  final Future<void> _gate;

  @override
  Future<Product?> findByBarcode(String barcode) async {
    await _gate;
    return super.findByBarcode(barcode);
  }
}
