import '../../widgets/garage_summary.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/status_badge.dart';

import 'staff_roster_dialog.dart';

/// Branch-scoped leave roster; leave records are independent of payroll.
class StaffLeaveScreen extends StatefulWidget {
  const StaffLeaveScreen(
      {super.key,
      required this.client,
      required this.branches,
      required this.shopId,
      required this.today,
      required this.onAttendance,
      required this.isOwner});
  final ClassicApiClient client;
  final List<BranchSummary> branches;
  final String shopId;
  final bool isOwner;
  final String today;
  final void Function(String date, String name, String id) onAttendance;
  @override
  State<StaffLeaveScreen> createState() => _StaffLeaveScreenState();
}

class _StaffLeaveScreenState extends State<StaffLeaveScreen> {
  String _filter = 'All';
  late Future<Map<String, dynamic>> _requests;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant StaffLeaveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId || oldWidget.client != widget.client) _refresh();
  }

  void _refresh() => _requests = widget.client
      .readStaff('leave-requests', query: {if (widget.shopId != 'all') 'shop_id': widget.shopId});

  Future<void> _newRequest() async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _LeaveRequestDialog(
            today: widget.today,
            client: widget.client,
            branches: widget.branches,
            shopId: widget.shopId));
    if (saved == true && mounted) {
      setState(() {
        _filter = 'All';
        _refresh();
      });
    }
  }

  Future<void> _decide(Map<String, dynamic> request, String action) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _LeaveDecisionDialog(client: widget.client, request: request, action: action));
    if (saved == true && mounted) {
      setState(() {
        _filter = 'All';
        _refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.staff);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 6, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
          onPressed: _newRequest,
          icon: const Icon(Icons.add),
          label: const Text('Add leave'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)),
          onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => StaffRosterDialog(
                    client: widget.client,
                    shopId: widget.shopId,
                    branches: widget.branches,
                  )),
          icon: const Icon(Icons.calendar_month),
          label: const Text('Planned shifts'),
        )
      ]),
      const SizedBox(height: 8),
      const Text(
          'Approval does not change attendance or pay. Mark leave for each day in Attendance.',
          style: TextStyle(color: ClassicColors.muted)),
      const SizedBox(height: 12),
      FutureBuilder<Map<String, dynamic>>(
        key: ValueKey((widget.shopId, widget.client)),
        future: _requests,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Semantics(
                liveRegion: true,
                label: 'Loading leave requests',
                child: const LinearProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final denied = error is ApiException && error.statusCode == 403;
            final preview = error is ApiException &&
                (error.statusCode == 501 || error.code == 'NOT_IMPLEMENTED');
            return Semantics(
                liveRegion: true,
                child: Card(
                  color: denied
                      ? ClassicColors.steelPale
                      : preview
                          ? ClassicColors.utilityTint
                          : ClassicColors.dangerPale,
                  child: ListTile(
                    leading: Icon(
                        denied
                            ? Icons.lock_outline
                            : preview
                                ? Icons.science_outlined
                                : Icons.error_outline,
                        color: denied
                            ? ClassicColors.steel
                            : preview
                                ? ClassicColors.utilityAccent
                                : ClassicColors.danger),
                    title: Text(
                        denied
                            ? 'Branch access required'
                            : preview
                                ? 'Leave records unavailable in this preview'
                                : 'Could not load leave requests',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: denied
                                ? ClassicColors.steel
                                : preview
                                    ? ClassicColors.utilityAccent
                                    : ClassicColors.danger)),
                    subtitle: Text(preview
                        ? 'Connect the leave service to review saved requests.'
                        : denied
                            ? 'Ask an owner to check your branch access.'
                            : 'Check the connection, then retry.'),
                    trailing: denied || preview
                        ? null
                        : TextButton(
                            onPressed: () => setState(_refresh), child: const Text('Retry')),
                  ),
                ));
          }
          final rows =
              (snapshot.data!['leaveRequests'] as List<dynamic>).cast<Map<String, dynamic>>();
          if (rows.isEmpty) {
            return Card(
                color: areaStyle.tint,
                child: ListTile(
                  leading: Icon(Icons.event_available_outlined, color: areaStyle.accent),
                  title: const Text('No leave requests yet'),
                  subtitle: const Text('New staff requests and owner decisions will appear here.'),
                ));
          }

          const keys = ['REQUESTED', 'APPROVED', 'REJECTED'];
          int count(String key) => rows.where((e) => e['status'] == key).length;
          final filters = <String, String>{
            'All': 'All ${rows.length}',
            for (final entry in const {
              'REQUESTED': 'Pending',
              'APPROVED': 'Approved',
              'REJECTED': 'Rejected'
            }.entries)
              if (count(entry.key) > 0) entry.key: '${entry.value} ${count(entry.key)}'
          };
          final filter = filters.containsKey(_filter) ? _filter : 'All';
          final visible = rows.where((row) => filter == 'All' || row['status'] == filter).toList()
            ..sort(
                (a, b) => keys.indexOf('${a['status']}').compareTo(keys.indexOf('${b['status']}')));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GarageTabs(
                labels: filters.values.toList(),
                index: filters.keys.toList().indexOf(filter),
                color: areaStyle.accent,
                onSelect: (v) => setState(() => _filter = filters.keys.elementAt(v))),
            if (visible.isEmpty) const Text('No requests in this group.'),
            ...visible.map((row) {
              final status = row['status'] as String;
              final statusDisplay = leaveRequestStatusDisplay(status, AppLocalizations.of(context));

              final start = row['startDate'] as String;
              final end = row['endDate'] as String;
              final days = DateTime.parse('${end}T00:00:00Z')
                      .difference(DateTime.parse('${start}T00:00:00Z'))
                      .inDays +
                  1;
              return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            runSpacing: 6,
                            spacing: 8,
                            children: [
                              Text('${row['employeeName']}',
                                  style:
                                      const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                              StatusBadge(label: statusDisplay.label, tone: statusDisplay.tone),
                            ]),
                        Text(
                            "${row['shopId'].toString().replaceFirst('shop_', 'Shop ')} · $days ${days == 1 ? 'day' : 'days'}"),
                        const SizedBox(height: 8),
                        Text(
                            start == end
                                ? garageDate(start)
                                : '${garageDate(start)} – ${garageDate(end)}',
                            style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
                        Text('${row['reason']}'),
                        Text('Added by ${row['createdByName']}',
                            style: const TextStyle(color: ClassicColors.muted)),
                        if ((row['decisionNote'] ?? '') != '')
                          Text('Decision · ${row['decisionNote']}'),
                        if (status == 'APPROVED')
                          Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                  onPressed: () => widget.onAttendance(
                                      widget.today.compareTo(start) >= 0 &&
                                              widget.today.compareTo(end) <= 0
                                          ? widget.today
                                          : start,
                                      row['employeeName'] as String,
                                      row['employeeId'] as String),
                                  icon: const Icon(Icons.fact_check_outlined),
                                  label: const Text('Check attendance'))),
                        if (status == 'REQUESTED' && widget.isOwner)
                          Wrap(spacing: 10, children: [
                            FilledButton(
                                onPressed: () => _decide(row, 'approve'),
                                style: FilledButton.styleFrom(
                                    backgroundColor: ClassicColors.green,
                                    foregroundColor: Colors.white),
                                child: const Text('Approve')),
                            TextButton(
                                onPressed: () => _decide(row, 'reject'),
                                style: TextButton.styleFrom(foregroundColor: ClassicColors.danger),
                                child: const Text('Reject')),
                          ])
                      ])));
            })
          ]);
        },
      ),
    ]);
  }
}

