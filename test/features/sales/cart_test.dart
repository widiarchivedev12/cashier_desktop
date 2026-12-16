import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/sales/cart.dart';
import 'package:flutter_test/flutter_test.dart';

Product product(int id, String name, int price, {int cost = 0}) => Product(
      id: id,
      name: name,
      barcode: null,
      sellPrice: price,
      costPrice: cost,
      trackStock: false,
      stockQty: 0,
      isActive: true,
    );

void main() {
  final a = product(1, 'A', 5000, cost: 3000);
  final b = product(2, 'B', 2500, cost: 1000);

  test('adding the same product twice gives one line with qty 2', () {
    final cart = const Cart().add(a).add(a);
    expect(cart.lines.length, 1);
    expect(cart.lines.single.qty, 2);
  });

  test('subtotal 2x5000 + 1x2500 = 12500', () {
    final cart = const Cart().add(a).add(a).add(b);
    expect(cart.subtotal, 12500);
    expect(cart.total, 12500);
  });

  test('line snapshots name, price and cost', () {
    final line = const Cart().add(a).lines.single;
    expect(line.productId, 1);
    expect(line.name, 'A');
    expect(line.unitPrice, 5000);
    expect(line.unitCost, 3000);
  });

  test('percent discount rounds down', () {
    final ten = Cart(lines: [_line(10000)], discount: const Discount.percent(10));
    expect(ten.discountAmount, 1000);
    final odd = Cart(lines: [_line(10001)], discount: const Discount.percent(15));
    expect(odd.discountAmount, 1500);
  });

  test('amount discount reduces total', () {
    final cart = Cart(lines: [_line(10000)], discount: const Discount.amount(3000));
    expect(cart.discountAmount, 3000);
    expect(cart.total, 7000);
  });

  test('amount discount larger than subtotal is clamped; total is 0', () {
    final cart = Cart(lines: [_line(10000)], discount: const Discount.amount(99999));
    expect(cart.discountAmount, 10000);
    expect(cart.total, 0);
  });

  test('percent over 100 is clamped; total is 0', () {
    final cart = Cart(lines: [_line(10000)], discount: const Discount.percent(150));
    expect(cart.discountAmount, 10000);
    expect(cart.total, 0);
  });

  test('negative discounts mean no discount', () {
    final p = Cart(lines: [_line(10000)], discount: const Discount.percent(-5));
    final n = Cart(lines: [_line(10000)], discount: const Discount.amount(-1));
    expect(p.discountAmount, 0);
    expect(n.discountAmount, 0);
    expect(p.total, 10000);
    expect(n.total, 10000);
  });

  test('empty cart: total 0, isEmpty, discount stays 0', () {
    final cart = const Cart().withDiscount(const Discount.amount(500));
    expect(cart.isEmpty, isTrue);
    expect(cart.total, 0);
    expect(cart.discountAmount, 0);
  });

  test('setQty changes qty; 0 or less removes the line', () {
    var cart = const Cart().add(a).add(b);
    cart = cart.setQty(1, 5);
    expect(cart.lines.firstWhere((l) => l.productId == 1).qty, 5);
    cart = cart.setQty(1, 0);
    expect(cart.lines.map((l) => l.productId), [2]);
    expect(cart.setQty(2, -3).isEmpty, isTrue);
  });

  test('setQty for unknown product changes nothing', () {
    final cart = const Cart().add(a);
    expect(cart.setQty(99, 3).lines.single.qty, 1);
  });

  test('remove deletes the line', () {
    final cart = const Cart().add(a).add(b).remove(1);
    expect(cart.lines.map((l) => l.productId), [2]);
  });

  test('cart is immutable', () {
    final original = const Cart().add(a);
    original.add(a);
    original.setQty(1, 9);
    expect(original.lines.single.qty, 1);
    expect(() => original.lines.add(_line(1)), throwsUnsupportedError);
  });

  test('toJson/fromJson round trip for every discount type', () {
    for (final d in const [
      Discount.none(),
      Discount.amount(1500),
      Discount.percent(12),
    ]) {
      final cart = const Cart().add(a).add(a).add(b).withDiscount(d);
      final restored = Cart.fromJson(cart.toJson());
      expect(restored.lines.length, cart.lines.length);
      expect(restored.subtotal, cart.subtotal);
      expect(restored.discountAmount, cart.discountAmount);
      expect(restored.total, cart.total);
      expect(restored.toJson(), cart.toJson());
    }
  });
}

CartLine _line(int price) => CartLine(
    productId: 1, name: 'X', unitPrice: price, unitCost: 0, qty: 1);
