import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import 'price_catalog_dialog.dart';

class ManagePricingDialog extends StatefulWidget {
  const ManagePricingDialog({super.key, required this.client, required this.segment});
  final ClassicApiClient client;
  final String segment;
  @override
  State<ManagePricingDialog> createState() => _ManagePricingDialogState();
}

class _ManagePricingDialogState extends State<ManagePricingDialog> {
  late Future<List<Map<String, dynamic>>> _prices;
  bool _changed = false;

  @override
  void initState() { super.initState(); _prices = widget.client.fetchPricing(widget.segment); }

  Future<void> _open([Map<String, dynamic>? price]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PriceCatalogDialog(client: widget.client, segment: widget.segment, price: price),
    );
    if (!mounted) return;
    if (saved == true) _changed = true;
    setState(() => _prices = widget.client.fetchPricing(widget.segment));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
    title: Text('Rates · ${vehicleTypes[widget.segment] ?? widget.segment}'),
    content: SizedBox(
      width: 420,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _prices,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Could not load prices. Close and retry.');
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          if (snapshot.data!.isEmpty) return const Text('No rates saved for this vehicle type.');
          return SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: snapshot.data!.map((price) => ListTile(
              title: Text(price['name'] as String),
              subtitle: Text('${price['type']} · ${formatPaiseInr((price['unitPaise'] as num).toInt())}'),
              trailing: IconButton(tooltip: 'Edit price', icon: const Icon(Icons.edit_outlined), onPressed: () => _open(price)),
            )).toList(),
          ));
        },
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(_changed), child: const Text('Done')),
      FilledButton(onPressed: () => _open(), child: const Text('Add price')),
    ],
    ),
  );
}
