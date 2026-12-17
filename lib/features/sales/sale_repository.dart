import 'dart:convert';

import 'package:drift/drift.dart';

import '../../data/app_database.dart';
import 'cart.dart';

class EmptyCartException implements Exception {
  @override
  String toString() => 'Keranjang kosong';
}

class InsufficientCashException implements Exception {
  InsufficientCashException({required this.total, required this.received});
  final int total;
  final int? received;

  @override
  String toString() => 'Uang diterima kurang dari total';
}

class AlreadyVoidedException implements Exception {
  @override
  String toString() => 'Transaksi sudah dibatalkan';
}

class HeldCartSummary {
  const HeldCartSummary({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.itemCount,
    required this.total,
  });

  final int id;
  final String? label;
  final DateTime createdAt;
  final int itemCount;
  final int total;
}

class SaleRepository {
  SaleRepository(this._db);

  final AppDatabase _db;

  Future<Sale> checkout(
    Cart cart, {
    required PaymentMethod method,
    int? cashReceived,
    DateTime? now,
  }) async {
    if (cart.isEmpty) throw EmptyCartException();
    final total = cart.total;
    int? change;
    int? received;
    if (method == PaymentMethod.cash) {
      if (cashReceived == null || cashReceived < total) {
        throw InsufficientCashException(total: total, received: cashReceived);
      }
      received = cashReceived;
      change = cashReceived - total;
    }
    final at = now ?? DateTime.now();

    return _db.transaction(() async {
      final receipt = await _nextReceiptNumber(at);
      final saleId = await _db.into(_db.sales).insert(SalesCompanion.insert(
            receiptNumber: receipt,
            createdAt: at,
            status: SaleStatus.completed,
            subtotal: cart.subtotal,
            discountAmount: Value(cart.discountAmount),
            total: total,
            paymentMethod: method,
            cashReceived: Value(received),
            changeAmount: Value(change),
          ));
      for (final line in cart.lines) {
        await _db.into(_db.saleItems).insert(SaleItemsCompanion.insert(
              saleId: saleId,
              productId: Value(line.productId),
              nameSnapshot: line.name,
              unitPrice: line.unitPrice,
              unitCost: line.unitCost,
              qty: line.qty,
            ));
        // Stock may go negative; untracked products are left alone.
        await _db.customUpdate(
          'UPDATE products SET stock_qty = stock_qty - ? '
          'WHERE id = ? AND track_stock = 1',
          variables: [Variable.withInt(line.qty), Variable.withInt(line.productId)],
          updates: {_db.products},
        );
      }
      return (_db.select(_db.sales)..where((t) => t.id.equals(saleId)))
          .getSingle();
    });
  }

  Future<void> voidSale(int saleId, {required String reason}) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'Alasan wajib diisi');
    }
    await _db.transaction(() async {
      final sale = await byId(saleId);
      if (sale == null) throw StateError('Transaksi $saleId tidak ditemukan');
      if (sale.status == SaleStatus.voided) throw AlreadyVoidedException();

      await (_db.update(_db.sales)..where((t) => t.id.equals(saleId))).write(
        SalesCompanion(
          status: const Value(SaleStatus.voided),
          voidReason: Value(trimmed),
          voidedAt: Value(DateTime.now()),
        ),
      );
      final items = await (_db.select(_db.saleItems)
            ..where((t) => t.saleId.equals(saleId)))
          .get();
      for (final item in items) {
        final productId = item.productId;
        if (productId == null) continue;
        await _db.customUpdate(
          'UPDATE products SET stock_qty = stock_qty + ? '
          'WHERE id = ? AND track_stock = 1',
          variables: [Variable.withInt(item.qty), Variable.withInt(productId)],
          updates: {_db.products},
        );
      }
    });
  }

  Future<Sale?> byId(int id) =>
      (_db.select(_db.sales)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<SaleItem>> itemsOf(int saleId) => (_db.select(_db.saleItems)
        ..where((t) => t.saleId.equals(saleId))
        ..orderBy([(t) => OrderingTerm.asc(t.id)]))
      .get();

  Future<int> holdCart(Cart cart, {String? label}) async {
    if (cart.isEmpty) throw EmptyCartException();
    final trimmed = label?.trim();
    return _db.into(_db.heldCarts).insert(HeldCartsCompanion.insert(
          label: Value(trimmed == null || trimmed.isEmpty ? null : trimmed),
          createdAt: DateTime.now(),
          payloadJson: jsonEncode(cart.toJson()),
        ));
  }

  Future<List<HeldCartSummary>> listHeld() async {
    final rows = await (_db.select(_db.heldCarts)
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)]))
        .get();
    return [
      for (final r in rows) _summary(r),
    ];
  }

  /// Returns the held cart and removes the hold.
  Future<Cart> resumeHeld(int heldId) => _db.transaction(() async {
        final row = await (_db.select(_db.heldCarts)
              ..where((t) => t.id.equals(heldId)))
            .getSingleOrNull();
        if (row == null) throw StateError('Tahanan $heldId tidak ditemukan');
        await discardHeld(heldId);
        return _decode(row);
      });

  Future<void> discardHeld(int heldId) =>
      (_db.delete(_db.heldCarts)..where((t) => t.id.equals(heldId))).go();

  HeldCartSummary _summary(HeldCart r) {
    final cart = _decode(r);
    return HeldCartSummary(
      id: r.id,
      label: r.label,
      createdAt: r.createdAt,
      itemCount: cart.lines.fold(0, (s, l) => s + l.qty),
      total: cart.total,
    );
  }

  Cart _decode(HeldCart r) => Cart.fromJson(
      Map<String, dynamic>.from(jsonDecode(r.payloadJson) as Map));

  /// `YYYYMMDD-NNNN`, counting every sale of that local day (voided included).
  Future<String> _nextReceiptNumber(DateTime at) async {
    final start = DateTime(at.year, at.month, at.day);
    final end = DateTime(at.year, at.month, at.day + 1);
    final count = await (_db.selectOnly(_db.sales)
          ..addColumns([_db.sales.id.count()])
          ..where(_db.sales.createdAt.isBiggerOrEqualValue(start) &
              _db.sales.createdAt.isSmallerThanValue(end)))
        .map((r) => r.read(_db.sales.id.count()) ?? 0)
        .getSingle();
    final y = at.year.toString().padLeft(4, '0');
    final m = at.month.toString().padLeft(2, '0');
    final d = at.day.toString().padLeft(2, '0');
    return '$y$m$d-${(count + 1).toString().padLeft(4, '0')}';
  }
}
