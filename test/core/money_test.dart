import 'package:cashier_desktop/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatRupiah uses dot thousand separators', () {
    expect(formatRupiah(12500), 'Rp 12.500');
    expect(formatRupiah(0), 'Rp 0');
    expect(formatRupiah(1234567), 'Rp 1.234.567');
  });

  test('parseRupiah', () {
    expect(parseRupiah('12.500'), 12500);
    expect(parseRupiah('abc'), isNull);
    expect(parseRupiah('-5'), isNull);
  });
}
