import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../sales/receipt_actions.dart';
import '../sales/receipt_pdf.dart';
import '../settings/owner_pin_gate.dart';
import 'report_export.dart';
import 'report_repository.dart';

class _ReportData {
  const _ReportData(this.summary, this.history);
  final ReportSummary summary;
  final List<Sale> history;
}

final _reportProvider =
    FutureProvider.autoDispose.family<_ReportData, DateTimeRange>((ref, range) async {
  final repo = ref.watch(reportRepositoryProvider);
  return _ReportData(await repo.summary(range), await repo.history(range));
});

DateTimeRange _dayRange(DateTime first, DateTime last) => DateTimeRange(
      start: DateTime(first.year, first.month, first.day),
      end: DateTime(last.year, last.month, last.day + 1),
    );

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _time(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Locked until the owner PIN is entered; stays unlocked while the page lives.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  bool _unlocked = false;
  late DateTimeRange _range = _dayRange(DateTime.now(), DateTime.now());

  Future<void> _unlock() async {
    if (await showOwnerPinGate(context, ref) && mounted) {
      setState(() => _unlocked = true);
    }
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(
          start: _range.start,
          end: _range.end.subtract(const Duration(days: 1))),
    );
    if (picked != null) {
      setState(() => _range = _dayRange(picked.start, picked.end));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Laporan')),
        body: Center(
          child: FilledButton.icon(
            key: const Key('unlock-reports'),
            onPressed: _unlock,
            icon: const Icon(Icons.lock_open),
            label: const Text('Buka laporan dengan PIN'),
          ),
        ),
      );
    }
    final data = ref.watch(_reportProvider(_range));
    final lastDay = _range.end.subtract(const Duration(days: 1));
    final sameDay = _range.start == DateTime(lastDay.year, lastDay.month, lastDay.day);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Laporan'),
        actions: [
          TextButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range),
            label: Text(sameDay
                ? _date(_range.start)
                : '${_date(_range.start)} - ${_date(lastDay)}'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (d) => _ReportBody(
          data: d,
          range: _range,
          onChanged: () => ref.invalidate(_reportProvider(_range)),
        ),
      ),
    );
  }
}

class _ReportBody extends ConsumerWidget {
  const _ReportBody(
      {required this.data, required this.range, required this.onChanged});
  final _ReportData data;
  final DateTimeRange range;
  final VoidCallback onChanged;

  Future<void> _save(BuildContext context, String name, String mime,
      Future<Uint8List> Function() build) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await FilePicker.saveFile(
          fileName: name, bytes: await build(), mimeType: mime);
      if (saved != null) {
        messenger.showSnackBar(const SnackBar(content: Text('Laporan disimpan')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Gagal menyimpan laporan: $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = data.summary;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('export-xlsx'),
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Ekspor Excel'),
              onPressed: () => _save(
                context,
                'laporan-${periodLabel(range).replaceAll('/', '-').replaceAll(' ', '')}.xlsx',
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                () => exportReportXlsx(data.summary, data.history, range),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('export-pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Ekspor PDF'),
              onPressed: () => _save(
                context,
                'laporan-${periodLabel(range).replaceAll('/', '-').replaceAll(' ', '')}.pdf',
                'application/pdf',
                () => exportReportPdf(data.summary, data.history, range),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _stat(context, 'Total penjualan', formatRupiah(s.totalSales), const Key('stat-total')),
            _stat(context, 'Transaksi', '${s.transactionCount}', const Key('stat-count')),
            _stat(context, 'Diskon', formatRupiah(s.totalDiscount), const Key('stat-discount')),
            _stat(context, 'Laba kotor', formatRupiah(s.grossProfit), const Key('stat-profit')),
          ],
        ),
        const SizedBox(height: 16),
        if (s.byMethod.isNotEmpty) ...[
          Text('Per metode bayar', style: Theme.of(context).textTheme.titleMedium),
          for (final e in s.byMethod.entries)
            ListTile(
              dense: true,
              title: Text(paymentMethodLabel(e.key)),
              trailing: Text(formatRupiah(e.value)),
            ),
        ],
        if (s.topProducts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Produk terlaris', style: Theme.of(context).textTheme.titleMedium),
          for (final t in s.topProducts)
            ListTile(
              dense: true,
              title: Text(t.name),
              subtitle: Text('${t.qty} terjual'),
              trailing: Text(formatRupiah(t.revenue)),
            ),
        ],
        const SizedBox(height: 8),
        Text('Riwayat transaksi', style: Theme.of(context).textTheme.titleMedium),
        if (data.history.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Belum ada transaksi pada rentang ini'),
          ),
        for (final sale in data.history)
          ListTile(
            key: Key('sale-${sale.id}'),
            title: Text(sale.receiptNumber),
            subtitle: Text('${_date(sale.createdAt)} ${_time(sale.createdAt)} · '
                '${paymentMethodLabel(sale.paymentMethod)}'),
            trailing: sale.status == SaleStatus.voided
                ? const Chip(label: Text('DIBATALKAN'))
                : Text(formatRupiah(sale.total)),
            onTap: () async {
              final changed = await showDialog<bool>(
                context: context,
                builder: (_) => _SaleDetailDialog(sale: sale),
              );
              if (changed == true) onChanged();
            },
          ),
      ],
    );
  }

