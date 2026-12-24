import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/status_badge.dart';

String _formatMilli(Object? raw) {
  if (raw is! num) return '—';
  final milli = raw.toInt();
  final whole = milli ~/ 1000;
  final fraction = (milli % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? '$whole' : '$whole.$fraction';
}

/// Owner workflow for dispatching, receiving, or cancelling transfers.
/// Mount from the stock area with the active branch list and selected shop id.
class StockTransfersScreen extends StatefulWidget {
  const StockTransfersScreen({super.key, required this.client, required this.branches, required this.shopId, this.canManage = false, this.onChanged});
  final ClassicApiClient client;
  final List<BranchSummary> branches;
  final String shopId;
  final bool canManage;
  final VoidCallback? onChanged;
  @override
  State<StockTransfersScreen> createState() => _StockTransfersScreenState();
}

class _StockTransfersScreenState extends State<StockTransfersScreen> {
  late Future<Map<String, dynamic>> _transfers;
  @override
  void initState() { super.initState(); _refresh(); }
  void _refresh() {
    _transfers = widget.client.readStaff('stock-transfers',
        query: {if (widget.shopId != 'all') 'shop_id': widget.shopId});
  }

  Future<void> _dispatch() async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _DispatchTransferDialog(client: widget.client, branches: widget.branches, selectedShopId: widget.shopId));
    if (saved == true && mounted) {
      widget.onChanged?.call();
      setState(_refresh);
    }
  }

  Future<void> _action(String id, String action) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _TransferActionDialog(client: widget.client, transferId: id, action: action));
    if (saved == true && mounted) {
      widget.onChanged?.call();
      setState(_refresh);
    }
  }

  Future<void> _receive(Map<String, dynamic> transfer) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _PartialTransferReceiptDialog(client: widget.client, transfer: transfer));
    if (saved == true && mounted) {
      widget.onChanged?.call();
      setState(_refresh);
    }
  }

  Future<void> _history(Map<String, dynamic> transfer) async {
    await showDialog<void>(context: context, builder: (_) => _TransferReceiptHistoryDialog(
      client: widget.client, transfer: transfer, shopId: widget.shopId));
  }

  Future<void> _noteDiscrepancy(Map<String, dynamic> transfer) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _TransferDiscrepancyDialog(client: widget.client, transfer: transfer));
    if (saved == true && mounted) setState(_refresh);
  }

  Future<void> _closeShortfall(Map<String, dynamic> transfer) async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _ShortfallClosureDialog(client: widget.client, transfer: transfer));
    if (mounted) { if (changed == true) widget.onChanged?.call(); setState(_refresh); }
  }

  Future<void> _reopenShortfall(Map<String, dynamic> transfer) async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _ShortfallReopenDialog(client: widget.client, transfer: transfer));
    if (mounted) { if (changed == true) widget.onChanged?.call(); setState(_refresh); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      const Expanded(child: Text('Interbranch transfers', style: TextStyle(fontWeight: FontWeight.w700))),
      if (widget.canManage) TextButton.icon(onPressed: _dispatch, icon: const Icon(Icons.local_shipping_outlined), label: const Text('Dispatch')),
    ]),
    const Text('Receipts add only the quantity received. Any balance remains in transit; cancellation is available before the first receipt.', style: TextStyle(fontSize: 12)),
    FutureBuilder<Map<String, dynamic>>(
      future: _transfers,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load transfers.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final transfers = (snapshot.data!['transfers'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (transfers.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('No transfers for this branch.'));
        return Column(children: transfers.map((transfer) {
          final status = transfer['status'] as String;
          final statusDisplay = stockTransferStatusDisplay(status, AppLocalizations.of(context));
          final received = (transfer['receivedQuantityMilli'] as num).toInt();
          return Card(child: ListTile(
            title: Text('${transfer['itemName']} · ${_formatMilli(transfer['quantityMilli'])} ${transfer['unit']}'),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${transfer['sourceShopName']} → ${transfer['destinationShopName']}'),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StatusBadge(label: statusDisplay.label, tone: statusDisplay.tone),
                if (status == 'SHORT_CLOSED')
                  Text('Shortfall ${_formatMilli(transfer['shortfallMilli'])} ${transfer['unit']}'),
              ]),
              const SizedBox(height: 4),
              Text('Received ${_formatMilli(received)} ${transfer['unit']} · ${transfer['createdAt']}'),
              if ((transfer['note'] as String).isNotEmpty) Text(transfer['note'] as String),
            ]),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              tooltip: 'Transfer actions',
              onSelected: (action) {
                if (action == 'history') { _history(transfer); }
                else if (action == 'receive') { _receive(transfer); }
                else if (action == 'discrepancy') { _noteDiscrepancy(transfer); }
                else if (action == 'closeShortfall') { _closeShortfall(transfer); }
                else if (action == 'reopenShortfall') { _reopenShortfall(transfer); }
                else { _action(transfer['id'] as String, action); }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'history', child: Text('Receipt and discrepancy history')),
                if (status == 'IN_TRANSIT' && widget.canManage) const PopupMenuItem(value: 'receive', child: Text('Record receipt')),
                if (status == 'IN_TRANSIT' && widget.canManage) const PopupMenuItem(value: 'discrepancy', child: Text('Note discrepancy')),
                if (status == 'IN_TRANSIT' && widget.canManage) const PopupMenuItem(value: 'closeShortfall', child: Text('Close remaining shortfall')),
                if (status == 'SHORT_CLOSED' && widget.canManage) const PopupMenuItem(value: 'reopenShortfall', child: Text('Correct and reopen shortfall')),
                if (status == 'IN_TRANSIT' && widget.canManage && received == 0) const PopupMenuItem(value: 'cancel', child: Text('Cancel and restore source stock')),
              ],
            ),
          ));
        }).toList());
      },
    ),
  ]);
}

