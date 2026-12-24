import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_state.dart';

class ShopStaffPicker extends ConsumerStatefulWidget {
  const ShopStaffPicker(
      {super.key, required this.shopId, required this.controller, required this.enabled});
  final String shopId;
  final TextEditingController controller;
  final bool enabled;

  @override
  ConsumerState<ShopStaffPicker> createState() => _ShopStaffPickerState();
}

class _ShopStaffPickerState extends ConsumerState<ShopStaffPicker> {
  late Future<List<String>> _names;
  bool _manual = false;

  @override
  void initState() {
    super.initState();
    _names = _load();
  }

  Future<List<String>> _load() async {
    final shop = widget.shopId;
    final data = await ref.read(apiClientProvider).readStaff('employees', query: {'shop_id': shop});
    // The job API stores a display name, so identical names share a menu item.
    final names = <String>{};
    for (final entry in data['employees'] as List) {
      if (entry['shopId'] != shop || (entry['active'] != 1 && entry['active'] != true)) continue;
      final name = (entry['name'] as String).trim();
      if (name.isNotEmpty) names.add(name);
    }
    return names.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
        future: _names,
        builder: (context, snapshot) {
          final names = snapshot.data ?? const <String>[];
          final saved = widget.controller.text.trim();
          final loading = snapshot.connectionState == ConnectionState.waiting;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_manual) ...[
              TextFormField(
                  controller: widget.controller,
                  enabled: widget.enabled,
                  maxLength: 60,
                  validator: (value) =>
                      (value?.trim().length ?? 0) > 60 ? 'Use a name up to 60 characters.' : null,
                  decoration: const InputDecoration(labelText: 'Staff name')),
              TextButton(
                  onPressed: widget.enabled ? () => setState(() => _manual = false) : null,
                  child: const Text('Choose from staff list instead')),
            ] else
              DropdownButtonFormField<String>(
                  key: ValueKey(widget.shopId),
                  initialValue: saved,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: const InputDecoration(labelText: 'Assigned staff'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Choose later')),
                    if (saved.isNotEmpty && !names.contains(saved))
                      DropdownMenuItem(value: saved, child: Text('$saved (saved)')),
                    for (final name in names) DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  validator: (value) => (value?.length ?? 0) > 60
                      ? 'Tap Enter name instead and use a shorter name.'
                      : null,
                  onChanged: widget.enabled && !loading
                      ? (value) => widget.controller.text = value ?? ''
                      : null),
            if (loading) const LinearProgressIndicator(),
            if (!loading && names.isEmpty)
              Text(snapshot.hasError
                  ? 'Could not load staff. You can still enter a name.'
                  : 'No active staff in this shop yet.'),
            if (!_manual)
              Wrap(alignment: WrapAlignment.spaceBetween, children: [
                TextButton(
                    onPressed: widget.enabled ? () => setState(() => _manual = true) : null,
                    child: const Text('Enter name instead')),
                if (snapshot.hasError)
                  TextButton(
                      onPressed: widget.enabled ? () => setState(() => _names = _load()) : null,
                      child: const Text('Try again')),
              ])
          ]);
        });
  }
}
