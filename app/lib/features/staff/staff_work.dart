import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/garage_summary.dart';
import '../jobs/job_tasks_panel.dart';
import '../jobs/job_detail_sheet.dart';

typedef StaffRow = Map<String, dynamic>;

class StaffTeam {
  const StaffTeam(this.people, {this.unmatched = const []});
  final List<StaffRow> people, unmatched;

  // Intake and washes store typed names. Only a unique full name in the same shop
  // can be shown under someone's record. Tasks always use the employee ID.
  factory StaffTeam.work(List<StaffRow> employees, StaffRow data) {
    final byId = {for (final person in employees) person['id']: person};
    final jobs = (data['openJobs'] as List?)?.cast<StaffRow>() ?? [];
    final tasks = (data['tasks'] as List?)?.cast<StaffRow>();
    final people = [
      for (final row in (data['employees'] as List).cast<StaffRow>())
        {
          ...?byId[row['id']],
          ...row,
          'jobs': jobs.where((job) => job['shopId'] == row['shopId']).toList(),
          'assigned': <StaffRow>[],
          if (tasks != null) 'tasks': tasks.where((t) => t['employeeId'] == row['id']).toList()
        }
    ];
    final unmatched = <StaffRow>[];
    String normalize(dynamic value) =>
        (value as String? ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    for (final entry in [...jobs, ...?(data['washes'] as List?)?.cast<StaffRow>()]) {
      final name = normalize(entry['staffName']);
      if (name.isEmpty || name == 'unassigned') continue;
      final matches = people.where((p) =>
          p['shopId'] == entry['shopId'] &&
          p['historicalOnly'] != 1 &&
          normalize(p['name']) == name);
      if (matches.length != 1) {
        unmatched.add(entry);
      } else {
        (matches.single['assigned'] as List).add(entry);
      }
    }
    return StaffTeam(people, unmatched: unmatched);
  }
}

String _vehicle(StaffRow job) =>
    "${job['registrationDisplay']} · ${job['washNumber'] != null ? 'Wash #${job['washNumber']}' : 'Job #${job['jobNumber']}'}";

class UnmatchedWork extends StatelessWidget {
  const UnmatchedWork(this.items, {super.key});
  final List<StaffRow> items;
  @override
  Widget build(BuildContext context) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Check ${items.length} unmatched assignments',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          children: [
            for (final item in items)
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                      "${item['staffName']} · ${item['shopId'].toString().replaceFirst('shop_', 'Shop ')}"),
                  subtitle: Text(_vehicle(item)))
          ]);
}

class StaffWork extends ConsumerStatefulWidget {
  const StaffWork({super.key, required this.person, required this.onChanged});
  final StaffRow person;
  final VoidCallback onChanged;
  @override
  ConsumerState<StaffWork> createState() => _StaffWorkState();
}

class _StaffWorkState extends ConsumerState<StaffWork> {
  bool _busy = false;
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is ApiException
              ? error.message
              : 'Could not confirm the result. Check the refreshed work list.')));
      widget.onChanged();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assign() async {
    final person = widget.person;
    final jobs = person['jobs'] as List<StaffRow>;
    final job = await showDialog<StaffRow>(
        context: context, builder: (_) => _ChooseJob(jobs: jobs, name: person['name'] as String));
    if (!mounted || job == null) return;
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AssignTaskDialog(
            client: ref.read(apiClientProvider),
            shopId: person['shopId'] as String,
            jobId: job['id'] as String,
            employeeId: person['id'] as String,
            assignmentLabel: "${person['name']}\n${_vehicle(job)}"));
    if (mounted && saved == true) widget.onChanged();
  }

  Future<void> _open(String id) async {
    final detail = await ref.read(apiClientProvider).fetchJobDetail(id);
    if (!mounted) return;
    await showJobDetailSheet(context, ref, job: detail.job);
    if (mounted) widget.onChanged();
  }

  Future<void> _complete(StaffRow task) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Finish this task?'),
                scrollable: true,
                content:
                    Text("${widget.person['name']} · ${_vehicle(task)}\n${task['description']}"),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true), child: const Text('Mark done'))
                ]));
    if (!mounted || ok != true) return;
    await ref
        .read(apiClientProvider)
        .writeStaff("tasks/${task['id']}/complete", body: {}, idempotencyKey: newOperationKey());
    if (mounted) widget.onChanged();
  }

  Widget _vehicleLink(StaffRow row) => TextButton(
      onPressed: _busy
          ? null
          : () {
              if (row['washNumber'] != null) {
                context.go('/wash');
                return;
              }
              _run(() => _open((row['jobId'] ?? row['id']) as String));
            },
      child: Text(_vehicle(row)));

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final tasks = p['tasks'] as List<StaffRow>?;
    final assigned = p['assigned'] as List<StaffRow>;
    final done = tasks?.where((t) => t['status'] == 'COMPLETED').toList() ?? [];
    final open = tasks?.where((t) => t['status'] == 'OPEN').toList() ?? [];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      if (tasks == null)
        Text(
            "${p['openTasks']} open · ${p['completedTasks']} done this month. Update the shop service for details.")
      else if (open.isEmpty && assigned.isEmpty)
        const Text('No open work', style: TextStyle(color: ClassicColors.muted)),
      for (final task in open) ...[
        if (task != open.first) const Divider(),
        Text(task['description'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              _vehicleLink(task),
              OutlinedButton(
                  onPressed: _busy ? null : () => _run(() => _complete(task)),
                  child: const Text('Finish'))
            ]),
      ],
      for (final row in assigned)
        if (!open.any((t) => t['jobId'] == row['id']))
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(row['washNumber'] != null ? 'Wash' : 'At check-in'),
            _vehicleLink(row)
          ]),
      if (done.isNotEmpty)
        ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('${done.length} finished this month'),
            children: [
              for (final task in done)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(task['description'] as String),
                    subtitle:
                        Text("${_vehicle(task)} · ${garageDate(task['completedDate'] as String)}"),
                    onTap: _busy ? null : () => _run(() => _open(task['jobId'] as String)))
            ]),
      if (p['active'] == 1 && p['historicalOnly'] != 1 && tasks != null)
        Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: ClassicColors.staffAccent, foregroundColor: Colors.white),
                onPressed: _busy ? null : () => _run(_assign),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Assign task'))),
    ]);
  }
}

class _ChooseJob extends StatefulWidget {
  const _ChooseJob({required this.jobs, required this.name});
  final List<StaffRow> jobs;
  final String name;
  @override
  State<_ChooseJob> createState() => _ChooseJobState();
}

class _ChooseJobState extends State<_ChooseJob> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    String clean(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s-]'), '');
    final jobs = widget.jobs
        .where((j) => clean("${_vehicle(j)} ${j['description']}").contains(clean(query)))
        .toList();
    return AlertDialog(
        title: Text('Choose a repair for ${widget.name}'),
        content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (widget.jobs.isNotEmpty)
                TextField(
                    decoration: const InputDecoration(
                        labelText: 'Vehicle or job number', prefixIcon: Icon(Icons.search)),
                    onChanged: (q) => setState(() => query = q)),
              if (jobs.isEmpty)
                Text(widget.jobs.isEmpty ? 'No open repairs in this shop.' : 'No matching repair.'),
              Flexible(
                  child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: jobs.length,
                      itemBuilder: (context, i) {
                        final job = jobs[i];
                        return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(_vehicle(job)),
                            subtitle: Text(job['description'] as String,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.pop(context, job));
                      })),
            ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))
        ]);
  }
}
