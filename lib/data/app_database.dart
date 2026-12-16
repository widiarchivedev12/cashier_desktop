import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

export 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Products, Sales, SaleItems, HeldCarts, AppSettings])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  AppDatabase.defaults() : super(driftDatabase(name: 'kasir_offline'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          // Barcode must be unique only among active products.
          await customStatement(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_products_active_barcode '
            'ON products (barcode) WHERE is_active = 1 AND barcode IS NOT NULL',
          );
        },
      );
}
