/// Indonesian digit grouping, matching the study. Values are display-only.
String number(num n, [int decimals = 0]) {
  final parts = n.abs().toStringAsFixed(decimals).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
  return '${n < 0 ? '−' : ''}$whole${decimals > 0 ? ',${parts[1]}' : ''}';
}

String rupiah(num n) => 'Rp ${number(n)}';

/// Rounded percentage change with an explicit sign.
String change(num now, num before) {
  final p = ((now - before) / before * 100).round();
  return '${p > 0
      ? '+'
      : p < 0
      ? '−'
      : ''}${p.abs()}%';
}
