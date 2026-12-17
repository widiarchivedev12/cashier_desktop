import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'cart.dart';
import 'sale_repository.dart';

/// Returns the completed [Sale], or null if cancelled.
Future<Sale?> showCheckoutDialog(BuildContext context, Cart cart) =>
    showDialog<Sale>(
      context: context,
      builder: (_) => CheckoutDialog(cart: cart),
    );

String paymentLabel(PaymentMethod m) => switch (m) {
      PaymentMethod.cash => 'Tunai',
      PaymentMethod.qris => 'QRIS',
      PaymentMethod.transfer => 'Transfer',
      PaymentMethod.debit => 'Debit',
    };

class CheckoutDialog extends ConsumerStatefulWidget {
  const CheckoutDialog({super.key, required this.cart});
  final Cart cart;

  @override
  ConsumerState<CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends ConsumerState<CheckoutDialog> {
  final _cash = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  String? _error;
  bool _busy = false;

  int get _total => widget.cart.total;
  int? get _received => parseRupiah(_cash.text);

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sale = await ref.read(saleRepositoryProvider).checkout(
            widget.cart,
            method: _method,
            cashReceived: _method == PaymentMethod.cash ? _received : null,
          );
      if (mounted) Navigator.pop(context, sale);
    } on InsufficientCashException {
      if (mounted) setState(() => _error = 'Uang diterima kurang dari total');
    } on EmptyCartException {
      if (mounted) setState(() => _error = 'Keranjang kosong');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final received = _received;
    final change = received == null ? null : received - _total;
    return AlertDialog(
      title: const Text('Pembayaran'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total', style: Theme.of(context).textTheme.labelLarge),
            Text(formatRupiah(_total),
                key: const Key('checkout-total'),
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final m in PaymentMethod.values)
                  ChoiceChip(
                    label: Text(paymentLabel(m)),
                    selected: _method == m,
                    onSelected: (_) => setState(() {
                      _method = m;
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (_method == PaymentMethod.cash) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('cash-field'),
                controller: _cash,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Uang diterima',
                  suffix: TextButton(
                    onPressed: () => setState(() => _cash.text = '$_total'),
                    child: const Text('Uang pas'),
                  ),
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _confirm(),
              ),
              const SizedBox(height: 8),
              if (change != null && change >= 0)
                Text('Kembalian: ${formatRupiah(change)}',
                    key: const Key('change-text'),
                    style: Theme.of(context).textTheme.titleMedium)
              else if (change != null)
                Text('Kurang: ${formatRupiah(-change)}',
                    key: const Key('shortfall-text'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          key: const Key('confirm-payment'),
          onPressed: _busy ? null : _confirm,
          child: const Text('Selesaikan'),
        ),
      ],
    );
  }
}
