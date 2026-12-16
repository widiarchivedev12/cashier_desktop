import '../../data/app_database.dart';

sealed class Discount {
  const Discount();
  const factory Discount.none() = NoDiscount;
  const factory Discount.amount(int rupiah) = AmountDiscount;
  const factory Discount.percent(int percent) = PercentDiscount;

  /// Discount in rupiah for [subtotal], clamped to `[0, subtotal]`.
  int applyTo(int subtotal);

  Map<String, dynamic> toJson();

  factory Discount.fromJson(Map<String, dynamic> j) => switch (j['type']) {
        'amount' => Discount.amount(j['value'] as int),
        'percent' => Discount.percent(j['value'] as int),
        _ => const Discount.none(),
      };
}

class NoDiscount extends Discount {
  const NoDiscount();

  @override
  int applyTo(int subtotal) => 0;

  @override
  Map<String, dynamic> toJson() => {'type': 'none'};
}

class AmountDiscount extends Discount {
  const AmountDiscount(this.rupiah);
  final int rupiah;

  @override
  int applyTo(int subtotal) => rupiah.clamp(0, subtotal);

  @override
  Map<String, dynamic> toJson() => {'type': 'amount', 'value': rupiah};
}

class PercentDiscount extends Discount {
  const PercentDiscount(this.percent);
  final int percent;

  /// Rounded down: `subtotal * percent ~/ 100`.
  @override
  int applyTo(int subtotal) => (subtotal * percent.clamp(0, 100) ~/ 100).clamp(0, subtotal);

  @override
  Map<String, dynamic> toJson() => {'type': 'percent', 'value': percent};
}

class CartLine {
  const CartLine({
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.unitCost,
    required this.qty,
  });

  final int productId;
  final String name;
  final int unitPrice;
  final int unitCost;
  final int qty;

  int get lineTotal => unitPrice * qty;

  CartLine withQty(int qty) => CartLine(
        productId: productId,
        name: name,
        unitPrice: unitPrice,
        unitCost: unitCost,
        qty: qty,
      );

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'unitPrice': unitPrice,
        'unitCost': unitCost,
        'qty': qty,
      };

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
        productId: j['productId'] as int,
        name: j['name'] as String,
        unitPrice: j['unitPrice'] as int,
        unitCost: j['unitCost'] as int,
        qty: j['qty'] as int,
      );
}

/// Immutable shopping cart. Every change returns a new [Cart].
class Cart {
  const Cart({this.lines = const [], this.discount = const Discount.none()});

  final List<CartLine> lines;
  final Discount discount;

  bool get isEmpty => lines.isEmpty;

  int get subtotal => lines.fold(0, (sum, l) => sum + l.lineTotal);

  int get discountAmount => discount.applyTo(subtotal);

  int get total => subtotal - discountAmount;

  Cart add(Product p) {
    final i = lines.indexWhere((l) => l.productId == p.id);
    if (i == -1) {
      return _with([
        ...lines,
        CartLine(
          productId: p.id,
          name: p.name,
          unitPrice: p.sellPrice,
          unitCost: p.costPrice,
          qty: 1,
        ),
      ]);
    }
    return setQty(p.id, lines[i].qty + 1);
  }

  /// Setting [qty] to 0 or less removes the line.
  Cart setQty(int productId, int qty) {
    if (qty <= 0) return remove(productId);
    return _with([
      for (final l in lines) l.productId == productId ? l.withQty(qty) : l,
    ]);
  }

  Cart remove(int productId) =>
      _with([for (final l in lines) if (l.productId != productId) l]);

  Cart withDiscount(Discount d) => Cart(lines: lines, discount: d);

  Cart _with(List<CartLine> next) =>
      Cart(lines: List.unmodifiable(next), discount: discount);

  Map<String, dynamic> toJson() => {
        'lines': [for (final l in lines) l.toJson()],
        'discount': discount.toJson(),
      };

  factory Cart.fromJson(Map<String, dynamic> j) => Cart(
        lines: List.unmodifiable([
          for (final l in j['lines'] as List)
            CartLine.fromJson(Map<String, dynamic>.from(l as Map)),
        ]),
        discount: Discount.fromJson(
            Map<String, dynamic>.from(j['discount'] as Map)),
      );
}
