import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import 'repair_guide.dart';

class JobBillingDialog extends StatefulWidget {
  const JobBillingDialog(
      {super.key,
      required this.client,
      required this.job,
      required this.issueInvoice,
      this.openingDueId});

  final ClassicApiClient client;
  final JobItem job;
  final bool issueInvoice;
  final String? openingDueId;

  @override
  State<JobBillingDialog> createState() => _JobBillingDialogState();
}

class _JobBillingDialogState extends State<JobBillingDialog> {
  late final TextEditingController _amount;
  late final TextEditingController _description;
  final _upi = TextEditingController();
  final _bank = TextEditingController();
  final _reference = TextEditingController();
  String _upiMode = 'UPI_SHOP_QR';
  String _paymentMode = 'CASH';
  bool _splitPayment = false;
  String _requestKey = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;

  @override
  void initState() {
    super.initState();
    final latestEstimate = widget.job.estimates.firstOrNull;
    final amount = widget.issueInvoice
        ? (latestEstimate?['approvedTotalPaise'] as num?)?.toInt() ?? widget.job.estimatedTotalPaise
        : widget.job.balanceDuePaise;
    _amount = TextEditingController(text: (amount / 100).toStringAsFixed(2));
    final approved = widget.job.approvedWork.join(', ');
    _description = TextEditingController(
        text: approved.isNotEmpty && approved.length <= 200 ? approved : 'Workshop service');
  }

