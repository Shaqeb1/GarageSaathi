import 'package:material_ui/material_ui.dart';
import '../../core/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/garage_summary.dart';

class StaffEntryDialog extends StatefulWidget {
  const StaffEntryDialog(
      {super.key,
      required this.client,
      required this.kind,
      required this.shopId,
      required this.day,
      required this.month,
      this.initialStatus,
      this.moneyKind = 'SALARY_PAYMENT',
      this.employee,
      this.branches = const [],
      this.payroll,
      this.entry});
  final ClassicApiClient client;
  final String kind;
  final String shopId;
  final String day;
  final String? initialStatus;
  final String moneyKind;
  final String month;
  final Map<String, dynamic>? employee;
  final List<BranchSummary> branches;
  final Map<String, dynamic>? payroll;
  final Map<String, dynamic>? entry;
  @override
  State<StaffEntryDialog> createState() => _StaffEntryDialogState();
}

class _StaffEntryDialogState extends State<StaffEntryDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _note = TextEditingController();
  String _status = 'PRESENT';
  late String _moneyKind;
  bool _active = true;
  bool _saving = false;
  bool _uncertain = false;
  String? _paymentMode;
  String? _selectedShop;
  bool _cashReturned = false;
  String _key = newOperationKey();
  String? _error;

  @override
  void initState() {
    super.initState();
    _moneyKind = widget.moneyKind;
    _selectedShop = widget.shopId;
    if (widget.kind == 'employee') {
      _first.text = (widget.employee?['name'] as String?) ?? '';
      _second.text = (widget.employee?['roleTitle'] as String?) ?? '';
      _active = (widget.employee?['active'] as num?)?.toInt() != 0;
    } else if (widget.kind == 'attendance') {
      _status = widget.initialStatus ?? 'PRESENT';
      _first.text = widget.day;
    } else if (widget.kind == 'correctTerms') {
      _first.text = (widget.payroll?['effectiveMonth'] as String?) ?? widget.month;
      final previous = (widget.payroll?['monthlyPaise'] as num?)?.toInt();
      _second.text = previous == null ? '' : (previous / 100).toStringAsFixed(2);
    } else if (widget.kind == 'transfer') {
      _selectedShop = null;
    } else {
      _first.text = widget.month;
    }
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final id = widget.employee?['id'] as String?;
    late String path;
    late Map<String, Object?> body;
    if (widget.kind == 'employee') {
      if (_first.text.trim().isEmpty || _second.text.trim().isEmpty) {
        setState(() => _error = 'Enter a name and role.');
        return;
      }
      path = id == null ? 'employees' : 'employees/$id/edit';
      body = id == null
          ? {'shopId': widget.shopId, 'name': _first.text.trim(), 'roleTitle': _second.text.trim()}
          : {
              'expectedVersion': widget.employee!['version'],
              'name': _first.text.trim(),
              'roleTitle': _second.text.trim(),
              'active': _active
            };
    } else if (widget.kind == 'transfer') {
      if (_selectedShop == null || _selectedShop == widget.shopId) {
        setState(() => _error = 'Choose a different branch.');
        return;
      }
      path = 'employees/$id/transfer';
      body = {
        'expectedVersion': widget.employee!['version'],
        'fromShopId': widget.shopId,
        'toShopId': _selectedShop
      };
    } else if (widget.kind == 'reverse') {
      if (_note.text.trim().isEmpty || (_cashReturned && _selectedShop == null)) {
        setState(() => _error = 'Enter a reason and select the cash-return branch.');
        return;
      }
      path = 'employees/$id/payments/${widget.entry!['id']}/reverse';
      body = {
        'reason': _note.text.trim(),
        'cashReturned': _cashReturned,
        if (_cashReturned) 'returnShopId': _selectedShop
      };
    } else if (widget.kind == 'payslip') {
      if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(_first.text.trim())) {
        setState(() => _error = 'Enter a valid month.');
        return;
      }
      path = 'employees/$id/payslips';
      body = {'salaryMonth': _first.text.trim()};
    } else if (widget.kind == 'attendance') {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_first.text.trim())) {
        setState(() => _error = 'Enter a date as YYYY-MM-DD.');
        return;
      }

      if (widget.initialStatus != null && _note.text.trim().isEmpty) {
        setState(() => _error = 'Add a reason for this correction.');
        return;
      }
      path = 'employees/$id/attendance';
      body = {'businessDate': _first.text.trim(), 'status': _status, 'note': _note.text.trim()};
    } else {
      final amount = parseRupees(_second.text);
      if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(_first.text.trim()) ||
          amount == null ||
          amount > 100000000 ||
          (widget.kind == 'payment' && amount == 0)) {
        setState(() => _error = 'Enter a valid month and amount.');
        return;
      }
      if (widget.kind == 'correctTerms' && _note.text.trim().isEmpty) {
        setState(() => _error = 'Enter a correction reason.');
        return;
      }
      if (widget.kind == 'payment' &&
          (_moneyKind == 'ADVANCE' || _moneyKind == 'SALARY_PAYMENT') &&
          (_paymentMode == null || _selectedShop == null)) {
        setState(() => _error = 'Choose the payment method and paying branch.');
        return;
      }
      path = widget.kind == 'terms'
          ? 'employees/$id/pay-terms'
          : widget.kind == 'correctTerms'
              ? 'employees/$id/pay-terms/correct'
              : 'employees/$id/payments';
      body = widget.kind == 'terms'
          ? {'effectiveMonth': _first.text.trim(), 'monthlyPaise': amount}
          : widget.kind == 'correctTerms'
              ? {
                  'effectiveMonth': _first.text.trim(),
                  'previousPaise': widget.payroll!['monthlyPaise'],
                  'correctedPaise': amount,
                  'reason': _note.text.trim()
                }
              : {
                  'salaryMonth': _first.text.trim(),
                  'kind': _moneyKind,
                  'amountPaise': amount,
                  'note': _note.text.trim(),
                  if (_moneyKind == 'ADVANCE' || _moneyKind == 'SALARY_PAYMENT')
                    'paymentMode': _paymentMode,
                  if (_moneyKind == 'ADVANCE' || _moneyKind == 'SALARY_PAYMENT')
                    'payingShopId': _selectedShop
                };
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff(path, body: body, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'The result is unconfirmed. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    final balance = widget.payroll?['remainingPaise'] as int?;
    final adjustment = _moneyKind.startsWith('ADJUSTMENT');
    final payment = widget.kind == 'payment' && !adjustment;
    final salary = payment && _moneyKind == 'SALARY_PAYMENT';
    final amount = parseRupees(_second.text) ?? 0;
    final title = switch (widget.kind) {
      'employee' => widget.employee == null ? 'Add employee' : 'Edit employee',
      'attendance' => widget.initialStatus == null ? 'Mark attendance' : 'Correct attendance',
      'terms' => 'Set monthly salary',
      'correctTerms' => 'Correct salary',
      'transfer' => 'Transfer employee',
      'reverse' => 'Correct payroll entry',
      'payslip' => 'Make payslip',
      _ => adjustment
          ? 'Adjust salary'
          : salary
              ? 'Record salary paid'
              : 'Record advance',
    };
    return PopScope(
        canPop: enabled,
        child: AlertDialog(
          title: Text(title),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.kind == 'reverse')
              Text(
                  '${staffEntryKindDisplay(widget.entry!['kind'] as String? ?? '', AppLocalizations.of(context))} · ${formatPaiseInr((widget.entry!['amountPaise'] as num).toInt())} · ${widget.entry!['businessDate']}'),
            if (widget.kind == 'payslip')
              const Text('This saves a snapshot of the current salary and payroll entries.'),
            if (widget.kind == 'attendance')
              Text('${widget.employee?['name']} · ${garageDate(widget.day)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            if (widget.kind == 'employee')
              TextField(
                  controller: _first,
                  enabled: enabled,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Staff name')),
            if (const ['payment', 'terms', 'payslip', 'correctTerms'].contains(widget.kind))
              Text(
                  "${widget.employee?['name']} · ${DateFormat('MMMM yyyy').format(DateTime.parse('${_first.text}-01'))}",
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (payment) ...[
              if (balance == null)
                const Text('Monthly salary has not been set.')
              else if (balance <= 0)
                Text(balance == 0
                    ? 'Salary is fully paid.'
                    : 'Extra paid ${formatPaiseInr(-balance)}')
              else if (salary)
                TextButton(
                    onPressed: enabled
                        ? () => setState(() => _second.text = (balance / 100).toStringAsFixed(2))
                        : null,
                    child: Text('Use full balance · ${formatPaiseInr(balance)}'))
              else
                Text('Still to pay · ${formatPaiseInr(balance)}'),
              const SizedBox(height: 8),
            ],
            if (widget.kind == 'employee' ||
                widget.kind == 'terms' ||
                widget.kind == 'payment' ||
                widget.kind == 'correctTerms')
              TextField(
                  controller: _second,
                  onChanged: payment ? (_) => setState(() {}) : null,
                  enabled: enabled,
                  maxLength: widget.kind == 'employee' ? 80 : 12,
                  keyboardType: widget.kind == 'employee'
                      ? TextInputType.text
                      : const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: widget.kind == 'employee' ? 'Role' : 'Amount (₹)')),
            if (widget.kind == 'employee' && widget.employee != null)
              SwitchListTile(
                  title: const Text('Active'),
                  value: _active,
                  onChanged: enabled ? (value) => setState(() => _active = value) : null),
            if (widget.kind == 'attendance')
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final key in const ['PRESENT', 'ABSENT', 'HALF_DAY', 'LEAVE', 'WEEKLY_OFF'])
                  ChoiceChip(
                      label: Text(attendanceStatusDisplay(key, AppLocalizations.of(context)).label),
                      selected: _status == key,
                      onSelected: enabled ? (_) => setState(() => _status = key) : null)
              ]),
            if (adjustment && widget.kind == 'payment')
              DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Entry type'),
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: _moneyKind,
                  items: const [
                    DropdownMenuItem(value: 'ADJUSTMENT_ADD', child: Text('Extra pay')),
                    DropdownMenuItem(value: 'ADJUSTMENT_DEDUCT', child: Text('Deduction')),
                  ],
                  onChanged: enabled ? (value) => setState(() => _moneyKind = value!) : null),
            if (payment) ...[
              if (balance != null && amount > 0)
                Text(
                    amount > balance
                        ? 'Extra paid after this entry · ${formatPaiseInr(amount - balance)}'
                        : 'Left to pay · ${formatPaiseInr(balance - amount)}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: amount > balance ? Theme.of(context).colorScheme.error : null)),
              const SizedBox(height: 8),
              const Text('How did you pay?'),
              Wrap(spacing: 6, children: [
                for (final mode in const {'CASH': 'Cash', 'UPI': 'UPI', 'BANK': 'Bank'}.entries)
                  ChoiceChip(
                      label: Text(mode.value),
                      selected: _paymentMode == mode.key,
                      onSelected: enabled ? (_) => setState(() => _paymentMode = mode.key) : null)
              ]),
              if (_paymentMode == 'CASH')
                const Text('Cash reduces the paying shop’s drawer balance.'),
              const SizedBox(height: 12),
            ],
            if (widget.kind == 'reverse' && widget.entry?['paymentMode'] == 'CASH')
              SwitchListTile(
                  title: const Text('Cash actually returned'),
                  value: _cashReturned,
                  onChanged: enabled ? (value) => setState(() => _cashReturned = value) : null),
            if (widget.kind == 'transfer' ||
                (widget.kind == 'payment' &&
                    (_moneyKind == 'ADVANCE' || _moneyKind == 'SALARY_PAYMENT')) ||
                (widget.kind == 'reverse' && _cashReturned))
              DropdownButtonFormField<String>(
                isExpanded: true,
                itemHeight: null,
                initialValue: widget.branches.any((branch) => branch.id == _selectedShop)
                    ? _selectedShop
                    : null,
                decoration: InputDecoration(
                    labelText: widget.kind == 'transfer'
                        ? 'Destination branch'
                        : widget.kind == 'reverse'
                            ? 'Cash-return branch'
                            : 'Paying branch'),
                items: widget.branches
                    .where((branch) => widget.kind != 'transfer' || branch.id != widget.shopId)
                    .map((branch) => DropdownMenuItem(value: branch.id, child: Text(branch.name)))
                    .toList(),
                onChanged: enabled ? (value) => setState(() => _selectedShop = value) : null,
              ),
            if (widget.kind == 'attendance' ||
                widget.kind == 'payment' ||
                widget.kind == 'reverse' ||
                widget.kind == 'correctTerms')
              TextField(
                  controller: _note,
                  enabled: enabled,
                  maxLength: 200,
                  decoration: InputDecoration(
                      labelText: widget.kind == 'reverse' || widget.kind == 'correctTerms'
                          ? 'Correction reason'
                          : widget.kind == 'attendance'
                              ? 'Note / correction reason'
                              : 'Note (optional)',
                      helperText:
                          widget.initialStatus != null ? 'Required for a correction.' : null)),
            if (_error != null)
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
          actions: [
            TextButton(
                onPressed: enabled ? () => Navigator.pop(context, false) : null,
                child: const Text('Cancel')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving…'
                    : _uncertain
                        ? 'Retry'
                        : payment
                            ? salary
                                ? 'Save salary'
                                : 'Save advance'
                            : 'Save')),
          ],
        ));
  }
}
