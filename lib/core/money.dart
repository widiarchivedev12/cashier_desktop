/// Formats whole rupiah as `Rp 12.500` (dot thousands separator, no decimals).
String formatRupiah(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return '${negative ? '-' : ''}Rp $buf';
}

/// Parses user input such as `12.500` or `Rp 12.500` into whole rupiah.
/// Returns null for empty, non-numeric, or negative input.
int? parseRupiah(String input) {
  var s = input.trim();
  if (s.toLowerCase().startsWith('rp')) s = s.substring(2).trim();
  s = s.replaceAll('.', '');
  if (s.isEmpty || !RegExp(r'^\d+$').hasMatch(s)) return null;
  return int.tryParse(s);
}
