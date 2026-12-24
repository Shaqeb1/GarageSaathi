import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';

/// Read-only ledger diagnostic; a physical stock count remains a separate step.
class StockReconciliationDialog extends StatefulWidget {
  const StockReconciliationDialog({super.key, required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;
  @override
  State<StockReconciliationDialog> createState() => _StockReconciliationDialogState();
}

class _StockReconciliationDialogState extends State<StockReconciliationDialog> {
  late Future<Map<String, dynamic>> _result;
  @override
  void initState() { super.initState(); _result = _load(); }
  Future<Map<String, dynamic>> _load() => widget.client.readStaff('inventory/reconciliation', query: {'shop_id': widget.shopId});

  String _quantity(Object? raw) {
    final value = (raw as num).toInt();
    final fraction = (value.abs() % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${value < 0 ? '-' : ''}${value.abs() ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Stock ledger reconciliation'),
    content: SizedBox(width: 540, height: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: _result,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Could not load ledger reconciliation.'),
          TextButton(onPressed: () => setState(() => _result = _load()), child: const Text('Retry')),
        ]));
        }
        final data = snapshot.data!;
        final items = (data['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        final count = (data['mismatchCount'] as num).toInt();
        return ListView(children: [
          Text(data['basis'] as String, style: const TextStyle(color: ClassicColors.muted)),
          const SizedBox(height: 12),
          Text(count == 0 ? 'No recorded balance mismatches.' : '$count item${count == 1 ? '' : 's'} need review.',
            style: const TextStyle(fontWeight: FontWeight.w700)),
          const Text('Use the item movement history and a physical stock count to investigate. This view makes no changes.'),
          for (final item in items) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${item['name']} · ${item['sku']} · ${item['shopId']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('On hand ${_quantity(item['onHandMilli'])} · movement ledger ${_quantity(item['ledgerMilli'])} · reserved ${_quantity(item['reservedMilli'])} ${item['unit']}'),
              if (item['onHandMilli'] != item['ledgerMilli']) const Text('On-hand quantity differs from recorded movements.'),
              if ((item['reservedMilli'] as num) < 0 || (item['reservedMilli'] as num) > (item['onHandMilli'] as num))
                const Text('Reservation balance is outside the on-hand quantity.'),
            ],
          ))),
          if (count > items.length) Text('Showing ${items.length} of $count mismatches.', style: const TextStyle(color: ClassicColors.muted)),
        ]);
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}