class _TransferReceiptHistoryDialog extends StatelessWidget {
  const _TransferReceiptHistoryDialog({required this.client, required this.transfer, required this.shopId});
  final ClassicApiClient client;
  final Map<String, dynamic> transfer;
  final String shopId;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Transfer history'),
    content: SizedBox(width: 420, child: FutureBuilder<Map<String, dynamic>>(
      future: client.readStaff('stock-transfers/${transfer['id']}/receipts', query: {if (shopId != 'all') 'shop_id': shopId}),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load receipt history.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final data = snapshot.data!;
        final receipts = (data['receipts'] as List<dynamic>).cast<Map<String, dynamic>>();
        final discrepancies = (data['discrepancies'] as List<dynamic>).cast<Map<String, dynamic>>();
        return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Receipts', style: TextStyle(fontWeight: FontWeight.bold)),
          if (data['legacyFullReceipt'] == true) Text('The full quantity (${_formatMilli(data['legacyQuantityMilli'])} ${transfer['unit']}) was received under the earlier full-receipt workflow.\n${data['outcomeAt']} · ${data['outcomeBy']}')
          else if (data['status'] == 'CANCELLED') Text('The transfer was cancelled before receipt and its quantity restored to the source branch.\n${data['outcomeAt']} · ${data['outcomeBy']}')
          else if (receipts.isEmpty) const Text('No receipts have been recorded.'),
          ...receipts.map((receipt) => ListTile(
            title: Text('${_formatMilli(receipt['quantityMilli'])} ${transfer['unit']}'),
            subtitle: Text('${receipt['createdAt']} · ${receipt['recordedBy']}${(receipt['note'] as String).isEmpty ? '' : '\n${receipt['note']}'}'),
          )),
          if ((data['closureHistory'] as List<dynamic>? ?? const []).isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Shortfall closure history', style: TextStyle(fontWeight: FontWeight.bold)),
            for (final closure in (data['closureHistory'] as List<dynamic>).cast<Map<String, dynamic>>())
              ListTile(contentPadding: EdgeInsets.zero,
                title: Text('${_formatMilli(closure['shortfallMilli'])} ${transfer['unit']} · ${stockTransferKindDisplay(closure['kind'] as String? ?? '', AppLocalizations.of(context))}'),
                subtitle: Text('Closed ${closure['createdAt']} · ${closure['recordedBy']}\nReason: ${closure['reason']}${closure['reopenedAt'] == null ? '' : '\nReopened ${closure['reopenedAt']} · ${closure['reopenedBy']}\nReason: ${closure['reopenReason']}'}')),
            const Text('Closing or reopening does not move stock or post accounting value.'),
          ],
          const SizedBox(height: 12),
          const Text('Discrepancy observations', style: TextStyle(fontWeight: FontWeight.bold)),
          const Text('Notes do not settle or move stock.'),
          if (discrepancies.isEmpty) const Text('No discrepancy observations recorded.'),
          ...discrepancies.map((note) => ListTile(
            title: Text('${stockTransferKindDisplay(note['kind'] as String? ?? '', AppLocalizations.of(context))} · ${_formatMilli(note['quantityMilli'])} ${transfer['unit']}'),
            subtitle: Text('${note['createdAt']} · ${note['recordedBy']}\n${note['note']}'),
          )),
        ]));
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _DispatchTransferDialog extends StatefulWidget {
  const _DispatchTransferDialog({required this.client, required this.branches, required this.selectedShopId});
  final ClassicApiClient client;
  final List<BranchSummary> branches;
  final String selectedShopId;
  @override
  State<_DispatchTransferDialog> createState() => _DispatchTransferDialogState();
}

