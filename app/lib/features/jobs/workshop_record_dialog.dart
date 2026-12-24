import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import 'repair_guide.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import 'manage_pricing_dialog.dart';

class WorkshopRecordDialog extends StatefulWidget {
  const WorkshopRecordDialog(
      {super.key,
      required this.job,
      required this.client,
      required this.kind,
      this.canManagePrices = false});
  final JobItem job;
  final ClassicApiClient client;
  final String kind;
  final bool canManagePrices;
  @override
  State<WorkshopRecordDialog> createState() => _WorkshopRecordDialogState();
}

class _EstimateLine {
  final description = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final price = TextEditingController();
  final discount = TextEditingController(text: '0');
  final discountReason = TextEditingController();
  final overrideReason = TextEditingController();
  String? catalogId;
  int? catalogPrice;
  bool addDiscount = false;
  String type = 'LABOUR';
  void dispose() {
    description.dispose();
    quantity.dispose();
    price.dispose();
    discount.dispose();
    discountReason.dispose();
    overrideReason.dispose();
  }
}

class _WorkshopRecordDialogState extends State<WorkshopRecordDialog> {
  final _lines = <_EstimateLine>[_EstimateLine()];
  final _text = TextEditingController();
  final _note = TextEditingController();
  String? _outcome;
  bool? _passed;
  late final List<String?> _decisions;
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;
  late Future<List<Map<String, dynamic>>> _prices;

  @override
  void initState() {
    super.initState();
    final latest = widget.job.estimates.firstOrNull;
    if (widget.kind == 'decision' &&
        widget.job.customerName != 'Walk-in customer' &&
        widget.job.customerName.length <= 80) {
      _text.text = widget.job.customerName;
    }
    if (widget.kind == 'estimate' && latest == null && widget.job.estimatedTotalPaise > 0) {
      _lines.first.price.text = (widget.job.estimatedTotalPaise / 100).toStringAsFixed(2);
    }
    _decisions = List.filled((latest?['lines'] as List<dynamic>?)?.length ?? 0, null);
    _prices = widget.kind == 'estimate'
        ? widget.client.fetchPricing(widget.job.segment)
        : Future.value([]);
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _text.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final latest = widget.job.estimates.firstOrNull;
    late String path;
    late Map<String, Object?> body;
    if (widget.kind == 'estimate') {
      final lines = <Map<String, Object>>[];
      for (final line in _lines) {
        final quantity = int.tryParse(line.quantity.text.trim());
        final price = parseRupees(line.price.text);
        final discount = parseRupees(line.discount.text);
        if (line.description.text.trim().isEmpty ||
            quantity == null ||
            quantity < 1 ||
            quantity > 1000 ||
            price == null ||
            discount == null ||
            discount > quantity * price ||
            (discount > 0 && line.discountReason.text.trim().isEmpty) ||
            (line.catalogPrice != null &&
                price != line.catalogPrice &&
                line.overrideReason.text.trim().isEmpty)) {
          setState(() => _error =
              'Check each line, its price and discount. Add a reason for discounts or catalog price changes.');
          return;
        }
        lines.add({
          'type': line.type,
          'description': line.description.text.trim(),
          'quantity': quantity,
          'unitPaise': price,
          'discountPaise': discount,
          if (discount > 0) 'discountReason': line.discountReason.text.trim(),
          if (line.catalogId != null) 'catalogId': line.catalogId!,
          if (line.catalogId != null &&
              price != line.catalogPrice &&
              line.overrideReason.text.trim().isNotEmpty)
            'overrideReason': line.overrideReason.text.trim()
        });
      }
      if ((_total ?? 0) > 100000000) {
        setState(() => _error = 'The estimate cannot exceed ₹10,00,000.');
        return;
      }
      path = 'estimates';
      body = {'expectedRevision': latest?['revision'] ?? 0, 'lines': lines};
    } else if (widget.kind == 'decision') {
      if (_text.text.trim().isEmpty ||
          latest == null ||
          _decisions.any((decision) => decision == null)) {
        setState(() => _error = 'Enter the customer name and choose a decision for each line.');
        return;
      }
      path = 'estimates/${latest['id']}/decision';
      body = {'customerName': _text.text.trim(), 'decisions': _decisions};
    } else if (widget.kind == 'quality') {
      if (_text.text.trim().isEmpty || _passed == null) {
        setState(() => _error = 'Describe the check and select its result.');
        return;
      }
      path = 'quality';
      body = {
        'checks': [
          {'description': _text.text.trim(), 'passed': _passed}
        ],
        'note': _note.text.trim()
      };
    } else {
      if (_text.text.trim().isEmpty || _outcome == null) {
        setState(() => _error = 'Enter the recipient and select the old-parts outcome.');
        return;
      }
      path = 'handover';
      body = {
        'recipient': _text.text.trim(),
        'oldPartsOutcome': _outcome,
        'note': _note.text.trim()
      };
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client
          .saveWorkshopRecord(jobId: widget.job.id, path: path, body: body, idempotencyKey: _key);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'Could not confirm the result. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      // A transport or response decoding error can happen after the server
      // commits the record. Keep the captured form and idempotency key locked
      // so the only available action replays the same request.
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'Could not confirm the result. Retry the same entry.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  int? get _total {
    var sum = 0;
    for (final line in _lines) {
      final qty = int.tryParse(line.quantity.text.trim());
      final price = parseRupees(line.price.text);
      final discount = parseRupees(line.discount.text);
      if (qty == null || qty < 1 || price == null || discount == null || discount > price * qty) {
        return null;
      }
      sum += qty * price - discount;
    }
    return sum;
  }

  int _lineAmount(Map<String, dynamic> line) =>
      (line['quantity'] as num).toInt() * (line['unitPaise'] as num).toInt() -
      ((line['discountPaise'] as num?)?.toInt() ?? 0);

  Widget _field(TextEditingController controller, String label,
      {bool amount = false, bool quantity = false, int? limit, String? hint}) {
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: TextField(
            controller: controller,
            enabled: !_saving && !_uncertain,
            maxLength: limit,
            keyboardType: amount || quantity
                ? TextInputType.numberWithOptions(decimal: amount)
                : TextInputType.text,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(labelText: label, hintText: hint, counterText: '')));
  }