  @override
  void dispose() {
    for (final field in [_amount, _description, _upi, _bank, _reference]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final controllers = _splitPayment ? [_amount, _upi, _bank] : [_amount];
    final entered = controllers
        .map((field) => field.text.trim().isEmpty ? 0 : parseRupees(field.text))
        .toList();
    if (entered.any((amount) => amount == null)) {
      setState(() => _error = 'Enter amounts in rupees with up to two decimal places.');
      return;
    }
    final amounts = entered.cast<int>();
    final total = amounts.fold(0, (sum, amount) => sum + amount);
    if (total < 1 ||
        total > 100000000 ||
        (!widget.issueInvoice && total > widget.job.balanceDuePaise)) {
      setState(() => _error = widget.issueInvoice
          ? 'Enter a positive invoice total up to ₹10,00,000.'
          : 'Enter a payment amount within the outstanding balance.');
      return;
    }
    if (widget.issueInvoice && _description.text.trim().isEmpty) {
      setState(() => _error = 'Enter the work covered by this invoice.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.issueInvoice) {
        await widget.client.issueJobInvoice(
          jobId: widget.job.id,
          description: _description.text.trim(),
          totalPaise: total,
          idempotencyKey: _requestKey,
        );
      } else {
        final reference = _reference.text.trim();
        final tenders = _splitPayment
            ? [
                if (amounts[0] > 0) PaymentTender(mode: 'CASH', amountPaise: amounts[0]),
                if (amounts[1] > 0)
                  PaymentTender(mode: _upiMode, amountPaise: amounts[1], reference: reference),
                if (amounts[2] > 0)
                  PaymentTender(
                      mode: 'BANK_TRANSFER', amountPaise: amounts[2], reference: reference),
              ]
            : [
                PaymentTender(
                  mode: _paymentMode == 'UPI' ? _upiMode : _paymentMode,
                  amountPaise: amounts.single,
                  reference: _paymentMode == 'CASH' ? '' : reference,
                ),
              ];
        if (widget.openingDueId != null) {
          await widget.client.writeStaff('opening-dues/${widget.openingDueId}/payments',
              body: {'tenders': tenders.map((tender) => tender.toJson()).toList()},
              idempotencyKey: _requestKey);
        } else {
          await widget.client.recordSplitPayment(
              jobId: widget.job.id, tenders: tenders, idempotencyKey: _requestKey);
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = (error.statusCode < 400 || error.statusCode >= 500) &&
            !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED');
        _error =
            _uncertain ? 'Could not confirm the result. Retry the same submission.' : error.message;
        if (!_uncertain) _requestKey = newOperationKey();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'Could not confirm the result. Retry the same submission.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _money(TextEditingController controller, String label) => TextField(
        controller: controller,
        enabled: !_saving && !_uncertain,
        readOnly: widget.issueInvoice && widget.job.estimates.isNotEmpty,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(labelText: label),
      );

  int _currentPaymentTotal() {
    final fields = _splitPayment ? [_amount, _upi, _bank] : [_amount];
    return fields.fold<int>(0, (sum, field) {
      final value = field.text.trim().isEmpty ? 0 : parseRupees(field.text);
      return sum + (value ?? 0);
    });
  }

  Widget _spaced(Widget child) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.finance);
    final entered = _currentPaymentTotal();
    final remaining = widget.job.balanceDuePaise - entered;
    final overpaid = !widget.issueInvoice && remaining < 0;

    return PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        actionsOverflowButtonSpacing: 8,
        title: Text(widget.issueInvoice ? 'Make bill' : 'Record payment',
            style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
        scrollable: true,
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  [
                    if (!widget.issueInvoice && widget.job.customerName.trim().isNotEmpty)
                      widget.job.customerName,
                    if (widget.job.registrationDisplay.isNotEmpty) widget.job.registrationDisplay
                  ].join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (widget.issueInvoice && widget.job.estimates.isNotEmpty) ...[
                Text('Customer approved  ${formatPaiseInr(widget.job.approvedAmount)}',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: ClassicColors.jobsAccent)),
                for (final item in widget.job.approvedWork) Text('• $item'),
                const SizedBox(height: 16),
              ],
              if (widget.issueInvoice)
                TextField(
                  controller: _description,
                  maxLength: 200,
                  enabled: !_saving && !_uncertain,
                  decoration: const InputDecoration(labelText: 'Work done'),
                )
              else
                Card(
                  color: areaStyle.tint,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Balance due',
                            style: TextStyle(fontWeight: FontWeight.w600, color: areaStyle.accent)),
                        const SizedBox(height: 4),
                        Text(
                          formatPaiseInr(widget.job.balanceDuePaise),
                          style: TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w800, color: areaStyle.accent),
                        ),
                        const SizedBox(height: 8),
                        Text('Amount entered  ${formatPaiseInr(entered)}'),
                        if (overpaid)
                          Semantics(
                            liveRegion: true,
                            child: Text('Over balance by ${formatPaiseInr(-remaining)}',
                                style: const TextStyle(
                                    color: ClassicColors.danger, fontWeight: FontWeight.w700)),
                          )
                        else
                          Text('Balance after payment  ${formatPaiseInr(remaining)}'),
                      ],
                    ),
                  ),
                ),
              if (!widget.issueInvoice)
                _spaced(
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in const [
                        ('CASH', 'Cash'),
                        ('UPI', 'UPI'),
                        ('BANK_TRANSFER', 'Bank transfer'),
                      ])
                        ChoiceChip(
                          label: Text(choice.$2),
                          chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                          selected: !_splitPayment && _paymentMode == choice.$1,
                          selectedColor: areaStyle.tint,
                          checkmarkColor: areaStyle.accent,
                          labelStyle: TextStyle(
                              color: !_splitPayment && _paymentMode == choice.$1
                                  ? areaStyle.accent
                                  : ClassicColors.muted),
                          onSelected: _saving || _uncertain
                              ? null
                              : (_) => setState(() {
                                    _splitPayment = false;
                                    _paymentMode = choice.$1;
                                  }),
                        ),
                      ChoiceChip(
                        label: const Text('Split payment'),
                        chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                        selected: _splitPayment,
                        selectedColor: areaStyle.tint,
                        checkmarkColor: areaStyle.accent,
                        labelStyle: TextStyle(
                            color: _splitPayment ? areaStyle.accent : ClassicColors.muted),
                        onSelected: _saving || _uncertain
                            ? null
                            : (_) => setState(() => _splitPayment = !_splitPayment),
                      ),
                    ],
                  ),
                ),
              _spaced(
                _money(
                  _amount,
                  widget.issueInvoice
                      ? 'Bill total (₹)'
                      : _splitPayment
                          ? 'Cash amount (₹)'
                          : switch (_paymentMode) {
                              'UPI' => 'UPI amount (₹)',
                              'BANK_TRANSFER' => 'Bank transfer amount (₹)',
                              _ => 'Cash amount (₹)',
                            },
                ),
              ),
              if (!widget.issueInvoice) ...[
                if (_splitPayment) ...[
                  _spaced(_money(_upi, 'UPI amount (₹)')),
                  _spaced(_upiAccountPicker()),
                  _spaced(_money(_bank, 'Bank transfer amount (₹)')),
                ] else if (_paymentMode == 'UPI')
                  _spaced(_upiAccountPicker()),
                if (_splitPayment || _paymentMode != 'CASH')
                  _spaced(
                    TextField(
                      controller: _reference,
                      maxLength: 100,
                      enabled: !_saving && !_uncertain,
                      decoration: const InputDecoration(
                        labelText: 'Payment reference',
                        hintText: 'Optional UPI or bank reference',
                      ),
                    ),
                  ),
                if (!_splitPayment && _paymentMode == 'BANK_TRANSFER')
                  _spaced(
                    const Text(
                      'Enter the bank transfer reference if available.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
              ],
              if (widget.issueInvoice)
                const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('This issues the bill. Record payment in the next step.')),
              if (!widget.issueInvoice && remaining > 0)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('${formatPaiseInr(remaining)} will stay in udhar.',
                        style: const TextStyle(
                            color: ClassicColors.amber, fontWeight: FontWeight.w700))),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving || _uncertain ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
            onPressed: _saving || overpaid ? null : _save,
            child: Text(
              _saving
                  ? 'Saving…'
                  : _uncertain
                      ? 'Try again'
                      : widget.issueInvoice
                          ? 'Make bill'
                          : 'Save receipt · ${formatPaiseInr(entered)}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _upiAccountPicker() => DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: _upiMode,
        decoration: const InputDecoration(labelText: 'UPI account'),
        items: const [
          DropdownMenuItem(value: 'UPI_SHOP_QR', child: Text('Shop UPI')),
          DropdownMenuItem(value: 'UPI_PERSONAL', child: Text('Personal UPI')),
        ],
        onChanged: _saving || _uncertain ? null : (value) => setState(() => _upiMode = value!),
      );
}