class _LeaveRequestDialog extends StatefulWidget {
  final String today;
  const _LeaveRequestDialog(
      {required this.today, required this.client, required this.branches, required this.shopId});
  final ClassicApiClient client;
  final List<BranchSummary> branches;
  final String shopId;
  @override
  State<_LeaveRequestDialog> createState() => _LeaveRequestDialogState();
}

class _LeaveRequestDialogState extends State<_LeaveRequestDialog> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _reason = TextEditingController();
  String? _branchId;
  String? _employeeId;
  Future<Map<String, dynamic>>? _employees;
  String _key = newOperationKey();
  Map<String, Object?>? _pendingBody;
  String? _error;
  bool _saving = false;
  bool _uncertain = false;
  @override
  void initState() {
    super.initState();
    if (widget.shopId != 'all') {
      _branchId = widget.shopId;
      _loadEmployees();
    }
  }

  void _loadEmployees() {
    final branch = _branchId;
    if (branch != null) {
      _employees = widget.client.readStaff('employees', query: {'shop_id': branch});
    }
    _employeeId = null;
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _reason.dispose();
    super.dispose();
  }

  bool _validDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final date = DateTime.tryParse(value);
    return date != null &&
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}' ==
            value;
  }

  Future<void> _save() async {
    if (_branchId == null ||
        _employeeId == null ||
        !_validDate(_start.text.trim()) ||
        !_validDate(_end.text.trim()) ||
        _end.text.trim().compareTo(_start.text.trim()) < 0 ||
        _reason.text.trim().isEmpty) {
      setState(() => _error = 'Choose an employee, choose leave dates, and add a reason.');
      return;
    }
    if (_saving) return;
    _pendingBody ??= {
      'shopId': _branchId,
      'employeeId': _employeeId,
      'startDate': _start.text.trim(),
      'endDate': _end.text.trim(),
      'reason': _reason.text.trim(),
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('leave-requests', idempotencyKey: _key, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = _isUncertain(e);
        _error = _uncertain
            ? 'Result unconfirmed. Retry the same request.'
            : (e as ApiException).message;
        if (!_uncertain) {
          _key = newOperationKey();
          _pendingBody = null;
        }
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
          title: const Text('Record leave request'),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.shopId == 'all')
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _branchId,
                decoration: const InputDecoration(labelText: 'Branch'),
                items: widget.branches
                    .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
                    .toList(),
                onChanged: enabled
                    ? (value) => setState(() {
                          _branchId = value;
                          _loadEmployees();
                          _key = newOperationKey();
                        })
                    : null,
              ),
            if (_branchId != null && _employees != null)
              FutureBuilder<Map<String, dynamic>>(
                key: ValueKey(_branchId),
                future: _employees,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return const Text('Unable to load employees.');
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final employees = (snapshot.data!['employees'] as List<dynamic>)
                      .cast<Map<String, dynamic>>()
                      .where((item) => (item['active'] as num).toInt() == 1)
                      .toList();
                  if (employees.isEmpty) return const Text('No active employees in this branch.');
                  final selected =
                      employees.any((e) => e['id'] == _employeeId) ? _employeeId : null;
                  return DropdownButtonFormField<String>(
                    initialValue: selected,
                    isExpanded: true,
                    itemHeight: null,
                    decoration: const InputDecoration(labelText: 'Employee'),
                    items: employees
                        .map((e) => DropdownMenuItem(
                            value: e['id'] as String,
                            child: Text('${e['name']} · ${e['roleTitle']}')))
                        .toList(),
                    onChanged: enabled
                        ? (value) => setState(() {
                              _employeeId = value;
                              _key = newOperationKey();
                            })
                        : null,
                  );
                },
              ),
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (final item in const {0: 'Today', 1: 'Tomorrow'}.entries)
                OutlinedButton(
                    onPressed: !enabled
                        ? null
                        : () => setState(() {
                              final day = DateTime.parse('${widget.today}T00:00:00Z')
                                  .add(Duration(days: item.key))
                                  .toIso8601String()
                                  .substring(0, 10);
                              _start.text = day;
                              _end.text = day;
                            }),
                    child: Text(item.value)),
            ]),
            OutlinedButton.icon(
                icon: const Icon(Icons.date_range),
                label: Text(_start.text.isEmpty
                    ? 'Choose leave dates'
                    : _start.text == _end.text
                        ? garageDate(_start.text)
                        : '${garageDate(_start.text)} – ${garageDate(_end.text)}'),
                onPressed: !enabled
                    ? null
                    : () async {
                        final dates = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100, 12, 31),
                            currentDate: DateTime.parse(widget.today),
                            initialDateRange: _start.text.isEmpty
                                ? null
                                : DateTimeRange(
                                    start: DateTime.parse(_start.text),
                                    end: DateTime.parse(_end.text)));
                        if (dates != null && mounted) {
                          setState(() {
                            _start.text = dates.start.toIso8601String().substring(0, 10);
                            _end.text = dates.end.toIso8601String().substring(0, 10);
                          });
                        }
                      }),
            const SizedBox(height: 12),
            TextField(
                controller: _reason,
                enabled: enabled,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Reason')),
            if (_error != null)
              Semantics(
                  liveRegion: true,
                  child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)))),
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
                        ? 'Retry same request'
                        : 'Record request')),
          ],
        ));
  }
}

