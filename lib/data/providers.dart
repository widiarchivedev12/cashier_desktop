import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/products/product_import.dart';
import '../features/sales/cart_controller.dart';
import '../features/products/product_repository.dart';
import '../features/reports/report_repository.dart';
import '../features/sales/sale_repository.dart';
import '../features/settings/backup_service.dart';
import '../features/settings/pin_service.dart';
import '../features/settings/settings_repository.dart';
import 'app_database.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.defaults();
  ref.onDispose(db.close);
  return db;
});

final pinServiceProvider =
    Provider<PinService>((ref) => PinService(ref.watch(databaseProvider)));

final settingsRepositoryProvider = Provider<SettingsRepository>(
    (ref) => SettingsRepository(ref.watch(databaseProvider)));

final productRepositoryProvider = Provider<ProductRepository>(
    (ref) => ProductRepository(ref.watch(databaseProvider)));

final productImporterProvider = Provider<ProductImporter>((ref) =>
    ProductImporter(
        ref.watch(productRepositoryProvider), ref.watch(databaseProvider)));

final saleRepositoryProvider = Provider<SaleRepository>(
    (ref) => SaleRepository(ref.watch(databaseProvider)));

final reportRepositoryProvider = Provider<ReportRepository>(
    (ref) => ReportRepository(ref.watch(databaseProvider)));

final backupServiceProvider = Provider<BackupService>((ref) => BackupService(
      ref.watch(databaseProvider),
      onRestored: () => ref.read(cartControllerProvider.notifier).clear(),
    ));
