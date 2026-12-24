import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';

class StockMovementDialog extends StatefulWidget {
  const StockMovementDialog({super.key, required this.client, required this.part});
  final ClassicApiClient client;
  final PartStockItem part;

  @override
  State<StockMovementDialog> createState() => _StockMovementDialogState();
}

class _StockMovementDialogState extends State<StockMovementDialog> {
  late Future<Map<String, dynamic>> _history;

  @override
  void initState() {
    super.initState();
    _history = _load();
  }

  Future<Map<String, dynamic>> _load() =>
      widget.client.readStaff('inventory/${widget.part.id}/movements');

  String _quantity(int amount) {
    final abs = amount.abs();
    final fraction = (abs % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${amount < 0 ? '−' : '+'}${abs ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'} ${widget.part.unit}';
  }

  String _source(Map<String, dynamic> row) {
    final reference = row['sourceReference'] as String?;
    return switch (row['sourceType']) {
      'PURCHASE_RECEIPT' => 'Purchase receipt${reference == null ? '' : ' · $reference'}',
      'SUPPLIER_RETURN' => 'Supplier return${reference == null ? '' : ' · $reference'}',
      'COUNTER_SALE' => 'Counter sale${reference == null ? '' : ' · $reference'}',
      'COUNTER_SALE_RETURN' => 'Counter sale return${reference == null ? '' : ' · $reference'}',
      'JOB_PART' => 'Job parts${reference == null ? '' : ' · Job $reference'}',
      'STOCK_COUNT' => 'Stock count',
      'TRANSFER' => 'Transfer${reference == null ? '' : ' · $reference'}',
      _ => 'Stock movement',
    };
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Stock history · ${widget.part.sku}'),
    content: SizedBox(width: 520, height: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Could not load this branch’s stock history.'),
            TextButton(onPressed: () => setState(() => _history = _load()), child: const Text('Retry')),
          ]));
        }
        final data = snapshot.data!;
        final movements = (data['movements'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (movements.isEmpty) return const Center(child: Text('No stock movements recorded.'));
        return ListView(children: [
          const Text('Recorded changes for this item and branch. Times are stored in UTC.',
            style: TextStyle(color: ClassicColors.muted)),
          for (final row in movements)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_source(row)),
              subtitle: Text('${row['reason']}\n${row['createdAt']} · ${row['createdByName']}'),
              isThreeLine: true,
              trailing: Text(_quantity((row['deltaMilli'] as num).toInt()),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          if (data['hasMore'] == true)
            const Text('Showing the latest 100 movements. Older entries are not shown here.',
              style: TextStyle(color: ClassicColors.muted)),
        ]);
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}
