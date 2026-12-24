import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';

import '../../core/theme/classic_theme.dart';
import '../stock/stock_quantity.dart';
import '../stock/repair_parts.dart';

Future<bool> showJobPartMovement(BuildContext context,
    {required JobItem job,
    required ClassicApiClient client,
    String? itemId,
    String action = 'ISSUE'}) async {
  return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) =>
              _JobPartMovementDialog(job: job, client: client, itemId: itemId, action: action)) ??
      false;
}

/// Job scoped inventory issue and return history. Mount in the job detail view.
class JobPartsPanel extends ConsumerStatefulWidget {
  const JobPartsPanel({super.key, required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;
  @override
  ConsumerState<JobPartsPanel> createState() => _JobPartsPanelState();
}

class _JobPartsPanelState extends ConsumerState<JobPartsPanel> {
  late Future<Map<String, dynamic>> _movements;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _movements = widget.client.readStaff('jobs/${widget.job.id}/parts');
  }

  Future<void> _openMovement([String? id, String action = 'ISSUE']) async {
    final saved = await showJobPartMovement(context,
        job: widget.job, client: widget.client, itemId: id, action: action);
    if (!mounted || !saved) return;
    ref.invalidate(stockProvider);
    ref.invalidate(overviewProvider);
    ref.invalidate(repairPartsProvider);
    setState(_refresh);
  }

  Future<void> _correctConsumption(Map<String, dynamic> entry) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _ConsumptionCorrectionDialog(client: widget.client, job: widget.job, entry: entry));
    if (saved == true && mounted) {
      ref.invalidate(repairPartsProvider);
      setState(_refresh);
    }
  }

  bool get _open => widget.job.stage != 'DELIVERED_AND_CLOSED';
  Widget _part(Map<String, dynamic> row, {bool reservation = false}) {
    final id = row['itemId'] as String;
    final pending = (row[reservation ? 'reservedMilli' : 'unconsumedMilli'] as num).toInt();
    final unit = row['unit'];
    return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: pending > 0 ? ClassicColors.stockTint : ClassicColors.greenPale),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${row["name"]}', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${row["sku"]}', style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          if (!reservation)
            Text(
                'Issued ${_formatMilli(row["issuedMilli"])} · Used ${_formatMilli(row["consumedMilli"])} · Returned ${_formatMilli(row["returnedMilli"])} $unit'),
          if (pending > 0) ...[
            const SizedBox(height: 6),
            Text('${_formatMilli(pending)} $unit ${reservation ? "reserved" : "with staff"}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, color: ClassicColors.stockAccent)),
            Wrap(spacing: 8, children: [
              if (_open)
                FilledButton(
                    onPressed: () => _openMovement(id, reservation ? 'ISSUE_RESERVED' : 'CONSUME'),
                    child: Text(reservation ? 'Issue reserved' : 'Mark used')),
              if (reservation || _open)
                OutlinedButton(
                    onPressed: () => _openMovement(id, reservation ? 'RELEASE' : 'RETURN'),
                    child: Text(reservation ? 'Release' : 'Return unused')),
            ]),
          ],
        ]));
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Job parts', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              if (_open)
                TextButton.icon(
                    onPressed: () => _openMovement(),
                    icon: const Icon(Icons.add),
                    label: const Text('Issue or reserve')),
            ]),
        const Text('Add billable parts to the estimate separately.',
            style: TextStyle(color: ClassicColors.muted, fontSize: 13)),
        FutureBuilder<Map<String, dynamic>>(
          future: _movements,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Row(children: [
                const Expanded(child: Text('Unable to load part history.')),
                TextButton(onPressed: () => setState(_refresh), child: const Text('Retry')),
              ]);
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final records =
                (snapshot.data!['movements'] as List<dynamic>).cast<Map<String, dynamic>>();
            final summary = (snapshot.data!['summary'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>();
            final reservations = (snapshot.data!['reservations'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>();
            final reservationHistory =
                (snapshot.data!['reservationHistory'] as List<dynamic>? ?? const [])
                    .cast<Map<String, dynamic>>();
            final consumptionHistory =
                (snapshot.data!['consumptionHistory'] as List<dynamic>? ?? const [])
                    .cast<Map<String, dynamic>>();

            if (summary.isEmpty &&
                reservations.isEmpty &&
                records.isEmpty &&
                reservationHistory.isEmpty &&
                consumptionHistory.isEmpty) {
              return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text('No parts recorded yet.'));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final row in reservations.where((r) => (r['reservedMilli'] as num) > 0))
                _part(row, reservation: true),
              for (final row in summary) _part(row),
              if (records.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Movement history (${records.length})'),
                  children: records
                      .map((record) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${record['name']} · ${record['action'] == 'ISSUE' ? 'Issued' : 'Returned'} ${record['quantity']} ${record['unit']}'),
                            subtitle: Text('${record['createdByName']} · ${record['createdAt']}'),
                          ))
                      .toList(),
                ),
              if (reservationHistory.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Reservation history (${reservationHistory.length})'),
                  children: reservationHistory
                      .map((entry) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${entry['name']} · ${entry['action']} ${_formatMilli(entry['quantityMilli'])} ${entry['unit']}'),
                            subtitle: Text('${entry['createdByName']} · ${entry['createdAt']}'),
                          ))
                      .toList(),
                ),
              if (consumptionHistory.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Consumption history (${consumptionHistory.length})'),
                  children: consumptionHistory.map((entry) {
                    final isCorrection = entry['reversalOf'] != null;
                    final isReversed = (entry['isReversed'] as num?)?.toInt() == 1;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                          '${entry['name']} · ${isCorrection ? 'Consumption corrected' : 'Consumed'} ${_formatMilli(entry['quantityMilli'])} ${entry['unit']}${isReversed ? ' · Corrected' : ''}'),
                      subtitle: Text(
                          '${entry['createdByName']} · ${entry['createdAt']}${(entry['note'] as String).isEmpty ? '' : '\n${entry['note']}'}'),
                      trailing: !isCorrection && !isReversed
                          ? TextButton(
                              onPressed: () => _correctConsumption(entry),
                              child: const Text('Correct'))
                          : null,
                    );
                  }).toList(),
                ),
            ]);
          },
        ),
      ]);

  String _formatMilli(Object? value) {
    final milli = (value as num).toInt();
    final fraction =
        (milli.abs() % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${milli < 0 ? '-' : ''}${milli.abs() ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'}';
  }
}

class _ConsumptionCorrectionDialog extends StatefulWidget {
  const _ConsumptionCorrectionDialog(
      {required this.client, required this.job, required this.entry});
  final ClassicApiClient client;
  final JobItem job;
  final Map<String, dynamic> entry;
  @override
  State<_ConsumptionCorrectionDialog> createState() => _ConsumptionCorrectionDialogState();
}

class _ConsumptionCorrectionDialogState extends State<_ConsumptionCorrectionDialog> {
  final _reason = TextEditingController();
  bool _busy = false, _uncertain = false;
  String? _error, _key;
  Map<String, Object?>? _body;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_body == null) {
      if (_reason.text.trim().isEmpty) {
        setState(() => _error = 'Enter why this consumption record is being corrected.');
        return;
      }
      _body = {'reason': _reason.text.trim()};
      _key = newOperationKey();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff(
          'jobs/${widget.job.id}/parts/consumption/${widget.entry['id']}/reverse',
          body: _body!,
          idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final apiError = error is ApiException ? error : null;
      setState(() {
        _uncertain = apiError == null || apiError.isNetworkError || apiError.statusCode >= 500;
        _error =
            _uncertain ? 'The result is unknown. Retry the same correction.' : apiError!.message;
        if (!_uncertain) {
          _body = null;
          _key = null;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _busy || _uncertain;
    return PopScope(
        canPop: !locked,
        child: AlertDialog(
          title: const Text('Correct consumption record'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                'This preserves the original ${_formatQuantity(widget.entry['quantityMilli'])} ${widget.entry['unit']} entry and adds a reasoned reversal. It does not change stock movements or the invoice.'),
            TextField(
                controller: _reason,
                enabled: !locked,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Correction reason *')),
            if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
          actions: [
            TextButton(
                onPressed: locked ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy
                    ? 'Saving…'
                    : _uncertain
                        ? 'Retry same correction'
                        : 'Correct record')),
          ],
        ));
  }

  String _formatQuantity(Object? value) {
    final milli = (value as num).toInt();
    final fraction = (milli % 1000).toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${milli ~/ 1000}${fraction.isEmpty ? '' : '.$fraction'}';
  }
}

class _JobPartMovementDialog extends StatefulWidget {
  const _JobPartMovementDialog(
      {required this.job, required this.client, required this.itemId, required this.action});
  final String? itemId;
  final String action;

  final JobItem job;
  final ClassicApiClient client;
  @override
  State<_JobPartMovementDialog> createState() => _JobPartMovementDialogState();
}

class _JobPartMovementDialogState extends State<_JobPartMovementDialog> {
  late Future<Map<String, dynamic>> _inventory;
  String? _itemId;
  final _quantity = TextEditingController(text: '1');
  String _action = 'ISSUE';
  String _query = '';
  int _available = 0;
  String? _error;
  String? _pendingKey;
  Map<String, Object?>? _pendingBody;
  final _note = TextEditingController();
  bool _saving = false;
  bool _uncertain = false;
  @override
  void initState() {
    super.initState();

    _itemId = widget.itemId;
    _action = widget.action;
    if (!_fromShelf) _quantity.clear();
    _inventory = _loadInventory();
  }

  bool get _fromShelf => _action == 'ISSUE' || _action == 'RESERVE';
  Future<Map<String, dynamic>> _loadInventory() async {
    final (items, parts) = await (
      widget.client.fetchStock(shopId: widget.job.shopId),
      widget.client.readStaff('jobs/${widget.job.id}/parts')
    ).wait;
    final summary = (parts['summary'] as List<dynamic>).cast<Map<String, dynamic>>();
    final reservations = (parts['reservations'] as List<dynamic>).cast<Map<String, dynamic>>();
    return {
      'items': items,
      'reserved': {
        for (final row in reservations)
          row['itemId'] as String: (row['reservedMilli'] as num).toInt()
      },
      'withStaff': {
        for (final row in summary) row['itemId'] as String: (row['unconsumedMilli'] as num).toInt()
      }
    };
  }

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final milli = stockMilli(_quantity.text);
    if (milli == null || milli <= 0 || _itemId == null) {
      setState(() => _error = 'Enter a positive quantity with up to 3 decimals.');
      return;
    }
    if (!_uncertain && milli > _available) {
      setState(() => _error = 'Only ${stockUnits(_available / 1000)} available for this action.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final key = _pendingKey ??= newOperationKey();
    final isReservation =
        _action == 'RESERVE' || _action == 'RELEASE' || _action == 'ISSUE_RESERVED';
    final isConsumption = _action == 'CONSUME';
    final body = _pendingBody ??= isConsumption
        ? {'itemId': _itemId, 'quantityMilli': milli, 'note': _note.text.trim()}
        : {
            'itemId': _itemId,
            'action': _action == 'ISSUE_RESERVED' ? 'ISSUE' : _action,
            'quantityMilli': milli
          };
    try {
      final path =
          'jobs/${widget.job.id}/parts${isConsumption ? '/consumption' : isReservation ? '/reservations' : ''}';
      await widget.client.writeStaff(path, idempotencyKey: key, body: body);
      _pendingKey = null;
      _pendingBody = null;
      _uncertain = false;
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final e = error is ApiException ? error : null;
      setState(() {
        _uncertain = e == null ||
            (e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500));
        _error = _uncertain ? 'Result unconfirmed. Retry this same movement.' : e!.message;
        if (!_uncertain) {
          _pendingKey = null;
          _pendingBody = null;
        }
      });
      if (e?.statusCode == 409) _inventory = _loadInventory();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _saving || _uncertain;
    final (label, help) = switch (_action) {
      'RESERVE' => ('Reserve', 'Hold on the shelf for this repair.'),
      'RELEASE' => ('Release', 'Make reserved parts available to other jobs.'),
      'ISSUE_RESERVED' => ('Issue reserved', 'Take these reserved parts off the shelf.'),
      'CONSUME' => ('Mark used', 'Already taken off the shelf. This records what was fitted.'),
      'RETURN' => ('Return unused', 'Put unused parts back on the shelf.'),
      _ => ('Issue part', 'Take parts off the shelf and give them to staff.'),
    };
    return PopScope(
        canPop: !locked,
        child: AlertDialog(
            scrollable: true,
            title: Text(widget.job.registrationDisplay),
            content: SizedBox(
                width: 380,
                child: FutureBuilder<Map<String, dynamic>>(
                    future: _inventory,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return TextButton(
                            onPressed: () => setState(() {
                                  _inventory = _loadInventory();
                                }),
                            child: const Text('Could not load parts. Retry'));
                      }
                      if (!snapshot.hasData) return const LinearProgressIndicator();
                      final parts = snapshot.data!['items'] as List<PartStockItem>;
                      final part = parts.where((p) => p.id == _itemId).firstOrNull;
                      if (part == null) {
                        if (widget.itemId != null) {
                          return const Text('This part is no longer listed in this shop.');
                        }
                        final matches = parts
                            .where((p) => [p.name, p.sku, p.barcode, p.rack, p.fitment, p.brand]
                                .join(' ')
                                .toLowerCase()
                                .contains(_query))
                            .toList();
                        return Column(mainAxisSize: MainAxisSize.min, children: [
                          TextField(
                              decoration: const InputDecoration(
                                  labelText: 'Find a part', prefixIcon: Icon(Icons.search)),
                              onChanged: (v) => setState(() => _query = v.trim().toLowerCase())),
                          if (matches.isEmpty) const Text('No matching parts in this shop.'),
                          if (matches.isNotEmpty)
                            SizedBox(
                                height: 280,
                                child: ListView.builder(
                                    itemCount: matches.length,
                                    itemBuilder: (_, i) {
                                      final p = matches[i];
                                      return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          enabled: p.available > 0,
                                          title: Text(p.name),
                                          subtitle: Text(
                                              '${p.sku} · ${stockUnits(p.available)} ${p.unit} available'),
                                          onTap: () => setState(() {
                                                _itemId = p.id;
                                                _query = '';
                                                _error = null;
                                              }));
                                    })),
                        ]);
                      }
                      final reserved = _action == 'ISSUE_RESERVED' || _action == 'RELEASE';
                      _available = _fromShelf
                          ? (part.available * 1000).round()
                          : (snapshot.data![reserved ? 'reserved' : 'withStaff']
                                  as Map<String, int>)[part.id] ??
                              0;
                      return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(part.name,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                            Text(
                                '${part.sku} · ${stockUnits(_available / 1000)} ${part.unit} ${_fromShelf ? "available" : reserved ? "reserved" : "with staff"}'),
                            if (widget.itemId == null)
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                      onPressed: locked
                                          ? null
                                          : () => setState(() {
                                                _itemId = null;
                                                _quantity.text = '1';
                                              }),
                                      child: const Text('Change part'))),
                            if (_fromShelf)
                              Wrap(spacing: 8, children: [
                                for (final option in [('ISSUE', 'Issue'), ('RESERVE', 'Reserve')])
                                  ChoiceChip(
                                      label: Text(option.$2),
                                      selected: _action == option.$1,
                                      showCheckmark: false,
                                      chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                                      onSelected: locked
                                          ? null
                                          : (_) => setState(() => _action = option.$1))
                              ]),
                            Text(help, style: const TextStyle(color: ClassicColors.muted)),
                            const SizedBox(height: 14),
                            TextField(
                                controller: _quantity,
                                enabled: !locked,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(
                                    labelText: 'Quantity (${part.unit})',
                                    suffixIcon: !_fromShelf && _available > 0
                                        ? TextButton(
                                            onPressed: locked
                                                ? null
                                                : () => setState(() =>
                                                    _quantity.text = stockUnits(_available / 1000)),
                                            child: const Text('All'))
                                        : null)),
                            if (_action == 'CONSUME')
                              TextField(
                                  controller: _note,
                                  enabled: !locked,
                                  maxLength: 300,
                                  decoration: const InputDecoration(labelText: 'Note (optional)')),
                            if (_error != null)
                              Text(_error!, style: const TextStyle(color: ClassicColors.danger)),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: _saving ? null : _save,
                                child: Text(_saving
                                    ? 'Saving…'
                                    : _uncertain
                                        ? 'Retry same movement'
                                        : label)),
                          ]);
                    })),
            actions: [
              TextButton(
                  onPressed: locked ? null : () => Navigator.pop(context, false),
                  child: const Text('Cancel'))
            ]));
  }
}