Iterable<String> _invoiceLineDescriptions(JobItem job) sync* {
  final revision = job.invoice!.estimateRevisionId;
  if (revision == null) return;
  final estimate = job.estimates.where((item) => item['id'] == revision).firstOrNull;
  final lines = estimate?['lines'] as List? ?? const [];
  final decisions = estimate?['decisions'] as List? ?? const [];
  for (var i = 0; i < lines.length && i < decisions.length; i++) {
    if (decisions[i] != 'ACCEPTED') continue;
    final line = lines[i] as Map;
    final quantity = (line['quantity'] as num).toInt();
    final unit = (line['unitPaise'] as num).toInt();
    final discount = (line['discountPaise'] as num?)?.toInt() ?? 0;
    final total = (line['totalPaise'] as num?)?.toInt() ?? quantity * unit - discount;
    final reduction = discount > 0 ? ' - ${formatPaiseInr(discount)} discount' : '';
    yield '${line['description']} · $quantity × ${formatPaiseInr(unit)}$reduction = ${formatPaiseInr(total)}';
  }
}

Future<void> showIssuedInvoice(BuildContext context, JobItem job) {
  final invoice = job.invoice!;
  final summary = [
    'Invoice ${invoice.invoiceNumber}',
    invoice.shopName,
    invoice.businessDate,
    'Customer ${invoice.customerName}',
    '${invoice.registration} · ${invoice.vehicleName}',
    invoice.description,
    ..._invoiceLineDescriptions(job),
    'Total ${formatPaiseInr(invoice.totalPaise)}',
    'Paid ${formatPaiseInr(job.paidPaise)}',
    'Balance due ${formatPaiseInr(job.balanceDuePaise)}',
  ].join('\n');

  Future<void> exportInvoice(BuildContext dialogContext, {required bool print}) async {
    try {
      final bytes = await buildInvoicePdf(job);
      if (print) {
        await Printing.layoutPdf(
            name: 'Invoice ${invoice.invoiceNumber}', onLayout: (_) async => bytes);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: 'invoice-${invoice.invoiceNumber}.pdf');
      }
    } catch (_) {
      if (dialogContext.mounted) {
        ScaffoldMessenger.of(dialogContext).showSnackBar(
            const SnackBar(content: Text('Unable to prepare the invoice. Please try again.')));
      }
    }
  }

  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Issued invoice'),
      scrollable: true,
      content: SelectableText(summary),
      actions: [
        TextButton(
            onPressed: () => exportInvoice(context, print: true), child: const Text('Print PDF')),
        TextButton(
            onPressed: () => exportInvoice(context, print: false), child: const Text('Share PDF')),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: summary));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text(
                        'Invoice text copied. Paste it into your chosen messaging app to send.')),
              );
            }
          },
          child: const Text('Copy bill details'),
        ),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
      ],
    ),
  );
}

Future<Uint8List> buildInvoicePdf(JobItem job) async {
  final invoice = job.invoice!;
  final fontData = await rootBundle.load('assets/fonts/Inter-Variable.ttf');
  final font = pw.Font.ttf(fontData);
  final document = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));
  document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (_) => [
            pw.Text(invoice.shopName,
                style: const pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 12),
            pw.Text('Invoice ${invoice.invoiceNumber}'),
            pw.Text('Date ${invoice.businessDate}'),
            pw.Divider(),
            pw.Text('Customer ${invoice.customerName}'),
            pw.Text('${invoice.registration} · ${invoice.vehicleName}'),
            pw.SizedBox(height: 16),
            pw.Text(invoice.description),
            for (final line in _invoiceLineDescriptions(job))
              pw.Padding(padding: const pw.EdgeInsets.only(top: 6), child: pw.Text(line)),
            pw.Divider(),
            pw.Text('Total ${formatPaiseInr(invoice.totalPaise)}'),
            pw.Text('Paid ${formatPaiseInr(job.paidPaise)}'),
            pw.Text('Balance due ${formatPaiseInr(job.balanceDuePaise)}'),
          ]));
  return document.save();
}
