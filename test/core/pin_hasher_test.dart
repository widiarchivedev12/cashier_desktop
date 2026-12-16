import 'package:cashier_desktop/core/pin_hasher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final hasher = PinHasher();

  test('hash differs each time but both verify', () {
    final a = hasher.hash('x');
    final b = hasher.hash('x');
    expect(a, isNot(b));
    expect(hasher.verify('x', a), isTrue);
    expect(hasher.verify('x', b), isTrue);
  });

  test('wrong secret and malformed stored value do not verify', () {
    final a = hasher.hash('x');
    expect(hasher.verify('y', a), isFalse);
    expect(hasher.verify('x', 'garbage'), isFalse);
    expect(hasher.verify('x', ''), isFalse);
  });
}
