import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../data/app_database.dart';
import 'product_repository.dart';

class ImportRow {
  const ImportRow(this.rowNumber, this.input);
  final int rowNumber;
  final ProductInput input;
}

class ImportError {
  const ImportError(this.rowNumber, this.message);
  final int rowNumber;
  final String message;
}

class ImportPreview {
  const ImportPreview(this.valid, this.errors);
  final List<ImportRow> valid;
  final List<ImportError> errors;
}

class ImportResult {
  const ImportResult(
      {required this.created, required this.updated, required this.skipped});
  final int created;
  final int updated;
  final int skipped;
}

const sampleProductsCsv =
    'name,barcode,sell_price,cost_price,track_stock,stock_qty\n'
    'Mie Goreng,8991234567890,3500,2800,1,24\n'
    'Teh Botol,8992345678901,5000,3900,1,12\n'
    'Plastik Kresek,,500,200,0,0\n';

class ProductImporter {
  ProductImporter(this._repo, this._db);

  final ProductRepository _repo;
  final AppDatabase _db;

  static const _columns = [
    'name',
    'barcode',
    'sell_price',
    'cost_price',
    'track_stock',
    'stock_qty',
  ];

  ImportPreview parse(Uint8List bytes, {required String fileName}) {
    final lower = fileName.toLowerCase();
    final List<List<String>> rows;
    try {
      if (lower.endsWith('.xlsx')) {
        rows = _readXlsx(bytes);
      } else if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
        rows = _readCsv(bytes);
      } else {
        return _fail('Format file tidak didukung. Gunakan .csv atau .xlsx');
      }
    } catch (_) {
      return _fail('File tidak bisa dibaca. Pastikan formatnya benar');
    }
    return _validate(rows);
  }

  /// True when committing would change the price of an existing product.
  /// Price changes need the owner PIN, in the import just like in the form.
  Future<bool> willChangePrices(ImportPreview p) async {
    for (final row in p.valid) {
      final barcode = row.input.barcode;
      if (barcode == null) continue;
      final existing = await _repo.findByBarcode(barcode);
      if (existing != null &&
          (existing.sellPrice != row.input.sellPrice ||
              existing.costPrice != row.input.costPrice)) {
        return true;
      }
    }
    return false;
  }

  Future<ImportResult> commit(ImportPreview p) async {
    var created = 0, updated = 0;
    await _db.transaction(() async {
      for (final row in p.valid) {
        final barcode = row.input.barcode;
        final existing =
            barcode == null ? null : await _repo.findByBarcode(barcode);
        if (existing != null) {
          await _repo.update(existing.id, row.input);
          updated++;
        } else {
          await _repo.create(row.input);
          created++;
        }
      }
    });
    return ImportResult(
        created: created, updated: updated, skipped: p.errors.length);
  }

  ImportPreview _fail(String message) =>
      ImportPreview(const [], [ImportError(0, message)]);

  // ---- reading ----

  List<List<String>> _readCsv(Uint8List bytes) {
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final firstLine = text.split(RegExp(r'\r?\n')).first;
    final delimiter =
        ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length
            ? ';'
            : ',';
    return _splitCsv(text, delimiter);
  }

  /// Minimal RFC-4180 reader: quoted fields, doubled quotes, newlines in quotes.
  List<List<String>> _splitCsv(String text, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var sawContent = false;

    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      endField();
      rows.add(row);
      row = <String>[];
      sawContent = false;
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
        sawContent = true;
      } else if (c == delimiter) {
        endField();
        sawContent = true;
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        endRow();
      } else {
        field.write(c);
        sawContent = true;
      }
    }
    if (sawContent || field.isNotEmpty) endRow();
    return rows;
  }

  List<List<String>> _readXlsx(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel.tables.values.first;
    return [
      for (final r in sheet.rows)
        [for (final cell in r) _cellText(cell?.value)],
    ];
  }

  /// Numbers become plain digits, never scientific notation.
  String _cellText(CellValue? v) {
    if (v == null) return '';
    if (v is DoubleCellValue) {
      final d = v.value;
      if (d == d.truncateToDouble() && d.abs() < 1e15) {
        return d.toInt().toString();
      }
      return d.toString();
    }
    return v.toString();
  }

  // ---- validating ----

  ImportPreview _validate(List<List<String>> rows) {
    if (rows.isEmpty) return _fail('File kosong');
    final header = [for (final h in rows.first) h.trim().toLowerCase()];
    final index = {for (final c in _columns) c: header.indexOf(c)};
    final missing = [
      for (final c in ['name', 'sell_price'])
        if (index[c] == -1) c,
    ];
    if (missing.isNotEmpty) {
      return ImportPreview(const [], [
        ImportError(1, 'Kolom wajib tidak ditemukan: ${missing.join(', ')}'),
      ]);
    }

    String cell(List<String> r, String col) {
      final i = index[col]!;
      return (i >= 0 && i < r.length) ? r[i].trim() : '';
    }

    final valid = <ImportRow>[];
    final errors = <ImportError>[];
    final seenBarcodes = <String>{};

    for (var i = 1; i < rows.length; i++) {
      final r = rows[i];
      if (r.every((c) => c.trim().isEmpty)) continue;
      final rowNumber = i + 1;
      String? error;

      final name = cell(r, 'name');
      if (name.isEmpty) error = 'Nama kosong';

      final barcodeRaw = cell(r, 'barcode');
      String? barcode;
      if (error == null && barcodeRaw.isNotEmpty) {
        error = _barcodeProblem(barcodeRaw);
        barcode = barcodeRaw;
        if (error == null && !seenBarcodes.add(barcodeRaw)) {
          error = 'Barcode $barcodeRaw sudah ada di baris sebelumnya';
        }
      }

      final sell = error == null ? _price(cell(r, 'sell_price')) : null;
      if (error == null && sell == null) {
        error = 'Harga jual kosong, negatif, atau bukan angka';
      }
      final costText = cell(r, 'cost_price');
      final cost = error == null
          ? (costText.isEmpty ? 0 : _price(costText))
          : null;
      if (error == null && cost == null) {
        error = 'Harga modal negatif atau bukan angka';
      }

      final track = error == null ? _bool(cell(r, 'track_stock')) : null;
      if (error == null && track == null) {
        error = 'track_stock harus 1/0, ya/tidak, atau true/false';
      }
      final qtyText = cell(r, 'stock_qty');
      final qty = qtyText.isEmpty ? 0 : int.tryParse(qtyText);
      if (error == null && qty == null) error = 'stock_qty harus bilangan bulat';

      if (error != null) {
        errors.add(ImportError(rowNumber, error));
        continue;
      }
      valid.add(ImportRow(
        rowNumber,
        ProductInput(
          name: name,
          barcode: barcode,
          sellPrice: sell!,
          costPrice: cost!,
          trackStock: track!,
          stockQty: qty!,
        ),
      ));
    }
    return ImportPreview(valid, errors);
  }

  /// Barcodes are never guessed. Excel damage that is detectable is rejected:
  /// scientific notation / decimals, and digit counts no standard code has
  /// (7 = EAN-8 and 11 = UPC-A that lost a leading zero).
  String? _barcodeProblem(String b) {
    if (RegExp(r'[eE][+-]?\d').hasMatch(b) || b.contains('.') || b.contains(',')) {
      return 'Barcode "$b" tampak rusak (notasi ilmiah/desimal dari Excel). '
          'Format kolom barcode sebagai Teks lalu ekspor ulang';
    }
    if (RegExp(r'^\d+$').hasMatch(b) && (b.length == 7 || b.length == 11)) {
      return 'Barcode "$b" mungkin kehilangan nol di depan. '
          'Format kolom barcode sebagai Teks lalu ekspor ulang';
    }
    return null;
  }

  /// Whole rupiah. Accepts `12500`, `12.500`, `Rp 12.500`, `12500.00`.
  int? _price(String s) {
    var t = s.trim();
    if (t.toLowerCase().startsWith('rp')) t = t.substring(2).trim();
    if (RegExp(r'^\d+$').hasMatch(t)) return int.tryParse(t);
    if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
      return int.tryParse(t.replaceAll('.', ''));
    }
    final decimal = RegExp(r'^(\d+)[.,]0{1,2}$').firstMatch(t);
    if (decimal != null) return int.tryParse(decimal.group(1)!);
    return null;
  }

  bool? _bool(String s) {
    switch (s.toLowerCase()) {
      case '':
      case '0':
      case 'false':
      case 'tidak':
      case 'no':
      case 'n':
        return false;
      case '1':
      case 'true':
      case 'ya':
      case 'yes':
      case 'y':
        return true;
    }
    return null;
  }
}
