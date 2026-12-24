import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';

class WashPaymentDialog extends StatefulWidget {
  const WashPaymentDialog({super.key, required this.wash, required this.client});
  final WashOrder wash;
  final ClassicApiClient client;
  @override
  State<WashPaymentDialog> createState() => _WashPaymentDialogState();
}

class _WashPaymentDialogState extends State<WashPaymentDialog> {
  final _cash = TextEditingController();
  final _upi = TextEditingController();
  final _reference = TextEditingController();
  String _account = 'UPI_SHOP_QR';
  String _method = 'CASH';
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  int get _balance => widget.wash.balanceDuePaise;
  String tr(String en, String hi) =>
      AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;
  String _rupees(int paise) => (paise / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    if (const {'UPI_SHOP_QR', 'UPI_PERSONAL'}.contains(widget.wash.paymentMode)) {
      _account = widget.wash.paymentMode;
      _method = 'UPI';
    }
    _select(_method);
  }

  void _select(String method) {
    if (_method == method && (_cash.text.isNotEmpty || _upi.text.isNotEmpty)) return;
    _method = method;
    _cash.text = method == 'CASH' ? _rupees(_balance) : '';
    _upi.text = method == 'UPI' ? _rupees(_balance) : '';
    _error = null;
  }

  @override
  void dispose() {
    _cash.dispose();
    _upi.dispose();
    _reference.dispose();
    super.dispose();
  }

  int? _read(TextEditingController field) =>
      field.text.trim().isEmpty ? 0 : parseRupees(field.text);

  List<PaymentTender>? get _receipt {
    final cash = _read(_cash);
    final upi = _read(_upi);
    if (cash == null || upi == null || cash + upi <= 0 || cash + upi > _balance) return null;
    return [
      if (cash > 0) PaymentTender(mode: 'CASH', amountPaise: cash),
      if (upi > 0)
        PaymentTender(mode: _account, amountPaise: upi, reference: _reference.text.trim())
    ];
  }

  Future<void> _save() async {
    if (_saving) return;
    final tenders = _receipt;
    if (tenders == null) {
      setState(() => _error = tr('Enter an amount up to ${formatPaiseInr(_balance)}.',
          '${formatPaiseInr(_balance)} तक की रकम लिखें।'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client
          .recordWashPayment(washId: widget.wash.id, idempotencyKey: _key, tenders: tenders);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is ApiException && error.statusCode >= 400 && error.statusCode < 500) {
          _uncertain = false;
          _key = newOperationKey();
          _error = error.message;
        } else {
          _uncertain = true;
          _error = tr('Could not confirm the payment. Retry this receipt.',
              'भुगतान की पुष्टि नहीं मिली। इसी रसीद को फिर भेजें।');
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _money(TextEditingController controller, String label) {
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
            controller: controller,
            enabled: !_saving && !_uncertain,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onTap: () => controller.selection =
                TextSelection(baseOffset: 0, extentOffset: controller.text.length),
            onChanged: (value) => setState(() {
                  _error = null;
                  if (_method == 'SPLIT' && controller == _cash) {
                    final cash = parseRupees(value);
                    _upi.text =
                        cash != null && cash > 0 && cash < _balance ? _rupees(_balance - cash) : '';
                  }
                }),
            decoration: InputDecoration(labelText: label)));
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    final total = _receipt?.fold<int>(0, (sum, t) => sum + t.amountPaise);
    final amount = total == null ? '' : formatPaiseInr(total);
    final remaining = total == null ? null : _balance - total;
    return PopScope(
        canPop: enabled,
        child: AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            title: Text(tr('Wash payment', 'धुलाई का भुगतान'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            scrollable: true,
            content: SizedBox(
                width: 370,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${widget.wash.registrationDisplay} · ${widget.wash.packageName}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: ClassicColors.financeTint,
                          borderRadius: BorderRadius.circular(16)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('Balance due', 'बकाया')),
                        Text(formatPaiseInr(_balance),
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 25,
                                color: ClassicColors.financeAccent)),
                        if (widget.wash.paidPaise > 0)
                          Text(tr('Already paid ${formatPaiseInr(widget.wash.paidPaise)}',
                              '${formatPaiseInr(widget.wash.paidPaise)} पहले मिले')),
                        if (remaining != null)
                          Text(
                              tr('After payment · ${formatPaiseInr(remaining)} due',
                                  'भुगतान के बाद · ${formatPaiseInr(remaining)} बाकी'),
                              style: TextStyle(
                                  color: remaining > 0
                                      ? ClassicColors.amber
                                      : ClassicColors.financeAccent,
                                  fontWeight: FontWeight.w600))
                      ])),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, children: [
                    for (final choice in [
                      ('CASH', tr('Cash', 'नकद')),
                      ('UPI', 'UPI'),
                      ('SPLIT', tr('Split', 'दोनों'))
                    ])
                      ChoiceChip(
                          label: Text(choice.$2),
                          selected: _method == choice.$1,
                          chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                          selectedColor: ClassicColors.financeAccent,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                              color: _method == choice.$1 ? Colors.white : ClassicColors.ink,
                              fontWeight: FontWeight.w600),
                          onSelected: enabled ? (_) => setState(() => _select(choice.$1)) : null)
                  ]),
                  if (_method == 'SPLIT')
                    Text(tr('Enter cash first. Check the UPI amount before saving.',
                        'पहले नकद रकम लिखें। फिर UPI रकम जाँचें।')),
                  if (_method != 'UPI') _money(_cash, tr('Cash (₹)', 'नकद (₹)')),
                  if (_method != 'CASH') ...[
                    _money(_upi, 'UPI (₹)'),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                        initialValue: _account,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: tr('UPI account', 'UPI खाता')),
                        items: const [
                          DropdownMenuItem(value: 'UPI_SHOP_QR', child: Text('Shop UPI')),
                          DropdownMenuItem(value: 'UPI_PERSONAL', child: Text('Personal UPI')),
                        ],
                        onChanged: enabled ? (v) => setState(() => _account = v!) : null),
                    const SizedBox(height: 12),
                    TextField(
                        controller: _reference,
                        enabled: enabled,
                        maxLength: 100,
                        decoration: InputDecoration(
                            labelText: tr('UPI reference (optional)', 'UPI संदर्भ (वैकल्पिक)'))),
                  ],
                  if (_error != null)
                    Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: const TextStyle(color: ClassicColors.danger))),
                ])),
            actions: [
              TextButton(
                  onPressed: enabled ? () => Navigator.pop(context, false) : null,
                  child: Text(tr('Cancel', 'रद्द करें'))),
              FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(backgroundColor: ClassicColors.financeAccent),
                  child: Text(_saving
                      ? tr('Saving…', 'दर्ज कर रहे हैं…')
                      : _uncertain
                          ? tr('Retry receipt', 'फिर से भेजें')
                          : total == null
                              ? tr('Save receipt', 'रसीद सहेजें')
                              : tr('Save receipt · $amount', 'रसीद सहेजें · $amount')))
            ]));
  }
}
