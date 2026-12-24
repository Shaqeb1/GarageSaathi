part of 'cash_screen.dart';

class _ExpenseSheet extends ConsumerStatefulWidget {
  const _ExpenseSheet({required this.cash});

  final CashRegisterSummary cash;

  @override
  ConsumerState<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<_ExpenseSheet> {
  final _descController = TextEditingController();
  final _amountController = TextEditingController();
  bool _isOwnerPickup = false;
  bool _saving = false;
  bool _uncertain = false;
  String _key = newOperationKey();
  String? _error;
  late final ClassicApiClient _client;

  @override
  void initState() {
    super.initState();
    _client = ref.read(apiClientProvider);
  }

  Future<void> _save() async {
    final amount = parseRupees(_amountController.text);
    final description = _descController.text.trim();
    if (_saving) return;
    if (amount == null || amount < 1 || amount > 100000000 || description.isEmpty) {
      setState(() => _error = 'Enter a description and an amount up to ₹10,00,000.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _client.logCashExpense(
        shopId: widget.cash.shopId,
        amountPaise: amount,
        description: description,
        isOwnerPickup: _isOwnerPickup,
        idempotencyKey: _key,
      );
      if (!mounted) return;
      Navigator.of(context).pop(_isOwnerPickup
          ? 'Owner pickup saved · ${formatPaiseInr(amount)}'
          : 'Expense saved · ${formatPaiseInr(amount)}');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = (error.statusCode < 400 || error.statusCode >= 500) &&
            !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED');
        _error = _uncertain ? 'The result is unconfirmed. Retry the same movement.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'The result is unconfirmed. Retry the same movement.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _descController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String tr(String en, String hi) => _tr(context, en, hi);
    final amount = parseRupees(_amountController.text);
    final enabled = !_saving && !_uncertain;
    final cash = widget.cash;
    final owner = ref.watch(bootstrapProvider).value?.actor.isOwner == true;
    return _EntryPanel(
        enabled: enabled,
        title: _isOwnerPickup
            ? tr('Owner pickup', 'मालिक ने निकाला')
            : tr('Add expense', 'खर्च जोड़ें'),
        cash: cash,
        children: [
          if (owner)
            Wrap(spacing: 8, children: [
              for (final pickup in [false, true])
                ChoiceChip(
                    selected: _isOwnerPickup == pickup,
                    label: Text(pickup
                        ? tr('Owner pickup', 'मालिक ने निकाला')
                        : tr('Shop expense', 'दुकान का खर्च')),
                    showCheckmark: false,
                    labelStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: pickup == _isOwnerPickup ? Colors.white : ClassicColors.ink),
                    selectedColor: ClassicColors.financeAccent,
                    chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                    onSelected: !enabled
                        ? null
                        : (_) => setState(() {
                              if (pickup == _isOwnerPickup) return;
                              _isOwnerPickup = pickup;
                              _descController.text = pickup ? 'Owner pickup' : '';
                              _error = null;
                            }))
            ]),
          const SizedBox(height: 6),
          Text(_isOwnerPickup
              ? tr('This reduces drawer cash and is listed separately from shop expenses.',
                  'यह रकम नकद से घटेगी और दुकान के खर्च से अलग दिखेगी।')
              : tr('Record money paid out of the cash drawer.',
                  'ड्रॉअर से दिए गए नकद खर्च को दर्ज करें।')),
          const SizedBox(height: 18),
          TextField(
              controller: _amountController,
              enabled: enabled,
              onChanged: (_) => setState(() => _error = null),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Amount (₹)', 'रकम (₹)'))),
          const SizedBox(height: 16),
          TextField(
              controller: _descController,
              enabled: enabled,
              maxLength: 200,
              decoration: InputDecoration(
                  labelText: tr('Description', 'विवरण'),
                  hintText: tr('What was it for?', 'किस लिए?'))),
          if (!_isOwnerPickup)
            Wrap(spacing: 6, children: [
              for (final name in [
                tr('Tea', 'चाय'),
                tr('Fuel', 'ईंधन'),
                tr('Supplies', 'सामान'),
                tr('Courier', 'कूरियर')
              ])
                ActionChip(
                    label: Text(name),
                    onPressed: enabled ? () => setState(() => _descController.text = name) : null)
            ]),
          const SizedBox(height: 12),
          _CashLine(
              label: tr('Cash left in drawer', 'शेष नकद'),
              value: formatPaiseInr(cash.expectedDrawerPaise - (amount ?? 0)),
              highlight: true,
              isLast: true),
          if (_error != null) _Warning(_error!),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving
                  ? tr('Saving…', 'सहेज रहे हैं…')
                  : _uncertain
                      ? tr('Retry same entry', 'फिर कोशिश करें')
                      : [
                          _isOwnerPickup
                              ? tr('Save pickup', 'निकासी सहेजें')
                              : tr('Save expense', 'खर्च सहेजें'),
                          if (amount != null) formatPaiseInr(amount)
                        ].join(' · ')))
        ]);
  }
}

