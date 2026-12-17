import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'backup_service.dart';
import 'owner_pin_gate.dart';
import 'settings_repository.dart';

/// Opens the settings page behind the owner PIN. Does nothing if the PIN fails.
Future<void> openSettings(BuildContext context, WidgetRef ref) async {
  if (!await showOwnerPinGate(context, ref)) return;
  if (!context.mounted) return;
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _footer = TextEditingController();
  int _width = 58;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ref.read(settingsRepositoryProvider).load().then((s) {
      if (!mounted) return;
      setState(() {
        _name.text = s.name;
        _address.text = s.address;
        _phone.text = s.phone;
        _footer.text = s.receiptFooter;
        _width = s.receiptWidthMm;
        _loaded = true;
      });
    });
  }

  Future<void> _save() async {
    await ref.read(settingsRepositoryProvider).save(StoreSettings(
          name: _name.text.trim(),
          address: _address.text.trim(),
          phone: _phone.text.trim(),
          receiptFooter: _footer.text.trim(),
          receiptWidthMm: _width,
        ));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Pengaturan disimpan')));
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _exportBackup() async {
    if (!await showOwnerPinGate(context, ref) || !mounted) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = 'kasir-backup-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}.db';
    final dir = Directory.systemTemp.createTempSync('kasir_export_');
    try {
      final temp = '${dir.path}${Platform.pathSeparator}$name';
      await ref.read(backupServiceProvider).exportTo(temp);
      final saved = await FilePicker.saveFile(
        fileName: name,
        bytes: await File(temp).readAsBytes(),
      );
      if (saved != null && mounted) _toast('Backup disimpan');
    } catch (e) {
      if (mounted) _toast('Gagal membuat backup: $e');
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  Future<void> _restoreBackup() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['db'],
    );
    final path = file?.path;
    if (path == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pulihkan backup?'),
        content: const Text(
            'Semua data saat ini (produk, transaksi, pengaturan, dan PIN) '
            'akan DIGANTI dengan isi file backup. Tindakan ini tidak bisa dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ganti data')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!await showOwnerPinGate(context, ref) || !mounted) return;
    final result = await ref.read(backupServiceProvider).restoreFrom(path);
    if (!mounted) return;
    switch (result) {
      case RestoreResult.ok:
        _toast('Backup dipulihkan');
      case RestoreResult.invalidFile:
        _toast('File bukan backup kasir yang valid. Data tidak diubah');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nama toko')),
                TextField(controller: _address, decoration: const InputDecoration(labelText: 'Alamat')),
                TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Telepon')),
                TextField(controller: _footer, decoration: const InputDecoration(labelText: 'Catatan kaki struk')),
                const SizedBox(height: 16),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 58, label: Text('Struk 58 mm')),
                    ButtonSegment(value: 80, label: Text('Struk 80 mm')),
                  ],
                  selected: {_width},
                  onSelectionChanged: (v) => setState(() => _width = v.first),
                ),
                const SizedBox(height: 24),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(onPressed: _save, child: const Text('Simpan')),
                ),
                const Divider(height: 48),
                Text('Backup', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('export-backup'),
                      onPressed: _exportBackup,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Ekspor backup'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('restore-backup'),
                      onPressed: _restoreBackup,
                      icon: const Icon(Icons.restore),
                      label: const Text('Pulihkan backup'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// First-run setup: store name + PIN, then the one-time recovery code.
class InitialSetupPage extends ConsumerStatefulWidget {
  const InitialSetupPage({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  ConsumerState<InitialSetupPage> createState() => _InitialSetupPageState();
}

class _InitialSetupPageState extends ConsumerState<InitialSetupPage> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  String? _recoveryCode;
  String? _error;

  Future<void> _submit() async {
    try {
      final code = await ref.read(pinServiceProvider).setup(_pin.text);
      final repo = ref.read(settingsRepositoryProvider);
      await repo.save((await repo.load()).copyWith(name: _name.text.trim()));
      if (mounted) setState(() => _recoveryCode = code);
    } on ArgumentError {
      setState(() => _error = 'PIN harus 4-6 digit angka');
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _recoveryCode;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan awal')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: code == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nama toko')),
                    TextField(
                      controller: _pin,
                      obscureText: true,
                      maxLength: 6,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'PIN owner (4-6 digit)'),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (_error != null)
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _submit, child: const Text('Simpan')),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Kode pemulihan Anda:'),
                    SelectableText(code,
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 12),
                    const Text(
                      'Catat sekarang, tidak bisa ditampilkan lagi. '
                      'Kode ini dibutuhkan bila PIN lupa.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: widget.onDone, child: const Text('Sudah saya catat')),
                  ],
                ),
        ),
      ),
    );
  }
}
