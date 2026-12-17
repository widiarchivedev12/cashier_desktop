import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show DateTimeRange;

import '../../data/app_database.dart';

class TopProduct {
  const TopProduct({required this.name, required this.qty, required this.revenue});
  final String name;
  final int qty;
  final int revenue;
}

class ReportSummary {
  const ReportSummary({
    required this.totalSales,
    required this.transactionCount,
    required this.totalDiscount,
    required this.grossProfit,
    required this.byMethod,
    required this.topProducts,
  });

  final int totalSales;
  final int transactionCount;
  final int totalDiscount;
  final int grossProfit;
  final Map<PaymentMethod, int> byMethod;
  final List<TopProduct> topProducts;
}

class ReportRepository {
  ReportRepository(this._db, {this.topLimit = 10});

  final AppDatabase _db;
  final int topLimit;

  /// All sales in `[range.start, range.end)`, newest first, voided included.
  Future<List<Sale>> history(DateTimeRange range) => _salesIn(range).get();

  Future<ReportSummary> summary(DateTimeRange range) async {
    final sales = await (_salesIn(range)
          ..where((t) => t.status.equalsValue(SaleStatus.completed)))
        .get();

    var totalSales = 0, totalDiscount = 0;
    final byMethod = <PaymentMethod, int>{};
    for (final s in sales) {
      totalSales += s.total;
      totalDiscount += s.discountAmount;
      byMethod[s.paymentMethod] = (byMethod[s.paymentMethod] ?? 0) + s.total;
    }

    var itemProfit = 0;
    final top = <Object, _TopAcc>{};
    if (sales.isNotEmpty) {
      final items = await (_db.select(_db.saleItems)
            ..where((t) => t.saleId.isIn(sales.map((s) => s.id))))
          .get();
      for (final i in items) {
        itemProfit += (i.unitPrice - i.unitCost) * i.qty;
        final acc = top.putIfAbsent(i.productId ?? i.nameSnapshot, () => _TopAcc(i.nameSnapshot));
        acc.qty += i.qty;
        acc.revenue += i.unitPrice * i.qty;
      }
    }

    final ranked = top.values.toList()
      ..sort((a, b) {
        final byQty = b.qty.compareTo(a.qty);
        return byQty != 0 ? byQty : a.name.compareTo(b.name);
      });

    return ReportSummary(
      totalSales: totalSales,
      transactionCount: sales.length,
      totalDiscount: totalDiscount,
      grossProfit: itemProfit - totalDiscount,
      byMethod: byMethod,
      topProducts: [
        for (final t in ranked.take(topLimit))
          TopProduct(name: t.name, qty: t.qty, revenue: t.revenue),
      ],
    );
  }

  SimpleSelectStatement<$SalesTable, Sale> _salesIn(DateTimeRange range) =>
      _db.select(_db.sales)
        ..where((t) =>
            t.createdAt.isBiggerOrEqualValue(range.start) &
            t.createdAt.isSmallerThanValue(range.end))
        ..orderBy([
          (t) => OrderingTerm.desc(t.createdAt),
          (t) => OrderingTerm.desc(t.id),
        ]);
}

class _TopAcc {
  _TopAcc(this.name);
  final String name;
  int qty = 0;
  int revenue = 0;
}
