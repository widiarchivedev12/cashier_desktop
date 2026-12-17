import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../sales/receipt_pdf.dart' show paymentMethodLabel;
import 'report_repository.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';
String _dateTime(DateTime d) => '${_date(d)} ${_two(d.hour)}:${_two(d.minute)}';

/// `[start, end)` shown to people as first day - last day.
String periodLabel(DateTimeRange r) {
  final last = r.end.subtract(const Duration(days: 1));
  final first = DateTime(r.start.year, r.start.month, r.start.day);
  final lastDay = DateTime(last.year, last.month, last.day);
  return first == lastDay ? _date(first) : '${_date(first)} - ${_date(lastDay)}';
}

String _statusLabel(Sale s) =>
    s.status == SaleStatus.voided ? 'Dibatalkan' : 'Selesai';

/// Two sheets: "Ringkasan" and "Transaksi". Money cells are numbers.
Future<Uint8List> exportReportXlsx(
    ReportSummary s, List<Sale> sales, DateTimeRange r) async {
  final excel = Excel.createExcel();
  final defaultName = excel.getDefaultSheet()!;
  excel.rename(defaultName, 'Ringkasan');
  final summary = excel['Ringkasan'];
  final tx = excel['Transaksi'];

  void kv(String label, CellValue value) =>
      summary.appendRow([TextCellValue(label), value]);

  summary.appendRow([TextCellValue('Laporan Penjualan')]);
  kv('Periode', TextCellValue(periodLabel(r)));
  summary.appendRow([]);
  kv('Total penjualan', IntCellValue(s.totalSales));
  kv('Jumlah transaksi', IntCellValue(s.transactionCount));
  kv('Total diskon', IntCellValue(s.totalDiscount));
  kv('Laba kotor', IntCellValue(s.grossProfit));
  summary.appendRow([]);
  summary.appendRow([TextCellValue('Per metode bayar')]);
  for (final e in s.byMethod.entries) {
    kv(paymentMethodLabel(e.key), IntCellValue(e.value));
  }
  summary.appendRow([]);
  summary.appendRow([
    TextCellValue('Produk terlaris'),
    TextCellValue('Terjual'),
    TextCellValue('Omzet'),
  ]);
  for (final t in s.topProducts) {
    summary.appendRow([
      TextCellValue(t.name),
      IntCellValue(t.qty),
      IntCellValue(t.revenue),
    ]);
  }

  tx.appendRow([
    for (final h in ['No. Struk', 'Tanggal', 'Metode', 'Subtotal', 'Diskon', 'Total', 'Status'])
      TextCellValue(h),
  ]);
  for (final sale in sales) {
    tx.appendRow([
      TextCellValue(sale.receiptNumber),
      TextCellValue(_dateTime(sale.createdAt)),
      TextCellValue(paymentMethodLabel(sale.paymentMethod)),
      IntCellValue(sale.subtotal),
      IntCellValue(sale.discountAmount),
      IntCellValue(sale.total),
      TextCellValue(_statusLabel(sale)),
    ]);
  }

  return Uint8List.fromList(excel.encode()!);
}

/// A4 report: summary on top, transaction table below (paginated).
Future<Uint8List> exportReportPdf(
  ReportSummary s,
  List<Sale> sales,
  DateTimeRange r, {
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress);
  final title = pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold);
  final heading = pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold);

  pw.Widget kv(String k, String v) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [pw.Text(k), pw.Text(v)],
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    build: (_) => [
      pw.Text('Laporan Penjualan', style: title),
      pw.Text('Periode: ${periodLabel(r)}'),
      pw.SizedBox(height: 12),
      kv('Total penjualan', formatRupiah(s.totalSales)),
      kv('Jumlah transaksi', '${s.transactionCount}'),
      kv('Total diskon', formatRupiah(s.totalDiscount)),
      kv('Laba kotor', formatRupiah(s.grossProfit)),
      if (s.byMethod.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text('Per metode bayar', style: heading),
        for (final e in s.byMethod.entries)
          kv(paymentMethodLabel(e.key), formatRupiah(e.value)),
      ],
      if (s.topProducts.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text('Produk terlaris', style: heading),
        for (final t in s.topProducts)
          kv('${t.name} (${t.qty})', formatRupiah(t.revenue)),
      ],
      pw.SizedBox(height: 14),
      pw.Text('Transaksi', style: heading),
      pw.SizedBox(height: 4),
      pw.TableHelper.fromTextArray(
        headers: const ['No. Struk', 'Tanggal', 'Metode', 'Total', 'Status'],
        data: [
          for (final sale in sales)
            [
              sale.receiptNumber,
              _dateTime(sale.createdAt),
              paymentMethodLabel(sale.paymentMethod),
              formatRupiah(sale.total),
              _statusLabel(sale),
            ],
        ],
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 9),
        cellAlignments: {3: pw.Alignment.centerRight},
      ),
    ],
  ));
  return doc.save();
}
