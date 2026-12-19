import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// Asks for the owner PIN. Returns true only when the PIN is correct.
Future<bool> showOwnerPinGate(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PinDialog(ref: ref),
  );
  return ok ?? false;
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.ref});
  final WidgetRef ref;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  final _code = TextEditingController();
  final _newPin = TextEditingController();
  bool _recovery = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _code.dispose();
    _newPin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final service = widget.ref.read(pinServiceProvider);
    if (_recovery) {
      try {
        final ok = await service.resetWithRecoveryCode(_code.text, _newPin.text);
        if (!mounted) return;
        if (ok) {
          Navigator.pop(context, true);
        } else {
          setState(() => _error = 'Kode pemulihan salah');
        }
      } on ArgumentError {
        setState(() => _error = 'PIN baru harus 4-6 digit angka');
      }
      return;
    }
    final ok = await service.verify(_pin.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _error = 'PIN salah';
        _pin.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_recovery ? 'Atur ulang PIN' : 'Masukkan PIN owner'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_recovery)
              TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'PIN'),
                onSubmitted: (_) => _submit(),
              )
            else ...[
              TextField(
                controller: _code,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Kode pemulihan'),
              ),
              TextField(
                controller: _newPin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'PIN baru'),
                onSubmitted: (_) => _submit(),
              ),
            ],
            if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _recovery = !_recovery;
            _error = null;
          }),
          child: Text(_recovery ? 'Kembali' : 'Lupa PIN?'),
        ),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}

/// Shows [child] only after the owner PIN was entered. The lock is per widget
/// instance, so leaving the page and coming back asks for the PIN again.
class OwnerLock extends ConsumerStatefulWidget {
  const OwnerLock({
    super.key,
    required this.title,
    required this.buttonLabel,
    required this.unlockKey,
    required this.child,
  });

  final String title;
  final String buttonLabel;
  final Key unlockKey;
  final Widget child;

  @override
  ConsumerState<OwnerLock> createState() => _OwnerLockState();
}

class _OwnerLockState extends ConsumerState<OwnerLock> {
  bool _unlocked = false;

  Future<void> _unlock() async {
    if (await showOwnerPinGate(context, ref) && mounted) {
      setState(() => _unlocked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked) return widget.child;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: FilledButton.icon(
          key: widget.unlockKey,
          onPressed: _unlock,
          icon: const Icon(Icons.lock_open),
          label: Text(widget.buttonLabel),
        ),
      ),
    );
  }
}
