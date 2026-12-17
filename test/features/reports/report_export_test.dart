import 'dart:convert';

import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/features/reports/report_export.dart';
import 'package:cashier_desktop/features/reports/report_repository.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

Sale sale(int id, int total, PaymentMethod m,
        {SaleStatus status = SaleStatus.completed, int discount = 0}) =>
    Sale(
      id: id,
      receiptNumber: '20261216-000$id',
      createdAt: DateTime(2026, 12, 16, 8 + id),
      status: status,
      subtotal: total + discount,
      discountAmount: discount,
      total: total,
      paymentMethod: m,
      cashReceived: null,
      changeAmount: null,
      voidReason: null,
      voidedAt: null,
    );

final sales = [
  sale(1, 12500, PaymentMethod.cash),
  sale(2, 4500, PaymentMethod.qris, discount: 500),
  sale(3, 10000, PaymentMethod.cash),
  sale(4, 50000, PaymentMethod.transfer, status: SaleStatus.voided),
];

const summary = ReportSummary(
  totalSales: 27000,
  transactionCount: 3,
  totalDiscount: 500,
  grossProfit: 13000,
  byMethod: {PaymentMethod.cash: 22500, PaymentMethod.qris: 4500},
  topProducts: [
    TopProduct(name: 'Mie Goreng', qty: 5, revenue: 17500),
    TopProduct(name: 'Teh', qty: 3, revenue: 9000),
  ],
);

final range = DateTimeRange(
    start: DateTime(2026, 12, 16), end: DateTime(2026, 12, 18));

String text(Data? d) => d?.value?.toString() ?? '';

void main() {
  group('xlsx', () {
    late Excel excel;
    setUp(() async {
      excel = Excel.decodeBytes(await exportReportXlsx(summary, sales, range));
    });

    test('has the Ringkasan and Transaksi sheets', () {
      expect(excel.tables.keys, containsAll(['Ringkasan', 'Transaksi']));
    });

    test('transaction rows equal the input count (plus header)', () {
      final rows = excel['Transaksi'].rows;
      expect(rows.length, sales.length + 1);
      expect(text(rows.first.first), contains('Struk'));
      expect(text(rows[1].first), '20261216-0001');
    });

    test('totals are numeric cells, not text', () {
      final rows = excel['Transaksi'].rows;
      final totalCol = rows.first.indexWhere((c) => text(c) == 'Total');
      expect(rows[1][totalCol]!.value, isA<IntCellValue>());
      expect((rows[1][totalCol]!.value as IntCellValue).value, 12500);
    });

    test('voided sale is labelled in the Status column', () {
      final rows = excel['Transaksi'].rows;
      final statusCol = rows.first.indexWhere((c) => text(c) == 'Status');
      expect(text(rows[4][statusCol]), 'Dibatalkan');
      expect(text(rows[1][statusCol]), 'Selesai');
    });

    test('summary total cell equals totalSales as a number', () {
      final rows = excel['Ringkasan'].rows;
      final row = rows.firstWhere((r) => text(r.first) == 'Total penjualan');
      final cell = row[1]!.value;
      expect(cell, isA<IntCellValue>());
      expect((cell as IntCellValue).value, summary.totalSales);
    });

    test('summary lists period, counts, methods and top products', () {
      final all = excel['Ringkasan']
          .rows
          .expand((r) => r)
          .map(text)
          .toList();
      expect(all, contains('Jumlah transaksi'));
      expect(all, contains('Laba kotor'));
      expect(all, contains('Tunai'));
      expect(all, contains('QRIS'));
      expect(all, contains('Mie Goreng'));
      expect(all.any((t) => t.contains('16/12/2026') && t.contains('17/12/2026')),
          isTrue);
    });
  });

  group('pdf', () {
    test('starts with %PDF and is non-empty', () async {
      final bytes = await exportReportPdf(summary, sales, range);
      expect(bytes, isNotEmpty);
      expect(latin1.decode(bytes.sublist(0, 4)), '%PDF');
    });

    test('contains the date range and key figures', () async {
      final raw = latin1.decode(
          await exportReportPdf(summary, sales, range, compress: false));
      final words = RegExp(r'\[\((.*?)\)\]TJ')
          .allMatches(raw)
          .map((m) => m.group(1)!)
          .join(' ');
      expect(words, contains('16/12/2026'));
      expect(words, contains('17/12/2026'));
      expect(words, contains('Rp 27.000'));
      expect(words, contains('20261216-0001'));
    });

    test('many transactions paginate without error', () async {
      final many = [
        for (var i = 1; i <= 200; i++) sale(i, 1000 * i, PaymentMethod.cash),
      ];
      final bytes = await exportReportPdf(summary, many, range);
      expect(latin1.decode(bytes.sublist(0, 4)), '%PDF');
    });

    test('empty report still produces a PDF and xlsx', () async {
      const empty = ReportSummary(
          totalSales: 0,
          transactionCount: 0,
          totalDiscount: 0,
          grossProfit: 0,
          byMethod: {},
          topProducts: []);
      final pdf = await exportReportPdf(empty, const [], range);
      expect(latin1.decode(pdf.sublist(0, 4)), '%PDF');
      final xlsx = Excel.decodeBytes(await exportReportXlsx(empty, const [], range));
      expect(xlsx['Transaksi'].rows.length, 1);
    });
  });
}
