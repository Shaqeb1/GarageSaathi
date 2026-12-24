import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/classic_page_header.dart';

class VehicleRemindersScreen extends ConsumerStatefulWidget {
  const VehicleRemindersScreen({super.key});
  @override
  ConsumerState<VehicleRemindersScreen> createState() => _VehicleRemindersScreenState();
}

class _VehicleRemindersScreenState extends ConsumerState<VehicleRemindersScreen> {
  int _revision = 0;
  String? _loadKey;
  ClassicApiClient? _loadedApi;
  Future<List<Map<String, dynamic>>>? _loadedRows;
  bool _refreshingDate = false;
  String? _dateError;
  void _refresh() => setState(() => _revision++);

  Future<void> _refreshBusinessDate() async {
    if (_refreshingDate) return;
    setState(() { _refreshingDate = true; _dateError = null; });
    try {
      ref.invalidate(bootstrapProvider);
      await ref.read(bootstrapProvider.future);
    } catch (_) {
      if (mounted) setState(() => _dateError = 'Could not refresh the business date. Check the connection and try again.');
    } finally {
      if (mounted) setState(() => _refreshingDate = false);
    }
  }
  Future<List<Map<String, dynamic>>> _load(ClassicApiClient api, String shop) async {
    final data = await api.readStaff('vehicle-reminders', query: {if (shop != 'all') 'shop_id': shop});
    return (data['reminders'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final api = ref.watch(apiClientProvider);
    final businessToday = ref.watch(appConfigProvider).useSyntheticData
        ? DateTime(2026, 12, 12)
        : DateTime.now();
    final businessDate = ref.watch(bootstrapProvider).value?.businessDate;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.customers);
    final loadKey = '$shop-$_revision';
    if (_loadKey != loadKey || _loadedApi != api) {
      _loadKey = loadKey;
      _loadedApi = api;
      _loadedRows = _load(api, shop);
    }
    return ListView(padding: ClassicSpacing.page(context), children: [
      ClassicPageHeader(
        eyebrow: 'CUSTOMER CARE',
        title: 'Vehicle due dates',
        subtitle: 'Record service, insurance, PUC, and warranty dates from customer records.',
        area: ClassicArea.customers,
        bottomSpacing: 14,
        action: IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ),
      Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: shop == 'all' ? null : () async {
        final saved = await showDialog<bool>(context: context, barrierDismissible: false,
          builder: (_) => _VehicleReminderCreateDialog(api: api, shop: shop, initialDate: businessToday));
        if (saved == true && mounted) _refresh();
      }, style: FilledButton.styleFrom(backgroundColor: areaStyle.accent, foregroundColor: Colors.white), icon: const Icon(Icons.add), label: const Text('Add due date'))),
      if (shop == 'all') ClassicSectionCard(
        area: ClassicArea.customers,
        tinted: true,
        margin: const EdgeInsets.only(top: 8),
        padding: EdgeInsets.zero,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.info_outline, color: areaStyle.accent),
          title: const Text('Select one branch to add a due date.'),
        ),
      ),
      ClassicSectionCard(
        area: ClassicArea.customers,
        tinted: true,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(businessDate == null
            ? 'Business date not loaded. Refresh to calculate due status.'
            : 'Status uses last-loaded business date $businessDate. Refresh when the business day changes.',
          style: const TextStyle(color: ClassicColors.muted)),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: areaStyle.accent,
            side: BorderSide(color: areaStyle.accent),
          ),
          onPressed: _refreshingDate ? null : _refreshBusinessDate,
          icon: _refreshingDate ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
          label: Text(_refreshingDate ? 'Refreshing date…' : 'Refresh date'),
        ),
        ]),
      ),
      if (_dateError != null) Semantics(liveRegion: true, child: Padding(
        padding: const EdgeInsets.only(top: 8), child: Text(_dateError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      )),
      const SizedBox(height: 12),
      FutureBuilder<List<Map<String, dynamic>>>(key: ValueKey((loadKey, api)), future: _loadedRows, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Semantics(
          label: 'Loading vehicle reminders', liveRegion: true,
          child: const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())));
        }
        if (snapshot.hasError) {
          return ClassicStateCard.loadFailure(
            error: snapshot.error!,
            title: 'Could not load vehicle reminders',
            onRetry: _refresh,
          );
        }
        if (!snapshot.hasData) return const ClassicStateCard(icon: Icons.cloud_off_outlined, title: 'Could not load vehicle reminders', message: 'Refresh the list to try again.');
        final rows = snapshot.data!;
        if (rows.isEmpty) return const ClassicStateCard(icon: Icons.event_available_outlined, title: 'No vehicle due dates', message: 'Add an explicit date from a vehicle in this branch. The app will not estimate mileage or service dates.');
        return Column(children: rows.map((row) => _ReminderCard(row: row, api: api, businessDate: businessDate, writable: shop != 'all', onChanged: _refresh)).toList());
      }),
      ClassicSectionCard(
        area: ClassicArea.customers,
        tinted: true,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Icon(Icons.info_outline, color: areaStyle.accent),
          const SizedBox(width: 8),
          const Expanded(child: Text('Dates and completion are entered manually. This screen does not send messages, verify coverage, or estimate mileage.')),
        ]),
      ),
    ]);
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.row, required this.api, required this.businessDate, required this.writable, required this.onChanged});
  final Map<String, dynamic> row; final ClassicApiClient api; final String? businessDate; final bool writable; final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final done = row['status'] == 'DONE';
    final due = DateTime.tryParse(row['dueDate'] as String? ?? '');
    final today = DateTime.tryParse(businessDate ?? '');
    final days = due == null || today == null ? null : DateTime.utc(due.year, due.month, due.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final dateStatus = done ? 'Completed' : due == null ? 'Due date unavailable' : days == null ? 'Status unavailable until the business date is loaded' : days < 0 ? 'Overdue by ${-days} days' : days == 0 ? 'Due today' : days <= 30 ? 'Due in $days days' : 'Upcoming';
    return Card(margin: const EdgeInsets.only(bottom: 9), child: ListTile(
      leading: Icon(done ? Icons.check_circle_outline : Icons.event_note_outlined, color: done ? ClassicColors.muted : ClassicColors.ink),
      title: Text('${_kindLabel(row['kind'])} · ${row['dueDate'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${row['registration'] ?? 'Vehicle'} · ${row['customerName'] ?? 'Customer'}${row['makeModel'] == null ? '' : ' · ${row['makeModel']}'}\n$dateStatus${row['note'] == null || row['note'] == '' ? '' : '\n${row['note']}'}${done ? '\nMarked complete${row['completionNote'] == null ? '' : ': ${row['completionNote']}'}' : ''}'),
      isThreeLine: true,
      trailing: done ? const Text('Done') : writable ? TextButton(onPressed: () async {
        final saved = await showDialog<bool>(context: context, barrierDismissible: false,
          builder: (_) => _VehicleReminderCompleteDialog(api: api, row: row));
        if (saved == true) onChanged();
      }, child: const Text('Complete')) : null,
    ));
  }
}

