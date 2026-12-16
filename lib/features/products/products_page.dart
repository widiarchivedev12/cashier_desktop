import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../settings/owner_pin_gate.dart';
import 'product_form.dart';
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
      appBar: AppBar(title: const Text('Produk')),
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
