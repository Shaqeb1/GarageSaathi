import 'package:material_ui/material_ui.dart';
import '../../core/l10n/app_localizations.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/status_badge.dart';

class JobTasksPanel extends StatefulWidget {
  const JobTasksPanel({super.key, required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;
  @override
  State<JobTasksPanel> createState() => _JobTasksPanelState();
}

class _JobTasksPanelState extends State<JobTasksPanel> {
  late Future<Map<String, dynamic>> _tasks;
  final Map<String, String> _keys = {};
  final Set<String> _saving = {};
  @override
  void initState() { super.initState(); _refresh(); }
  void _refresh() { _tasks = widget.client.readStaff('jobs/${widget.job.id}/tasks'); }

  Future<void> _complete(String id) async {
    setState(() => _saving.add(id));
    try {
      await widget.client.writeStaff('tasks/$id/complete', body: {}, idempotencyKey: _keys.putIfAbsent(id, newOperationKey));
      _keys.remove(id);
      if (mounted) setState(_refresh);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.statusCode >= 400 && error.statusCode < 500) _keys.remove(id);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      if (error.statusCode == 409) setState(_refresh);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not confirm task completion. Refresh to check its status.')));
      setState(_refresh);
    } finally { if (mounted) setState(() => _saving.remove(id)); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      const Expanded(child: Text('Assigned tasks', style: TextStyle(fontWeight: FontWeight.w700))),
      TextButton.icon(
        onPressed: widget.job.stage == 'DELIVERED_AND_CLOSED' ? null : () async {
          final saved = await showDialog<bool>(context: context, barrierDismissible: false,
          builder: (_) => AssignTaskDialog(client: widget.client, jobId: widget.job.id, shopId: widget.job.shopId));
          if (saved == true && mounted) setState(_refresh);
        },
        icon: const Icon(Icons.add), label: const Text('Assign'),
      ),
    ]),
    FutureBuilder<Map<String, dynamic>>(
      future: _tasks,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Unable to load assigned tasks.'),
          TextButton.icon(onPressed: () => setState(_refresh), icon: const Icon(Icons.refresh), label: const Text('Retry')),
        ]);
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final tasks = snapshot.data!['tasks'] as List<dynamic>;
        if (tasks.isEmpty) return const Text('No assigned tasks.');
        return Column(children: tasks.map((task) {
          final status = jobTaskStatusDisplay('${task['status']}', AppLocalizations.of(context));
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(task['description'] as String),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Assigned to ${task['employeeName']}'),
                const SizedBox(height: 4),
                StatusBadge(label: status.label, tone: status.tone),
              ],
            ),
            isThreeLine: true,
            trailing: task['status'] == 'OPEN'
                ? TextButton(onPressed: _saving.contains(task['id']) ? null : () => _complete(task['id'] as String), child: const Text('Complete'))
                : null,
          );
        }).toList());
      },
    ),
  ]);
}

class AssignTaskDialog extends StatefulWidget {
  const AssignTaskDialog({super.key, required this.client, required this.jobId, required this.shopId,
    this.employeeId, this.assignmentLabel});
  final ClassicApiClient client;
  final String jobId, shopId;
  final String? employeeId, assignmentLabel;
  @override
  State<AssignTaskDialog> createState() => _AssignTaskDialogState();
}

class _AssignTaskDialogState extends State<AssignTaskDialog> {
  final _description = TextEditingController();
  late Future<Map<String, dynamic>> _employees;
  String? _employeeId;
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;
  @override
  void initState() {
    super.initState();
    _employeeId = widget.employeeId;
    if (_employeeId == null) {
      _employees = widget.client.readStaff('employees', query: {'shop_id': widget.shopId});
    }
  }
  @override
  void dispose() { _description.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_employeeId == null || _description.text.trim().isEmpty) {
      setState(() => _error = 'Choose an employee and describe the task.'); return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.jobId}/tasks',
        body: {'employeeId': _employeeId, 'description': _description.text.trim()}, idempotencyKey: _key);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'Could not confirm the task. Retry the same entry.' : error.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
        _uncertain = true;
        _error = 'Could not confirm the task. Retry the same entry.';
      });
      }
    } finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    return PopScope(canPop: enabled, child: AlertDialog(
      title: const Text('Assign task'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
      if (widget.assignmentLabel != null) Padding(padding: const EdgeInsets.only(bottom: 12),
        child: Text(widget.assignmentLabel!, style: const TextStyle(fontWeight: FontWeight.w700))),
      if (widget.employeeId == null)
        FutureBuilder<Map<String, dynamic>>(
          future: _employees,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Unable to load employees.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final employees = (snapshot.data!['employees'] as List<dynamic>).cast<Map<String, dynamic>>()
                .where((item) => (item['active'] as num).toInt() == 1).toList();
            if (employees.isEmpty) return const Text('Add an active employee to this branch first.');
            return DropdownButtonFormField<String>(
              initialValue: _employeeId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Employee'),
              items: employees.map((employee) => DropdownMenuItem(value: employee['id'] as String, child: Text(employee['name'] as String))).toList(),
              onChanged: enabled ? (value) => setState(() => _employeeId = value) : null,
            );
          },
        ),
        TextField(controller: _description, enabled: enabled, maxLength: 200, decoration: const InputDecoration(labelText: 'Task')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: enabled ? () => Navigator.pop(context, false) : null, child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry' : 'Assign')),
      ],
    ));
  }
}
