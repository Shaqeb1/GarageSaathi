import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format/indian_format.dart';
import '../core/theme/classic_theme.dart';
import '../data/models.dart';

/// Opens an estimate preview. It does not create or issue an invoice.
Future<void> showInvoicePreviewDialog(
  BuildContext context, {
  required JobItem job,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _InvoicePreviewDialog(job: job),
  );
}

class _InvoicePreviewDialog extends StatefulWidget {
  const _InvoicePreviewDialog({required this.job});

  final JobItem job;

  @override
  State<_InvoicePreviewDialog> createState() => _InvoicePreviewDialogState();
}

class _InvoicePreviewDialogState extends State<_InvoicePreviewDialog> {
  late bool _sampleGst;

  @override
  void initState() {
    super.initState();
    _sampleGst = widget.job.isGstInvoice;
  }

  Future<void> _copyMessage(BuildContext context) async {
    final job = widget.job;
    final message = [
      'Classic Automotive estimate preview',
      '${job.registrationDisplay} · ${job.makeModel}',
      'Current estimate ${formatPaiseInr(job.estimatedTotalPaise)}',
      'Recorded balance due ${formatPaiseInr(job.balanceDuePaise)}',
      'Please contact the workshop to confirm the final estimate.',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: message));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Estimate message copied. Paste it into your messaging app to send.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.finance);
    final totalPaise = job.estimatedTotalPaise;
    final taxablePaise = _sampleGst ? (totalPaise * 100 / 118).round() : totalPaise;
    final gstPaise = _sampleGst ? totalPaise - taxablePaise : 0;
    final halfGstPaise = (gstPaise / 2).round();

    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      actionsOverflowButtonSpacing: 8,
      scrollable: true,
      backgroundColor: ClassicColors.surface,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Estimate preview',
            style: TextStyle(fontWeight: FontWeight.w800, color: ClassicColors.financeAccent),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                  child: Text('Show sample GST breakdown', style: TextStyle(fontSize: 15))),
              Switch(
                value: _sampleGst,
                activeThumbColor: areaStyle.accent,
                onChanged: (value) => setState(() => _sampleGst = value),
              ),
            ],
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: ClassicColors.line),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'CLASSIC AUTOMOTIVE',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: areaStyle.accent,
                ),
              ),
              const Text(
                'Multi-Brand Car Repair & Wash',
                style: TextStyle(fontSize: 12, color: ClassicColors.muted),
              ),
              const SizedBox(height: 8),
              Text(
                'Job #${job.jobNumber} · ${job.businessDate}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Divider(height: 20),
              Text(
                '${job.registrationDisplay} · ${job.makeModel}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                'Customer: ${job.customerName}',
                style: const TextStyle(fontSize: 12, color: ClassicColors.muted),
              ),
              const SizedBox(height: 12),
              if (job.lineItems.isEmpty)
                _LineRow(
                  title: job.complaintSummary,
                  amount: formatPaiseInr(totalPaise),
                )
              else
                ...job.lineItems.map(
                  (line) => _LineRow(
                    title: '${line.title} (${line.quantityLabel})',
                    amount: formatPaiseInr(line.totalPaise),
                  ),
                ),
              const Divider(height: 20),
              if (_sampleGst) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: ClassicColors.amberPale,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Sample only. These illustrative tax figures do not set tax treatment or issue a tax invoice.',
                    style: TextStyle(fontSize: 12, color: ClassicColors.amber),
                  ),
                ),
                const SizedBox(height: 8),
                _LineRow(
                  title: 'Illustrative taxable amount',
                  amount: formatPaiseInr(taxablePaise),
                ),
                _LineRow(
                  title: 'Illustrative CGST (9%)',
                  amount: formatPaiseInr(halfGstPaise),
                ),
                _LineRow(
                  title: 'Illustrative SGST (9%)',
                  amount: formatPaiseInr(gstPaise - halfGstPaise),
                ),
              ],
              _LineRow(
                title: 'Estimate total',
                amount: formatPaiseInr(totalPaise),
                bold: true,
              ),
              _LineRow(
                title: 'Recorded payments',
                amount: formatPaiseInr(job.paidPaise),
              ),
              _LineRow(
                title: 'Recorded balance due',
                amount: formatPaiseInr(job.balanceDuePaise),
                bold: true,
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ClassicColors.paper,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ClassicColors.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.receipt_long_outlined, size: 22, color: areaStyle.accent),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'This estimate does not confirm payment. Record receipts from the job billing screen.',
                        style: TextStyle(fontSize: 12, color: ClassicColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)),
          onPressed: () => _copyMessage(context),
          icon: const Icon(Icons.copy_outlined, size: 18),
          label: const Text('Copy message'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.title,
    required this.amount,
    this.bold = false,
  });

  final String title;
  final String amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: bold ? 14 : 12,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: style),
                Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(amount, style: style)),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: Text(title, style: style)),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(amount, style: style, maxLines: 1),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
