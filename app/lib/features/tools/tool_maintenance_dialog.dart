import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/synthetic_repository.dart';

/// Records a maintenance or loss report without changing the tool's custody
/// or availability status.
class ToolMaintenanceDialog extends StatefulWidget {
  const ToolMaintenanceDialog({super.key, required this.api, required this.tool});

  final ClassicApiClient api;
  final Map<String, dynamic> tool;

  @override
  State<ToolMaintenanceDialog> createState() => _ToolMaintenanceDialogState();
}

class _ToolMaintenanceDialogState extends State<ToolMaintenanceDialog> {
  late final TextEditingController _date;
  final _note = TextEditingController();
  String _eventType = 'MAINTENANCE';
  bool _busy = false;
  bool _uncertain = false;
  String? _error;
  String? _key;
  Map<String, Object?>? _body;

  static String _today(ClassicApiClient api) {
    final now = api is SyntheticWorkshopRepository ? DateTime(2026, 12, 12) : DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() { super.initState(); _date = TextEditingController(text: _today(widget.api)); }

  bool get _locked => _busy || _uncertain;

  @override
  void dispose() {
    _date.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_body == null) {
      final date = _date.text.trim();
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
        setState(() => _error = 'Enter the date as YYYY-MM-DD.');
        return;
      }
      if (_note.text.trim().isEmpty) {
        setState(() => _error = 'Add a note about this record.');
        return;
      }
      _body = {'eventType': _eventType, 'eventDate': date, 'note': _note.text.trim()};
      _key = newOperationKey();
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.api.writeStaff('tools/${widget.tool['id']}/condition-events',
          idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _uncertain = _isUncertain(error);
        _error = _errorText(error);
        if (!_uncertain) { _key = null; _body = null; }
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: Text('${widget.tool['name'] ?? 'Tool'} record'),
    content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'MAINTENANCE', label: Text('Maintenance'), icon: Icon(Icons.build_outlined)),
            ButtonSegment(value: 'LOSS', label: Text('Loss'), icon: Icon(Icons.search_off_outlined)),
          ],
          selected: {_eventType},
          onSelectionChanged: _locked ? null : (value) => setState(() => _eventType = value.first),
        ),
        const SizedBox(height: 10),
        TextField(controller: _date, enabled: !_locked, decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)')),
        TextField(controller: _note, enabled: !_locked, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Notes', hintText: 'Describe the maintenance or reported loss')),
        const SizedBox(height: 8),
        const Text('This report is added to the tool history. It does not determine whether the tool is currently available.',
          style: TextStyle(color: Colors.black54, fontSize: 12)),
        if (_error != null) Text(_error!, style: const TextStyle(color: ClassicColors.danger)),
        if (_uncertain) const Text('The save result is unknown. Retry the same request to confirm safely.',
          style: TextStyle(color: Colors.black54)),
      ],
    ))),
    actions: [
      TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same request' : 'Save record')),
    ],
  ));
}

bool _isUncertain(Object error) => error is! ApiException || error.statusCode == 0 ||
    (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
String _errorText(Object error) => error is ApiException ? error.message : 'Could not save. Check the connection and retry.';
