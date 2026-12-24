import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';

class PriceCatalogDialog extends StatefulWidget {
  const PriceCatalogDialog({super.key, required this.client, required this.segment, this.price});
  final ClassicApiClient client;
  final String segment;
  final Map<String, dynamic>? price;
  @override
  State<PriceCatalogDialog> createState() => _PriceCatalogDialogState();
}

class _PriceCatalogDialogState extends State<PriceCatalogDialog> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  String _type = 'LABOUR';
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;
  String _pendingAction = 'edit';
  @override
  void initState() {
    super.initState();
    if (widget.price != null) {
      _name.text = widget.price!['name'] as String;
      _price.text = ((widget.price!['unitPaise'] as num).toInt() / 100).toStringAsFixed(2);
      _type = widget.price!['type'] as String;
    }
  }
  @override
  void dispose() { _name.dispose(); _price.dispose(); super.dispose(); }

  Future<void> _save({String action = 'edit'}) async {
    final price = parseRupees(_price.text);
    if (action != 'retire' && (_name.text.trim().isEmpty || price == null || price > 100000000)) {
      setState(() => _error = 'Enter a name and valid price.');
      return;
    }
    setState(() { _saving = true; _error = null; _pendingAction = action; });
    try {
      if (widget.price == null) {
        await widget.client.createPrice(
          body: {'name': _name.text.trim(), 'type': _type, 'segment': widget.segment, 'unitPaise': price},
          idempotencyKey: _key,
        );
      } else {
        await widget.client.changePrice(
          id: widget.price!['id'] as String,
          body: {'action': action, 'expectedVersion': widget.price!['version'],
            if (action == 'edit') 'name': _name.text.trim(),
            if (action == 'edit') 'unitPaise': price},
          idempotencyKey: _key,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'Could not confirm the price. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    return PopScope(
      canPop: enabled,
      child: AlertDialog(
        title: Text(widget.price == null ? 'Add rate' : 'Edit rate'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Vehicle type · ${vehicleTypes[widget.segment] ?? widget.segment}'),
          TextField(controller: _name, enabled: enabled, maxLength: 100, decoration: const InputDecoration(labelText: 'Name')),
          DropdownButtonFormField<String>(
            initialValue: _type,
            items: const [
              DropdownMenuItem(value: 'LABOUR', child: Text('Labour rate')),
              DropdownMenuItem(value: 'SERVICE', child: Text('Service package')),
            ],
            onChanged: enabled && widget.price == null ? (value) => setState(() => _type = value!) : null,
          ),
          TextField(controller: _price, enabled: enabled, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Price (₹)')),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          if (widget.price != null && !_uncertain)
            TextButton(
              onPressed: enabled ? () async {
                final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
                  title: const Text('Retire this price?'),
                  content: const Text('Existing estimates keep their recorded prices.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Retire')),
                  ],
                ));
                if (confirmed == true && mounted) await _save(action: 'retire');
              } : null,
              child: const Text('Retire'),
            ),
          TextButton(onPressed: enabled ? () => Navigator.of(context).pop(false) : null, child: const Text('Cancel')),
          FilledButton(onPressed: _saving ? null : () => _save(action: _uncertain ? _pendingAction : 'edit'), child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry' : 'Save')),
        ],
      ),
    );
  }
}
