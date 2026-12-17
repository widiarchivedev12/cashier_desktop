import 'dart:convert';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:cashier_desktop/features/sales/cart.dart';
import 'package:cashier_desktop/features/sales/sale_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository products;
  late SaleRepository sales;
  late Product tracked; // 5000, stock 10
  late Product untracked; // 2500
  final day1 = DateTime(2026, 12, 16, 10, 30);

  Future<Product> make(String name, int sell,
      {int cost = 1000, bool track = false, int stock = 0}) async {
    final id = await products.create(ProductInput(
        name: name,
        sellPrice: sell,
        costPrice: cost,
        trackStock: track,
        stockQty: stock));
    return (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<int> stockOf(int id) async =>
      (await (db.select(db.products)..where((t) => t.id.equals(id))).getSingle())
          .stockQty;

  Cart cartOf(List<(Product, int)> items) {
    var c = const Cart();
    for (final (p, qty) in items) {
      c = c.add(p).setQty(p.id, qty);
    }
    return c;
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    products = ProductRepository(db);
    sales = SaleRepository(db);
    tracked = await make('Tracked', 5000, cost: 3000, track: true, stock: 10);
    untracked = await make('Untracked', 2500);
  });
  tearDown(() => db.close());

  Cart basic() => cartOf([(tracked, 2), (untracked, 1)]); // 12500

  group('checkout', () {
    test('cash: change and receipt number', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.cash, cashReceived: 15000, now: day1);
      expect(sale.total, 12500);
      expect(sale.changeAmount, 2500);
      expect(sale.cashReceived, 15000);
      expect(sale.receiptNumber, '20261216-0001');
      expect(sale.status, SaleStatus.completed);
    });

    test('receipt numbers increase per day and restart next day', () async {
      Future<String> n(DateTime t) async => (await sales.checkout(basic(),
              method: PaymentMethod.qris, now: t))
          .receiptNumber;
      expect(await n(day1), '20261216-0001');
      expect(await n(day1.add(const Duration(hours: 1))), '20261216-0002');
      expect(await n(DateTime(2026, 12, 17, 0, 0, 1)), '20261217-0001');
      expect(await n(DateTime(2026, 12, 16, 23, 59)), '20261216-0003');
    });

    test('voided sales still count toward the day number', () async {
      final s1 = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      await sales.voidSale(s1.id, reason: 'salah');
      final s2 = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      expect(s2.receiptNumber, '20261216-0002');
    });

    test('tracked stock decreases, untracked unchanged', () async {
      await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      expect(await stockOf(tracked.id), 8);
      expect(await stockOf(untracked.id), 0);
    });

    test('stock may go negative', () async {
      final p = await make('Low', 1000, track: true, stock: 1);
      await sales.checkout(cartOf([(p, 3)]),
          method: PaymentMethod.qris, now: day1);
      expect(await stockOf(p.id), -2);
    });

    test('items keep snapshots after product edits', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      await products.update(
          tracked.id,
          const ProductInput(
              name: 'Renamed',
              sellPrice: 9999,
              costPrice: 8888,
              trackStock: true,
              stockQty: 8));
      final items = await (db.select(db.saleItems)
            ..where((t) => t.saleId.equals(sale.id)))
          .get();
      final item = items.firstWhere((i) => i.productId == tracked.id);
      expect(item.nameSnapshot, 'Tracked');
      expect(item.unitPrice, 5000);
      expect(item.unitCost, 3000);
      expect(item.qty, 2);
    });

    test('discount is stored and reduces total', () async {
      final cart = basic().withDiscount(const Discount.amount(2500));
      final sale = await sales.checkout(cart,
          method: PaymentMethod.qris, now: day1);
      expect(sale.subtotal, 12500);
      expect(sale.discountAmount, 2500);
      expect(sale.total, 10000);
    });

    test('cash below total throws; nothing changes', () async {
      await expectLater(
          sales.checkout(basic(),
              method: PaymentMethod.cash, cashReceived: 5000, now: day1),
          throwsA(isA<InsufficientCashException>()));
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.saleItems).get(), isEmpty);
      expect(await stockOf(tracked.id), 10);
    });

    test('cash without cashReceived throws', () async {
      await expectLater(
          sales.checkout(basic(), method: PaymentMethod.cash, now: day1),
          throwsA(isA<InsufficientCashException>()));
    });

    test('exact cash gives zero change', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.cash, cashReceived: 12500, now: day1);
      expect(sale.changeAmount, 0);
    });

    test('empty cart throws EmptyCartException', () async {
      await expectLater(
          sales.checkout(const Cart(),
              method: PaymentMethod.cash, cashReceived: 1000, now: day1),
          throwsA(isA<EmptyCartException>()));
      expect(await db.select(db.sales).get(), isEmpty);
    });

    test('non-cash methods need no cashReceived; change is null', () async {
      for (final m in [
        PaymentMethod.qris,
        PaymentMethod.transfer,
        PaymentMethod.debit
      ]) {
        final sale = await sales.checkout(basic(), method: m, now: day1);
        expect(sale.changeAmount, isNull);
        expect(sale.cashReceived, isNull);
        expect(sale.paymentMethod, m);
      }
    });

    test('100% discount: total 0, cash 0 accepted', () async {
      final cart = basic().withDiscount(const Discount.percent(100));
      final sale = await sales.checkout(cart,
          method: PaymentMethod.cash, cashReceived: 0, now: day1);
      expect(sale.total, 0);
      expect(sale.changeAmount, 0);
    });

    test('itemsOf returns the sale lines in order', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      final items = await sales.itemsOf(sale.id);
      expect(items.map((i) => i.nameSnapshot), ['Tracked', 'Untracked']);
      expect(items.map((i) => i.qty), [2, 1]);
    });

    test('byId returns sale or null', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      expect((await sales.byId(sale.id))?.receiptNumber, sale.receiptNumber);
      expect(await sales.byId(9999), isNull);
    });
  });

  group('void', () {
    test('marks voided, stores reason, restores tracked stock', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      expect(await stockOf(tracked.id), 8);
      await sales.voidSale(sale.id, reason: 'Salah input');
      final voided = (await sales.byId(sale.id))!;
      expect(voided.status, SaleStatus.voided);
      expect(voided.voidReason, 'Salah input');
      expect(voided.voidedAt, isNotNull);
      expect(await stockOf(tracked.id), 10);
    });

    test('second void throws and does not restore stock twice', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      await sales.voidSale(sale.id, reason: 'a');
      await expectLater(sales.voidSale(sale.id, reason: 'b'),
          throwsA(isA<AlreadyVoidedException>()));
      expect(await stockOf(tracked.id), 10);
      expect((await sales.byId(sale.id))!.voidReason, 'a');
    });

    test('blank reason is rejected and sale stays completed', () async {
      final sale = await sales.checkout(basic(),
          method: PaymentMethod.qris, now: day1);
      await expectLater(
          sales.voidSale(sale.id, reason: '   '), throwsArgumentError);
      expect((await sales.byId(sale.id))!.status, SaleStatus.completed);
      expect(await stockOf(tracked.id), 8);
    });

    test('unknown sale id throws', () async {
      await expectLater(sales.voidSale(404, reason: 'x'), throwsStateError);
    });
  });

  group('hold', () {
    test('hold then resume returns same cart and removes the hold', () async {
      final cart = basic().withDiscount(const Discount.percent(10));
      final id = await sales.holdCart(cart, label: 'Meja 3');
      final held = await sales.listHeld();
      expect(held.single.id, id);
      expect(held.single.label, 'Meja 3');
      expect(held.single.itemCount, 3);
      expect(held.single.total, cart.total);

      final resumed = await sales.resumeHeld(id);
      expect(jsonEncode(resumed.toJson()), jsonEncode(cart.toJson()));
      expect(await sales.listHeld(), isEmpty);
    });

    test('discardHeld removes without resuming', () async {
      final id = await sales.holdCart(basic());
      await sales.discardHeld(id);
      expect(await sales.listHeld(), isEmpty);
    });

    test('resuming an unknown hold throws', () async {
      await expectLater(sales.resumeHeld(404), throwsStateError);
    });

    test('holding an empty cart throws', () async {
      await expectLater(
          sales.holdCart(const Cart()), throwsA(isA<EmptyCartException>()));
    });

    test('resume twice: second fails, cart not duplicated', () async {
      final id = await sales.holdCart(basic());
      await sales.resumeHeld(id);
      await expectLater(sales.resumeHeld(id), throwsStateError);
    });
  });

}
