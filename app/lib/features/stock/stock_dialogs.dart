part of 'stock_screen.dart';

class _VendorSettlementDialog extends StatefulWidget {
  const _VendorSettlementDialog({required this.client, required this.purchase});
  final ClassicApiClient client;
  final ExternalPurchaseItem purchase;
  @override
  State<_VendorSettlementDialog> createState() => _VendorSettlementDialogState();
}

class _VendorSettlementDialogState extends State<_VendorSettlementDialog> {
  late final TextEditingController _amount;
  final _reference = TextEditingController();
  String _mode = 'CASH';
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _amount =
        TextEditingController(text: (widget.purchase.vendorDuePaise! / 100).toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseRupees(_amount.text);
    if (amount == null || amount < 1 || amount > widget.purchase.vendorDuePaise!) {
      setState(() => _error = 'Enter an amount within the outstanding balance.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('external-purchases/${widget.purchase.id}/settlements',
          idempotencyKey: _key,
          body: {'amountPaise': amount, 'mode': _mode, 'reference': _reference.text.trim()});
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'The result is unconfirmed. Retry the same payment.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        title: Text('Pay ${widget.purchase.vendorName}'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: _amount,
              enabled: !_saving && !_uncertain,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₹)')),
          DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment method'),
              initialValue: _mode,
              items: const [
                DropdownMenuItem(value: 'CASH', child: Text('Cash from drawer')),
                DropdownMenuItem(value: 'UPI', child: Text('UPI'))
              ],
              onChanged: _saving || _uncertain ? null : (value) => setState(() => _mode = value!)),
          TextField(
              controller: _reference,
              enabled: !_saving && !_uncertain,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Reference (optional)')),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: _saving || _uncertain ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_uncertain ? 'Retry' : 'Record payment'))
        ],
      ));
}

class _ExternalPurchaseDialog extends StatefulWidget {
  const _ExternalPurchaseDialog({required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;
  @override
  State<_ExternalPurchaseDialog> createState() => _ExternalPurchaseDialogState();
}

class _ExternalPurchaseDialogState extends State<_ExternalPurchaseDialog> {
  final _plate = TextEditingController();
  final _part = TextEditingController();
  final _vendor = TextEditingController();
  final _buyer = TextEditingController();
  final _cost = TextEditingController();
  final _bill = TextEditingController();
  final _warranty = TextEditingController();
  String _condition = 'GENUINE_OEM';
  String _payment = 'VENDOR_UDHAR';
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_plate, _part, _vendor, _buyer, _cost, _bill, _warranty]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final cost = parseRupees(_cost.text);
    final bill = parseRupees(_bill.text);
    if ([_plate, _part, _vendor, _buyer].any((field) => field.text.trim().isEmpty) ||
        cost == null ||
        cost < 1 ||
        cost > 100000000 ||
        bill == null ||
        bill > 100000000) {
      setState(() => _error = 'Complete the required fields and enter valid prices.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('external-purchases', idempotencyKey: _key, body: {
        'shopId': widget.shopId,
        'jobPlate': _plate.text.trim(),
        'partName': _part.text.trim(),
        'vendorName': _vendor.text.trim(),
        'buyerName': _buyer.text.trim(),
        'costPaise': cost,
        'billPricePaise': bill,
        'conditionTag': _condition,
        'paymentStatus': _payment,
        'warrantyNote': _warranty.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'The result is unconfirmed. Retry the same purchase.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        title: const Text('Buy for a vehicle'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final field in [
            (_plate, 'Vehicle registration'),
            (_part, 'Part name'),
            (_vendor, 'Vendor'),
            (_buyer, 'Bought by'),
            (_cost, 'Purchase cost (₹)'),
            (_bill, 'Customer price (₹)'),
          ])
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                    controller: field.$1,
                    enabled: !_saving && !_uncertain,
                    keyboardType: [_cost, _bill].contains(field.$1)
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                    decoration: InputDecoration(labelText: field.$2))),
          DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _condition,
              decoration: const InputDecoration(labelText: 'Part condition'),
              items: const [
                DropdownMenuItem(value: 'GENUINE_OEM', child: Text('Genuine OEM')),
                DropdownMenuItem(value: 'OES_AFTERMARKET', child: Text('Aftermarket')),
                DropdownMenuItem(value: 'USED_SECOND_HAND', child: Text('Used'))
              ],
              onChanged:
                  _saving || _uncertain ? null : (value) => setState(() => _condition = value!)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _payment,
              decoration: const InputDecoration(labelText: 'Payment'),
              items: const [
                DropdownMenuItem(value: 'VENDOR_UDHAR', child: Text('Supplier udhar')),
                DropdownMenuItem(value: 'PAID_CASH', child: Text('Cash from drawer')),
                DropdownMenuItem(value: 'PAID_UPI', child: Text('Paid UPI'))
              ],
              onChanged:
                  _saving || _uncertain ? null : (value) => setState(() => _payment = value!)),
          const SizedBox(height: 12),
          TextField(
              controller: _warranty,
              enabled: !_saving && !_uncertain,
              decoration: const InputDecoration(labelText: 'Warranty (optional)')),
          const Text('Check the repair bill separately. This purchase adds no shelf stock.',
              style: TextStyle(color: ClassicColors.muted)),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: _saving || _uncertain ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save, child: Text(_uncertain ? 'Retry' : 'Save')),
        ],
      ));
}

