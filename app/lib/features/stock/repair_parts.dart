import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/app_state.dart';
import 'stock_quantity.dart';

/// An open job may have both a reservation and parts already with staff.
class RepairPart {
  RepairPart.fromJson(Map<String, dynamic> row)
      : name = row['name'] as String,
        sku = row['sku'] as String,
        unit = row['unit'] as String,
        held = (row['reservedMilli'] as num).toInt(),
        withStaff = (row['unconsumedMilli'] as num).toInt(),
        used = (row['consumedMilli'] as num).toInt();
  final String name, sku, unit;
  final int held, withStaff, used;

  String get description {
    String quantity(int n) => '${stockUnits(n / 1000)} $unit';
    return [
      name,
      if (held > 0) '${quantity(held)} reserved',
      if (withStaff > 0) '${quantity(withStaff)} with staff',
      if (used > 0) '${quantity(used)} used'
    ].join(' · ');
  }
}

final repairPartsProvider = FutureProvider.autoDispose<Map<String, List<RepairPart>>>((ref) async {
  final shop = ref.watch(selectedShopProvider);
  final data = await ref
      .watch(apiClientProvider)
      .readStaff('inventory/repair-parts', query: {'shop_id': shop});
  final result = <String, List<RepairPart>>{};
  for (final row in (data['parts'] as List).cast<Map<String, dynamic>>()) {
    result.putIfAbsent(row['jobId'] as String, () => []).add(RepairPart.fromJson(row));
  }
  return result;
});