class _VehicleReminderCreateDialog extends StatefulWidget {
  const _VehicleReminderCreateDialog({required this.api, required this.shop, required this.initialDate});
  final ClassicApiClient api; final String shop;
  final DateTime initialDate;
  @override
  State<_VehicleReminderCreateDialog> createState() => _VehicleReminderCreateDialogState();
}
class _VehicleReminderCreateDialogState extends State<_VehicleReminderCreateDialog> {
  late Future<List<Map<String, dynamic>>> _vehicles;
  final _note = TextEditingController();
  final _vehicleSearch = TextEditingController();
  late DateTime _due;
  String? _vehicleId, _error, _key;
  String _kind = 'SERVICE';
  Map<String, Object?>? _pending;
  bool _busy = false, _uncertain = false;
  bool get _locked => _busy || _uncertain;
  @override
  void initState() { super.initState(); _due = widget.initialDate; _loadVehicles(); }
  void _loadVehicles() { _vehicleId = null; _vehicles = widget.api.readStaff('vehicles', query: {'shopId': widget.shop, 'q': _vehicleSearch.text.trim(), 'limit': '100'}).then((data) =>
    (data['vehicles'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().map((r) => Map<String, dynamic>.from(r)).toList()); }
  @override
  void dispose() { _note.dispose(); _vehicleSearch.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_vehicleId == null) { setState(() => _error = 'Choose a vehicle from this branch directory.'); return; }
    _pending ??= {'shopId': widget.shop, 'vehicleId': _vehicleId!, 'kind': _kind,
      'dueDate': '${_due.year.toString().padLeft(4, '0')}-${_due.month.toString().padLeft(2, '0')}-${_due.day.toString().padLeft(2, '0')}', 'note': _note.text.trim()};
    _key ??= newOperationKey();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.api.writeStaff('vehicle-reminders', idempotencyKey: _key!, body: _pending!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _uncertain = _isUncertain(error); _error = _errorMessage(error);
        if (!_uncertain) { _pending = null; _key = null; } });
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: const Text('Add vehicle due date'),
    content: SizedBox(width: 460, height: 430, child: Column(children: [
      Row(children: [
        Expanded(child: TextField(controller: _vehicleSearch, enabled: !_locked,
          decoration: const InputDecoration(labelText: 'Search vehicles'),
          onSubmitted: (_) { if (!_locked) setState(_loadVehicles); })),
        IconButton(tooltip: 'Search vehicles', onPressed: _locked ? null : () => setState(_loadVehicles), icon: const Icon(Icons.search)),
      ]),
      Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(future: _vehicles, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        final unsupported = snapshot.error is ApiException && (snapshot.error as ApiException).isUnsupported;
        return Column(mainAxisSize: MainAxisSize.min, children: [Text(unsupported ? 'The vehicle directory is unavailable in this workspace.' : 'Could not load vehicles.'),
          if (!unsupported) TextButton(onPressed: _busy ? null : () => setState(_loadVehicles), child: const Text('Retry'))]);
      }
      if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
      final vehicles = snapshot.data!;
      if (vehicles.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('No matching vehicles. Try another registration or customer.'));
      final selected = vehicles.any((v) => v['id'] == _vehicleId) ? _vehicleId : null;
      return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: selected, isExpanded: true, decoration: const InputDecoration(labelText: 'Choose a vehicle'),
          items: vehicles.map((v) => DropdownMenuItem(value: v['id'] as String,
            child: Text('${v['registrationDisplay']} · ${v['customerName']} · ${v['makeModel']}', overflow: TextOverflow.ellipsis))).toList(),
          onChanged: _locked ? null : (value) => setState(() { _vehicleId = value; _pending = null; _key = null; })),
        DropdownButtonFormField<String>(initialValue: _kind, decoration: const InputDecoration(labelText: 'Due date type'),
          items: const [DropdownMenuItem(value: 'SERVICE', child: Text('Service')), DropdownMenuItem(value: 'INSURANCE', child: Text('Insurance')),
            DropdownMenuItem(value: 'PUC', child: Text('PUC')), DropdownMenuItem(value: 'WARRANTY', child: Text('Warranty'))],
          onChanged: _locked ? null : (value) => setState(() { _kind = value!; _pending = null; _key = null; })),
        ListTile(enabled: !_locked, contentPadding: EdgeInsets.zero, title: Text('Due date: ${_due.day}/${_due.month}/${_due.year}'), trailing: const Icon(Icons.calendar_month), onTap: _locked ? null : () async {
          final date = await showDatePicker(context: context, initialDate: _due, firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (date != null && mounted) setState(() { _due = date; _pending = null; _key = null; });
        }),
        TextField(controller: _note, enabled: !_locked, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Note (optional)')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_uncertain) const Text('The result is unknown. Retry the same date record to confirm safely.', style: TextStyle(color: ClassicColors.muted)),
      ]));
    })),
    ])),
    actions: [TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same record' : 'Save date'))],
  ));
}

