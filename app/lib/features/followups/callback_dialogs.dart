part of 'followups_screen.dart';

class _CreateDialog extends StatefulWidget {
  const _CreateDialog(
      {required this.api, required this.shop, required this.initialDate, required this.seed});
  final ClassicApiClient api;
  final String shop;
  final DateTime initialDate;
  final CallbackSeed seed;
  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  final _name = TextEditingController(),
      _phone = TextEditingController(),
      _registration = TextEditingController(),
      _note = TextEditingController();
  late DateTime _date;
  bool _busy = false;
  String? _error;
  String? _pendingKey;
  Map<String, Object?>? _pendingBody;
  bool _uncertain = false;
  bool get _locked => _busy || _uncertain;
  @override
  void initState() {
    super.initState();
    _date = widget.initialDate;
    _name.text = widget.seed.name;
    _registration.text = widget.seed.registration;
    _phone.text = widget.seed.phone;
    _note.text = widget.seed.reason;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _registration.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty ||
        _note.text.trim().isEmpty ||
        (_phone.text.trim().isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(_phone.text.trim()))) {
      setState(() => _error =
          'Enter a customer name and reminder. Enter only the last 4 phone digits if known.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _pendingBody ??= {
      'shopId': widget.shop,
      if (widget.seed.customerId != null) 'customerId': widget.seed.customerId,
      if (widget.seed.vehicleId != null) 'vehicleId': widget.seed.vehicleId,
      'customerName': _name.text.trim(),
      'phoneLast4': _phone.text.trim(),
      'registration': _registration.text.trim(),
      'dueDate': _date.toIso8601String().substring(0, 10),
      'note': _note.text.trim(),
    };
    _pendingKey ??= newOperationKey();
    try {
      await widget.api.writeStaff('followups', idempotencyKey: _pendingKey!, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _uncertain = _isUncertain(e);
          _error = _friendly(e);
          if (!_uncertain) {
            _pendingKey = null;
            _pendingBody = null;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_locked,
      child: AlertDialog(
          title: const Text('New follow-up'),
          content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (widget.seed.customerId != null) ...[
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          [
                            _name.text,
                            if (_registration.text.isNotEmpty) _registration.text,
                            if (_phone.text.isNotEmpty) '•• ${_phone.text}'
                          ].join(' · '),
                          style: const TextStyle(fontWeight: FontWeight.w700))),
                ] else ...[
                  TextField(
                      controller: _name,
                      enabled: !_locked,
                      decoration: const InputDecoration(labelText: 'Customer name')),
                  const SizedBox(height: 12),
                  TextField(
                      controller: _registration,
                      enabled: !_locked,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'Vehicle number (optional)')),
                  const SizedBox(height: 12),
                  TextField(
                      controller: _phone,
                      enabled: !_locked,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      decoration:
                          const InputDecoration(labelText: 'Last 4 phone digits (optional)')),
                ],
                const SizedBox(height: 10),
                Wrap(spacing: 6, children: [
                  for (final reason in ['Service due', 'Payment reminder', 'Check repair'])
                    ActionChip(
                        label: Text(reason), onPressed: _locked ? null : () => _note.text = reason)
                ]),
                const SizedBox(height: 10),
                TextField(
                    controller: _note,
                    enabled: !_locked,
                    maxLines: 2,
                    maxLength: 300,
                    decoration: const InputDecoration(labelText: 'Reminder / reason')),
                _DateChoices(
                    today: widget.initialDate,
                    date: _date,
                    locked: _locked,
                    change: (date) => setState(() => _date = date)),
                if (_error != null)
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                if (_uncertain)
                  const Text(
                      'The save result is unknown. Retry the same request to confirm it safely.',
                      style: TextStyle(color: ClassicColors.muted)),
              ]))),
          actions: [
            TextButton(
                onPressed: _locked ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy
                    ? 'Saving…'
                    : _uncertain
                        ? 'Retry same save'
                        : _error == null
                            ? 'Save follow-up'
                            : 'Try again'))
          ]));
}

class _RescheduleDialog extends StatefulWidget {
  const _RescheduleDialog(
      {required this.api, required this.id, required this.oldDueDate, required this.businessToday});
  final ClassicApiClient api;
  final String id, oldDueDate;
  final DateTime businessToday;
  @override
  State<_RescheduleDialog> createState() => _RescheduleDialogState();
}

class _RescheduleDialogState extends State<_RescheduleDialog> {
  final _reason = TextEditingController();
  late DateTime _date;
  String? _error, _key;
  Map<String, Object?>? _body;
  bool _busy = false, _uncertain = false;
  bool get _locked => _busy || _uncertain;

