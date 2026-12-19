import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../settings/owner_pin_gate.dart';
import 'product_form.dart';
import 'product_import.dart';
import 'product_repository.dart';

class ProductsPage extends ConsumerStatefulWidget {
  const ProductsPage({super.key});

  @override
  ConsumerState<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends ConsumerState<ProductsPage> {
  String _query = '';

  void _toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _add() async {
    final input = await showProductForm(context);
    if (input == null) return;
    try {
      await ref.read(productRepositoryProvider).create(input);
    } on DuplicateBarcodeException catch (e) {
      _toast('$e');
    }
  }

  Future<void> _downloadSample() async {
    final saved = await FilePicker.saveFile(
      fileName: 'contoh_produk.csv',
      bytes: Uint8List.fromList(utf8.encode(sampleProductsCsv)),
      mimeType: 'text/csv',
    );
    if (saved != null) _toast('Contoh file disimpan');
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'xlsx'],
    );
    if (file == null) return;
    final importer = ref.read(productImporterProvider);
    final preview =
        importer.parse(await file.readAsBytes(), fileName: file.name);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ImportPreviewDialog(preview: preview),
    );
    if (confirmed != true || !mounted) return;
    if (await importer.willChangePrices(preview)) {
      if (!mounted || !await showOwnerPinGate(context, ref)) return;
    }
    final result = await importer.commit(preview);
    _toast('Impor selesai: ${result.created} baru, ${result.updated} diperbarui, '
        '${result.skipped} baris dilewati');
  }

  Future<void> _edit(Product p) async {
    final input = await showProductForm(context, product: p);
    if (input == null || !mounted) return;
    // Changing a price needs the owner PIN; name/stock/barcode edits do not.
    final priceChanged =
        input.sellPrice != p.sellPrice || input.costPrice != p.costPrice;
    if (priceChanged && !await showOwnerPinGate(context, ref)) return;
    try {
      await ref.read(productRepositoryProvider).update(p.id, input);
    } on DuplicateBarcodeException catch (e) {
      _toast('$e');
    }
  }

  Future<void> _deactivate(Product p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nonaktifkan produk?'),
        content: Text('${p.name} tidak akan muncul lagi di penjualan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Nonaktifkan')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!await showOwnerPinGate(context, ref)) return;
    await ref.read(productRepositoryProvider).deactivate(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(_productsProvider(_query));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Produk'),
        actions: [
          TextButton.icon(
            onPressed: _downloadSample,
            icon: const Icon(Icons.download),
            label: const Text('Unduh contoh file'),
          ),
          TextButton.icon(
            onPressed: _import,
            icon: const Icon(Icons.upload_file),
            label: const Text('Impor CSV/Excel'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Tambah produk'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari nama atau barcode',
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: products.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (list) => list.isEmpty
                  ? const Center(child: Text('Belum ada produk'))
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = list[i];
                        return ListTile(
                          title: Text(p.name),
                          subtitle: Text([
                            if (p.barcode != null) p.barcode!,
                            if (p.trackStock) 'Stok ${p.stockQty}',
                          ].join(' · ')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(formatRupiah(p.sellPrice)),
                              IconButton(
                                tooltip: 'Nonaktifkan',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _deactivate(p),
                              ),
                            ],
                          ),
                          onTap: () => _edit(p),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Re-queries when the search text changes, and when the product list changes.
final _productsProvider =
    StreamProvider.family<List<Product>, String>((ref, query) {
  final repo = ref.watch(productRepositoryProvider);
  return repo.watchActive().asyncMap((_) => repo.search(query));
});

class _ImportPreviewDialog extends StatelessWidget {
  const _ImportPreviewDialog({required this.preview});
  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pratinjau impor'),
      content: SizedBox(
        width: 460,
        height: 320,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${preview.valid.length} baris siap diimpor, '
                '${preview.errors.length} baris bermasalah'),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final e in preview.errors)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.error_outline, color: Colors.red),
                      title: Text(e.rowNumber == 0 ? e.message : 'Baris ${e.rowNumber}: ${e.message}'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(
          onPressed: preview.valid.isEmpty ? null : () => Navigator.pop(context, true),
          child: const Text('Impor'),
        ),
      ],
    );
  }
}
