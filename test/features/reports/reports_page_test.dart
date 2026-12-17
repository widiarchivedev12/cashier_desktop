import 'package:cashier_desktop/data/app_database.dart';
import 'package:cashier_desktop/data/providers.dart';
import 'package:cashier_desktop/features/products/product_repository.dart';
import 'package:cashier_desktop/features/reports/reports_page.dart';
import 'package:cashier_desktop/features/sales/cart.dart';
import 'package:cashier_desktop/features/sales/sale_repository.dart';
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

  Future<int> seed(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      await PinService(db).setup('1234');
      final repo = ProductRepository(db);
      final id = await repo.create(const ProductInput(
          name: 'Mie', sellPrice: 3500, costPrice: 2800));
      final p = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
      final sale = await SaleRepository(db).checkout(const Cart().add(p),
          method: PaymentMethod.qris);
      return sale.id;
    }))!;
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ReportsPage()),
    ));
  }

  Future<void> unlock(WidgetTester tester, String pin) async {
    await tester.tap(find.byKey(const Key('unlock-reports')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), pin);
    await tester.tap(find.text('OK'));
    await settle(tester);
  }

  testWidgets('locked until the right PIN is entered', (tester) async {
    await seed(tester);
    await pump(tester);
    expect(find.byKey(const Key('stat-total')), findsNothing);

    await unlock(tester, '9999');
    expect(find.text('PIN salah'), findsOneWidget);
    expect(find.byKey(const Key('stat-total')), findsNothing);
  });

  testWidgets('correct PIN shows today\'s summary and history', (tester) async {
    await seed(tester);
    await pump(tester);
    await unlock(tester, '1234');
    expect(tester.widget<Text>(find.byKey(const Key('stat-total'))).data, 'Rp 3.500');
    expect(tester.widget<Text>(find.byKey(const Key('stat-count'))).data, '1');
  });

  testWidgets('void needs PIN and a reason; sale then shows DIBATALKAN',
      (tester) async {
    final saleId = await seed(tester);
    await pump(tester);
    await unlock(tester, '1234');

    await tester.tap(find.byKey(Key('sale-$saleId')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('void-sale')));
    await tester.pumpAndSettle();
    // PIN gate
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('OK'));
    await settle(tester);
    // reason is mandatory
    var confirm = tester.widget<FilledButton>(find.byKey(const Key('confirm-void')));
    expect(confirm.onPressed, isNull);
    await tester.enterText(find.byKey(const Key('void-reason')), 'Salah input');
    await tester.pump();
    confirm = tester.widget<FilledButton>(find.byKey(const Key('confirm-void')));
    expect(confirm.onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('confirm-void')));
    await settle(tester);

    expect(find.text('DIBATALKAN'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('stat-count'))).data, '0');
  });
}
