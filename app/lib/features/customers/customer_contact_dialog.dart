import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';

/// Opens the branch-scoped customer phone editor. Do not call with `shopId: all`.
Future<bool?> showCustomerContactDialog({
  required BuildContext context,
  required ClassicApiClient client,
  required String customerId,
  required String shopId,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => CustomerContactDialog(client: client, customerId: customerId, shopId: shopId),
);

class CustomerContactDialog extends StatefulWidget {
  const CustomerContactDialog({super.key, required this.client, required this.customerId, required this.shopId});
  final ClassicApiClient client;
  final String customerId, shopId;
  @override
  State<CustomerContactDialog> createState() => _CustomerContactDialogState();
}

class _CustomerContactDialogState extends State<CustomerContactDialog> {
  final _phone = TextEditingController();
  int? _revision;
  int? _phoneRevision;
  String _savedPhone = '';
  Map<String, dynamic>? _latestCheck;
  bool _checked = false;
  bool _loading = true, _busy = false, _uncertain = false, _stale = false;
  String? _error, _key, _branchLast4, _directoryLast4;
  Map<String, Object?>? _pending;
  bool get _locked => _busy || _uncertain;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _phone.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.client.readStaff('customers/${widget.customerId}/contact', query: {'shop_id': widget.shopId});
      if (!mounted) return;
      final contact = data['contact'] as Map<String, dynamic>;
      setState(() {
        _revision = (contact['revision'] as num).toInt();
        _branchLast4 = contact['phoneLast4'] as String?;
        _directoryLast4 = contact['directoryPhoneLast4'] as String?;
        _phone.text = contact['phone'] as String? ?? '';
        _savedPhone = _phone.text;
        _phoneRevision = (contact['phoneRevision'] as num?)?.toInt();
        _latestCheck = contact['latestCheck'] as Map<String, dynamic>?;
        _checked = contact['checked'] == true;
        _loading = false; _stale = false;
      });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = _errorMessage(error); });
    }
  }

  Future<void> _recordCheck() async {
    if (_revision == null || _phoneRevision == null || _phone.text.trim() != _savedPhone.trim() || _savedPhone.isEmpty) return;
    final result = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _ContactCheckDialog(client: widget.client, customerId: widget.customerId, shopId: widget.shopId,
        revision: _revision!, phoneRevision: _phoneRevision!, expectedEventId: _latestCheck?['id'] as String? ?? '',
        revoke: _checked));
    if (result == true && mounted) await _load();
  }

  Future<void> _save() async {
    if (_revision == null || _stale) return;
    _pending ??= {'shopId': widget.shopId, 'phone': _phone.text.trim(), 'expectedRevision': _revision};
    _key ??= newOperationKey();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.client.writeStaff('customers/${widget.customerId}/contact', idempotencyKey: _key!, body: _pending!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final conflict = error is ApiException && error.statusCode == 409;
      setState(() {
        _busy = false; _uncertain = _isUncertain(error); _stale = conflict;
        _error = _uncertain ? 'Save result unknown. Retry this exact request to confirm safely.'
            : conflict ? 'Contact changed in another update. Close and reopen to review the latest number.' : _errorMessage(error);
        if (!_uncertain) { _pending = null; _key = null; }
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: const Text('Customer phone number'),
    scrollable: true,
    content: SizedBox(width: 420, child: _loading
      ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      : _revision == null ? Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error ?? 'Contact unavailable.', style: const TextStyle(color: ClassicColors.muted)),
          TextButton(onPressed: _busy ? null : _load, child: const Text('Retry loading')),
        ])
      : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: _phone, enabled: !_locked && !_stale, keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() {}),
            maxLength: 30, decoration: const InputDecoration(labelText: 'Phone number', hintText: '+91 98765 43210')),
          Text('Saved for this shop · ${_branchLast4 == null ? 'not recorded' : 'ending $_branchLast4'}', style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          const Text('Enter 7–15 digits. Clear the field and save to remove the number for this shop.', style: TextStyle(color: ClassicColors.muted, fontSize: 12)),
          const SizedBox(height: 8),
          Text('Only this shop sees the full number. ${_directoryLast4 == null ? 'No shared digits yet.' : 'The last number saved across shops ends in $_directoryLast4.'}', style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          const SizedBox(height: 12),
          Text(_checked ? 'Number checked by staff' : 'Number needs checking', style: const TextStyle(fontWeight: FontWeight.w700)),
          if (_latestCheck != null) Text('${_latestCheck!['action'] == 'CONFIRM' ? 'Checked' : 'Check cleared'} by ${_latestCheck!['recordedByName']} · ${_latestCheck!['recordedAt']}\n${_latestCheck!['note']}${!_checked && _latestCheck!['action'] == 'CONFIRM' ? '\nThe number was saved again after this check.' : ''}',
            style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          const Text('Check the number with the customer after saving a change. Ask permission before sending messages.', style: TextStyle(color: ClassicColors.muted, fontSize: 12)),
          TextButton.icon(onPressed: _locked || _stale || _phoneRevision == null || _savedPhone.isEmpty || _phone.text.trim() != _savedPhone.trim() ? null : _recordCheck,
            icon: Icon(_checked ? Icons.undo : Icons.fact_check_outlined), label: Text(_checked ? 'Clear staff check' : 'Mark number as checked')),
          if (_latestCheck != null) TextButton.icon(
            onPressed: _locked ? null : () => showDialog<void>(context: context, builder: (_) => _ContactCheckHistoryDialog(
              client: widget.client, customerId: widget.customerId, shopId: widget.shopId)),
            icon: const Icon(Icons.history), label: const Text('Contact check history')),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_uncertain) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Do not close this dialog until the same request is confirmed.', style: TextStyle(color: ClassicColors.muted))),
        ])),
    actions: [
      TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Close')),
      if (_revision != null && (_uncertain || _phone.text.trim() != _savedPhone.trim())) FilledButton(onPressed: _busy || _stale ? null : _save,
        child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same save' : 'Save number')),
    ],
  ));
}