class _DispatchTransferDialogState extends State<_DispatchTransferDialog> {
  final _quantity = TextEditingController(text: '1');
  final _note = TextEditingController();
  late String? _sourceShopId;
  String? _destinationShopId;
  String? _itemId;
  Future<Map<String, dynamic>>? _items;
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  int? _milli(String raw) {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(raw.trim());
    if (match == null) return null;
    final whole = int.tryParse(match.group(1)!);
    if (whole == null || whole > 1000000) return null;
    final fraction = (match.group(2) ?? '').padRight(3, '0');
    return whole * 1000 + (fraction.isEmpty ? 0 : int.parse(fraction));
  }

  @override
  void initState() {
    super.initState();
    _sourceShopId = widget.selectedShopId == 'all' ? null : widget.selectedShopId;
    if (_sourceShopId != null) _loadItems();
  }
  @override
  void dispose() { _quantity.dispose(); _note.dispose(); super.dispose(); }
  void _loadItems() {
    final source = _sourceShopId;
    if (source == null) return;
    _itemId = null;
    _items = widget.client.readStaff('inventory', query: {'shop_id': source});
  }

  Future<void> _save() async {
    if (_saving) return;
    final quantityMilli = _milli(_quantity.text);
    if (_sourceShopId == null || _destinationShopId == null || _itemId == null || quantityMilli == null || quantityMilli <= 0 || quantityMilli > 1000000000) {
      setState(() => _error = 'Choose both branches and a part, then enter a positive quantity to 3 decimal places.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('inventory/$_itemId/transfers', idempotencyKey: _key, body: {
        'destinationShopId': _destinationShopId,
        'quantityMilli': quantityMilli,
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Dispatch result unconfirmed. Retry the same transfer.' : e.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) setState(() { _uncertain = true; _error = 'Dispatch result unconfirmed. Retry the same transfer.'; });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = !_saving && !_uncertain;
    final sourceBranches = widget.branches;
    final destinationBranches = widget.branches.where((branch) => branch.id != _sourceShopId).toList();
    return PopScope(canPop: canEdit, child: AlertDialog(
      title: const Text('Dispatch stock transfer'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_sourceShopId == null) DropdownButtonFormField<String>(
          initialValue: _sourceShopId,
          decoration: const InputDecoration(labelText: 'Source branch'),
          items: sourceBranches.map((branch) => DropdownMenuItem(value: branch.id, child: Text(branch.name))).toList(),
          onChanged: canEdit ? (value) => setState(() { _sourceShopId = value; _destinationShopId = null; _loadItems(); _key = newOperationKey(); }) : null,
        ) else Align(alignment: Alignment.centerLeft, child: Text('Source: ${sourceBranches.where((b) => b.id == _sourceShopId).firstOrNull?.name ?? _sourceShopId}')),
        DropdownButtonFormField<String>(
          initialValue: _destinationShopId,
          decoration: const InputDecoration(labelText: 'Destination branch'),
          items: destinationBranches.map((branch) => DropdownMenuItem(value: branch.id, child: Text(branch.name))).toList(),
          onChanged: canEdit ? (value) => setState(() { _destinationShopId = value; _key = newOperationKey(); }) : null,
        ),
        if (_items != null) FutureBuilder<Map<String, dynamic>>(
          future: _items,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Unable to load source inventory.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final items = (snapshot.data!['items'] as List<dynamic>).cast<Map<String, dynamic>>();
            if (items.isEmpty) return const Text('No source inventory items.');
            final selected = items.any((item) => item['id'] == _itemId) ? _itemId : items.first['id'] as String;
            _itemId = selected;
            return DropdownButtonFormField<String>(
              initialValue: selected, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Part'),
              items: items.map((item) => DropdownMenuItem(value: item['id'] as String, child: Text('${item['name']} · ${item['quantity']} on hand, ${((item['quantity'] as num) - ((item['reserved'] as num?) ?? 0))} ${item['unit']} available', overflow: TextOverflow.ellipsis))).toList(),
              onChanged: canEdit ? (value) => setState(() { _itemId = value; _key = newOperationKey(); }) : null,
            );
          },
        ),
        TextField(controller: _quantity, enabled: canEdit,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
          decoration: const InputDecoration(labelText: 'Dispatch quantity')),
        TextField(controller: _note, enabled: canEdit, maxLength: 200,
          decoration: const InputDecoration(labelText: 'Note (optional)')),
        const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(top: 8), child: Text('Dispatch deducts stock immediately. The destination is credited as receipts are recorded. Cancellation is available before the first receipt.', style: TextStyle(fontSize: 12)))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
      actions: [
        TextButton(onPressed: canEdit ? () => Navigator.pop(context, false) : null, child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same dispatch' : 'Dispatch')),
      ],
    ));
  }
}

class _ShortfallReopenDialog extends StatefulWidget {
  const _ShortfallReopenDialog({required this.client, required this.transfer});
  final ClassicApiClient client;
  final Map<String, dynamic> transfer;
  @override
  State<_ShortfallReopenDialog> createState() => _ShortfallReopenDialogState();
}

class _ShortfallReopenDialogState extends State<_ShortfallReopenDialog> {
  final _reason = TextEditingController();
  final _key = newOperationKey();
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _conflict = false;
  String? _error;
  @override
  void dispose() { _reason.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving || _conflict) return;
    final closureId = widget.transfer['closureId'];
    if (_body == null && (closureId is! String || closureId.isEmpty || _reason.text.trim().isEmpty)) {
      setState(() => _error = 'A current closure and a correction reason are required.'); return;
    }
    _body ??= {'expectedClosureId': closureId, 'reason': _reason.text.trim()};
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('stock-transfers/${widget.transfer['id']}/shortfall-reopen', body: _body!, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final api = error is ApiException ? error : null;
      setState(() {
        _uncertain = api == null || (api.code != 'NOT_IMPLEMENTED' && (api.statusCode < 400 || api.statusCode >= 500));
        _conflict = api?.statusCode == 409 || api?.statusCode == 404;
        _error = _uncertain ? 'Result unconfirmed. Retry the same correction before leaving.'
          : _conflict ? '${api!.message} Return to refresh the transfer.' : api!.message;
        if (!_uncertain) _body = null;
      });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_saving && !_uncertain && !_conflict;
    return PopScope(canPop: editable || _conflict, child: AlertDialog(
      title: const Text('Correct shortfall closure'), scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Reopen this transfer to correct a mistaken closure. Its remaining quantity becomes in transit again; stock and accounting do not change. The original closure remains in history.'),
        TextField(controller: _reason, enabled: editable, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Correction reason required')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: _conflict ? () => Navigator.pop(context, true) : editable ? () => Navigator.pop(context, false) : null,
          child: Text(_conflict ? 'Back and refresh' : 'Cancel')),
        if (!_conflict) FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same correction' : 'Reopen transfer')),
      ],
    ));
  }
}

