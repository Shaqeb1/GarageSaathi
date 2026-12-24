import 'package:material_ui/material_ui.dart';

import '../core/format/indian_format.dart';
import '../data/api_client.dart';

class ReversePaymentDialog extends StatefulWidget {
  const ReversePaymentDialog({
    super.key,
    required this.client,
    required this.kind,
    required this.paymentId,
    required this.amountPaise,
    required this.mode,
    required this.businessDate,
  });

  final ClassicApiClient client;
  final String kind;
  final String paymentId;
  final int amountPaise;
  final String mode;
  final String businessDate;

  @override
  State<ReversePaymentDialog> createState() => _ReversePaymentDialogState();
}

class _ReversePaymentDialogState extends State<ReversePaymentDialog> {
  final _reason = TextEditingController();
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Enter a reason for the reversal.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff(
        'payments/${widget.kind}/${widget.paymentId}/reverse',
        body: {
          'reason': _reason.text.trim(),
          'businessDate': widget.businessDate,
        },
        idempotencyKey: _key,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain
            ? 'The result is unconfirmed. Retry the same reversal.'
            : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_uncertain,
    child: AlertDialog(
      title: const Text('Reverse payment'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Reverse ${formatPaiseInr(widget.amountPaise)} · ${widget.mode}. This adjusts collections for ${widget.businessDate} and restores the customer balance.',
          ),
          TextField(
            controller: _reason,
            enabled: !_saving && !_uncertain,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving || _uncertain
              ? null
              : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_uncertain ? 'Retry' : 'Reverse'),
        ),
      ],
    ),
  );
}
