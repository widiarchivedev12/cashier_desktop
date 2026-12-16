import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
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
