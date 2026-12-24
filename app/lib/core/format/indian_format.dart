import 'package:intl/intl.dart';

/// Vehicle types shared by job cards, vehicle records and wash prices.
const vehicleTypes = <String, String>{
  'TWO_WHEELER': 'Two-wheeler',
  'HATCHBACK': 'Hatchback',
  'SEDAN': 'Sedan',
  'COMPACT_SUV': 'Compact SUV',
  'SUV_7': '7-seater SUV',
  'LUXURY': 'Luxury',
};

final NumberFormat _inrWholeFormat = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

final NumberFormat _inrDecimalFormat = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

/// Formats integer paise in Indian rupee notation (`₹12,440` or `₹12,440.50`).
String formatPaiseInr(int paise) {
  final isNegative = paise < 0;
  final absPaise = paise.abs();
  final rupees = absPaise / 100.0;
  final formatted = absPaise % 100 == 0
      ? _inrWholeFormat.format(rupees)
      : _inrDecimalFormat.format(rupees);
  return isNegative ? '-$formatted' : formatted;
}

/// Normalizes an Indian registration plate to uppercase alphanumeric characters.
String normalizePlate(String raw) {
  return raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
}

int? parseRupees(String input) {
  final match = RegExp(r'^([0-9]{1,7})(?:\.([0-9]{1,2}))?$').firstMatch(input.trim());
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final paise = int.parse((match.group(2) ?? '').padRight(2, '0'));
  return rupees * 100 + paise;
}
