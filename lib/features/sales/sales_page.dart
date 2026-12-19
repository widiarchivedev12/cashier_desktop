import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../products/product_form.dart';
import '../products/product_repository.dart';
import 'cart.dart';
import 'cart_controller.dart';
import 'checkout_dialog.dart';
import 'receipt_actions.dart';
import 'sale_repository.dart';

class SalesPage extends ConsumerStatefulWidget {
  const SalesPage({super.key});

  @override
  ConsumerState<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends ConsumerState<SalesPage> {
  final _search = TextEditingController();
  final _discount = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _discount.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  void _refocus() => WidgetsBinding.instance
      .addPostFrameCallback((_) => _searchFocus.requestFocus());

  Future<void> _submit(String text) async {
    final q = text.trim();
    if (q.isEmpty) {
      _refocus();
      return;
    }
    // Clear before the lookup: a scanner may already be typing the next code.
    _search.clear();
    final result = await ref.read(cartControllerProvider.notifier).submitQuery(q);
    if (!mounted) return;
    switch (result) {
      case ScanAdded():
        break;
      case ScanNotFound():
        if (looksLikeBarcode(q)) {
          await _offerAddProduct(q);
        } else {
          _search.text = q; // let the person fix the typo
          _toast('Produk "$q" tidak ditemukan');
        }
      case ScanMultiple(:final products):
        final picked = await _pickProduct(products);
        if (picked != null) {
          ref.read(cartControllerProvider.notifier).add(picked);
        } else {
          _search.text = q;
        }
    }
    _refocus();
  }

  Future<void> _offerAddProduct(String barcode) async {
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Barcode belum terdaftar'),
        content: Text('Barcode belum terdaftar. Tambah produk?\n$barcode'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tidak')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tambah produk')),
        ],
      ),
    );
    if (add != true || !mounted) return;
    final input = await showProductForm(context, initialBarcode: barcode);
    if (input == null || !mounted) return;
    try {
      final id = await ref.read(productRepositoryProvider).create(input);
      final product = await (ref.read(databaseProvider).select(
              ref.read(databaseProvider).products)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      ref.read(cartControllerProvider.notifier).add(product);
    } on DuplicateBarcodeException catch (e) {
      _toast('$e');
    }
  }

  Future<Product?> _pickProduct(List<Product> products) => showDialog<Product>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Pilih produk'),
          children: [
            for (final p in products)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, p),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [Text(p.name), Text(formatRupiah(p.sellPrice))],
                ),
              ),
          ],
        ),
      );

  Future<void> _pay() async {
    final cart = ref.read(cartControllerProvider);
    if (cart.isEmpty) return;
    final sale = await showCheckoutDialog(context, cart);
    if (sale == null || !mounted) {
      _refocus();
      return;
    }
    ref.read(cartControllerProvider.notifier).clear();
    _discount.clear();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Transaksi berhasil'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('No. struk ${sale.receiptNumber}'),
            Text('Total ${formatRupiah(sale.total)}'),
            if (sale.changeAmount != null)
              Text('Kembalian ${formatRupiah(sale.changeAmount!)}',
                  style: Theme.of(ctx).textTheme.titleLarge),
          ],
        ),
        actions: [
          TextButton(
              key: const Key('save-receipt-pdf'),
              onPressed: () => saveReceiptPdf(context, ref, sale),
              child: const Text('Simpan PDF')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Selesai')),
        ],
      ),
    );
    _refocus();
  }

  Future<void> _hold() async {
    final cart = ref.read(cartControllerProvider);
    if (cart.isEmpty) return;
    await ref.read(saleRepositoryProvider).holdCart(cart);
    ref.read(cartControllerProvider.notifier).clear();
    _discount.clear();
    if (mounted) _toast('Transaksi ditahan');
    _refocus();
  }

  Future<void> _showHeld() async {
    final repo = ref.read(saleRepositoryProvider);
    final held = await repo.listHeld();
    if (!mounted) return;
    if (held.isEmpty) {
      _toast('Tidak ada transaksi yang ditahan');
      return;
    }
    final picked = await showDialog<HeldCartSummary>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Transaksi ditahan'),
        children: [
          for (final h in held)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, h),
              child: Text('${h.label ?? 'Tahanan #${h.id}'} · '
                  '${h.itemCount} item · ${formatRupiah(h.total)}'),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    if (!ref.read(cartControllerProvider).isEmpty) {
      _toast('Selesaikan atau tahan keranjang saat ini dulu');
      return;
    }
    final cart = await repo.resumeHeld(picked.id);
    ref.read(cartControllerProvider.notifier).replace(cart);
    _discount.text = switch (cart.discount) {
      AmountDiscount(:final rupiah) => '$rupiah',
      PercentDiscount(:final percent) => '$percent%',
      NoDiscount() => '',
    };
    _refocus();
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartControllerProvider);
    final notifier = ref.read(cartControllerProvider.notifier);
    final discountOk = parseDiscountInput(_discount.text) != null;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f12): _pay,
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Penjualan'),
          actions: [
            TextButton.icon(
              key: const Key('held-button'),
              onPressed: _showHeld,
              icon: const Icon(Icons.pause_circle_outline),
              label: const Text('Tahanan'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      key: const Key('search-field'),
                      controller: _search,
                      focusNode: _searchFocus,
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.qr_code_scanner),
                        hintText: 'Scan barcode atau ketik nama produk, lalu Enter',
                      ),
                      onSubmitted: _submit,
                    ),
                  ),
                  Expanded(
                    child: cart.isEmpty
                        ? const Center(child: Text('Keranjang kosong'))
                        : ListView.separated(
                            itemCount: cart.lines.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final l = cart.lines[i];
                              return ListTile(
                                title: Text(l.name),
                                subtitle: Text(formatRupiah(l.unitPrice)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline),
                                      onPressed: () =>
                                          notifier.setQty(l.productId, l.qty - 1),
                                    ),
                                    Text('${l.qty}'),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline),
                                      onPressed: () =>
                                          notifier.setQty(l.productId, l.qty + 1),
                                    ),
                                    SizedBox(
                                      width: 110,
                                      child: Text(formatRupiah(l.lineTotal),
                                          textAlign: TextAlign.right),
                                    ),
                                    IconButton(
                                      tooltip: 'Hapus',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => notifier.remove(l.productId),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            SizedBox(
              width: 320,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _row('Subtotal', formatRupiah(cart.subtotal)),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('discount-field'),
                      controller: _discount,
                      decoration: InputDecoration(
                        labelText: 'Diskon (Rp atau %)',
                        hintText: '5000 atau 10%',
                        errorText: discountOk ? null : 'Isi nominal atau persen',
                      ),
                      onChanged: (v) {
                        final d = parseDiscountInput(v);
                        notifier.setDiscount(d ?? const Discount.none());
                        setState(() {});
                      },
                    ),
                    _row('Potongan', '- ${formatRupiah(cart.discountAmount)}'),
                    const Divider(),
                    _row('Total', formatRupiah(cart.total),
                        key: const Key('cart-total'), big: true),
                    const Spacer(),
                    OutlinedButton(
                      key: const Key('hold-button'),
                      onPressed: cart.isEmpty ? null : _hold,
                      child: const Text('Tahan'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      key: const Key('pay-button'),
                      onPressed: cart.isEmpty ? null : _pay,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Bayar (F12)'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, {Key? key, bool big = false}) {
    final style = big
        ? Theme.of(context).textTheme.headlineSmall
        : Theme.of(context).textTheme.bodyLarge;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: style),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(value, key: key, style: style),
          ),
        ),
      ],
    );
  }
}