class _ContactCheckHistoryDialog extends StatefulWidget {
  const _ContactCheckHistoryDialog({required this.client, required this.customerId, required this.shopId});
  final ClassicApiClient client;
  final String customerId, shopId;
  @override State<_ContactCheckHistoryDialog> createState() => _ContactCheckHistoryDialogState();
}
class _ContactCheckHistoryDialogState extends State<_ContactCheckHistoryDialog> {
  late Future<Map<String, dynamic>> _history;
  String _filter = 'ALL';
  @override void initState() { super.initState(); _load(); }
  void _load() {
    _history = widget.client.readStaff('customers/${widget.customerId}/contact-check-history',
        query: {'shop_id': widget.shopId});
  }
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Staff contact check history'),
    content: SizedBox(width: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: _history,
      builder: (context,snapshot) {
        if (snapshot.hasError) return TextButton(onPressed: () => setState(_load), child: const Text('Unable to load contact check history · Retry'));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final history = (snapshot.data!['history'] as List<dynamic>).cast<Map<String,dynamic>>();
        if (history.isEmpty) return const Text('No staff checks recorded.');
        final visible = history.where((event) => _filter == 'ALL' || event['action'] == _filter).toList();
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Filters apply to the latest 100 loaded events for this branch contact. A staff check is not OTP verification or consent.', style: TextStyle(fontSize: 12)),
          DropdownButton<String>(value: _filter, items: const [
            DropdownMenuItem(value:'ALL',child:Text('All events')),
            DropdownMenuItem(value:'CONFIRM',child:Text('Checks recorded')),
            DropdownMenuItem(value:'REVOKE',child:Text('Checks cleared')),
          ], onChanged: (value) { if (value != null) setState(() => _filter = value); }),
          if (visible.isEmpty) const Text('No loaded events match this filter.')
          else Flexible(child: ListView(shrinkWrap:true,children:[for (final event in visible) ListTile(
            title: Text(event['action'] == 'CONFIRM' ? 'Staff check recorded' : 'Staff check cleared'),
            subtitle: Text('${event['recordedByName']} · ${event['recordedAt']}\n${event['note']}'),
          )])),
        ]);
      },
    )),
    actions:[TextButton(onPressed: () => Navigator.pop(context),child:const Text('Done'))],
  );
}

class _ContactCheckDialog extends StatefulWidget {
  const _ContactCheckDialog({required this.client, required this.customerId, required this.shopId,
    required this.revision, required this.phoneRevision, required this.expectedEventId, required this.revoke});
  final ClassicApiClient client;
  final String customerId, shopId, expectedEventId;
  final int revision, phoneRevision;
  final bool revoke;
  @override State<_ContactCheckDialog> createState() => _ContactCheckDialogState();
}
class _ContactCheckDialogState extends State<_ContactCheckDialog> {
  final _note = TextEditingController();
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _stale = false;
  @override void dispose() { _note.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_body == null && _note.text.trim().isEmpty) { setState(() => _error = 'Enter how the number was checked or why the check is being cleared.'); return; }
    _body ??= { 'shopId':widget.shopId, 'expectedRevision':widget.revision, 'phoneRevision':widget.phoneRevision,
      'expectedEventId':widget.expectedEventId, 'action':widget.revoke ? 'REVOKE' : 'CONFIRM', 'note':_note.text.trim() };
    _key ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('customers/${widget.customerId}/contact-check', body:_body!, idempotencyKey:_key!);
      if (mounted) Navigator.pop(context,true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = _isUncertain(error);
      setState(() { _saving = false; _uncertain = uncertain; _stale = error is ApiException && error.statusCode == 409;
        _error = uncertain ? 'Result unknown. Retry the same check.' : _stale ? 'The number or check changed. Reload the contact.' : _errorMessage(error);
        if (!uncertain) { _body = null; _key = null; }
      });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: Text(widget.revoke ? 'Clear this check?' : 'Confirm number'), scrollable: true,
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(widget.revoke ? 'The previous check stays in the history.' : 'Confirm only if you checked this number yourself. This does not verify an OTP or give permission to send messages.'),
      TextField(controller: _note, enabled: !_saving && !_uncertain && !_stale, maxLength:300,
        decoration: InputDecoration(labelText: widget.revoke ? 'Reason for clearing' : 'How did you check?', helperText: widget.revoke ? null : 'For example, customer confirmed at the counter.', helperMaxLines: 3)),
      const Text('Do not enter the phone number or private message text in this note.', style: TextStyle(color: ClassicColors.muted, fontSize:12)),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context,_stale), child: Text(_stale ? 'Reload contact' : 'Cancel')),
      FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same request' : widget.revoke ? 'Clear check' : 'Record check'))],
  ));
}

bool _isUncertain(Object error) => error is! ApiException || error.statusCode == 0 ||
    (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
String _errorMessage(Object error) => error is ApiException ? error.message : 'Could not load or save the contact. Check the connection and retry.';
