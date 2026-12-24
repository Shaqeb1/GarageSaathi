part of 'cash_screen.dart';

class _ActivitySheet extends StatefulWidget {
  const _ActivitySheet({required this.cash, required this.client, required this.expenses});
  final CashRegisterSummary cash;
  final ClassicApiClient client;
  final bool expenses;
  @override
  State<_ActivitySheet> createState() => _ActivitySheetState();
}

class _ActivitySheetState extends State<_ActivitySheet> {
  final _scroll = ScrollController();
  final _entries = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _more = true;
  String? _error;
  int _page = 1;
  String tr(String en, String hi) => _tr(context, en, hi);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.client.readStaff('cash/activity', query: {
        'shop_id': widget.cash.shopId,
        'section': widget.expenses ? 'expenses' : 'receipts',
        'page': '$_page'
      });
      if (!mounted) return;
      if (data['businessDate'] != widget.cash.businessDate) {
        _error = 'The business date changed. Refresh accounts for the new day.';
        return;
      }
      _entries.addAll((data['entries'] as List).cast<Map<String, dynamic>>());
      _page++;
      _more = data['hasMore'] == true;
    } catch (_) {
      if (mounted) _error = 'Could not load these entries.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _item(Map<String, dynamic> item) {
    final cash = widget.cash;
    final kind = item['kind'];
    final amount = (item['amountPaise'] as num).toInt();
    final marker = switch (kind) {
      'OWNER_PICKUP' => tr('Owner pickup', 'मालिक ने निकाला'),
      'EXPENSE' => tr('Shop expense', 'दुकान का खर्च'),
      'PAYROLL' => tr('Staff', 'कर्मचारी'),
      'REVERSAL' => tr('Reversal', 'भुगतान वापसी'),
      _ => null,
    };
    final info = [
      if (marker != null && item['description'] != marker) marker,
      if (item['mode'] != null)
        paymentModeDisplay(item['mode'] as String, AppLocalizations.of(context)),
      if (!cash.single) _shopName(item['shopId'] as String),
      if ((item['detail'] ?? '') != '' && item['detail'] != item['mode']) item['detail'],
    ];
    return Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration:
            const BoxDecoration(border: Border(bottom: BorderSide(color: ClassicColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, runSpacing: 4, children: [
            Text(item['description'] as String? ?? marker ?? '',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(formatPaiseInr(amount),
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: kind == 'REVERSAL'
                        ? ClassicColors.danger
                        : widget.expenses
                            ? ClassicColors.amber
                            : ClassicColors.financeAccent))
          ]),
          if (info.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(info.join(' · '), style: const TextStyle(color: ClassicColors.muted))
          ]
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final cash = widget.cash;
    final expenses = widget.expenses;
    final total = expenses ? cash.cashExpensesPaise + cash.ownerPickupPaise : cash.collected;
    final listed = _entries.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as num).toInt());
    return SafeArea(
        top: false,
        child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(20),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('${_shopName(cash.shopId)} · ${garageDate(cash.businessDate)}',
                            style: const TextStyle(
                                color: ClassicColors.financeAccent, fontWeight: FontWeight.w700))),
                    IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close))
                  ]),
                  Text(
                      expenses
                          ? tr('Money out', 'नकद निकासी')
                          : tr('Daily receipts', 'आज की रसीदें'),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  if (expenses)
                    GarageStats([
                      stat(tr('Expenses', 'खर्च'), formatPaiseInr(cash.cashExpensesPaise),
                          ClassicColors.amber, ClassicColors.amberPale),
                      stat(
                          tr('Owner pickups', 'मालिक ने निकाला'),
                          formatPaiseInr(cash.ownerPickupPaise),
                          ClassicColors.financeAccent,
                          ClassicColors.financeTint)
                    ])
                  else
                    _CashLine(
                        label: tr('Net collections', 'कुल वसूली'),
                        value: formatPaiseInr(cash.collected),
                        highlight: true),
                  for (final entry in _entries) _item(entry),
                  if (_loading)
                    const LinearProgressIndicator()
                  else if (_error != null) ...[
                    _Warning(_error!),
                    TextButton(onPressed: _load, child: Text(tr('Retry', 'फिर कोशिश करें')))
                  ] else if (_more)
                    TextButton(onPressed: _load, child: Text(tr('Show more', 'और देखें')))
                  else if (listed != total)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                            tr('The listed entries differ from the total by ${formatPaiseInr((listed - total).abs())}. Some older totals have no item details.',
                                'सूची और कुल रकम में ${formatPaiseInr((listed - total).abs())} का अंतर है। कुछ पुराने हिसाब में विवरण नहीं है।'),
                            style: const TextStyle(color: ClassicColors.amber)))
                  else if (_entries.isEmpty)
                    Text(tr('No entries today.', 'आज कोई प्रविष्टि नहीं है।')),
                  const SizedBox(height: 12),
                  OutlinedButton(
                      onPressed: () => Navigator.pop(context), child: Text(tr('Done', 'हो गया')))
                ])));
  }
}