class _LeaveDecisionDialog extends StatefulWidget {
  const _LeaveDecisionDialog({required this.client, required this.request, required this.action});
  final ClassicApiClient client;
  final Map<String, dynamic> request;
  final String action;
  @override
  State<_LeaveDecisionDialog> createState() => _LeaveDecisionDialogState();
}

class _LeaveDecisionDialogState extends State<_LeaveDecisionDialog> {
  final _note = TextEditingController();
  String _key = newOperationKey();
  Map<String, Object?>? _pendingBody;
  bool _saving = false;
  bool _uncertain = false;
  String? _error;
  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    _pendingBody ??= {
      'expectedRevision': (widget.request['revision'] as num).toInt(),
      'note': _note.text.trim()
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('leave-requests/${widget.request['id']}/${widget.action}',
          idempotencyKey: _key, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.statusCode == 409 && e.code == 'CONFLICT') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('The leave request changed. The roster has been refreshed.')));
        Navigator.pop(context, true);
        return;
      }
      setState(() {
        _uncertain = _isUncertain(e);
        _error = _uncertain
            ? 'Result unconfirmed. Retry the same decision.'
            : (e as ApiException).message;
        if (!_uncertain) {
          _key = newOperationKey();
          _pendingBody = null;
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    final approving = widget.action == 'approve';
    return PopScope(
        canPop: enabled,
        child: AlertDialog(
          title: Text(approving ? 'Approve leave request?' : 'Reject leave request?'),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                '${widget.request['employeeName']} · ${garageDate(widget.request['startDate'] as String)} to ${garageDate(widget.request['endDate'] as String)}'),
            Text(widget.request['reason'] as String),
            TextField(
                controller: _note,
                enabled: enabled,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Decision note (optional)')),
            if (_error != null)
              Semantics(
                  liveRegion: true,
                  child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)))),
          ]),
          actions: [
            TextButton(
                onPressed: enabled ? () => Navigator.pop(context, false) : null,
                child: const Text('Back')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving
                    ? 'Saving…'
                    : _uncertain
                        ? 'Retry same decision'
                        : approving
                            ? 'Approve'
                            : 'Reject')),
          ],
        ));
  }
}

bool _isUncertain(Object error) =>
    error is! ApiException ||
    (error.code != 'NOT_IMPLEMENTED' && (error.statusCode < 400 || error.statusCode >= 500));