class _EntryPanel extends StatelessWidget {
  const _EntryPanel(
      {required this.cash, required this.enabled, required this.title, required this.children});
  final CashRegisterSummary cash;
  final bool enabled;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: enabled,
      child: SafeArea(
          top: false,
          child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(
                                  '${_shopName(cash.shopId)} · ${garageDate(cash.businessDate)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: ClassicColors.financeAccent))),
                          IconButton(
                              tooltip: 'Close',
                              onPressed: enabled ? () => Navigator.of(context).pop() : null,
                              icon: const Icon(Icons.close))
                        ]),
                        Text(title,
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 14),
                        ...children,
                      ])))));
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: true,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(text,
              style: const TextStyle(color: ClassicColors.danger, fontWeight: FontWeight.w600))));
}

class _Variance extends StatelessWidget {
  const _Variance({required this.difference});
  final int difference;
  @override
  Widget build(BuildContext context) {
    final match = difference == 0;
    final amount = formatPaiseInr(difference.abs());
    return Semantics(
        liveRegion: true,
        child: AnimatedContainer(
            duration: ClassicMotion.effective(context, ClassicMotion.selection),
            decoration: BoxDecoration(
                color: match ? ClassicColors.greenPale : ClassicColors.amberPale,
                borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(match ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded,
                  color: match ? ClassicColors.green : ClassicColors.amber),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      match
                          ? _tr(context, 'Cash matches', 'नकद सही है')
                          : difference < 0
                              ? _tr(context, 'Short by $amount', '$amount कम')
                              : _tr(context, 'Over by $amount', '$amount ज़्यादा'),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: match ? ClassicColors.green : ClassicColors.amber)))
            ])));
  }
}

class _ClosingSheet extends ConsumerStatefulWidget {
  const _ClosingSheet({required this.cash});
  final CashRegisterSummary cash;
  @override
  ConsumerState<_ClosingSheet> createState() => _ClosingSheetState();
}

class _ClosingSheetState extends ConsumerState<_ClosingSheet> {
  final _count = TextEditingController();
  final _note = TextEditingController();
  late CashRegisterSummary cash = widget.cash;
  late final ClassicApiClient _client = ref.read(apiClientProvider);
  bool _review = false;
  bool _busy = false;
  bool _uncertain = false;
  String _key = newOperationKey();
  String? _error;
  int? get counted => parseRupees(_count.text);
  String tr(String en, String hi) => _tr(context, en, hi);