class _InventoryImportDialog extends StatefulWidget {
  const _InventoryImportDialog({required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;
  @override
  State<_InventoryImportDialog> createState() => _InventoryImportDialogState();
}

class _InventoryImportDialogState extends State<_InventoryImportDialog> {
  final _json = TextEditingController();
  final _key = newOperationKey();
  String? _error;
  Map<String, dynamic>? _preview;
  bool _busy = false;
  bool _uncertain = false;
  @override
  void dispose() {
    _json.dispose();
    super.dispose();
  }

  Future<void> _validate() async {
    dynamic decoded;
    try {
      decoded = jsonDecode(_json.text);
    } catch (_) {
      setState(() => _error = 'Enter a JSON array of inventory rows.');
      return;
    }
    if (decoded is! List) {
      setState(() => _error = 'Enter a JSON array of inventory rows.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.client.writeStaff('inventory/import/validate',
          idempotencyKey: newOperationKey(), body: {'shopId': widget.shopId, 'items': decoded});
      if (!mounted) return;
      setState(() {
        _preview = result;
        _uncertain = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() =>
            _error = error is ApiException ? error.message : 'Unable to validate this import.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit() async {
    if (_preview?['valid'] != true) return;
    final rows = jsonDecode(_json.text) as List<dynamic>;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('inventory/import',
          idempotencyKey: _key, body: {'shopId': widget.shopId, 'items': rows});
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          final e = error is ApiException ? error : null;
          _uncertain = e == null || e.statusCode < 400 || e.statusCode >= 500;
          _error = _uncertain
              ? 'Result unconfirmed. Retry the same import.'
              : (e?.message ?? 'Import failed.');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_busy && !_uncertain,
      child: AlertDialog(
        title: const Text('Import inventory catalogue'),
        scrollable: true,
        content: SizedBox(
            width: 520,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                      'Paste a JSON array with sku and name. Optional fields: barcode, fitment, brand, category, rack, unit, minimumMilli, openingMilli, sellingPaise, purchasePaise.'),
                  const SizedBox(height: 10),
                  TextField(
                      controller: _json,
                      minLines: 5,
                      maxLines: 12,
                      enabled: !_busy && _preview == null,
                      decoration: const InputDecoration(
                          hintText: '[{"sku":"ABC-1","name":"Oil filter"}]',
                          border: OutlineInputBorder())),
                  if (_preview != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            '${_preview!['rowCount']} rows · ${_preview!['message']}${(_preview!['duplicates'] as List).isNotEmpty ? '\n${(_preview!['duplicates'] as List).join(', ')}' : ''}')),
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ])),
        actions: [
          TextButton(
              onPressed: _busy || _uncertain ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          if (_preview == null)
            FilledButton(
                onPressed: _busy ? null : _validate, child: Text(_busy ? 'Checking…' : 'Validate')),
          if (_preview != null) ...[
            TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _preview = null;
                          _error = null;
                        }),
                child: const Text('Edit rows')),
            FilledButton(
                onPressed: _busy || _preview!['valid'] != true ? null : _commit,
                child: Text(_uncertain
                    ? 'Retry import'
                    : _busy
                        ? 'Importing…'
                        : 'Commit import')),
          ],
        ],
      ));
}

class _NewStockDialog extends StatefulWidget {
  const _NewStockDialog({required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;
  @override
  State<_NewStockDialog> createState() => _NewStockDialogState();
}

class _NewStockDialogState extends State<_NewStockDialog> {
  final _sku = TextEditingController();
  final _unit = TextEditingController(text: 'pcs');
  final _barcode = TextEditingController();
  final _fitment = TextEditingController();
  final _name = TextEditingController();
  final _rack = TextEditingController();
  final _minimum = TextEditingController(text: '0');
  final _quantity = TextEditingController(text: '0');
  final _selling = TextEditingController(text: '0');
  final _cost = TextEditingController();
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _sku,
      _unit,
      _barcode,
      _fitment,
      _name,
      _rack,
      _minimum,
      _quantity,
      _selling,
      _cost
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final quantity = stockMilli(_quantity.text.trim());
    final minimum = stockMilli(_minimum.text.trim());
    final selling = parseRupees(_selling.text);
    final cost = _cost.text.trim().isEmpty ? null : parseRupees(_cost.text);
    if (_sku.text.trim().isEmpty ||
        _name.text.trim().isEmpty ||
        _unit.text.trim().isEmpty ||
        _unit.text.trim().length > 20 ||
        quantity == null ||
        minimum == null ||
        selling == null ||
        selling > 100000000 ||
        (_cost.text.trim().isNotEmpty && (cost == null || cost > 100000000))) {
      setState(() =>
          _error = 'Enter a name, SKU, unit, quantities with up to 3 decimals and valid prices.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('inventory', idempotencyKey: _key, body: {
        'shopId': widget.shopId,
        'sku': _sku.text.trim(),
        'unit': _unit.text.trim(),
        'name': _name.text.trim(),
        'rack': _rack.text.trim(),
        'barcode': _barcode.text.trim(),
        'fitment': _fitment.text.trim(),
        'minimumMilli': minimum,
        'openingMilli': quantity,
        'sellingPaise': selling,
        'purchasePaise': cost,
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'The result is unconfirmed. Retry the same item.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        title: const Text('Add part'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final field in [
            (_name, 'Part name'),
            (_sku, 'SKU / part number'),
            (_unit, 'Unit (pcs, set, L)'),
            (_quantity, 'Opening quantity'),
            (_minimum, 'Minimum quantity'),
            (_selling, 'Selling price (₹)'),
            (_cost, 'Purchase cost (₹, optional)')
          ])
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                    controller: field.$1,
                    enabled: !_saving && !_uncertain,
                    keyboardType: [_quantity, _minimum, _selling, _cost].contains(field.$1)
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                    decoration: InputDecoration(labelText: field.$2))),
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Rack, barcode & fitment'),
              children: [
                for (final field in [
                  (_rack, 'Rack'),
                  (_barcode, 'Barcode'),
                  (_fitment, 'Vehicle fitment')
                ])
                  TextField(
                      controller: field.$1,
                      enabled: !_saving && !_uncertain,
                      decoration: InputDecoration(labelText: field.$2))
              ]),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: _saving || _uncertain ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save, child: Text(_uncertain ? 'Retry' : 'Save')),
        ],
      ));
}