  Widget _stat(BuildContext context, String label, String value, Key key) => SizedBox(
        width: 220,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.labelLarge),
                Text(value, key: key, style: Theme.of(context).textTheme.headlineSmall),
              ],
            ),
          ),
        ),
      );
}

class _SaleDetailDialog extends ConsumerWidget {
  const _SaleDetailDialog({required this.sale});
  final Sale sale;

  Future<void> _void(BuildContext context, WidgetRef ref) async {
    if (!await showOwnerPinGate(context, ref) || !context.mounted) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _VoidReasonDialog(),
    );
    if (reason == null || !context.mounted) return;
    await ref.read(saleRepositoryProvider).voidSale(sale.id, reason: reason);
    if (context.mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voided = sale.status == SaleStatus.voided;
    return AlertDialog(
      title: Text(sale.receiptNumber),
      content: SizedBox(
        width: 380,
        child: FutureBuilder<List<SaleItem>>(
          future: ref.read(saleRepositoryProvider).itemsOf(sale.id),
          builder: (context, snap) {
            final items = snap.data ?? const <SaleItem>[];
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (voided)
                  Text('DIBATALKAN: ${sale.voidReason ?? '-'}',
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                for (final i in items)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text('${i.qty} x ${i.nameSnapshot}')),
                      Text(formatRupiah(i.unitPrice * i.qty)),
                    ],
                  ),
                const Divider(),
                Text('Subtotal ${formatRupiah(sale.subtotal)}'),
                if (sale.discountAmount > 0)
                  Text('Diskon - ${formatRupiah(sale.discountAmount)}'),
                Text('Total ${formatRupiah(sale.total)}',
                    style: Theme.of(context).textTheme.titleMedium),
                Text('Bayar: ${paymentMethodLabel(sale.paymentMethod)}'),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => saveReceiptPdf(context, ref, sale),
            child: const Text('Simpan PDF')),
        if (!voided)
          TextButton(
            key: const Key('void-sale'),
            onPressed: () => _void(context, ref),
            child: Text('Batalkan', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Tutup')),
      ],
    );
  }
}

class _VoidReasonDialog extends StatefulWidget {
  const _VoidReasonDialog();

  @override
  State<_VoidReasonDialog> createState() => _VoidReasonDialogState();
}

class _VoidReasonDialogState extends State<_VoidReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _reason.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Batalkan transaksi'),
      content: TextField(
        key: const Key('void-reason'),
        controller: _reason,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Alasan (wajib)'),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali')),
        FilledButton(
          key: const Key('confirm-void'),
          onPressed: valid ? () => Navigator.pop(context, _reason.text.trim()) : null,
          child: const Text('Batalkan transaksi'),
        ),
      ],
    );
  }
}