  @override
  void dispose() {
    _count.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_busy) return;
    final amount = counted;
    if (amount == null || amount > 100000000) {
      setState(() => _error = tr(
          'Enter the counted cash, from ₹0 to ₹10,00,000.', '₹0 से ₹10,00,000 तक गिना नकद लिखें।'));
      return;
    }
    if (_client != ref.read(apiClientProvider) || cash.shopId != ref.read(selectedShopProvider)) {
      setState(() => _error = 'The shop or session changed. Check the original drawer.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    if (!_uncertain) {
      try {
        final latest = await _client.fetchCashSummary(shopId: cash.shopId);
        if (!mounted) return;
        if (latest.closed ||
            latest.businessDate != cash.businessDate ||
            latest.shopId != cash.shopId) {
          Navigator.pop(
              context, 'The day changed or was already closed. Check the updated drawer.');
          return;
        }
        final changed = latest.expectedDrawerPaise != cash.expectedDrawerPaise ||
            latest.cashCollectedPaise != cash.cashCollectedPaise ||
            latest.upiCollectedPaise != cash.upiCollectedPaise ||
            latest.bankCollectedPaise != cash.bankCollectedPaise ||
            latest.openingPaise != cash.openingPaise ||
            latest.pendingDuesPaise != cash.pendingDuesPaise ||
            latest.cashExpensesPaise != cash.cashExpensesPaise ||
            latest.ownerPickupPaise != cash.ownerPickupPaise;
        cash = latest;
        if (changed || !_review) {
          setState(() {
            _busy = false;
            _review = !changed;
            if (changed) {
              _count.clear();
              _error = 'The drawer changed. Check the new totals and count again.';
            }
          });
          return;
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'Could not refresh the drawer. Try again before closing.';
          });
        }
        return;
      }
    }
    try {
      await _client.saveCashClosing(
          shopId: cash.shopId,
          businessDate: cash.businessDate,
          countedPaise: amount,
          note: _note.text.trim(),
          idempotencyKey: _key);
      if (!mounted) return;
      Navigator.pop(
          context,
          tr('Day closed · ${formatPaiseInr(amount)} counted',
              'दिन बंद हुआ · ${formatPaiseInr(amount)} गिने'));
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException &&
          ((error.statusCode >= 400 && error.statusCode < 500) ||
              (error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'))) {
        _uncertain = false;
        _key = newOperationKey();
        _error = error.message;
        _review = false;
      } else {
        _uncertain = true;
        _error = tr('Could not confirm the close. Retry this same count.',
            'पुष्टि नहीं मिली। इसी गिनती को फिर भेजें।');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = counted;
    final enabled = !_busy && !_uncertain;
    return _EntryPanel(
        cash: cash,
        enabled: enabled,
        title: _review
            ? tr('Review day close', 'हिसाब जाँचें')
            : tr('Physical cash count', 'नकद गिनें'),
        children: [
          LinearProgressIndicator(
              value: _review ? 1 : 0.5,
              backgroundColor: ClassicColors.line,
              minHeight: 5,
              color: ClassicColors.financeAccent,
              borderRadius: BorderRadius.circular(6)),
          const SizedBox(height: 16),
          if (!_review) ...[
            Text(tr('Count the notes and coins in the drawer. Leave out UPI and bank payments.',
                'सिर्फ़ नोट और सिक्के गिनें। UPI और बैंक की रकम न जोड़ें।')),
            _CashLine(
                label: tr('Expected cash', 'अपेक्षित नकद'),
                value: formatPaiseInr(cash.expectedDrawerPaise),
                highlight: true,
                isLast: true),
            const SizedBox(height: 8),
            TextField(
                controller: _count,
                enabled: enabled,
                onChanged: (_) => setState(() => _error = null),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Cash counted (₹)', 'गिना नकद (₹)'))),
            const SizedBox(height: 12),
          ] else ...[
            _CashLine(
                label: tr('Today’s collections', 'आज की वसूली'),
                value: formatPaiseInr(cash.collected)),
            _CashLine(
                label: tr('Cash expenses', 'नकद खर्च'),
                value: formatPaiseInr(cash.cashExpensesPaise)),
            _CashLine(
                label: tr('Owner pickups', 'मालिक ने निकाला'),
                value: formatPaiseInr(cash.ownerPickupPaise)),
            _CashLine(
                label: tr('Expected cash', 'अपेक्षित नकद'),
                value: formatPaiseInr(cash.expectedDrawerPaise)),
            _CashLine(
                label: tr('Counted cash', 'गिना नकद'),
                value: formatPaiseInr(amount!),
                highlight: true,
                isLast: true),
          ],
          if (amount != null) _Variance(difference: amount - cash.expectedDrawerPaise),
          if (!_review) ...[
            const SizedBox(height: 16),
            TextField(
                controller: _note,
                enabled: enabled,
                maxLength: 200,
                decoration: InputDecoration(labelText: tr('Note (optional)', 'नोट (वैकल्पिक)'))),
          ] else ...[
            if (_note.text.trim().isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text(_note.text.trim())),
            const SizedBox(height: 14),
            Text(tr('Closing locks today’s drawer. Any unpaid udhar stays open.',
                'आज के नकद का हिसाब बंद होगा। बाकी उधार खुला रहेगा।')),
            if (enabled)
              TextButton(
                  onPressed: () => setState(() {
                        _review = false;
                        _error = null;
                      }),
                  child: Text(tr('Edit count', 'गिनती बदलें')))
          ],
          if (_error != null) _Warning(_error!),
          const SizedBox(height: 10),
          FilledButton.icon(
              onPressed: _busy ? null : _continue,
              icon: Icon(_review ? Icons.lock_outline_rounded : Icons.arrow_forward_rounded,
                  size: 20),
              label: Text(_busy
                  ? tr('Checking…', 'कृपया रुकें…')
                  : _uncertain
                      ? tr('Retry same close', 'फिर कोशिश करें')
                      : _review
                          ? tr('Confirm day close', 'दिन बंद करें')
                          : tr('Review totals', 'हिसाब जाँचें'))),
        ]);
  }
}
