part of 'stock_screen.dart';

class _PartDetailSheet extends ConsumerStatefulWidget {
  const _PartDetailSheet({
    required this.part,
    required this.isOwner,
  });

  final PartStockItem part;
  final bool isOwner;

  @override
  ConsumerState<_PartDetailSheet> createState() => _PartDetailSheetState();
}

class _PartDetailSheetState extends ConsumerState<_PartDetailSheet> {
  final _receive = TextEditingController();
  String? _destination;
  String? _pendingAction;
  final _transferQuantityController = TextEditingController(text: '1');
  double? _pendingTransferQuantity;
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  late final Future<Map<String, dynamic>> _availability;

  @override
  void initState() {
    super.initState();
    _availability =
        ref.read(apiClientProvider).readStaff('inventory/${widget.part.id}/availability');
  }

  @override
  void dispose() {
    _receive.dispose();
    _transferQuantityController.dispose();
    super.dispose();
  }

  Future<void> _submit(String action) async {
    final received = stockMilli(_receive.text);
    if (action == 'receive' && (received == null || received <= 0 || received > 100000000)) {
      setState(() => _error = 'Enter 0.001 to 100,000, with up to 3 decimals.');
      return;
    }
    if (action == 'transfer' && !_uncertain) {
      final raw = _transferQuantityController.text.trim();
      final quantity = double.tryParse(raw);
      if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(raw) ||
          quantity == null ||
          !quantity.isFinite ||
          quantity <= 0 ||
          quantity > widget.part.available ||
          quantity > 1000000) {
        setState(() =>
            _error = 'Enter an available quantity greater than zero, with up to 3 decimal places.');
        return;
      }
      _pendingTransferQuantity = quantity;
    }
    setState(() {
      _saving = true;
      _error = null;
      _pendingAction = action;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final client = ref.read(apiClientProvider);
      if (action == 'receive') {
        await client.adjustStock(
            partId: widget.part.id, delta: received! / 1000, idempotencyKey: _key);
      } else {
        await client.transferStock(
            sku: widget.part.sku,
            fromShopId: widget.part.shopId,
            toShopId: _destination!,
            quantity: _pendingTransferQuantity!,
            idempotencyKey: _key);
      }
      ref.invalidate(stockProvider);
      ref.invalidate(overviewProvider);
      if (mounted) {
        Navigator.of(context).pop();
        _showStockWriteConfirmation(
          messenger,
          action == 'receive'
              ? 'Added ${stockAmount(received! / 1000, widget.part.unit)} · ${widget.part.name}'
              : 'Stock transfer recorded.',
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain
            ? 'The result is unconfirmed. Retry the same stock movement.'
            : error.message;
        if (!_uncertain) {
          _key = newOperationKey();
          _pendingAction = null;
          _pendingTransferQuantity = null;
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final part = widget.part;
    final isOwner = widget.isOwner;
    final locked = _saving || _uncertain;

    String tr(String en, String hi) => _tr(context, en, hi);
    final branches = ref.watch(bootstrapProvider).value?.branches ?? const <BranchSummary>[];
    return PopScope(
        canPop: !_saving && !_uncertain,
        child: Padding(
            padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                20 +
                    MediaQuery.viewInsetsOf(context).bottom +
                    MediaQuery.paddingOf(context).bottom),
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${part.sku} · ${_shop(part.shopId)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: ClassicColors.muted,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              part.name,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: _saving || _uncertain ? null : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                      [
                        if (part.rack.isNotEmpty) 'Rack ${part.rack}',
                        part.brand,
                        part.category,
                        part.fitment,
                        part.barcode
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: _hint),
                  const SizedBox(height: 12),
                  Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                          color: ClassicColors.stockTint, borderRadius: BorderRadius.circular(18)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                            '${stockAmount(part.available, part.unit)} ${tr("available", "उपलब्ध")}',
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700, color: _gold)),
                        Text(
                            '${stockUnits(part.quantity)} on hand · ${stockUnits(part.reserved)} reserved'),
                        Text(
                            'Minimum ${stockUnits(part.minimum)}${part.quantity < part.minimum ? ' · Short by ${stockAmount(part.minimum - part.quantity, part.unit)}' : ''}',
                            style: _bold),
                      ])),
                  const SizedBox(height: 10),
                  Text(
                      'Sell ${formatPaiseInr(part.sellingPricePaise)}${isOwner && part.purchasePricePaise != null ? ' · Cost ${formatPaiseInr(part.purchasePricePaise!)}' : ''}',
                      style: _bold),
                  const SizedBox(height: 14),
                  if (part.quantity < part.minimum)
                    FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: _gold, foregroundColor: Colors.white),
                        onPressed: locked
                            ? null
                            : () async {
                                final saved = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => _ReorderDraftDialog(
                                        client: ref.read(apiClientProvider), part: part));
                                if (saved == true && context.mounted) {
                                  Navigator.pop(context, 'orders');
                                }
                              },
                        icon: const Icon(Icons.playlist_add),
                        label: Text(tr('Plan reorder', 'ऑर्डर बनाएँ'))),
                  if (part.reserved > 0)
                    TextButton.icon(
                        onPressed: locked ? null : () => Navigator.pop(context, 'held'),
                        icon: const Icon(Icons.directions_car_outlined),
                        label: Text(tr('See related repairs', 'संबंधित मरम्मत देखें'))),
                  if (part.available > 0)
                    OutlinedButton.icon(
                        onPressed: locked ? null : () => Navigator.pop(context, 'repair'),
                        icon: const Icon(Icons.build_outlined),
                        label:
                            Text(tr('Issue or reserve for repair', 'मरम्मत के लिए दें या रखें'))),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading: const Icon(Icons.move_to_inbox_outlined),
                      title: Text(tr('Receive stock', 'स्टॉक जोड़ें')),
                      subtitle: const Text('For deliveries without an order', style: _hint),
                      children: [
                        const Text(
                            'Already ordered here? Receive it under Supplier orders to avoid counting it twice.',
                            style: _hint),
                        TextButton(
                            onPressed: locked ? null : () => Navigator.pop(context, 'orders'),
                            child: const Text('Supplier orders')),
                        TextField(
                            controller: _receive,
                            enabled: !locked,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() => _error = null),
                            decoration:
                                InputDecoration(labelText: 'Quantity received (${part.unit})')),
                        const SizedBox(height: 8),
                        if (_error != null && _pendingAction != 'transfer')
                          Text(_error!, style: const TextStyle(color: ClassicColors.danger)),
                        FilledButton(
                            onPressed: _saving || (_uncertain && _pendingAction != 'receive')
                                ? null
                                : () => _submit('receive'),
                            child: Text(_uncertain && _pendingAction == 'receive'
                                ? 'Retry receipt'
                                : 'Add to stock')),
                      ]),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history),
                      title: Text(tr('Counts & history', 'गिनती और रिकॉर्ड')),
                      children: [
                        OutlinedButton.icon(
                          onPressed: _saving || _uncertain
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => StockMovementDialog(
                                      part: part, client: ref.read(apiClientProvider))),
                          icon: const Icon(Icons.history),
                          label: const Text('Stock movement history'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _saving || _uncertain
                              ? null
                              : () async {
                                  final counted = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => StockCountDialog(
                                      part: part,
                                      client: ref.read(apiClientProvider),
                                    ),
                                  );
                                  if (counted == true && context.mounted) {
                                    final messenger = ScaffoldMessenger.maybeOf(context);
                                    ref.invalidate(stockProvider);
                                    ref.invalidate(overviewProvider);
                                    Navigator.of(context).pop();
                                    _showStockWriteConfirmation(messenger, 'Stock count recorded.');
                                  }
                                },
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('Count stock'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _saving || _uncertain
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => StockCountHistoryDialog(
                                      part: part, client: ref.read(apiClientProvider))),
                          icon: const Icon(Icons.history),
                          label: const Text('Count history'),
                        ),
                      ]),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading: const Icon(Icons.storefront_outlined),
                      title: Text(isOwner ? 'Other shops & transfers' : 'Other shops'),
                      children: [
                        FutureBuilder<Map<String, dynamic>>(
                          future: _availability,
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return const Text('Unable to load other branches.');
                            }
                            if (!snapshot.hasData) return const LinearProgressIndicator();
                            final rows = (snapshot.data!['availability'] as List<dynamic>)
                                .cast<Map<String, dynamic>>();
                            return Column(
                                children: rows
                                    .map((row) => ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          title: Text((row['shopId'] as String)
                                              .replaceAll('shop_', 'Shop ')),
                                          trailing: Text('${row['quantity']} ${row['unit']}'),
                                        ))
                                    .toList());
                          },
                        ),
                        const SizedBox(height: 16),
                        const SizedBox(height: 12),
                        if (isOwner)
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _destination,
                            decoration: const InputDecoration(labelText: 'Transfer to branch'),
                            items: branches
                                .where((branch) => branch.id != part.shopId)
                                .map((branch) =>
                                    DropdownMenuItem(value: branch.id, child: Text(branch.name)))
                                .toList(),
                            onChanged: _saving || _uncertain
                                ? null
                                : (value) => setState(() => _destination = value),
                          ),
                        if (isOwner) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _transferQuantityController,
                            enabled: !_saving && !_uncertain,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                            decoration: InputDecoration(
                              labelText: 'Transfer quantity (${part.unit})',
                              helperText:
                                  'Immediate transfer. Available: ${part.available} ${part.unit}',
                            ),
                          ),
                        ],
                        if (isOwner) ...[
                          if (_error != null && _pendingAction != 'receive')
                            Text(_error!, style: const TextStyle(color: ClassicColors.danger)),
                          FilledButton(
                              onPressed: part.available > 0 &&
                                      _destination != null &&
                                      !_saving &&
                                      (!_uncertain || _pendingAction == 'transfer')
                                  ? () => _submit('transfer')
                                  : null,
                              child: Text(_uncertain && _pendingAction == 'transfer'
                                  ? 'Retry transfer'
                                  : 'Transfer now')),
                        ],
                      ]),
                ]))));
  }
}