class _ShortfallClosureDialog extends StatefulWidget {
  const _ShortfallClosureDialog({required this.client, required this.transfer});
  final ClassicApiClient client;
  final Map<String, dynamic> transfer;
  @override
  State<_ShortfallClosureDialog> createState() => _ShortfallClosureDialogState();
}

class _ShortfallClosureDialogState extends State<_ShortfallClosureDialog> {
  final _reason = TextEditingController();
  final _key = newOperationKey();
  String _kind = 'MISSING';
  bool _saving = false, _uncertain = false, _conflict = false;
  String? _error;
  Map<String, Object?>? _body;
  @override
  void dispose() { _reason.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving || _conflict) return;
    final received = (widget.transfer['receivedQuantityMilli'] as num).toInt();
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() - received;
    if (_body == null && (_reason.text.trim().isEmpty || remaining <= 0)) {
      setState(() => _error = 'Enter a reason and check that quantity remains in transit.'); return;
    }
    _body ??= {'kind': _kind, 'reason': _reason.text.trim(), 'expectedReceivedMilli': received, 'shortfallMilli': remaining};
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('stock-transfers/${widget.transfer['id']}/shortfall-closure', body: _body!, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final api = error is ApiException ? error : null;
      setState(() {
        _uncertain = api == null || (api.code != 'NOT_IMPLEMENTED' && (api.statusCode < 400 || api.statusCode >= 500));
        _conflict = api?.statusCode == 409;
        _error = _uncertain ? 'Result unconfirmed. Retry the same closure before leaving.'
          : _conflict ? '${api!.message} Return to refresh the transfer.' : api!.message;
        if (!_uncertain) _body = null;
      });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_saving && !_uncertain && !_conflict;
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() - (widget.transfer['receivedQuantityMilli'] as num).toInt();
    return PopScope(canPop: editable || _conflict, child: AlertDialog(
      title: const Text('Close transfer shortfall'), scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Close all ${_formatMilli(remaining)} ${widget.transfer['unit']} still in transit as a shortfall?'),
        const Text('Already received stock stays at the destination. Receipts and cancellation are blocked until an owner records a correction and reopens the transfer. No accounting value is posted.'),
        DropdownButtonFormField<String>(initialValue: _kind, decoration: const InputDecoration(labelText: 'Shortfall type'),
          items: const [DropdownMenuItem(value: 'MISSING', child: Text('Missing')), DropdownMenuItem(value: 'DAMAGED', child: Text('Damaged')), DropdownMenuItem(value: 'OTHER', child: Text('Other'))],
          onChanged: editable ? (value) => setState(() => _kind = value ?? _kind) : null),
        TextField(controller: _reason, enabled: editable, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason required')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: _conflict ? () => Navigator.pop(context, true) : editable ? () => Navigator.pop(context, false) : null,
          child: Text(_conflict ? 'Back and refresh' : 'Cancel')),
        if (!_conflict) FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same closure' : 'Close with shortfall')),
      ],
    ));
  }
}