  Widget _choices<T>(Map<T, String> options, T? current, ValueChanged<T> select) {
    return Wrap(spacing: 6, runSpacing: 4, children: [
      for (final entry in options.entries)
        ChoiceChip(
            label: Text(entry.value),
            selected: current == entry.key,
            showCheckmark: false,
            chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
            selectedColor: entry.key == false ? ClassicColors.danger : ClassicColors.jobsAccent,
            labelStyle: TextStyle(
                color: current == entry.key ? Colors.white : ClassicColors.ink,
                fontWeight: FontWeight.w600),
            onSelected: _saving || _uncertain
                ? null
                : (_) => setState(() {
                      select(entry.key);
                      _error = null;
                    }))
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    final job = widget.job;
    final lines = (job.estimates.firstOrNull?['lines'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final approved = lines.indexed.fold<int>(
        0, (sum, pair) => sum + (_decisions[pair.$1] == 'ACCEPTED' ? _lineAmount(pair.$2) : 0));
    final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
    String tr(String en, String hindi) => hi ? hindi : en;
    final (title, save) = switch (widget.kind) {
      'estimate' => (tr('New estimate', 'नया अनुमान'), tr('Save estimate', 'अनुमान सेव करें')),
      'decision' => (
          tr('Customer decision', 'ग्राहक का जवाब'),
          tr('Save decision', 'जवाब सेव करें')
        ),
      'quality' => (tr('Final check', 'अंतिम जाँच'), tr('Save result', 'नतीजा सेव करें')),
      _ => (
          tr('Record delivery', 'डिलीवरी दर्ज करें'),
          tr('Confirm delivery', 'डिलीवरी की पुष्टि करें')
        ),
    };
    final total = _total;
    final name = job.customerName.trim();
    return PopScope(
        canPop: enabled,
        child: AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            scrollable: true,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(job.registrationDisplay,
                  style: const TextStyle(
                      color: ClassicColors.jobsAccent, fontSize: 14, fontWeight: FontWeight.w600)),
              Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700))
            ]),
            content: SizedBox(
                width: 460,
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.kind == 'estimate') ...[
                        Text(job.complaintSummary,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (job.estimates.isNotEmpty)
                          const Text(
                              'This replaces the previous quote. Include all work you want the customer to review.'),
                        Row(children: [
                          Expanded(
                              child: Text(vehicleTypes[job.segment] ?? job.segment,
                                  style: const TextStyle(color: ClassicColors.muted))),
                          if (widget.canManagePrices)
                            TextButton(
                                onPressed: enabled
                                    ? () async {
                                        final changed = await showDialog<bool>(
                                            context: context,
                                            barrierDismissible: false,
                                            builder: (_) => ManagePricingDialog(
                                                client: widget.client,
                                                segment: widget.job.segment));
                                        if (changed == true && mounted) {
                                          setState(() {
                                            for (final line in _lines) {
                                              if (line.catalogId != null) {
                                                line.description.clear();
                                                line.price.text = '0';
                                              }
                                              line.catalogId = null;
                                              line.catalogPrice = null;
                                            }
                                            _prices =
                                                widget.client.fetchPricing(widget.job.segment);
                                            _error =
                                                'Prices changed. Review and select the rates again.';
                                          });
                                        }
                                      }
                                    : null,
                                child: const Text('Edit rates')),
                        ]),
                        for (final (i, line) in _lines.indexed)
                          Padding(
                              key: ObjectKey(line),
                              padding: const EdgeInsets.only(top: 12),
                              child:
                                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                if (_lines.length > 1)
                                  Row(children: [
                                    Expanded(
                                        child: Text('Item ${i + 1}',
                                            style: const TextStyle(fontWeight: FontWeight.w700))),
                                    IconButton(
                                        tooltip: 'Remove item',
                                        icon: const Icon(Icons.delete_outline_rounded),
                                        onPressed: !enabled
                                            ? null
                                            : () {
                                                setState(() => _lines.remove(line));
                                                line.dispose();
                                              })
                                  ]),
                                FutureBuilder<List<Map<String, dynamic>>>(
                                  future: _prices,
                                  builder: (context, snapshot) {
                                    if (snapshot.hasError) {
                                      return const Text(
                                          'Could not load rates. Enter the price yourself.');
                                    }
                                    if (!snapshot.hasData) return const LinearProgressIndicator();
                                    return DropdownButtonFormField<String>(
                                      key: ValueKey(
                                          '${line.hashCode}-${line.catalogId ?? 'manual'}'),
                                      initialValue: line.catalogId ?? '',
                                      isExpanded: true,
                                      decoration:
                                          const InputDecoration(labelText: 'Rate or package'),
                                      items: [
                                        const DropdownMenuItem(
                                            value: '', child: Text('Manual price')),
                                        ...snapshot.data!.map((price) => DropdownMenuItem(
                                              value: price['id'] as String,
                                              child: Text(
                                                  '${price['name']} · ${formatPaiseInr((price['unitPaise'] as num).toInt())}',
                                                  overflow: TextOverflow.ellipsis),
                                            )),
                                      ],
                                      onChanged: enabled
                                          ? (id) => setState(() {
                                                line.overrideReason.clear();
                                                if (id == null || id.isEmpty) {
                                                  line.catalogId = null;
                                                  line.catalogPrice = null;
                                                  return;
                                                }
                                                final selected = snapshot.data!
                                                    .firstWhere((item) => item['id'] == id);
                                                line.catalogId = id;
                                                line.catalogPrice =
                                                    (selected['unitPaise'] as num).toInt();
                                                line.type = selected['type'] as String;
                                                line.description.text = selected['name'] as String;
                                                line.price.text =
                                                    (line.catalogPrice! / 100).toStringAsFixed(2);
                                              })
                                          : null,
                                    );
                                  },
                                ),
                                _field(line.description, tr('Work or part', 'काम या पार्ट'),
                                    limit: 200),
                                const SizedBox(height: 12),
                                DropdownButtonFormField<String>(
                                    key: ValueKey('${line.hashCode}-${line.type}'),
                                    isExpanded: true,
                                    initialValue: line.type,
                                    decoration: const InputDecoration(labelText: 'Type'),
                                    items: const [
                                      DropdownMenuItem(value: 'LABOUR', child: Text('Labour')),
                                      DropdownMenuItem(value: 'PART', child: Text('Part')),
                                      DropdownMenuItem(
                                          value: 'EXTERNAL', child: Text('Outside work')),
                                      DropdownMenuItem(value: 'SERVICE', child: Text('Service')),
                                    ],
                                    onChanged: enabled && line.catalogId == null
                                        ? (value) => setState(() => line.type = value!)
                                        : null),
                                Builder(builder: (context) {
                                  final quantity = _field(line.quantity, tr('Quantity', 'संख्या'),
                                      quantity: true);
                                  final price = _field(
                                      line.price, tr('Unit price (₹)', 'एक की कीमत (₹)'),
                                      amount: true);
                                  if (MediaQuery.sizeOf(context).width - 80 <
                                      MediaQuery.textScalerOf(context).scale(14) * 20) {
                                    return Column(children: [quantity, price]);
                                  }
                                  return Row(children: [
                                    Expanded(flex: 2, child: quantity),
                                    const SizedBox(width: 10),
                                    Expanded(flex: 3, child: price)
                                  ]);
                                }),
                                if (line.catalogId != null &&
                                    parseRupees(line.price.text) != line.catalogPrice)
                                  _field(line.overrideReason, 'Reason for price change',
                                      limit: 200),
                                if (line.addDiscount) ...[
                                  _field(line.discount, 'Item discount (₹)', amount: true),
                                  _field(line.discountReason, 'Discount reason', limit: 200),
                                ],
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton(
                                        onPressed: !enabled
                                            ? null
                                            : () => setState(() {
                                                  line.addDiscount = !line.addDiscount;
                                                  if (!line.addDiscount) {
                                                    line.discount.text = '0';
                                                    line.discountReason.clear();
                                                  }
                                                }),
                                        child: Text(line.addDiscount
                                            ? 'Remove discount'
                                            : '+ Add discount'))),
                                const Divider(),
                              ])),
                        TextButton.icon(
                            onPressed: enabled && _lines.length < 50
                                ? () => setState(() => _lines.add(_EstimateLine()))
                                : null,
                            icon: const Icon(Icons.add),
                            label: Text(tr('Add work or part', 'काम या पार्ट जोड़ें'))),
                        if (job.stage == 'CHECKED_IN' || job.stage == 'INSPECTION_AND_ESTIMATE')
                          const Text('Saving moves the job to waiting for customer approval.',
                              style: TextStyle(color: ClassicColors.muted, fontSize: 13)),
                      ] else if (widget.kind == 'decision') ...[
                        Text(tr('Record the customer’s answer for each item.',
                            'हर काम के लिए ग्राहक का जवाब दर्ज करें।')),
                        _field(_text, tr('Customer name', 'ग्राहक का नाम'), limit: 80),
                        for (final (i, line) in lines.indexed) ...[
                          const Divider(height: 26),
                          Text('${line['description']} · ${formatPaiseInr(_lineAmount(line))}',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          _choices({
                            'ACCEPTED': tr('Approve', 'मंज़ूर'),
                            'DECLINED': tr('Decline', 'मना किया'),
                            'DEFERRED': tr('Do later', 'बाद में')
                          }, _decisions[i], (v) => _decisions[i] = v),
                        ],
                      ] else if (widget.kind == 'quality') ...[
                        Text(job.complaintSummary,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (job.approvedWork.isNotEmpty) Text(job.approvedWork.join(' · ')),
                        _field(_text, tr('What did you check?', 'क्या जाँचा?'),
                            limit: 120, hint: 'e.g. Brake test'),
                        const SizedBox(height: 12),
                        _choices({true: tr('Passed', 'पास'), false: tr('Failed', 'फेल')}, _passed,
                            (v) => _passed = v),
                        if (_passed == false)
                          const Text('Fix the problem and check again before delivery.',
                              style: TextStyle(color: ClassicColors.danger)),
                        _field(_note, tr('Note (optional)', 'नोट (वैकल्पिक)'), limit: 500),
                      ] else ...[
                        Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                                color: job.hasBalance || job.invoice == null
                                    ? ClassicColors.amberPale
                                    : ClassicColors.greenPale,
                                borderRadius: BorderRadius.circular(14)),
                            child: Text(
                                job.hasBalance
                                    ? tr(
                                        '${formatPaiseInr(job.balanceDuePaise)} will remain in udhar. No payment will be recorded.',
                                        '${formatPaiseInr(job.balanceDuePaise)} उधार रहेगा। भुगतान दर्ज नहीं होगा।')
                                    : job.invoice == null
                                        ? tr('No bill issued. Confirm only if no payment is due.',
                                            'बिल नहीं बना है। सिर्फ़ तब पुष्टि करें जब कोई रकम बाकी नहीं है।')
                                        : tr('Paid in full · ${formatPaiseInr(job.paidPaise)}',
                                            'पूरा भुगतान · ${formatPaiseInr(job.paidPaise)}'),
                                style: const TextStyle(fontWeight: FontWeight.w700))),
                        const SizedBox(height: 14),
                        Text(tr('Hand over the keys and belongings first.',
                            'पहले चाबी और सामान लौटाएं।')),
                        if (job.belongings.isNotEmpty)
                          Text(job.belongings.join(' · '),
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                        _field(_text, tr('Who took the vehicle?', 'गाड़ी किसने ली?'), limit: 80),
                        if (name.isNotEmpty &&
                            name != 'Walk-in customer' &&
                            name.length <= 80 &&
                            _text.text != name)
                          TextButton(
                              onPressed: enabled ? () => setState(() => _text.text = name) : null,
                              child: Text(tr('Use $name', '$name चुनें'))),
                        const SizedBox(height: 10),
                        Text(tr('Old parts', 'पुराने पार्ट्स'),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        _choices({
                          'RETURNED': tr('Returned', 'लौटाए'),
                          'DECLINED': tr('Customer declined', 'ग्राहक ने मना किया'),
                          'NOT_APPLICABLE': tr('Not applicable', 'लागू नहीं')
                        }, _outcome, (v) => _outcome = v),
                        _field(_note, tr('Note (optional)', 'नोट (वैकल्पिक)'), limit: 500),
                      ],
                      if (_error != null)
                        Semantics(
                            liveRegion: true,
                            child:
                                Text(_error!, style: const TextStyle(color: ClassicColors.danger)))
                    ])),
            actions: [
              Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.kind == 'decision' || widget.kind == 'estimate')
                      Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                              widget.kind == 'decision'
                                  ? tr('Approved · ${formatPaiseInr(approved)}',
                                      'मंज़ूर · ${formatPaiseInr(approved)}')
                                  : total == null
                                      ? tr('Check prices', 'कीमत जाँचें')
                                      : tr('Total · ${formatPaiseInr(total)}',
                                          'कुल · ${formatPaiseInr(total)}'),
                              style: const TextStyle(
                                  color: ClassicColors.jobsAccent,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 17))),
                    Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                      TextButton(
                          onPressed: enabled ? () => Navigator.pop(context, false) : null,
                          child: Text(tr('Cancel', 'रद्द करें'))),
                      FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving
                              ? 'Saving…'
                              : _uncertain
                                  ? 'Retry'
                                  : save))
                    ])
                  ])
            ]));
  }
}
