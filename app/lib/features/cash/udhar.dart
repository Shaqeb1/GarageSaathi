part of 'cash_screen.dart';

class _OpeningHistoryDialog extends ConsumerStatefulWidget {
  const _OpeningHistoryDialog({required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;

  @override
  ConsumerState<_OpeningHistoryDialog> createState() => _OpeningHistoryDialogState();
}

class _OpeningHistoryDialogState extends ConsumerState<_OpeningHistoryDialog> {
  late Future<Map<String, dynamic>> _history;
  @override
  void initState() {
    super.initState();
    _history = widget.client.readStaff('opening-dues', query: {'shop_id': widget.shopId});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: const Text('Old udhar history', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
            width: 500,
            child: FutureBuilder<Map<String, dynamic>>(
              future: _history,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Could not load history. Please try again.');
                }
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final dues = (snapshot.data!['dues'] as List<dynamic>).cast<Map<String, dynamic>>();
                if (dues.isEmpty) return const Text('No opening balances recorded.');
                return SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: dues
                            .map((due) => ExpansionTile(
                                  tilePadding: EdgeInsets.zero,
                                  title: Text(
                                      '${due['customerName']} · ${(due['balancePaise'] as num) == 0 ? 'Paid in full' : '${formatPaiseInr((due['balancePaise'] as num).toInt())} due'}'),
                                  subtitle: Text([
                                    if ((due['registration'] ?? '') != '') due['registration'],
                                    _shopName(due['shopId'] as String),
                                    garageDate(due['businessDate'] as String)
                                  ].join(' · ')),
                                  children: [
                                    FutureBuilder<Map<String, dynamic>>(
                                      future: widget.client
                                          .readStaff('opening-dues/${due['id']}/payments'),
                                      builder: (context, payments) {
                                        if (payments.hasError) {
                                          return Text('Unable to load payments: ${payments.error}');
                                        }
                                        if (!payments.hasData) {
                                          return const LinearProgressIndicator();
                                        }
                                        final rows = (payments.data!['payments'] as List<dynamic>)
                                            .cast<Map<String, dynamic>>();
                                        if (rows.isEmpty) {
                                          return const ListTile(
                                              title: Text('No payments recorded'));
                                        }
                                        return Column(
                                            children: rows
                                                .map((row) => ListTile(
                                                      title: Text(
                                                          '${paymentModeDisplay(row['mode'] as String? ?? '', AppLocalizations.of(context))} · ${formatPaiseInr((row['amountPaise'] as num).toInt())}${row['isReversed'] == 1 ? ' · Reversed' : ''}'),
                                                      subtitle: Text(row['isReversed'] == 1 &&
                                                              row['reversalReason'] != null
                                                          ? '${row['collectedAt']}\nReversal reason: ${row['reversalReason']}'
                                                          : row['collectedAt'] as String),
                                                      trailing: row['isReversed'] == 1 ||
                                                              ref.watch(bootstrapProvider).value ==
                                                                  null
                                                          ? null
                                                          : TextButton(
                                                              style: TextButton.styleFrom(
                                                                  foregroundColor: Theme.of(context)
                                                                      .colorScheme
                                                                      .error),
                                                              onPressed: () async {
                                                                final saved = await showDialog<
                                                                        bool>(
                                                                    context: context,
                                                                    barrierDismissible: false,
                                                                    builder: (_) =>
                                                                        ReversePaymentDialog(
                                                                            client: widget.client,
                                                                            kind: 'opening',
                                                                            paymentId: row['id']
                                                                                as String,
                                                                            amountPaise:
                                                                                (row['amountPaise']
                                                                                        as num)
                                                                                    .toInt(),
                                                                            mode: row['mode']
                                                                                as String,
                                                                            businessDate: ref
                                                                                .read(
                                                                                    bootstrapProvider)
                                                                                .value!
                                                                                .businessDate));
                                                                if (!mounted) return;
                                                                ref.invalidate(bootstrapProvider);
                                                                if (saved == true) {
                                                                  setState(() => _history = widget
                                                                          .client
                                                                          .readStaff('opening-dues',
                                                                              query: {
                                                                            'shop_id': widget.shopId
                                                                          }));
                                                                }
                                                              },
                                                              child: const Text('Reverse')),
                                                    ))
                                                .toList());
                                      },
                                    ),
                                  ],
                                ))
                            .toList()));
              },
            )),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      );
}

class _OpeningDueDialog extends StatefulWidget {
  const _OpeningDueDialog({required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;

  @override
  State<_OpeningDueDialog> createState() => _OpeningDueDialogState();
}

class _OpeningDueDialogState extends State<_OpeningDueDialog> {
  final _name = TextEditingController();
  final _plate = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _plate.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseRupees(_amount.text);
    if (_name.text.trim().isEmpty || amount == null || amount < 1 || amount > 100000000) {
      setState(() => _error = 'Enter a customer name and a valid positive amount.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('opening-dues', idempotencyKey: _key, body: {
        'shopId': widget.shopId,
        'customerName': _name.text.trim(),
        'registration': _plate.text.trim(),
        'amountPaise': amount,
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = (error.statusCode < 400 || error.statusCode >= 500) &&
            !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED');
        _error = _uncertain ? 'The result is unconfirmed. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'The result is unconfirmed. Retry the same entry.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: const Text('Add old udhar', style: TextStyle(fontWeight: FontWeight.w700)),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Use this for an existing unpaid balance. This does not add money to the drawer.'),
          const SizedBox(height: 14),
          TextField(
              controller: _name,
              enabled: !_saving && !_uncertain,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Customer name')),
          TextField(
              controller: _plate,
              enabled: !_saving && !_uncertain,
              maxLength: 18,
              decoration: const InputDecoration(labelText: 'Vehicle registration (optional)')),
          TextField(
              controller: _amount,
              enabled: !_saving && !_uncertain,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount due (₹)')),
          TextField(
              controller: _note,
              enabled: !_saving && !_uncertain,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Source or note (optional)')),
          if (_error != null)
            Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]),
        actions: [
          TextButton(
              onPressed: _saving || _uncertain ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_uncertain ? 'Retry same entry' : 'Save udhar')),
        ],
      ));
}
