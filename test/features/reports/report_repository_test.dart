import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:cashier_desktop/features/reports/report_repository.dart';
import 'package:cashier_desktop/features/sales/cart.dart';
import 'package:cashier_desktop/features/sales/sale_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ProductRepository products;
  late SaleRepository sales;
  late ReportRepository reports;
  late Product a; // 5000 / cost 3000
  late Product b; // 2500 / cost 1000

  final day = DateTime(2026, 12, 16);
  final dayRange =
      DateTimeRange(start: day, end: DateTime(2026, 12, 17)); // [start, end)

  Future<Product> make(String name, int sell, int cost) async {
    final id = await products.create(
        ProductInput(name: name, sellPrice: sell, costPrice: cost));
    return (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
  }

  Cart cartOf(List<(Product, int)> items, {Discount? discount}) {
    var c = const Cart();
    for (final (p, q) in items) {
      c = c.add(p).setQty(p.id, q);
    }
    return discount == null ? c : c.withDiscount(discount);
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    products = ProductRepository(db);
    sales = SaleRepository(db);
    reports = ReportRepository(db);
    a = await make('A', 5000, 3000);
    b = await make('B', 2500, 1000);
  });
  tearDown(() => db.close());

  Future<Sale> sell(Cart cart, PaymentMethod m, DateTime at) =>
      sales.checkout(cart, method: m, cashReceived: m == PaymentMethod.cash ? 999999 : null, now: at);

  /// 3 completed + 1 voided on [day].
  Future<void> seedDay() async {
    await sell(cartOf([(a, 2), (b, 1)]), PaymentMethod.cash, day.add(const Duration(hours: 9))); // 12500
    await sell(cartOf([(a, 1)], discount: const Discount.amount(500)), PaymentMethod.qris,
        day.add(const Duration(hours: 10))); // 4500
    await sell(cartOf([(b, 4)]), PaymentMethod.cash, day.add(const Duration(hours: 11))); // 10000
    final voided = await sell(cartOf([(a, 10)]), PaymentMethod.transfer,
        day.add(const Duration(hours: 12))); // 50000
    await sales.voidSale(voided.id, reason: 'salah');
  }

  test('summary counts only completed sales', () async {
    await seedDay();
    final s = await reports.summary(dayRange);
    expect(s.transactionCount, 3);
    expect(s.totalSales, 12500 + 4500 + 10000);
  });

  test('byMethod sums completed sales per method', () async {
    await seedDay();
    final s = await reports.summary(dayRange);
    expect(s.byMethod[PaymentMethod.cash], 22500);
    expect(s.byMethod[PaymentMethod.qris], 4500);
    expect(s.byMethod[PaymentMethod.transfer] ?? 0, 0);
  });

  test('totalDiscount and grossProfit', () async {
    await seedDay();
    final s = await reports.summary(dayRange);
    expect(s.totalDiscount, 500);
    // items: A 2x2000 + B 1x1500 + A 1x2000 + B 4x1500 = 4000+1500+2000+6000
    expect(s.grossProfit, 13500 - 500);
  });

  test('topProducts sorted by quantity sold, voided excluded', () async {
    await seedDay();
    final s = await reports.summary(dayRange);
    expect(s.topProducts.map((t) => t.name), ['B', 'A']);
    expect(s.topProducts.map((t) => t.qty), [5, 3]);
  });

  test('range is [start, end): 23:59 included, next-day 00:00 excluded',
      () async {
    await sell(cartOf([(a, 1)]), PaymentMethod.qris, DateTime(2026, 12, 16, 23, 59));
    await sell(cartOf([(a, 1)]), PaymentMethod.qris, DateTime(2026, 12, 17, 0, 0));
    await sell(cartOf([(a, 1)]), PaymentMethod.qris, DateTime(2026, 12, 16, 0, 0));
    final s = await reports.summary(dayRange);
    expect(s.transactionCount, 2);
    final h = await reports.history(dayRange);
    expect(h.length, 2);
  });

  test('history includes voided sales, newest first', () async {
    await seedDay();
    final h = await reports.history(dayRange);
    expect(h.length, 4);
    expect(h.first.status, SaleStatus.voided); // 12:00 is the latest
    expect(h.map((s) => s.createdAt).toList(),
        (h.map((s) => s.createdAt).toList()..sort((x, y) => y.compareTo(x))));
  });

  test('empty range gives zeroed summary', () async {
    final s = await reports.summary(dayRange);
    expect(s.transactionCount, 0);
    expect(s.totalSales, 0);
    expect(s.grossProfit, 0);
    expect(s.topProducts, isEmpty);
    expect(s.byMethod, isEmpty);
  });

  test('profit uses snapshot cost even after the product changes', () async {
    await sell(cartOf([(a, 1)]), PaymentMethod.qris, day.add(const Duration(hours: 9)));
    await products.update(a.id,
        const ProductInput(name: 'A', sellPrice: 9000, costPrice: 8000));
    final s = await reports.summary(dayRange);
    expect(s.grossProfit, 2000);
  });
}
