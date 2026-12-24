import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_client.dart';
import '../../data/models.dart';

/// Submit with `showDialog(barrierDismissible: false, builder: (_) => StockCountDialog(...))`.
class StockCountDialog extends StatefulWidget {
  const StockCountDialog({super.key, required this.part, required this.client});
  final PartStockItem part;
  final ClassicApiClient client;
  @override
  State<StockCountDialog> createState() => _StockCountDialogState();
}

class _StockCountDialogState extends State<StockCountDialog> {
  final _counted = TextEditingController();
  final _reason = TextEditingController();
  int? _expectedMilli;
  int? _expectedMovementRevision;
  int? _reservedMilli;
  Map<String, Object?>? _pendingBody;
  bool _loadingSnapshot = true;
  bool _staleSnapshot = false;
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;

  int? _parseMilli(String input) {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(input.trim());
    if (match == null) return null;
    final fraction = (match.group(2) ?? '').padRight(3, '0');
    final whole = int.tryParse(match.group(1)!);
    if (whole == null || whole > 1000000) return null;
    return whole * 1000 + (fraction.isEmpty ? 0 : int.parse(fraction));
  }

  String _displayMilli(int milli) {
    final whole = milli.abs() ~/ 1000;
    final fraction = (milli.abs() % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${milli < 0 ? '-' : ''}$whole${fraction.isEmpty ? '' : '.$fraction'}';
  }

  @override
  void initState() {
    super.initState();
    _loadSnapshot();
  }

  Future<void> _loadSnapshot() async {
    try {
      final data = await widget.client.readStaff('inventory/${widget.part.id}/count-token');
      if (!mounted) return;
      setState(() {
        _expectedMilli = (data['quantityMilli'] as num).toInt();
        _expectedMovementRevision = (data['movementRevision'] as num).toInt();
        _reservedMilli = (data['reservedMilli'] as num?)?.toInt() ?? 0;
        _counted.text = _displayMilli(_expectedMilli!);
        _loadingSnapshot = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = error is ApiException ? error.message : 'Unable to load the stock snapshot.'; _loadingSnapshot = false; });
    }
  }

  @override
  void dispose() { _counted.dispose(); _reason.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    final countedMilli = _parseMilli(_counted.text);
    final reason = _reason.text.trim();
    if (_expectedMilli == null || _expectedMovementRevision == null || countedMilli == null || countedMilli > 1000000000) {
      setState(() => _error = 'Enter a non-negative quantity with up to 3 decimal places.');
      return;
    }
    if (_staleSnapshot) {
      setState(() => _error = 'Stock moved since this count began. Close and reopen the count, then recount.');
      return;
    }
    if (reason.isEmpty) {
      setState(() => _error = 'Enter why the stock count is being recorded.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    _pendingBody ??= {
      'expectedQuantityMilli': _expectedMilli,
      'expectedMovementRevision': _expectedMovementRevision,
      'countedQuantityMilli': countedMilli,
      'reason': reason,
    };
    try {
      await widget.client.writeStaff('inventory/${widget.part.id}/counts', idempotencyKey: _key, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final e = error is ApiException ? error : null;
      setState(() {
        _uncertain = e == null || (e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500));
        _staleSnapshot = e?.statusCode == 409;
        _error = _uncertain ? 'Result unconfirmed. Retry the same count.' : e?.statusCode == 409
            ? '${e?.message ?? 'The stock snapshot changed.'} Close and reopen the count, then recount.' : e?.message;
        if (!_uncertain) { _key = newOperationKey(); _pendingBody = null; }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain && !_loadingSnapshot && !_staleSnapshot;
    return PopScope(canPop: enabled, child: AlertDialog(
      title: const Text('Count inventory'),
      scrollable: true,
      content: _loadingSnapshot ? const SizedBox(width: 320, child: LinearProgressIndicator()) : Column(mainAxisSize: MainAxisSize.min, children: [
        Align(alignment: Alignment.centerLeft, child: Text('${widget.part.name} · ${widget.part.sku}')),
        if (_expectedMilli != null) Align(alignment: Alignment.centerLeft, child: Text('Expected snapshot: ${_displayMilli(_expectedMilli!)} ${widget.part.unit}')),
        if (_reservedMilli != null) Align(alignment: Alignment.centerLeft, child: Text('Reserved at snapshot: ${_displayMilli(_reservedMilli!)} ${widget.part.unit}. Reservations may change while counting.')),
        TextField(controller: _counted, enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
          decoration: InputDecoration(labelText: 'Counted quantity (${widget.part.unit})')),
        if (_expectedMilli != null && _parseMilli(_counted.text) != null)
          Align(alignment: Alignment.centerLeft, child: Text('Variance: ${_displayMilli(_parseMilli(_counted.text)! - _expectedMilli!)} ${widget.part.unit}')),
        const Text('Saving applies the variance to stock. This is not a valuation or financial entry.'),
        TextField(controller: _reason, enabled: enabled, maxLength: 300, maxLines: 2,
          decoration: const InputDecoration(labelText: 'Reason')),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
      actions: [
        TextButton(onPressed: !_saving && !_uncertain ? () => Navigator.pop(context, false) : null, child: const Text('Cancel')),
        FilledButton(onPressed: !_saving && (enabled || _uncertain) ? _save : null, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same count' : 'Record count')),
      ],
    ));
  }
}

class StockCountHistoryDialog extends StatefulWidget {
  const StockCountHistoryDialog({super.key, required this.part, required this.client});
  final PartStockItem part;
  final ClassicApiClient client;
  @override
  State<StockCountHistoryDialog> createState() => _StockCountHistoryDialogState();
}

class _StockCountHistoryDialogState extends State<StockCountHistoryDialog> {
  late Future<Map<String, dynamic>> _history;
  @override
  void initState() { super.initState(); _history = _load(); }
  Future<Map<String, dynamic>> _load() => widget.client.readStaff('inventory/${widget.part.id}/counts');

  String _quantity(Object? raw) {
    final milli = (raw as num).toInt();
    final fraction = (milli.abs() % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${milli < 0 ? '-' : ''}${milli.abs() ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Count history · ${widget.part.sku}'),
    content: SizedBox(width: 520, height: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Could not load count history.'),
          TextButton(onPressed: () => setState(() => _history = _load()), child: const Text('Retry')),
        ]));
        }
        final data = snapshot.data!;
        final counts = (data['counts'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (counts.isEmpty) return const Center(child: Text('No physical counts recorded for this item.'));
        return ListView(children: [
          const Text('Physical count snapshots and recorded adjustments for this item. No-change counts are included.'),
          for (final row in counts) ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Expected ${_quantity(row['expectedQuantityMilli'])} · Counted ${_quantity(row['countedQuantityMilli'])} ${widget.part.unit}'),
            subtitle: Text('Variance ${_quantity((row['countedQuantityMilli'] as num).toInt() - (row['expectedQuantityMilli'] as num).toInt())} ${widget.part.unit}\n${row['createdAt']} · ${row['createdByName']}\nReason: ${row['reason']}'),
            isThreeLine: true,
          ),
          if (data['hasMore'] == true) const Text('Showing the latest 50 counts. Older records are not shown here.'),
        ]);
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}