class _VehicleReminderCompleteDialog extends StatefulWidget {
  const _VehicleReminderCompleteDialog({required this.api, required this.row});
  final ClassicApiClient api; final Map<String, dynamic> row;
  @override
  State<_VehicleReminderCompleteDialog> createState() => _VehicleReminderCompleteDialogState();
}
class _VehicleReminderCompleteDialogState extends State<_VehicleReminderCompleteDialog> {
  final _note = TextEditingController();
  String? _error, _key; Map<String, Object?>? _pending;
  bool _busy = false, _uncertain = false;
  bool get _locked => _busy || _uncertain;
  @override
  void dispose() { _note.dispose(); super.dispose(); }
  Future<void> _save() async {
    _pending ??= {'expectedRevision': (widget.row['revision'] as num).toInt(), 'completionNote': _note.text.trim()};
    _key ??= newOperationKey();
    setState(() { _busy = true; _error = null; });
    try {
      await widget.api.writeStaff('vehicle-reminders/${widget.row['id']}/complete', idempotencyKey: _key!, body: _pending!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _uncertain = _isUncertain(error); _error = _errorMessage(error);
        if (!_uncertain) { _pending = null; _key = null; } });
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: const Text('Mark due date complete'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${widget.row['registration']} · ${_kindLabel(widget.row['kind'])} · due ${widget.row['dueDate']}'),
      TextField(controller: _note, enabled: !_locked, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Completion note (optional)')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (_uncertain) const Text('The result is unknown. Retry the same completion safely.', style: TextStyle(color: ClassicColors.muted)),
    ]),
    actions: [TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same completion' : 'Mark complete'))],
  ));
}


String _kindLabel(Object? kind) => switch (kind) { 'SERVICE' => 'Service', 'INSURANCE' => 'Insurance', 'PUC' => 'PUC', 'WARRANTY' => 'Warranty', _ => 'Vehicle reminder' };
bool _isUncertain(Object error) => error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
String _errorMessage(Object error) => error is ApiException ? error.message : 'Could not save. Check the connection and retry.';
