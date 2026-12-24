import 'package:material_ui/material_ui.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/shop_staff_picker.dart';

class WashAssignmentDialog extends StatefulWidget {
  const WashAssignmentDialog({super.key, required this.wash, required this.client});
  final WashOrder wash;
  final ClassicApiClient client;

  @override
  State<WashAssignmentDialog> createState() => _WashAssignmentDialogState();
}

class _WashAssignmentDialogState extends State<WashAssignmentDialog> {
  late final TextEditingController _name;
  String _key = newOperationKey();
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
        text: widget.wash.assignedWasher == 'Unassigned' ? '' : widget.wash.assignedWasher);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _name.text.trim().length > 60) {
      setState(() => _error = 'Choose a staff name up to 60 characters.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.assignWasher(
        washId: widget.wash.id,
        assignedWasher: _name.text.trim(),
        expectedWasher: widget.wash.assignedWasher,
        idempotencyKey: _key,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error =
            _uncertain ? 'Could not confirm the assignment. Retry the same update.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    return PopScope(
      canPop: enabled,
      child: AlertDialog(
        title: const Text('Assign wash staff'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ShopStaffPicker(shopId: widget.wash.shopId, controller: _name, enabled: enabled),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: enabled ? () => Navigator.of(context).pop(false) : null,
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving
                  ? 'Saving…'
                  : _uncertain
                      ? 'Retry'
                      : 'Save')),
        ],
      ),
    );
  }
}
