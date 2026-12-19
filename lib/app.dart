import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/providers.dart';
import 'features/products/products_page.dart';
import 'features/reports/reports_page.dart';
import 'features/sales/sales_page.dart';
import 'features/settings/owner_pin_gate.dart';
import 'features/settings/settings_page.dart';

final _isConfiguredProvider =
    FutureProvider<bool>((ref) => ref.watch(pinServiceProvider).isConfigured);

class KasirApp extends StatelessWidget {
  const KasirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kasir Offline',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const _Root(),
    );
  }
}

/// First run (no PIN yet) goes to setup; otherwise the main shell.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(_isConfiguredProvider);
    return configured.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Gagal membuka database: $e'))),
      data: (ok) => ok
          ? const MainShell()
          : InitialSetupPage(onDone: () => ref.invalidate(_isConfiguredProvider)),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  static const _destinations = [
    (Icons.point_of_sale, 'Penjualan'),
    (Icons.inventory_2_outlined, 'Produk'),
    (Icons.bar_chart, 'Laporan'),
    (Icons.settings_outlined, 'Pengaturan'),
  ];

  // Only the selected page is built, so Laporan and Pengaturan lock again
  // whenever the owner leaves them. The cart lives in a provider and survives.
  Widget _page() => switch (_index) {
        0 => const SalesPage(),
        1 => const ProductsPage(),
        2 => const ReportsPage(),
        _ => const OwnerLock(
            title: 'Pengaturan',
            buttonLabel: 'Buka pengaturan dengan PIN',
            unlockKey: Key('unlock-settings'),
            child: SettingsPage(),
          ),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final (icon, label) in _destinations)
                NavigationRailDestination(icon: Icon(icon), label: Text(label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: KeyedSubtree(key: ValueKey(_index), child: _page())),
        ],
      ),
    );
  }
}