class _TransferDiscrepancyDialog extends StatefulWidget {
  const _TransferDiscrepancyDialog({required this.client, required this.transfer});
  final ClassicApiClient client;
  final Map<String, dynamic> transfer;
  @override
  State<_TransferDiscrepancyDialog> createState() => _TransferDiscrepancyDialogState();
}

class _TransferDiscrepancyDialogState extends State<_TransferDiscrepancyDialog> {
  final _quantity = TextEditingController();
  final _note = TextEditingController();
  final _key = newOperationKey();
  String _kind = 'MISSING';
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  @override
  void dispose() { _quantity.dispose(); _note.dispose(); super.dispose(); }

  Future<void> _save() async {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(_quantity.text.trim());
    final whole = match == null ? null : int.tryParse(match.group(1)!);
    final amount = whole == null || whole > 1000000 ? 0 :
        whole * 1000 + int.parse((match!.group(2) ?? '').padRight(3, '0'));
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() - (widget.transfer['receivedQuantityMilli'] as num).toInt();
    if (amount <= 0 || amount > remaining || _note.text.trim().isEmpty) {
      setState(() => _error = 'Enter a description and a positive quantity no greater than the amount in transit.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('stock-transfers/${widget.transfer['id']}/discrepancy-notes',
        body: {'kind': _kind, 'quantityMilli': amount, 'note': _note.text.trim()}, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Result unconfirmed. Retry this same note.' : e.message;
      });
    } catch (_) {
      if (mounted) setState(() { _uncertain = true; _error = 'Result unconfirmed. Retry this same note.'; });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = !_saving && !_uncertain;
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() - (widget.transfer['receivedQuantityMilli'] as num).toInt();
    return PopScope(canPop: canEdit, child: AlertDialog(
      title: const Text('Note transfer discrepancy'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${_formatMilli(remaining)} ${widget.transfer['unit']} currently in transit.'),
        const Text('This records an observation only. It does not settle or move stock, and the balance remains in transit.'),
        DropdownButtonFormField<String>(initialValue: _kind, decoration: const InputDecoration(labelText: 'Observation'),
          items: const [DropdownMenuItem(value: 'MISSING', child: Text('Missing')), DropdownMenuItem(value: 'DAMAGED', child: Text('Damaged')), DropdownMenuItem(value: 'OTHER', child: Text('Other'))],
          onChanged: canEdit ? (value) => setState(() => _kind = value ?? _kind) : null),
        TextField(controller: _quantity, enabled: canEdit, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
          decoration: const InputDecoration(labelText: 'Observed quantity', helperText: 'Up to 3 decimal places')),
        TextField(controller: _note, enabled: canEdit, maxLength: 200, decoration: const InputDecoration(labelText: 'Description required')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: canEdit ? () => Navigator.pop(context, false) : null, child: const Text('Back')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same note' : 'Record observation')),
      ],
    ));
  }
}

class _PartialTransferReceiptDialog extends StatefulWidget {
  const _PartialTransferReceiptDialog({required this.client, required this.transfer});
  final ClassicApiClient client;
  final Map<String, dynamic> transfer;
  @override
  State<_PartialTransferReceiptDialog> createState() => _PartialTransferReceiptDialogState();
}

class _PartialTransferReceiptDialogState extends State<_PartialTransferReceiptDialog> {
  final _quantity = TextEditingController();
  final _note = TextEditingController();
  final _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void dispose() { _quantity.dispose(); _note.dispose(); super.dispose(); }

