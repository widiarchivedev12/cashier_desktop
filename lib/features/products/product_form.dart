import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import 'product_repository.dart';

/// Add/edit dialog. Returns the entered input, or null if cancelled.
/// [initialBarcode] pre-fills a new product (e.g. from an unknown scan).
Future<ProductInput?> showProductForm(
  BuildContext context, {
  Product? product,
  String? initialBarcode,
}) =>
    showDialog<ProductInput>(
      context: context,
      builder: (_) => ProductForm(product: product, initialBarcode: initialBarcode),
    );

class ProductForm extends StatefulWidget {
  const ProductForm({super.key, this.product, this.initialBarcode});
  final Product? product;
  final String? initialBarcode;

  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.product?.name ?? '');
  late final _barcode = TextEditingController(
      text: widget.product?.barcode ?? widget.initialBarcode ?? '');
  late final _sell =
      TextEditingController(text: _initial(widget.product?.sellPrice));
  late final _cost =
      TextEditingController(text: _initial(widget.product?.costPrice));
  late final _stock =
      TextEditingController(text: '${widget.product?.stockQty ?? 0}');
  late bool _trackStock = widget.product?.trackStock ?? false;

  static String _initial(int? v) => v == null ? '' : '$v';

  String? _price(String? v) => parseRupiah(v ?? '') == null ? 'Isi angka ≥ 0' : null;

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      ProductInput(
        name: _name.text.trim(),
        barcode: _barcode.text.trim(),
        sellPrice: parseRupiah(_sell.text)!,
        costPrice: parseRupiah(_cost.text)!,
        trackStock: _trackStock,
        stockQty: int.tryParse(_stock.text.trim()) ?? 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.product == null ? 'Tambah produk' : 'Ubah produk'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Nama'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Nama wajib diisi' : null,
                ),
                // A USB scanner types the code and presses Enter; swallow the
                // Enter so it does not submit the form.
                TextFormField(
                  controller: _barcode,
                  decoration: const InputDecoration(labelText: 'Barcode (opsional)'),
                  onFieldSubmitted: (_) {},
                ),
                TextFormField(
                  controller: _sell,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga jual'),
                  validator: _price,
                ),
                TextFormField(
                  controller: _cost,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga modal'),
                  validator: _price,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Lacak stok'),
                  value: _trackStock,
                  onChanged: (v) => setState(() => _trackStock = v),
                ),
                if (_trackStock)
                  TextFormField(
                    controller: _stock,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'-?\d*'))],
                    decoration: const InputDecoration(labelText: 'Stok'),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}
