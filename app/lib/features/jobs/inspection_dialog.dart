import 'package:material_ui/material_ui.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';

class InspectionDialog extends StatefulWidget {
  const InspectionDialog({super.key, required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;
  @override
  State<InspectionDialog> createState() => _InspectionDialogState();
}

class _InspectionDialogState extends State<InspectionDialog> {
  static const _templates = <String, Map<String, List<String>>>{
    'Check-in': {
      'Exterior condition': [
        'Front body condition',
        'Rear body condition',
        'Left body condition',
        'Right body condition',
        'Glass and mirrors',
      ],
      'Intake checks': [
        'Dashboard warning lights',
        'Fuel level indication',
        'Odometer display',
        'Keys and belongings',
      ],
    },
    'Service': {
      'Engine and fluids': [
        'Engine oil',
        'Oil filter',
        'Air filter',
        'Coolant',
        'Coolant hoses',
        'Belts',
        'Transmission fluid',
        'Fluid leaks',
      ],
      'Brakes and wheels': [
        'Brake pads',
        'Brake discs or drums',
        'Brake fluid',
        'Parking brake',
        'Tire condition',
        'Tire pressure',
        'Spare wheel',
        'Wheel alignment',
      ],
      'Electrical and visibility': [
        'Battery',
        'Charging system',
        'Headlights',
        'Brake lights',
        'Wipers',
        'Washer fluid',
        'Horn',
      ],
      'Ride and cabin': [
        'Suspension',
        'Steering',
        'Exhaust',
        'Air conditioning',
        'Cabin filter',
        'Seat belts',
      ],
    },
    'Pre-delivery': {
      'Completion checks': [
        'Work area clean',
        'Tools and loose parts cleared',
        'Fluid caps and covers secured',
        'Warning lights checked',
        'Road test or stationary check',
      ],
      'Handover checks': [
        'Customer belongings accounted for',
        'Keys accounted for',
        'Old parts handback confirmed',
      ],
    },
  };
  late String _template = widget.job.stage == 'CHECKED_IN' ? 'Check-in' : 'Service';
  final Map<String, String> _results = {};
  final Map<String, TextEditingController> _itemNotes = {};
  final _note = TextEditingController();
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;

  @override
  void dispose() {
    _note.dispose();
    for (final controller in _itemNotes.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_results.isEmpty) {
      setState(() => _error = 'Select a result for at least one item.');
      return;
    }
    if (_results.length > 60) {
      setState(() =>
          _error = 'An inspection can contain at most 60 items. Save fewer items in this entry.');
      return;
    }
    if (_note.text.trim().length > 500 ||
        _results.keys.any(
          (name) => (_itemNotes[name]?.text.trim().length ?? 0) > 300,
        )) {
      setState(() => _error = 'An inspection note is too long. Shorten it and try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.saveWorkshopRecord(
        jobId: widget.job.id,
        path: 'inspections',
        idempotencyKey: _key,
        body: {
          'items': _results.entries
              .map((entry) => {
                    'name': entry.key,
                    'result': entry.value,
                    'note': _itemNotes[entry.key]?.text.trim() ?? '',
                  })
              .toList(),
          'note': _note.text.trim()
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.isNetworkError || error.statusCode < 400 || error.statusCode >= 500;
        _error =
            _uncertain ? 'Could not confirm the inspection. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'Could not confirm the inspection. Retry the same entry.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    final groups = _templates[_template]!;
    final totalItems = _templates.values
        .expand((groups) => groups.values)
        .fold<int>(0, (count, items) => count + items.length);
    final attentionCount = _results.values.where((value) => value == 'ATTENTION').length;
    final urgentCount = _results.values.where((value) => value == 'URGENT').length;
    return PopScope(
      canPop: enabled,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: const Text('Vehicle inspection'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${widget.job.registrationDisplay} · ${widget.job.complaintSummary}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _template,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Inspection checklist'),
              items: _templates.keys
                  .map((template) => DropdownMenuItem(
                        value: template,
                        child: Text(template),
                      ))
                  .toList(),
              onChanged: enabled
                  ? (value) {
                      if (value != null) setState(() => _template = value);
                    }
                  : null,
            ),
            const SizedBox(height: 8),
            const Text('Record only what you checked. You can switch lists without losing entries.',
                style: TextStyle(color: ClassicColors.muted, fontSize: 13)),
            const SizedBox(height: 12),
            Semantics(
                liveRegion: true,
                label: '${_results.length} of $totalItems items recorded across checklists. '
                    '$attentionCount need attention. $urgentCount urgent.',
                child: ExcludeSemantics(
                    child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ClassicColors.cream,
                    borderRadius: BorderRadius.circular(ClassicRadii.card),
                  ),
                  child: Wrap(spacing: 16, runSpacing: 6, children: [
                    Text('${_results.length} checked',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (attentionCount > 0) Text('$attentionCount need attention'),
                    if (urgentCount > 0) Text('$urgentCount urgent'),
                  ]),
                ))),
            for (final group in groups.entries) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                key: PageStorageKey(group.key),
                initiallyExpanded: group.key == groups.keys.first,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 10),
                title: Text(group.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${group.value.where(_results.containsKey).length} of ${group.value.length} recorded'),
                children: [
                  for (final name in group.value) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(name),
                        initialValue: _results[name] ?? '',
                        isExpanded: true,
                        decoration: InputDecoration(labelText: name),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('Not checked')),
                          DropdownMenuItem(value: 'OK', child: Text('OK')),
                          DropdownMenuItem(value: 'ATTENTION', child: Text('Needs attention')),
                          DropdownMenuItem(value: 'URGENT', child: Text('Urgent')),
                          DropdownMenuItem(value: 'NOT_APPLICABLE', child: Text('Not applicable')),
                        ],
                        onChanged: enabled
                            ? (value) => setState(() {
                                  if (value == null || value.isEmpty) {
                                    _results.remove(name);
                                  } else {
                                    _results[name] = value;
                                  }
                                })
                            : null,
                      ),
                    ),
                    if (_results.containsKey(name))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextField(
                          controller: _itemNotes.putIfAbsent(name, TextEditingController.new),
                          enabled: enabled,
                          maxLength: 300,
                          decoration: InputDecoration(labelText: '$name note (optional)'),
                        ),
                      ),
                  ],
                ],
              ),
            ],
            TextField(
                controller: _note,
                enabled: enabled,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Inspection notes (optional)')),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: enabled ? () => Navigator.of(context).pop(false) : null,
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving || _results.isEmpty ? null : _save,
              child: Text(_saving
                  ? 'Saving…'
                  : _uncertain
                      ? 'Retry'
                      : 'Save inspection')),
        ],
      ),
    );
  }
}
