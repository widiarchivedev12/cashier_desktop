import 'package:drift/drift.dart';

import '../../data/app_database.dart';

class ProductInput {
  const ProductInput({
    required this.name,
    this.barcode,
    required this.sellPrice,
    required this.costPrice,
    this.trackStock = false,
    this.stockQty = 0,
  });

  final String name;
  final String? barcode;
  final int sellPrice;
  final int costPrice;
  final bool trackStock;
  final int stockQty;
}

class DuplicateBarcodeException implements Exception {
  DuplicateBarcodeException(this.barcode);
  final String barcode;

  @override
  String toString() => 'Barcode $barcode sudah dipakai produk aktif lain';
}

class ProductRepository {
  ProductRepository(this._db);

  final AppDatabase _db;

  Future<int> create(ProductInput p) async {
    final companion = _toCompanion(p);
    return _guardDuplicate(p.barcode, () async {
      return _db.transaction(() async {
        await _assertBarcodeFree(companion.barcode.value, exceptId: null);
        return _db.into(_db.products).insert(companion);
      });
    });
  }

  Future<void> update(int id, ProductInput p) async {
    final companion = _toCompanion(p);
    await _guardDuplicate(p.barcode, () async {
      await _db.transaction(() async {
        await _assertBarcodeFree(companion.barcode.value, exceptId: id);
        await (_db.update(_db.products)..where((t) => t.id.equals(id)))
            .write(companion);
      });
    });
  }

  Future<void> deactivate(int id) =>
      (_db.update(_db.products)..where((t) => t.id.equals(id)))
          .write(const ProductsCompanion(isActive: Value(false)));

  Future<Product?> findByBarcode(String barcode) =>
      (_db.select(_db.products)
            ..where((t) => t.barcode.equals(barcode) & t.isActive.equals(true)))
          .getSingleOrNull();

  Future<List<Product>> search(String query) {
    final q = query.trim();
    final select = _db.select(_db.products)
      ..where((t) {
        final active = t.isActive.equals(true);
        if (q.isEmpty) return active;
        return active &
            (t.name.lower().contains(q.toLowerCase()) |
                t.barcode.lower().contains(q.toLowerCase()));
      })
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return select.get();
  }

  Stream<List<Product>> watchActive() => (_db.select(_db.products)
        ..where((t) => t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .watch();

  ProductsCompanion _toCompanion(ProductInput p) {
    if (p.sellPrice < 0 || p.costPrice < 0) {
      throw ArgumentError('Harga tidak boleh negatif');
    }
    final barcode = p.barcode?.trim();
    return ProductsCompanion(
      name: Value(p.name.trim()),
      barcode: Value(barcode == null || barcode.isEmpty ? null : barcode),
      sellPrice: Value(p.sellPrice),
      costPrice: Value(p.costPrice),
      trackStock: Value(p.trackStock),
      stockQty: Value(p.trackStock ? p.stockQty : 0),
    );
  }

  Future<void> _assertBarcodeFree(String? barcode, {required int? exceptId}) async {
    if (barcode == null) return;
    final query = _db.select(_db.products)
      ..where((t) => t.barcode.equals(barcode) & t.isActive.equals(true));
    if (exceptId != null) query.where((t) => t.id.equals(exceptId).not());
    if (await query.getSingleOrNull() != null) {
      throw DuplicateBarcodeException(barcode);
    }
  }

  /// The partial unique index is the backstop; translate its violation.
  Future<T> _guardDuplicate<T>(String? barcode, Future<T> Function() body) async {
    try {
      return await body();
    } on DuplicateBarcodeException {
      rethrow;
    } catch (e) {
      if (barcode != null && e.toString().contains('UNIQUE constraint failed')) {
        throw DuplicateBarcodeException(barcode.trim());
      }
      rethrow;
    }
  }
}
