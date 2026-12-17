import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../settings/settings_repository.dart';

/// Roll-paper page: [widthMm] wide (58 or 80, otherwise 58), height follows
/// the content.
PdfPageFormat receiptPageFormat(int widthMm) {
  final mm = PdfPageFormat.mm;
  final w = widthMm == 80 ? 80.0 : 58.0;
  return PdfPageFormat(w * mm, double.infinity, marginAll: 3 * mm);
}

String paymentMethodLabel(PaymentMethod m) => switch (m) {
      PaymentMethod.cash => 'Tunai',
      PaymentMethod.qris => 'QRIS',
      PaymentMethod.transfer => 'Transfer',
      PaymentMethod.debit => 'Debit',
    };

String _two(int n) => n.toString().padLeft(2, '0');

String _formatDateTime(DateTime t) =>
    '${_two(t.day)}/${_two(t.month)}/${t.year} ${_two(t.hour)}:${_two(t.minute)}';

/// Builds a thermal-style receipt. Uses the built-in PDF font, so text outside
/// Latin-1 (e.g. emoji in a store name) is not rendered.
Future<Uint8List> buildReceiptPdf(
  Sale sale,
  List<SaleItem> items,
  StoreSettings store, {
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress);
  final voided = sale.status == SaleStatus.voided;

  const base = pw.TextStyle(fontSize: 8);
  final bold = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold);

  pw.Widget row(String left, String right, {pw.TextStyle? style}) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(left, style: style ?? base),
          pw.Text(right, style: style ?? base),
        ],
      );

  pw.Widget center(String text, {pw.TextStyle? style}) => pw.Center(
        child: pw.Text(text, style: style ?? base, textAlign: pw.TextAlign.center),
      );

  final divider = pw.Divider(thickness: 0.5, height: 6);

  doc.addPage(pw.Page(
    pageFormat: receiptPageFormat(store.receiptWidthMm),
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (voided)
          center('DIBATALKAN',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        if (store.name.isNotEmpty)
          center(store.name,
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        if (store.address.isNotEmpty) center(store.address),
        if (store.phone.isNotEmpty) center(store.phone),
        divider,
        row('No', sale.receiptNumber),
        row('Tanggal', _formatDateTime(sale.createdAt)),
        divider,
        for (final item in items) ...[
          pw.Text(item.nameSnapshot, style: base),
          row('  ${item.qty} x ${formatRupiah(item.unitPrice)}',
              formatRupiah(item.unitPrice * item.qty)),
        ],
        divider,
        row('Subtotal', formatRupiah(sale.subtotal)),
        if (sale.discountAmount > 0)
          row('Diskon', '- ${formatRupiah(sale.discountAmount)}'),
        row('Total', formatRupiah(sale.total), style: bold),
        row('Bayar', paymentMethodLabel(sale.paymentMethod)),
        if (sale.paymentMethod == PaymentMethod.cash &&
            sale.cashReceived != null) ...[
          row('Tunai', formatRupiah(sale.cashReceived!)),
          row('Kembalian', formatRupiah(sale.changeAmount ?? 0)),
        ],
        if (voided && sale.voidReason != null) ...[
          divider,
          pw.Text('Alasan batal: ${sale.voidReason}', style: base),
        ],
        if (store.receiptFooter.isNotEmpty) ...[
          divider,
          center(store.receiptFooter),
        ],
      ],
    ),
  ));

  return doc.save();
}
