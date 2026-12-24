import 'package:material_ui/material_ui.dart';

import '../../data/api_client.dart';

class CommunicationPreferencesDialog extends StatefulWidget {
  const CommunicationPreferencesDialog({super.key, required this.client, required this.customerId, required this.shopId});
  final ClassicApiClient client;
  final String customerId, shopId;
  @override
  State<CommunicationPreferencesDialog> createState() => _CommunicationPreferencesDialogState();
}

class _CommunicationPreferencesDialogState extends State<CommunicationPreferencesDialog> {
  int? _revision;
  String _phone = 'UNKNOWN', _sms = 'UNKNOWN', _whatsapp = 'UNKNOWN';
  bool _loading = true, _saving = false, _uncertain = false, _stale = false;
  String? _error, _key;
  Map<String, Object?>? _pending;
  bool get _locked => _saving || _uncertain;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.client.readStaff('customers/${widget.customerId}/communication-preferences', query: {'shop_id': widget.shopId});
      final preference = data['preference'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _phone = preference['phone'] as String; _sms = preference['sms'] as String;
        _whatsapp = preference['whatsapp'] as String; _revision = (preference['revision'] as num).toInt();
        _stale = false; _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error is ApiException ? error.message : 'Could not load preferences.'; });
    }
  }

  Future<void> _save() async {
    if (_revision == null || _stale) return;
    _pending ??= {'shopId': widget.shopId, 'expectedRevision': _revision, 'phone': _phone, 'sms': _sms, 'whatsapp': _whatsapp};
    _key ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('customers/${widget.customerId}/communication-preferences', body: _pending!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 ||
          (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
      setState(() {
        _saving = false; _uncertain = uncertain; _stale = error is ApiException && error.statusCode == 409;
        _error = uncertain ? 'Save result unknown. Retry the same request to confirm it.'
            : _stale ? 'Preferences changed. Reload before saving.'
            : error.message;
        if (!uncertain) { _pending = null; _key = null; }
      });
    }
  }

  Widget _field(String label, String value, ValueChanged<String> change) => DropdownButtonFormField<String>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: const [
      DropdownMenuItem(value: 'UNKNOWN', child: Text('Unknown')),
      DropdownMenuItem(value: 'PREFERRED', child: Text('Preferred')),
      DropdownMenuItem(value: 'OPTED_OUT', child: Text('Do not contact')),
    ],
    onChanged: _locked || _stale ? null : (value) { if (value != null) setState(() => change(value)); },
  );

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: const Text('Branch communication preferences'),
    scrollable: true,
    content: SizedBox(width: 420, child: _loading ? const Center(child: CircularProgressIndicator()) : Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Record the customer’s stated preferences for this branch. Unknown is the default. A preference is not proof of consent; the app does not send messages automatically.'),
        if (_revision != null) ...[
          _field('Phone', _phone, (value) => _phone = value),
          _field('SMS', _sms, (value) => _sms = value),
          _field('WhatsApp', _whatsapp, (value) => _whatsapp = value),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if ((_revision == null || _stale) && !_locked) TextButton(onPressed: _load, child: const Text('Reload')),
      ],
    )),
    actions: [
      TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Close')),
      if (_revision != null) FilledButton(onPressed: _saving || _stale ? null : _save,
        child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same save' : 'Save preferences')),
    ],
  ));
}