  @override
  void initState() {
    super.initState();
    final initial = DateTime.tryParse(widget.oldDueDate) ?? widget.businessToday;
    _date = initial.isBefore(DateTime(2020)) || initial.isAfter(DateTime(2100, 12, 31))
        ? widget.businessToday
        : initial;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_body == null) {
      final nextDate = _date.toIso8601String().substring(0, 10);
      if (nextDate == widget.oldDueDate) {
        setState(() => _error = 'Choose a different due date.');
        return;
      }
      _body = {
        'expectedDueDate': widget.oldDueDate,
        'dueDate': nextDate,
        'reason': _reason.text.trim()
      };
      _key = newOperationKey();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api
          .writeStaff('followups/${widget.id}/reschedule', idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.statusCode == 409 && error.code == 'CONFLICT') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
        Navigator.pop(context, true);
        return;
      }
      setState(() {
        _busy = false;
        _uncertain = _isUncertain(error);
        _error = _friendly(error);
        if (!_uncertain) {
          _key = null;
          _body = null;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_locked,
      child: AlertDialog(
        title: const Text('Reschedule follow-up'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Currently due ${garageDate(widget.oldDueDate)}'),
          _DateChoices(
              today: widget.businessToday,
              date: _date,
              locked: _locked,
              change: (date) => setState(() => _date = date)),
          TextField(
              controller: _reason,
              enabled: !_locked,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Reason (optional)')),
          const Text('The reminder remains open. Rescheduling does not contact the customer.',
              style: TextStyle(color: ClassicColors.muted)),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (_uncertain)
            const Text('The result is unknown. Retry the same request to confirm it safely.',
                style: TextStyle(color: ClassicColors.muted)),
        ]),
        actions: [
          TextButton(
              onPressed: _locked ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy
                  ? 'Saving…'
                  : _uncertain
                      ? 'Retry same request'
                      : 'Reschedule')),
        ],
      ));
}

class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.api, required this.id});
  final ClassicApiClient api;
  final String id;
  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  String? _outcome, _error, _key;
  Map<String, Object?>? _body;
  final _note = TextEditingController();
  bool _busy = false, _uncertain = false;
  bool get _locked => _busy || _uncertain;
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_outcome == null) {
      setState(() => _error = 'Choose an outcome.');
      return;
    }
    _body ??= {'outcome': _outcome!, 'outcomeNote': _note.text.trim()};
    _key ??= newOperationKey();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api
          .writeStaff('followups/${widget.id}/complete', idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _uncertain = _isUncertain(e);
          _error = _friendly(e);
          if (!_uncertain) {
            _key = null;
            _body = null;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_locked,
      child: AlertDialog(
        title: const Text('How did it go?'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!_uncertain)
            RadioGroup<String>(
                groupValue: _outcome,
                onChanged: (value) => setState(() => _outcome = value),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final option in const {
                    'CONTACTED': 'Contacted',
                    'NO_ANSWER': 'No answer',
                    'RESCHEDULED': 'Already rescheduled',
                    'DECLINED': 'Declined',
                    'OTHER': 'Other'
                  }.entries)
                    RadioListTile<String>(
                        value: option.key,
                        enabled: !_locked,
                        title: Text(option.value),
                        dense: true),
                ])),
          const SizedBox(height: 12),
          const Text('Saving closes this reminder. To keep it open, cancel and reschedule.'),
          TextField(
              controller: _note,
              enabled: !_locked,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Outcome note (optional)')),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (_uncertain)
            const Text('The result is unknown. Retry the same outcome safely.',
                style: TextStyle(color: ClassicColors.muted)),
        ]),
        actions: [
          TextButton(
              onPressed: _locked ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy
                  ? 'Saving…'
                  : _uncertain
                      ? 'Retry same outcome'
                      : 'Save outcome'))
        ],
      ));
}

String _friendly(Object error) =>
    error is ApiException ? error.message : 'Could not save. Check the connection and retry.';
bool _isUncertain(Object error) =>
    error is! ApiException ||
    error.statusCode == 0 ||
    error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED');

class _DateChoices extends StatelessWidget {
  const _DateChoices(
      {required this.today, required this.date, required this.locked, required this.change});
  final DateTime today, date;
  final bool locked;
  final ValueChanged<DateTime> change;
  @override
  Widget build(BuildContext context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(spacing: 6, children: [
              for (final (label, days) in [('Today', 0), ('Tomorrow', 1), ('Next week', 7)])
                ChoiceChip(
                    label: Text(label),
                    showCheckmark: false,
                    chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                    selected: DateUtils.isSameDay(date, DateUtils.addDaysToDate(today, days)),
                    onSelected:
                        locked ? null : (_) => change(DateUtils.addDaysToDate(today, days))),
            ]),
            ListTile(
                enabled: !locked,
                contentPadding: EdgeInsets.zero,
                title: Text('Due ${garageDate(_day(date))}'),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: locked
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100, 12, 31));
                        if (picked != null && context.mounted) change(picked);
                      }),
          ]);
}
