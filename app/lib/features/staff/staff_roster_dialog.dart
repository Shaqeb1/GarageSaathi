import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/synthetic_repository.dart';
import '../../widgets/status_badge.dart';

String _rosterDay(DateTime date) => '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String _shiftTime(Map<String, dynamic> row) => '${row['startsAt']}–${row['endsAt']}${(row['endsNextDay'] as num?)?.toInt() == 1 ? ' (+1 day)' : ''}';

class StaffRosterDialog extends StatefulWidget {
  const StaffRosterDialog({super.key, required this.client, required this.shopId, required this.branches});
  final ClassicApiClient client;
  final String shopId;
  final List<BranchSummary> branches;
  @override
  State<StaffRosterDialog> createState() => _StaffRosterDialogState();
}

class _StaffRosterDialogState extends State<StaffRosterDialog> {
  late String _shop;
  late DateTime _date;
  late Future<Map<String, dynamic>> _rows;

  @override
  void initState() {
    super.initState();
    _shop = widget.shopId;
    _date = widget.client is SyntheticWorkshopRepository ? DateTime(2026, 12, 12) : DateTime.now();
    _load();
  }
  void _load() => _rows = widget.client.readStaff('staff/roster', query: {'shop_id': _shop, 'date': _rosterDay(_date)});
  void _refresh() => setState(_load);

  Future<void> _edit([Map<String, dynamic>? row, bool cancel = false]) async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _RosterEditDialog(client: widget.client, shop: _shop, date: _date, row: row, cancel: cancel));
    if (mounted && changed == true) _refresh();
  }

  void _history(Map<String, dynamic> row) {
    final future = widget.client.readStaff('staff/roster/${row['id']}/history');
    showDialog<void>(context: context, builder: (_) => AlertDialog(
      title: const Text('Shift history'), scrollable: true,
      content: SizedBox(width: 420, child: FutureBuilder<Map<String, dynamic>>(
        future: future, builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('History could not be loaded. Close and reopen to retry.');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final rows = (snapshot.data!['history'] as List<dynamic>).cast<Map<String, dynamic>>();
          return Column(mainAxisSize: MainAxisSize.min, children: rows.map((event) {
            final status = rosterStatusDisplay('${event['status']}', AppLocalizations.of(context));
            return ListTile(
              title: Text('${event['shiftDate']} · ${_shiftTime(event)}'),
              subtitle: Text('Revision ${event['revision']} · ${event['recordedBy']} · ${event['recordedAt']}\n${event['note']}'),
              trailing: StatusBadge(label: status.label, tone: status.tone),
            );
          }).toList());
        },
      )), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.staff);
    return AlertDialog(
    title: Text('Planned shifts', style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
    content: SizedBox(width: 500, height: 500, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(color: areaStyle.tint, child: ListTile(
        leading: Icon(Icons.info_outline, color: areaStyle.accent),
        title: Text('Planning only', style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
        subtitle: const Text('Planned shifts do not record attendance, approve leave or change payroll.'),
      )),
      if (widget.shopId == 'all') DropdownButtonFormField<String>(
        initialValue: _shop,
        decoration: const InputDecoration(labelText: 'Branch'),
        items: [const DropdownMenuItem(value: 'all', child: Text('All branches')),
          ...widget.branches.map((branch) => DropdownMenuItem(value: branch.id, child: Text(branch.name)))],
        onChanged: (value) { if (value != null) setState(() { _shop = value; _load(); }); },
      ),
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)), onPressed: () async {
          final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (picked != null && mounted) setState(() { _date = picked; _load(); });
        }, icon: const Icon(Icons.calendar_today), label: Text(_rosterDay(_date))),
        FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: areaStyle.accent, foregroundColor: Colors.white), onPressed: _shop == 'all' ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Plan shift')),
        IconButton(onPressed: _refresh, tooltip: 'Refresh shifts', icon: const Icon(Icons.refresh)),
      ]),
      if (_shop == 'all') const Text('Select a branch to plan or change shifts.'),
      Expanded(child: FutureBuilder<Map<String, dynamic>>(future: _rows, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) {
          return Card(color: ClassicColors.dangerPale, child: ListTile(
          leading: const Icon(Icons.error_outline, color: ClassicColors.danger),
          title: const Text('Could not load planned shifts', style: TextStyle(color: ClassicColors.danger, fontWeight: FontWeight.w700)),
          subtitle: const Text('Check branch access or connection, then retry.'),
          trailing: TextButton(onPressed: _refresh, child: const Text('Retry')),
        ));
        }
        final rows = (snapshot.data!['assignments'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (rows.isEmpty) {
          return Card(color: areaStyle.tint, child: ListTile(
          leading: Icon(Icons.event_busy_outlined, color: areaStyle.accent),
          title: const Text('No shifts planned for this date'),
          subtitle: const Text('Choose a branch and select Plan shift to add a schedule.'),
        ));
        }
        return ListView(children: [
          const Text('At most 200 assignments are shown.'),
          ...rows.map((row) => Card(margin: const EdgeInsets.only(bottom: 12), child: ListTile(
            title: Text('${row['employeeName']} · ${_shiftTime(row)}'),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${row['shopId']} · recorded by ${row['recordedBy']}\n${row['note']}'),
              const SizedBox(height: 8),
              StatusBadge(
                label: rosterStatusDisplay('${row['status']}', AppLocalizations.of(context)).label,
                tone: rosterStatusDisplay('${row['status']}', AppLocalizations.of(context)).tone,
              ),
            ]),
            trailing: PopupMenuButton<String>(tooltip: 'Shift actions', onSelected: (action) {
                if (action == 'history') _history(row);
                if (action == 'correct') _edit(row);
                if (action == 'cancel') _edit(row, true);
              }, itemBuilder: (_) => [
                const PopupMenuItem(value: 'history', child: Text('History')),
                if (_shop != 'all' && row['status'] == 'PLANNED') const PopupMenuItem(value: 'correct', child: Text('Correct')),
                if (_shop != 'all' && row['status'] == 'PLANNED') const PopupMenuItem(value: 'cancel', child: Text('Cancel shift')),
              ]),
          ))),
        ]);
      })),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
  }
}

