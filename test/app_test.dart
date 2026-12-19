import 'package:cashier_desktop/app.dart';
import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/data/providers.dart';
import 'package:cashier_desktop/features/settings/pin_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const KasirApp(),
    ));
    await settle(tester);
  }

  testWidgets('first run goes to initial setup, not the main screens',
      (tester) async {
    await pump(tester);
    expect(find.text('Pengaturan awal'), findsOneWidget);
    expect(find.text('Penjualan'), findsNothing);
  });

  testWidgets('setup shows the recovery code once, then opens the app',
      (tester) async {
    await pump(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Nama toko'), 'Toko Maju');
    await tester.enterText(find.widgetWithText(TextField, 'PIN owner (4-6 digit)'), '123456');
    await tester.tap(find.text('Simpan'));
    await settle(tester);

    expect(find.textContaining('tidak bisa ditampilkan lagi'), findsOneWidget);
    await tester.tap(find.text('Sudah saya catat'));
    await settle(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byKey(const Key('search-field')), findsOneWidget);
  });

  testWidgets('invalid PIN in setup shows an error and stays', (tester) async {
    await pump(tester);
    await tester.enterText(find.widgetWithText(TextField, 'PIN owner (4-6 digit)'), '12');
    await tester.tap(find.text('Simpan'));
    await settle(tester);
    expect(find.text('PIN harus 4-6 digit angka'), findsOneWidget);
    expect(find.text('Pengaturan awal'), findsOneWidget);
  });

  group('configured', () {
    setUp(() async {
      await PinService(db).setup('1234');
    });

    testWidgets('shows the four destinations, sales first', (tester) async {
      await pump(tester);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect([for (final d in rail.destinations) (d.label as Text).data],
          ['Penjualan', 'Produk', 'Laporan', 'Pengaturan']);
      expect(rail.selectedIndex, 0);
      expect(find.byKey(const Key('search-field')), findsOneWidget);
    });

    testWidgets('Produk tab shows the product list', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Produk'));
      await settle(tester);
      expect(find.text('Belum ada produk'), findsOneWidget);
      // Drift schedules a zero-length timer when a watch stream is cancelled.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });

    testWidgets('Laporan and Pengaturan are locked until the PIN is entered',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('Laporan'));
      await settle(tester);
      expect(find.byKey(const Key('unlock-reports')), findsOneWidget);

      await tester.tap(find.text('Pengaturan'));
      await settle(tester);
      expect(find.byKey(const Key('unlock-settings')), findsOneWidget);
      expect(find.text('Ekspor backup'), findsNothing);

      await tester.tap(find.byKey(const Key('unlock-settings')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(find.text('Ekspor backup'), findsOneWidget);
    });

    testWidgets('leaving Pengaturan locks it again', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Pengaturan'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('unlock-settings')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('OK'));
      await settle(tester);

      await tester.tap(find.text('Penjualan'));
      await settle(tester);
      await tester.tap(find.text('Pengaturan'));
      await settle(tester);
      expect(find.byKey(const Key('unlock-settings')), findsOneWidget);
    });

    testWidgets('returning to Penjualan shows the sales screen', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Produk'));
      await settle(tester);
      await tester.tap(find.text('Penjualan'));
      await settle(tester);
      expect(find.byKey(const Key('search-field')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  });
}
