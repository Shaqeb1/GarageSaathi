/// Quantities are entered in the part's unit, stored in thousandths.
int? stockMilli(String text) {
  final match = RegExp(r'^(\d{1,7})(?:\.(\d{1,3}))?$').firstMatch(text.trim());
  if (match == null) return null;
  final value = int.parse(match[1]!) * 1000 + int.parse((match[2] ?? '').padRight(3, '0'));
  return value <= 1000000000 ? value : null;
}

String stockUnits(num amount) => amount.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

String stockAmount(num quantity, String unit) {
  final amount = stockUnits(quantity);
  final label = amount != '1' && (unit == 'set' || unit == 'piece') ? '${unit}s' : unit;
  return '$amount $label';
}