  int? get _quantityMilli {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(_quantity.text.trim());
    if (match == null) return null;
    final whole = int.tryParse(match.group(1)!);
    if (whole == null || whole > 1000000) return null;
    return whole * 1000 + int.parse((match.group(2) ?? '').padRight(3, '0'));
  }

  Future<void> _save() async {
    final amount = _quantityMilli;
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() -
        (widget.transfer['receivedQuantityMilli'] as num).toInt();
    if (amount == null || amount <= 0 || amount > remaining) {
      setState(() => _error = 'Enter a positive quantity no greater than the amount in transit.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('stock-transfers/${widget.transfer['id']}/receipts',
        body: {'quantityMilli': amount, 'note': _note.text.trim()}, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Result unconfirmed. Retry this same receipt.' : e.message;
      });
    } catch (_) {
      if (mounted) setState(() { _uncertain = true; _error = 'Result unconfirmed. Retry this same receipt.'; });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = !_saving && !_uncertain;
    final remaining = (widget.transfer['quantityMilli'] as num).toInt() -
        (widget.transfer['receivedQuantityMilli'] as num).toInt();
    return PopScope(canPop: canEdit, child: AlertDialog(
      title: const Text('Record transfer receipt'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${widget.transfer['itemName']} · ${_formatMilli(remaining)} ${widget.transfer['unit']} in transit'),
        TextField(controller: _quantity, enabled: canEdit, autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
          decoration: const InputDecoration(labelText: 'Quantity received', helperText: 'Up to 3 decimal places')),
        TextField(controller: _note, enabled: canEdit, maxLength: 200,
          decoration: const InputDecoration(labelText: 'Receipt note (optional)')),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
      actions: [
        TextButton(onPressed: canEdit ? () => Navigator.pop(context, false) : null, child: const Text('Back')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same receipt' : 'Record receipt')),
      ],
    ));
  }
}

class _TransferActionDialog extends StatefulWidget {
  const _TransferActionDialog({required this.client, required this.transferId, required this.action});
  final ClassicApiClient client;
  final String transferId;
  final String action;
  @override
  State<_TransferActionDialog> createState() => _TransferActionDialogState();
}

class _TransferActionDialogState extends State<_TransferActionDialog> {
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  Future<void> _save() async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('stock-transfers/${widget.transferId}/${widget.action}', body: {}, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Result unconfirmed. Retry the same action.' : e.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) setState(() { _uncertain = true; _error = 'Result unconfirmed. Retry the same action.'; });
    } finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: Text(widget.action == 'receive' ? 'Receive full transfer' : 'Cancel transfer'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(widget.action == 'receive'
          ? 'This records the entire dispatched quantity at the destination. Partial receipt is not supported.'
          : 'This cancels an in-transit transfer and restores the dispatched quantity to the source branch.'),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ]),
    actions: [
      TextButton(onPressed: !_saving && !_uncertain ? () => Navigator.pop(context, false) : null, child: const Text('Back')),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same action' : widget.action == 'receive' ? 'Receive full quantity' : 'Cancel transfer')),
    ],
  ));
}
