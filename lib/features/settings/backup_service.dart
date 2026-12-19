import 'dart:io';


import '../../data/app_database.dart';

enum RestoreResult { ok, invalidFile }

class BackupService {
  BackupService(this._db, {this.onRestored});

  final AppDatabase _db;

  /// Called after a successful restore, e.g. to drop in-memory state (the open
  /// cart) that refers to rows the restore just replaced.
  final void Function()? onRestored;

  /// Tables a backup must contain. Order = insert order (parents first).
  static const _required = ['products', 'sales', 'sale_items', 'app_settings'];
  static const _optional = ['held_carts'];

  /// Writes a consistent snapshot of the open database to [destPath].
  /// An existing file at [destPath] is replaced.
  Future<void> exportTo(String destPath) async {
    final temp = '$destPath.tmp';
    final tempFile = File(temp);
    if (tempFile.existsSync()) tempFile.deleteSync();
    try {
      await _db.customStatement('VACUUM INTO ?', [temp]);
      tempFile.renameSync(destPath);
    } finally {
      if (tempFile.existsSync()) tempFile.deleteSync();
    }
  }

  /// Replaces all data with the contents of [srcPath], or changes nothing.
  ///
  /// The file is copied to a temp location, attached to the live connection and
  /// validated; the swap runs in one transaction, so any failure rolls back.
  Future<RestoreResult> restoreFrom(String srcPath) async {
    final src = File(srcPath);
    if (!src.existsSync() || src.lengthSync() == 0) {
      return RestoreResult.invalidFile;
    }

    final dir = Directory.systemTemp.createTempSync('kasir_restore_');
    final copy = '${dir.path}${Platform.pathSeparator}restore.db';
    var attached = false;
    try {
      src.copySync(copy);
      await _db.customStatement('ATTACH DATABASE ? AS backup', [copy]);
      attached = true;

      final tables = await _validate();
      if (tables == null) return RestoreResult.invalidFile;

      await _db.transaction(() async {
        // Children first so foreign keys are never violated.
        for (final t in tables.reversed) {
          await _db.customStatement('DELETE FROM main.$t');
        }
        for (final t in tables) {
          final cols = (await _columns('main', t)).join(', ');
          await _db.customStatement(
              'INSERT INTO main.$t ($cols) SELECT $cols FROM backup.$t');
        }
        final fkViolations =
            await _db.customSelect('PRAGMA main.foreign_key_check').get();
        if (fkViolations.isNotEmpty) {
          throw const FormatException('backup breaks foreign keys');
        }
      });
      _db.markTablesUpdated(_db.allTables);
      onRestored?.call();
      return RestoreResult.ok;
    } catch (_) {
      return RestoreResult.invalidFile;
    } finally {
      if (attached) {
        try {
          await _db.customStatement('DETACH DATABASE backup');
        } catch (_) {}
      }
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Returns the tables to copy (in insert order), or null if the attached
  /// file is not a usable backup of this app.
  Future<List<String>?> _validate() async {
    final check = await _db.customSelect('PRAGMA backup.quick_check').get();
    if (check.length != 1 || check.single.data.values.first != 'ok') return null;

    final version = await _db
        .customSelect('PRAGMA backup.user_version')
        .map((r) => r.read<int>('user_version'))
        .getSingle();
    if (version > _db.schemaVersion) return null;

    final present = {
      for (final r in await _db
          .customSelect("SELECT name FROM backup.sqlite_master WHERE type = 'table'")
          .get())
        r.read<String>('name'),
    };
    if (!_required.every(present.contains)) return null;

    final tables = [
      ..._required,
      ..._optional.where(present.contains),
    ];
    for (final t in tables) {
      final backupCols = (await _columns('backup', t)).toSet();
      if (!(await _columns('main', t)).every(backupCols.contains)) return null;
    }
    return tables;
  }

  Future<List<String>> _columns(String schema, String table) async => [
        for (final r in await _db.customSelect('PRAGMA $schema.table_info($table)').get())
          r.read<String>('name'),
      ];
}
