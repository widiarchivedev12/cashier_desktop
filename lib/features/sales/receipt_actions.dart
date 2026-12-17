import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'receipt_pdf.dart';

/// Builds the receipt for [sale] and asks where to save it.
Future<void> saveReceiptPdf(
    BuildContext context, WidgetRef ref, Sale sale) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final items = await ref.read(saleRepositoryProvider).itemsOf(sale.id);
    final store = await ref.read(settingsRepositoryProvider).load();
    final bytes = await buildReceiptPdf(sale, items, store);
    final saved = await FilePicker.saveFile(
      fileName: 'struk-${sale.receiptNumber}.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
    );
    if (saved != null) {
      messenger.showSnackBar(const SnackBar(content: Text('Struk disimpan')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Gagal menyimpan struk: $e')));
  }
}