class _ReorderDraftDialog extends StatefulWidget {
  const _ReorderDraftDialog({required this.client, required this.part});
  final ClassicApiClient client;
  final PartStockItem part;
  @override
  State<_ReorderDraftDialog> createState() => _ReorderDraftDialogState();
}

class _ReorderDraftDialogState extends State<_ReorderDraftDialog> {
  late final Future<Map<String, dynamic>> _suppliers;
  late final TextEditingController _quantity;
  final _key = newOperationKey();
  String? _supplierId;
  String? _error;
  bool _saving = false;
  bool _uncertain = false;

  @override
  void initState() {
    super.initState();
    _suppliers = widget.client.readStaff('suppliers', query: {'shop_id': widget.part.shopId});
    _quantity = TextEditingController(text: stockUnits(widget.part.minimum - widget.part.quantity));
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final quantity = stockMilli(_quantity.text) ?? 0;
    if (_supplierId == null || quantity <= 0 || quantity > 1000000000) {
      setState(() => _error =
          'Choose an active supplier and enter a positive quantity with up to three decimal places.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client
          .writeStaff('inventory/${widget.part.id}/reorder-draft', idempotencyKey: _key, body: {
        'supplierId': _supplierId!,
        'quantityMilli': quantity,
        'expectedQuantityMilli': (widget.part.quantity * 1000).round(),
        'expectedMinimumMilli': (widget.part.minimum * 1000).round(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Result unconfirmed. Retry the same reorder draft.' : e.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'Result unconfirmed. Retry the same reorder draft.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_saving && !_uncertain;
    return PopScope(
        canPop: editable,
        child: AlertDialog(
          title: const Text('Plan a reorder'),
          scrollable: true,
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.part.name, style: _bold),
                Text(
                    '${widget.part.sku} · ${stockUnits(widget.part.quantity)} on hand · Minimum ${stockUnits(widget.part.minimum)}',
                    style: _hint),
                const SizedBox(height: 18),
                FutureBuilder<Map<String, dynamic>>(
                    future: _suppliers,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Text('Could not load suppliers. Close and retry.');
                      }
                      if (!snapshot.hasData) return const LinearProgressIndicator();
                      final suppliers = (snapshot.data!['suppliers'] as List<dynamic>)
                          .cast<Map<String, dynamic>>()
                          .where((s) => s['isActive'] == 1 || s['isActive'] == true)
                          .toList();
                      if (suppliers.isEmpty) {
                        return const Text(
                            'Go to Purchases → Supplier orders → Suppliers to add a supplier for this shop.');
                      }
                      return DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _supplierId,
                          decoration: const InputDecoration(labelText: 'Supplier'),
                          items: suppliers
                              .map((s) => DropdownMenuItem(
                                  value: '${s['id']}', child: Text('${s['name']}')))
                              .toList(),
                          onChanged:
                              editable ? (value) => setState(() => _supplierId = value) : null);
                    }),
                const SizedBox(height: 16),
                TextField(
                    controller: _quantity,
                    enabled: editable,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: 'Reorder quantity (${widget.part.unit})')),
                const SizedBox(height: 12),
                const Text(
                    'We filled in the shortage. You can adjust it. Contact the supplier after saving.',
                    style: _hint),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error))),
              ]),
          actions: [
            TextButton(
                onPressed: editable ? () => Navigator.pop(context, false) : null,
                child: const Text('Cancel')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving…'
                    : _uncertain
                        ? 'Retry same draft'
                        : 'Create draft')),
          ],
        ));
  }
}
