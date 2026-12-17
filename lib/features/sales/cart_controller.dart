import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'cart.dart';

sealed class ScanResult {
  const ScanResult();
  const factory ScanResult.added() = ScanAdded;
  const factory ScanResult.notFound() = ScanNotFound;
  const factory ScanResult.multiple(List<Product> products) = ScanMultiple;
}

class ScanAdded extends ScanResult {
  const ScanAdded();
}

class ScanNotFound extends ScanResult {
  const ScanNotFound();
}

class ScanMultiple extends ScanResult {
  const ScanMultiple(this.products);
  final List<Product> products;
}

/// Parses the discount box: empty = none, `10%` = percent, `5000` = rupiah.
/// Returns null when the text is neither.
Discount? parseDiscountInput(String text) {
  final t = text.trim();
  if (t.isEmpty) return const Discount.none();
  if (t.endsWith('%')) {
    final p = int.tryParse(t.substring(0, t.length - 1).trim());
    return p == null || p < 0 ? null : Discount.percent(p);
  }
  final rupiah = parseRupiah(t);
  return rupiah == null ? null : Discount.amount(rupiah);
}

/// A scanner types the barcode and presses Enter; so does a person typing a
/// name. Digit-only text of 8+ characters is treated as a barcode.
bool looksLikeBarcode(String text) => RegExp(r'^\d{8,}$').hasMatch(text.trim());

class CartController extends Notifier<Cart> {
  @override
  Cart build() => const Cart();

  /// Adds the product with this exact barcode, otherwise searches by name.
  Future<ScanResult> submitQuery(String text) async {
    final q = text.trim();
    final repo = ref.read(productRepositoryProvider);
    final exact = await repo.findByBarcode(q);
    if (exact != null) {
      add(exact);
      return const ScanResult.added();
    }
    final found = await repo.search(q);
    if (found.isEmpty) return const ScanResult.notFound();
    return ScanResult.multiple(found);
  }

  void add(Product p) => state = state.add(p);
  void setQty(int productId, int qty) => state = state.setQty(productId, qty);
  void remove(int productId) => state = state.remove(productId);
  void setDiscount(Discount d) => state = state.withDiscount(d);
  void clear() => state = const Cart();
  void replace(Cart cart) => state = cart;
}

final cartControllerProvider =
    NotifierProvider<CartController, Cart>(CartController.new);