class _RosterEditDialog extends StatefulWidget {
  const _RosterEditDialog({required this.client, required this.shop, required this.date, this.row, required this.cancel});
  final ClassicApiClient client;
  final String shop;
  final DateTime date;
  final Map<String, dynamic>? row;
  final bool cancel;
  @override State<_RosterEditDialog> createState() => _RosterEditDialogState();
}

class _RosterEditDialogState extends State<_RosterEditDialog> {
  late DateTime _date;
  late final TextEditingController _start, _end, _note;
  Future<Map<String, dynamic>>? _employees;
  String? _employee, _key, _error;
  Map<String, Object?>? _pending;
  bool _busy = false, _uncertain = false;
  bool get _locked => _busy || _uncertain;
  @override void initState() {
    super.initState();
    _date = DateTime.tryParse(widget.row?['shiftDate'] as String? ?? '') ?? widget.date;
    _start = TextEditingController(text: widget.row?['startsAt'] as String? ?? '09:00');
    _end = TextEditingController(text: widget.row?['endsAt'] as String? ?? '18:00');
    _note = TextEditingController(text: widget.row?['note'] as String? ?? '');
    _employee = widget.row?['employeeId'] as String?;
    if (widget.row == null) _employees = widget.client.readStaff('employees', query: {'shop_id': widget.shop});
  }
  @override void dispose() { _start.dispose(); _end.dispose(); _note.dispose(); super.dispose(); }

  Future<void> _save() async {
    final start = _start.text.trim(), end = _end.text.trim();
    final validTime = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (_employee == null || !validTime.hasMatch(start) || !validTime.hasMatch(end) || end == start) {
      setState(() => _error = 'Choose an employee and enter different times in HH:MM format. Use an earlier end time for an overnight shift.'); return;
    }
    _pending ??= {
      if (widget.row == null) 'shopId': widget.shop,
      if (widget.row == null) 'employeeId': _employee,
      if (widget.row != null) 'expectedRevision': (widget.row!['revision'] as num).toInt(),
      if (widget.row != null) 'status': widget.cancel ? 'CANCELLED' : 'PLANNED',
      'shiftDate': _rosterDay(_date), 'startsAt': start, 'endsAt': end, 'note': _note.text.trim(),
    };
    _key ??= newOperationKey();
    setState(() { _busy = true; _error = null; });
    try {
      final path = widget.row == null ? 'staff/roster' : 'staff/roster/${widget.row!['id']}/revise';
      await widget.client.writeStaff(path, body: _pending!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.statusCode == 409 && error.code == 'CONFLICT') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The shift or employee changed. The roster has been refreshed.')));
        Navigator.pop(context, true); return;
      }
      setState(() {
        _uncertain = error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
        _error = _uncertain ? 'Result unconfirmed. Retry the same request.' : (error as ApiException).message;
        if (!_uncertain) { _pending = null; _key = null; }
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: Text(widget.cancel ? 'Cancel planned shift?' : widget.row == null ? 'Plan shift' : 'Correct planned shift'),
    scrollable: true, content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (widget.row == null) FutureBuilder<Map<String, dynamic>>(future: _employees, builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Could not load staff. Close and retry.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final employees = (snapshot.data!['employees'] as List<dynamic>).cast<Map<String, dynamic>>().where((e) => (e['active'] as num).toInt() == 1).toList();
        return DropdownButtonFormField<String>(initialValue: _employee, isExpanded: true, decoration: const InputDecoration(labelText: 'Employee'),
          items: employees.map((e) => DropdownMenuItem(value: e['id'] as String, child: Text('${e['name']} · ${e['roleTitle']}'))).toList(),
          onChanged: _locked ? null : (value) => setState(() => _employee = value));
      }) else Text(widget.row!['employeeName'] as String),
      ListTile(contentPadding: EdgeInsets.zero, title: Text('Date: ${_rosterDay(_date)}'), trailing: const Icon(Icons.calendar_today),
        onTap: _locked || widget.cancel ? null : () async {
          final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(2100));
          if (picked != null && mounted) setState(() => _date = picked);
        }),
      TextField(controller: _start, enabled: !_locked && !widget.cancel, decoration: const InputDecoration(labelText: 'Start (HH:MM)')),
      TextField(controller: _end, enabled: !_locked && !widget.cancel,
        decoration: const InputDecoration(labelText: 'End (HH:MM)', helperText: 'Use an earlier time to end the shift the next day.')),
      TextField(controller: _note, enabled: !_locked, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Note (optional)')),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      const Card(color: ClassicColors.staffTint, child: ListTile(
        leading: Icon(Icons.info_outline, color: ClassicColors.staffAccent),
        title: Text('No attendance or payroll effect', style: TextStyle(color: ClassicColors.staffAccent, fontWeight: FontWeight.w700)),
        subtitle: Text('Past plans remain correctable. Future plans for departed staff can only be cancelled.'),
      )),
    ])),
    actions: [TextButton(onPressed: _locked ? null : () => Navigator.pop(context), child: const Text('Back')),
      FilledButton(style: FilledButton.styleFrom(backgroundColor: ClassicColors.staffAccent, foregroundColor: Colors.white), onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same request' : widget.cancel ? 'Cancel shift' : 'Save shift'))],
  ));
}
