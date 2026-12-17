import 'dart:convert';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/sales/receipt_pdf.dart';
import 'package:cashier_desktop/features/settings/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

Sale sale({
  SaleStatus status = SaleStatus.completed,
  PaymentMethod method = PaymentMethod.cash,
  int? cash = 15000,
  int? change = 2500,
}) =>
    Sale(
      id: 1,
      receiptNumber: '20261216-0007',
      createdAt: DateTime(2026, 12, 16, 9, 5),
      status: status,
      subtotal: 12500,
      discountAmount: 0,
      total: 12500,
      paymentMethod: method,
      cashReceived: cash,
      changeAmount: change,
      voidReason: null,
      voidedAt: null,
    );

const items = [
  SaleItem(
      id: 1,
      saleId: 1,
      productId: 1,
      nameSnapshot: 'Mie Goreng',
      unitPrice: 5000,
      unitCost: 3000,
      qty: 2),
  SaleItem(
      id: 2,
      saleId: 1,
      productId: 2,
      nameSnapshot: 'Teh Botol',
      unitPrice: 2500,
      unitCost: 1000,
      qty: 1),
];

const store = StoreSettings(
    name: 'Toko Maju',
    address: 'Jl. Mawar 1',
    phone: '0812',
    receiptFooter: 'Terima kasih',
    receiptWidthMm: 58);

/// The PDF library writes each word as its own `[(word)]TJ` operator in an
/// uncompressed stream; rejoin them with spaces to get readable text.
Future<String> rawBytes(Sale s, StoreSettings st) async =>
    latin1.decode(await buildReceiptPdf(s, items, st, compress: false));

Future<String> rawPdf(Sale s, StoreSettings st) async {
  final raw = await rawBytes(s, st);
  final words = RegExp(r'\[\((.*?)\)\]TJ').allMatches(raw).map((m) => m.group(1)!);
  return words.join(' ');
}

double mediaBoxWidth(String text) {
  final m = RegExp(r'/MediaBox\[0 0 ([\d.]+) ').firstMatch(text)!;
  return double.parse(m.group(1)!);
}

void main() {
  test('result is a non-empty PDF', () async {
    final bytes = await buildReceiptPdf(sale(), items, store);
    expect(bytes, isNotEmpty);
    expect(latin1.decode(bytes.sublist(0, 4)), '%PDF');
  });

  test('page width follows the 58/80 mm setting', () {
    expect(receiptPageFormat(58).width, closeTo(58 * PdfPageFormat.mm, 0.01));
    expect(receiptPageFormat(80).width, closeTo(80 * PdfPageFormat.mm, 0.01));
    expect(receiptPageFormat(99).width, closeTo(58 * PdfPageFormat.mm, 0.01));
  });

  test('the generated PDF page has the configured width', () async {
    final raw58 = await rawBytes(sale(), store);
    final raw80 = await rawBytes(sale(), store.copyWith(receiptWidthMm: 80));
    expect(mediaBoxWidth(raw58), closeTo(58 * PdfPageFormat.mm, 0.01));
    expect(mediaBoxWidth(raw80), closeTo(80 * PdfPageFormat.mm, 0.01));
  });

  test('cash receipt contains store, number, total, method, change', () async {
    final raw = await rawPdf(sale(), store);
    for (final text in [
      'Toko Maju',
      '20261216-0007',
      'Rp 12.500',
      'Tunai',
      'Kembalian',
      'Rp 2.500',
      'Mie Goreng',
      'Terima kasih',
    ]) {
      expect(raw, contains(text), reason: text);
    }
    expect(raw, isNot(contains('DIBATALKAN')));
  });

  test('non-cash receipt shows the method and no change line', () async {
    final raw = await rawPdf(
        sale(method: PaymentMethod.qris, cash: null, change: null), store);
    expect(raw, contains('QRIS'));
    expect(raw, isNot(contains('Kembalian')));
  });

  test('voided sale is marked DIBATALKAN', () async {
    final raw = await rawPdf(sale(status: SaleStatus.voided), store);
    expect(raw, contains('DIBATALKAN'));
  });

  test('discount line appears only when there is a discount', () async {
    final none = await rawPdf(sale(), store);
    expect(none, isNot(contains('Diskon')));
    final withDiscount = await rawPdf(
        sale().copyWith(discountAmount: 1000, total: 11500), store);
    expect(withDiscount, contains('Diskon'));
  });
}
