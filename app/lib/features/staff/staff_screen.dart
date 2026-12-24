import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';
import 'staff_entry_dialog.dart';
import 'payslips_dialog.dart';
import '../../widgets/garage_summary.dart';

import 'package:intl/intl.dart';
import 'staff_leave_screen.dart';
import 'staff_work.dart';

enum _Section { attendance, leave, pay, work }

typedef _Person = Map<String, dynamic>;
const _plum = ClassicColors.staffAccent;
String _money(dynamic amount) =>
    amount == null ? 'Not set' : formatPaiseInr((amount as num).toInt());
int? _due(_Person person) => person['payroll']?['remainingPaise'] as int?;

class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key, this.showLeave = false});
  final bool showLeave;
  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  late _Section _section = widget.showLeave ? _Section.leave : _Section.attendance;
  String? _day, _month, _employeeId;
  int _revision = 0;
  Object? _loadKey;
  Future<StaffTeam>? _team;
  final _search = TextEditingController();
  bool _searching = false;
  final _saving = <String>{};
  bool _refreshing = false;
  String? _refreshError;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _revision++);

  void _select(_Section section, {String? date, String? name, String? id}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _section = section;
      if (name != null) {
        _searching = true;
        _search.text = name;
        _employeeId = id;
      }
      if (date != null) _day = date;
      _revision++;
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshError = null;
      _revision++;
    });
    try {
      ref.invalidate(bootstrapProvider);
      await ref.read(bootstrapProvider.future);
    } catch (_) {
      if (mounted) {
        setState(() => _refreshError =
            'Could not refresh the business date. Check your connection and retry.');
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<StaffTeam> _load(
      ClassicApiClient client, String shop, String date, _Section section) async {
    final month = date.substring(0, 7);
    final attendance = section == _Section.attendance;
    final responses = await Future.wait([
      client.readStaff('employees', query: {'shop_id': shop, if (attendance) 'date': date}),
      if (section == _Section.work)
        client.readStaff('staff/performance',
            query: {'shop_id': shop, 'month': month, 'include_tasks': '1'}),
    ]);
    final people = (responses.first['employees'] as List)
        .cast<_Person>()
        .where((e) => !attendance || e['active'] == 1)
        .map((e) => {...e})
        .toList();
    if (section == _Section.work) {
      return StaffTeam.work(people, responses.last);
    }
    if (attendance && responses.first['date'] == date) return StaffTeam(people);
    // Older servers only expose per-person attendance. Never treat a failed read as an empty day.
    for (var i = 0; i < people.length; i += 5) {
      await Future.wait(people.skip(i).take(5).map((person) async {
        try {
          final path = attendance ? 'attendance' : 'payroll';
          final data =
              await client.readStaff('employees/${person['id']}/$path', query: {'month': month});
          if (attendance) {
            final row =
                (data['attendance'] as List).where((e) => e['businessDate'] == date).firstOrNull;
            person['attendanceStatus'] = row?['status'];
            person['attendanceNote'] = row?['note'];
          } else {
            person['payroll'] = data;
          }
        } catch (_) {
          person['loadFailed'] = true;
        }
      }));
    }
    return StaffTeam(people);
  }

  void _changed({bool money = false}) {
    if (!mounted) return;
    if (money) {
      ref.invalidate(cashSummaryProvider);
      ref.invalidate(overviewProvider);
    }
    _reload();
  }

  Future<void> _entry(String kind, String date,
      {_Person? person, String? moneyKind, String? branch}) async {
    final bootstrap = ref.read(bootstrapProvider).value;
    if (bootstrap == null) return;
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StaffEntryDialog(
            client: ref.read(apiClientProvider),
            kind: kind,
            day: date,
            month: date.substring(0, 7),
            shopId: branch ?? person!['shopId'] as String,
            employee: person,
            initialStatus: person?['attendanceStatus'] as String?,
            branches: bootstrap.branches,
            payroll: person?['payroll'] as _Person?,
            moneyKind: moneyKind ?? 'SALARY_PAYMENT'));
    if (saved == true) _changed(money: kind == 'payment');
  }

  Future<void> _details(_Person person, String date, bool pay) async {
    final bootstrap = ref.read(bootstrapProvider).value;
    if (bootstrap == null || (pay && !bootstrap.actor.isOwner)) return;
    await showDialog<void>(
        context: context,
        builder: (_) => _StaffDetailDialog(
            salary: pay,
            client: ref.read(apiClientProvider),
            employee: person,
            day: date,
            month: date.substring(0, 7),
            owner: bootstrap.actor.isOwner,
            branches: bootstrap.branches));
    _changed(money: pay);
  }

  Future<void> _mark(_Person person, String date) async {
    final id = person['id'] as String;
    if (_saving.contains(id)) return;
    setState(() => _saving.add(id));
    final leave = person['approvedLeave'] == 1;
    try {
      await ref.read(apiClientProvider).writeStaff('employees/$id/attendance',
          body: {'businessDate': date, 'status': leave ? 'LEAVE' : 'PRESENT', 'note': ''},
          idempotencyKey: newOperationKey());
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content:
                Text("${person['name']} · ${leave ? 'Leave' : 'Present'} · ${garageDate(date)}"),
            duration: const Duration(seconds: 2)));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error is ApiException
                ? error.message
                : 'Could not confirm attendance. Check the refreshed day before trying again.')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving.remove(id);
          _revision++;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    ref.listen(selectedShopProvider, (_, next) {
      _search.clear();
      _searching = false;
      _employeeId = null;
    });
    final bootstrap = ref.watch(bootstrapProvider).value;
    final owner = bootstrap?.actor.isOwner ?? false;
    final today = bootstrap?.businessDate;
    final client = ref.watch(apiClientProvider);
    final branches = bootstrap?.branches ?? const <BranchSummary>[];
    final section = !owner && _section == _Section.pay ? _Section.attendance : _section;
    final daily = section == _Section.attendance;
    final date = (daily ? _day : _month) ?? today;
    final sections = [_Section.attendance, _Section.leave, if (owner) _Section.pay, _Section.work];
    final loadKey = (client, shop, section, date, _revision);
    if (loadKey != _loadKey && date != null && section != _Section.leave) {
      _loadKey = loadKey;
      _team = _load(client, shop, date, section);
    }
    final branch = branches.where((b) => b.id == shop).firstOrNull?.name;
    return ListView(
        key: ValueKey((shop, section)),
        padding: ClassicSpacing.page(context),
        children: [
          ClassicPageHeader(
              title: 'Staff',
              eyebrow: shop == 'all' ? 'All shops' : branch ?? shop,
              area: ClassicArea.staff,
              bottomSpacing: 10,
              action: IconButton(
                  tooltip: 'Refresh staff and business date',
                  onPressed: _refreshing ? null : _refresh,
                  icon: const Icon(Icons.refresh))),
          GarageTabs(
              labels: ['Attendance', 'Leave', if (owner) 'Pay', 'Work'],
              index: sections.indexOf(section),
              color: _plum,
              onSelect: (i) => _select(sections[i])),
          if (_refreshError != null)
            Text(_refreshError!, style: const TextStyle(color: ClassicColors.danger)),
          if (today == null || date == null)
            const Text('Waiting for the shop date. Refresh to try again.')
          else if (section == _Section.leave)
            StaffLeaveScreen(
                key: ValueKey((shop, _revision)),
                client: client,
                branches: branches,
                shopId: shop,
                isOwner: owner,
                today: today,
                onAttendance: (day, name, id) =>
                    _select(_Section.attendance, date: day, name: name, id: id))
          else ...[
            _Period(
                date: date,
                today: today,
                daily: daily,
                onChange: (v) => setState(() {
                      if (daily) {
                        _day = v;
                      } else {
                        _month = v;
                      }
                    })),
            FutureBuilder<StaffTeam>(
                key: ValueKey(loadKey),
                future: _team,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return TextButton.icon(
                        onPressed: _reload,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Could not load staff. Retry'));
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator(color: _plum);
                  final people = snapshot.data!.people;
                  final query = _search.text.trim().toLowerCase();
                  final visible = people
                      .where((p) => _employeeId != null
                          ? p['id'] == _employeeId
                          : "${p['name']} ${p['roleTitle']} ${p['shopId']}"
                              .toLowerCase()
                              .contains(query))
                      .toList();
                  int rank(_Person p) {
                    if (p['loadFailed'] == true) return 0;
                    if (daily) return p['attendanceStatus'] == null ? 0 : 1;
                    if (section == _Section.pay) return (_due(p) ?? 1) > 0 ? 0 : 1;
                    return (p['openTasks'] as int) > 0 || (p['assigned'] as List).isNotEmpty
                        ? 0
                        : p['active'] == 1
                            ? 1
                            : 2;
                  }

                  visible.sort((a, b) {
                    final order = rank(a).compareTo(rank(b));
                    return order == 0 ? '${a['name']}'.compareTo('${b['name']}') : order;
                  });
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (people.isNotEmpty) _StaffSummary(people, section, date),
                    if (snapshot.data!.unmatched.isNotEmpty && query.isEmpty)
                      UnmatchedWork(snapshot.data!.unmatched),
                    Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                              onPressed: () => setState(() {
                                    _searching = !_searching;
                                    _search.clear();
                                    _employeeId = null;
                                  }),
                              icon: Icon(_searching ? Icons.close : Icons.search),
                              label: Text(_searching ? 'Clear search' : 'Find staff')),
                          if (section != _Section.pay && shop != 'all')
                            TextButton.icon(
                                onPressed: () => _entry('employee', today, branch: shop),
                                icon: const Icon(Icons.person_add_alt),
                                label: const Text('Add staff')),
                        ]),
                    if (_searching)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextField(
                              controller: _search,
                              autofocus: query.isEmpty,
                              decoration: const InputDecoration(
                                  labelText: 'Name or role', prefixIcon: Icon(Icons.search)),
                              onChanged: (_) => setState(() => _employeeId = null))),
                    if (visible.isEmpty)
                      Text(query.isNotEmpty
                          ? 'No matching staff.'
                          : shop == 'all'
                              ? 'Select a shop to add staff.'
                              : daily
                                  ? 'No active staff. Add staff or check inactive members in Work.'
                                  : 'No staff in this shop.'),
                    for (final person in visible) _personCard(person, date, section, branches),
                  ]);
                })
          ]
        ]);
  }

  Widget _personCard(_Person p, String date, _Section section, List<BranchSummary> branches) {
    final daily = section == _Section.attendance;
    final pay = section == _Section.pay;
    final historical = p['historicalOnly'] == 1;
    final failed = p['loadFailed'] == true;
    final branch = branches.where((b) => b.id == p['shopId']).firstOrNull?.name ?? p['shopId'];
    final status = p['attendanceStatus'] as String?;
    final badge =
        status == null ? null : attendanceStatusDisplay(status, AppLocalizations.of(context));
    final leave = p['approvedLeave'] == 1;
    final due = _due(p);
    final payroll = p['payroll'];
    final busy = _saving.contains(p['id']);
    final name = p['name'] as String;
    return Card(
        key: ValueKey(p['id']),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CircleAvatar(
                    radius: 20,
                    backgroundColor: ClassicColors.staffTint,
                    foregroundColor: _plum,
                    child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w700))),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  Text(
                      ref.read(selectedShopProvider) == 'all'
                          ? "${p['roleTitle']} · $branch"
                          : "${p['roleTitle']}",
                      style: const TextStyle(color: ClassicColors.muted, fontSize: 13)),
                ])),
                if (!historical)
                  IconButton(
                      tooltip: pay ? 'Salary details for $name' : 'Staff record for $name',
                      onPressed: () => _details(p, date, pay),
                      icon: const Icon(Icons.chevron_right, color: _plum)),
              ]),
              if (p['active'] != 1 || historical)
                Text(historical ? 'Transferred' : 'Inactive',
                    style: const TextStyle(color: ClassicColors.muted)),
              if (failed)
                TextButton(onPressed: _reload, child: const Text('Could not load record · Retry'))
              else if (daily) ...[
                if (leave && status != 'LEAVE')
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          status == null
                              ? 'Leave approved for this day'
                              : 'Approved leave · Check attendance',
                          style: const TextStyle(color: _plum, fontWeight: FontWeight.w700))),
                const SizedBox(height: 6),
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      if (badge != null)
                        StatusBadge(label: badge.label, tone: badge.tone)
                      else
                        FilledButton.icon(
                            onPressed: busy ? null : () => _mark(p, date),
                            icon: const Icon(Icons.check, size: 18),
                            style: FilledButton.styleFrom(
                                backgroundColor: leave ? _plum : ClassicColors.green,
                                foregroundColor: Colors.white),
                            label: Text(busy
                                ? 'Saving…'
                                : leave
                                    ? 'Mark leave'
                                    : 'Mark present')),
                      TextButton(
                          onPressed: busy ? null : () => _entry('attendance', date, person: p),
                          child: Text(status == null ? 'Other status' : 'Correct')),
                    ]),
                if ((p['attendanceNote'] ?? '') != '')
                  Text(p['attendanceNote'] as String,
                      style: const TextStyle(fontSize: 13, color: ClassicColors.muted)),
              ] else if (pay) ...[
                const SizedBox(height: 10),
                Text(
                    due == null
                        ? 'Salary not set'
                        : due == 0
                            ? 'Paid in full'
                            : due < 0
                                ? 'Extra paid  ${_money(-due)}'
                                : 'Due  ${_money(due)}',
                    style: TextStyle(
                        color: due == 0 ? ClassicColors.green : _plum,
                        fontSize: 19,
                        fontWeight: FontWeight.w700)),
                Text(
                    "Salary ${_money(payroll['monthlyPaise'])}  ·  Advance ${_money(payroll['advances'])}"),
                Text("Paid ${_money(payroll['salaryPayments'])}"),
                if ((payroll['adjustmentsAdd'] as int? ?? 0) > 0 ||
                    (payroll['adjustmentsDeduct'] as int? ?? 0) > 0)
                  Text(
                      "Extra ${_money(payroll['adjustmentsAdd'])}  ·  Deductions ${_money(payroll['adjustmentsDeduct'])}"),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  if (due == null || due > 0)
                    FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: _plum, foregroundColor: Colors.white),
                        onPressed: () => _entry(due == null ? 'terms' : 'payment', date, person: p),
                        child: Text(due == null ? 'Set salary' : 'Pay salary')),
                  OutlinedButton(
                      onPressed: () => _entry('payment', date, person: p, moneyKind: 'ADVANCE'),
                      child: const Text('Give advance')),
                  TextButton(
                      onPressed: () => _details(p, date, true),
                      child: const Text('History & payslips')),
                ])
              ] else
                StaffWork(person: p, onChanged: _reload),
            ])));
  }
}

class _Period extends StatelessWidget {
  const _Period(
      {required this.date, required this.today, required this.daily, required this.onChange});
  final String date, today;
  final bool daily;
  final ValueChanged<String?> onChange;
  @override
  Widget build(BuildContext context) {
    final value = DateTime.parse(date);
    final current = daily ? date == today : date.substring(0, 7) == today.substring(0, 7);
    final unit = daily ? 'day' : 'month';
    final label = daily ? DateFormat('EEE, d MMM yyyy') : DateFormat('MMMM yyyy');
    void change(DateTime next) => onChange(next.toIso8601String().substring(0, 10));
    Widget arrow(int step) {
      final next = daily
          ? DateTime(value.year, value.month, value.day + step)
          : DateTime(value.year, value.month + step);
      return IconButton(
          tooltip: step < 0 ? 'Previous $unit' : 'Next $unit',
          icon: Icon(step < 0 ? Icons.chevron_left : Icons.chevron_right),
          onPressed: next.year < 2000 || next.year > 2100 ? null : () => change(next));
    }

    return Column(children: [
      Row(children: [
        arrow(-1),
        Expanded(
            child: TextButton.icon(
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(label.format(value), textAlign: TextAlign.center),
                onPressed: () async {
                  final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100, 12, 31),
                      initialDate: value,
                      currentDate: DateTime.parse(today));
                  if (picked != null && context.mounted) change(picked);
                })),
        arrow(1)
      ]),
      if (!current)
        TextButton(onPressed: () => onChange(null), child: Text(daily ? 'Today' : 'This month')),
      const SizedBox(height: 8)
    ]);
  }
}

class _StaffSummary extends StatelessWidget {
  const _StaffSummary(this.people, this.section, this.date);
  final List<_Person> people;
  final _Section section;
  final String date;

  @override
  Widget build(BuildContext context) {
    final failed = people.where((e) => e['loadFailed'] == true).length;
    final known = people.where((e) => e['loadFailed'] != true);
    String title, subtitle;
    IconData icon;
    double? fraction;
    if (section == _Section.attendance) {
      int count(String? status) => known.where((e) => e['attendanceStatus'] == status).length;
      final remaining = count(null);
      final marked = known.length - remaining;
      title = remaining + failed == 0 ? 'All ${people.length} marked' : '$remaining left to mark';
      subtitle =
          "${count('PRESENT')} present  ·  ${count('HALF_DAY')} half day\n${count('ABSENT')} absent  ·  ${count('LEAVE') + count('WEEKLY_OFF')} leave or off";
      fraction = marked / people.length;
      icon = Icons.fact_check_outlined;
    } else if (section == _Section.pay) {
      final missing = known.where((p) => _due(p) == null).length;
      final due =
          known.map(_due).whereType<int>().where((v) => v > 0).fold<int>(0, (a, b) => a + b);
      int total(String key) => known.fold<int>(0, (a, p) => a + (p['payroll'][key] as int? ?? 0));
      title = '${_money(due)} still to pay';
      subtitle =
          "Paid ${_money(total('salaryPayments'))}  ·  Advances ${_money(total('advances'))}";
      if (missing > 0) subtitle += '\nSalary not set for $missing';
      icon = Icons.account_balance_wallet_outlined;
    } else {
      int total(String key) => known.fold<int>(0, (a, p) => a + (p[key] as int? ?? 0));
      final open = total('openTasks');
      final vehicles = known.fold<int>(0, (a, p) => a + (p['assigned'] as List).length);
      final free = known
          .where((p) =>
              p['active'] == 1 &&
              p['openTasks'] == 0 &&
              (p['assigned'] as List).isEmpty &&
              p['historicalOnly'] != 1)
          .length;
      title = '$open open ${open == 1 ? 'task' : 'tasks'}';
      subtitle =
          "${total('completedTasks')} done in ${DateFormat('MMMM').format(DateTime.parse(date))}  ·  $free with no open work\n$vehicles vehicles assigned by name";
      icon = Icons.build_outlined;
    }
    return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(colors: [Color(0xff5d2946), Color(0xff8f4768)])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700))),
            const SizedBox(width: 6),
            Icon(icon, color: Colors.white, size: 26)
          ]),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: Colors.white, height: 1.55)),
          if (failed > 0)
            Text('$failed unavailable · Totals are incomplete',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          if (fraction != null) ...[
            const SizedBox(height: 12),
            TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: fraction),
                duration: ClassicMotion.effective(context, ClassicMotion.selection),
                builder: (context, value, _) => LinearProgressIndicator(
                    value: value,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                    semanticsLabel: 'Attendance recorded'))
          ]
        ]));
  }
}

class _StaffDetailDialog extends StatefulWidget {
  const _StaffDetailDialog(
      {required this.salary,
      required this.client,
      required this.employee,
      required this.day,
      required this.month,
      required this.owner,
      required this.branches});
  final ClassicApiClient client;
  final Map<String, dynamic> employee;
  final String day;
  final String month;
  final bool owner, salary;
  final List<BranchSummary> branches;
  @override
  State<_StaffDetailDialog> createState() => _StaffDetailDialogState();
}

class _StaffDetailDialogState extends State<_StaffDetailDialog> {
  int _revision = 0;
  late Future<Map<String, dynamic>> _attendance;
  late Future<Map<String, dynamic>> _attendanceHistory;
  Future<Map<String, dynamic>>? _transfers;
  Future<Map<String, dynamic>>? _payroll;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final id = widget.employee['id'] as String;

    if (widget.salary) {
      _payroll = widget.client.readStaff('employees/$id/payroll', query: {'month': widget.month});
      return;
    }
    _attendance =
        widget.client.readStaff('employees/$id/attendance', query: {'month': widget.month});
    _attendanceHistory =
        widget.client.readStaff('employees/$id/attendance/history', query: {'month': widget.month});
    if (widget.owner) {
      _transfers = widget.client.readStaff('employees/$id/transfers');
    }
  }

  void _refreshDetails() => setState(() {
        _revision++;
        _reload();
      });
  Future<void> _add(String kind,
      {Map<String, dynamic>? payroll,
      Map<String, dynamic>? entry,
      String moneyKind = 'SALARY_PAYMENT'}) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StaffEntryDialog(
            client: widget.client,
            kind: kind,
            moneyKind: moneyKind,
            shopId: widget.employee['shopId'] as String,
            day: widget.day,
            month: widget.month,
            employee: widget.employee,
            branches: widget.branches,
            payroll: payroll,
            entry: entry));
    if (!mounted) return;
    if ((kind == 'employee' || kind == 'transfer') && saved == true) {
      Navigator.pop(context);
      return;
    }
    if (saved == true) _refreshDetails();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.employee['id'] as String;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.staff);
    return AlertDialog(
      title: Text(widget.employee['name'] as String,
          style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
      scrollable: true,
      content: SizedBox(
          width: 420,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!widget.salary) ...[
              Wrap(spacing: 6, children: [
                OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent),
                    onPressed: () => _add('employee'),
                    child: const Text('Edit staff')),
                if (widget.owner)
                  OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent),
                      onPressed: () => _add('transfer'),
                      child: const Text('Move shop')),
              ]),
              const SizedBox(height: 12),
              Text(
                  "Attendance · ${DateFormat('MMMM yyyy').format(DateTime.parse('${widget.month}-01'))}",
                  style: TextStyle(fontWeight: FontWeight.w700, color: areaStyle.accent)),
              FutureBuilder<Map<String, dynamic>>(
                key: ValueKey('attendance-$_revision'),
                future: _attendance,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _StaffDetailError(
                        label: 'Unable to load attendance.', onRetry: _refreshDetails);
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final entries = snapshot.data!['attendance'] as List<dynamic>;
                  if (entries.isEmpty) return const Text('No attendance recorded.');
                  final l10n = AppLocalizations.of(context);
                  final counts = <String, int>{};
                  for (final entry in entries) {
                    counts.update(entry['status'] as String, (v) => v + 1, ifAbsent: () => 1);
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final count in counts.entries)
                        StatusBadge(
                            label:
                                '${attendanceStatusDisplay(count.key, l10n).label} · ${count.value}',
                            tone: attendanceStatusDisplay(count.key, l10n).tone),
                    ]),
                    const SizedBox(height: 10),
                    for (final entry in entries)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Text(garageDate('${entry['businessDate']}')),
                                    Text(attendanceStatusDisplay('${entry['status']}', l10n).label,
                                        style: const TextStyle(fontWeight: FontWeight.w600)),
                                  ]),
                              if ((entry['note'] as String?)?.isNotEmpty == true)
                                Text(entry['note'] as String),
                            ],
                          )),
                  ]);
                },
              ),
              ExpansionTile(
                maintainState: true,
                tilePadding: EdgeInsets.zero,
                title: const Text('Attendance record history'),
                subtitle: const Text('Includes earlier records when a day was corrected.'),
                children: [
                  FutureBuilder<Map<String, dynamic>>(
                    key: ValueKey('attendance-history-$_revision'),
                    future: _attendanceHistory,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return _StaffDetailError(
                            label: 'Unable to load attendance history.', onRetry: _refreshDetails);
                      }
                      if (!snapshot.hasData) return const LinearProgressIndicator();
                      final rows = (snapshot.data!['history'] as List<dynamic>);
                      if (rows.isEmpty) {
                        return const ListTile(
                            title: Text('No attendance changes recorded for this month.'));
                      }
                      return Column(
                          children: rows
                              .map((row) => ListTile(
                                    dense: true,
                                    title: Text('${row['businessDate']}'),
                                    trailing: StatusBadge(
                                      label: attendanceStatusDisplay(
                                              '${row['status']}', AppLocalizations.of(context))
                                          .label,
                                      tone: attendanceStatusDisplay(
                                              '${row['status']}', AppLocalizations.of(context))
                                          .tone,
                                    ),
                                    subtitle: Text(
                                        'Recorded by ${row['recordedBy']} · ${row['recordedAt']}${(row['note'] as String).isEmpty ? '' : '\n${row['note']}'}'),
                                  ))
                              .toList());
                    },
                  )
                ],
              ),
              if (widget.owner) ...[
                const Divider(),
                FutureBuilder<Map<String, dynamic>>(
                  key: ValueKey('transfers-$_revision'),
                  future: _transfers,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _StaffDetailError(
                          label: 'Unable to load transfer history.', onRetry: _refreshDetails);
                    }
                    if (!snapshot.hasData) return const LinearProgressIndicator();
                    final transfers = snapshot.data!['transfers'] as List<dynamic>;
                    if (transfers.isEmpty) return const SizedBox.shrink();
                    return ExpansionTile(
                        title: const Text('Transfer history'),
                        children: transfers
                            .map((entry) => ListTile(
                                title: Text('${entry['fromShopId']} → ${entry['toShopId']}'),
                                subtitle: Text(entry['transferredAt'] as String)))
                            .toList());
                  },
                ),
              ],
            ],
            if (widget.owner && widget.salary) ...[
              Text(
                  "Salary · ${DateFormat('MMMM yyyy').format(DateTime.parse('${widget.month}-01'))}",
                  style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
              FutureBuilder<Map<String, dynamic>>(
                key: ValueKey('payroll-$_revision'),
                future: _payroll,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _StaffDetailError(
                        label: 'Unable to load payroll.', onRetry: _refreshDetails);
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final data = snapshot.data!;
                  final l10n = AppLocalizations.of(context);
                  String money(String key) =>
                      data[key] == null ? 'Not set' : formatPaiseInr((data[key] as num).toInt());
                  String paymentModeLabel(dynamic rawEntry) {
                    if (rawEntry is! Map<String, dynamic>) return 'Method not recorded';
                    final mode = rawEntry['paymentMode'];
                    if (mode is String && mode.isNotEmpty) return paymentModeDisplay(mode, l10n);
                    final kind = rawEntry['kind'];
                    return kind == 'ADVANCE' || kind == 'SALARY_PAYMENT'
                        ? 'Method not recorded'
                        : 'Adjustment';
                  }

                  final entries = (data['entries'] as List<dynamic>);
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    GarageHero(
                        (data['remainingPaise'] as num? ?? 0) < 0 ? 'Extra paid' : 'Balance to pay',
                        data['remainingPaise'] == null
                            ? 'Not set'
                            : formatPaiseInr((data['remainingPaise'] as num).abs().toInt()),
                        "Monthly salary  ${money('monthlyPaise')}"),
                    Text('Advances ${money('advances')} · Payments ${money('salaryPayments')}'),
                    Text(
                        'Additions ${money('adjustmentsAdd')} · Deductions ${money('adjustmentsDeduct')}'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: ClassicColors.green, foregroundColor: Colors.white),
                          onPressed: () => _add('payment', payroll: data),
                          child: const Text('Record salary paid')),
                      OutlinedButton(
                          onPressed: () => _add('payment', payroll: data, moneyKind: 'ADVANCE'),
                          child: const Text('Give advance')),
                    ]),
                    Wrap(spacing: 6, children: [
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
                          onPressed: () => _add('terms'),
                          child: const Text('Set salary')),
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
                          onPressed: () =>
                              _add('payment', payroll: data, moneyKind: 'ADJUSTMENT_ADD'),
                          child: const Text('Extra pay or deduction')),
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
                          onPressed: () => _add('payslip'),
                          child: const Text('Issue payslip')),
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
                          onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => PayslipsDialog(
                                  client: widget.client, employeeId: id, month: widget.month)),
                          child: const Text('View payslips')),
                    ]),
                    if (data['monthlyPaise'] != null)
                      TextButton(
                          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
                          onPressed: () => _add('correctTerms', payroll: data),
                          child: const Text('Correct salary')),
                    if (entries.isNotEmpty)
                      ExpansionTile(
                          title: const Text('Payment history'),
                          tilePadding: EdgeInsets.zero,
                          children: [
                            for (final entry in entries)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                    '${entry['businessDate']} · ${staffEntryKindDisplay(entry['kind'] as String? ?? '', AppLocalizations.of(context))} · ${formatPaiseInr((entry['amountPaise'] as num).toInt())}'),
                                subtitle: Text(
                                    '${paymentModeLabel(entry)}${entry['reversalOf'] != null ? ' · Reversal' : entry['isReversed'] == 1 ? ' · Reversed' : ''}${(entry['note'] as String).isEmpty ? '' : ' · ${entry['note']}'}'),
                                trailing: entry['reversalOf'] == null && entry['isReversed'] == 0
                                    ? TextButton(
                                        style: TextButton.styleFrom(
                                            foregroundColor: ClassicColors.danger),
                                        onPressed: () =>
                                            _add('reverse', entry: (entry as Map<String, dynamic>)),
                                        child: const Text('Correct'))
                                    : null,
                              ),
                          ]),
                  ]);
                },
              ),
            ],
          ])),
      actions: [
        TextButton(
            style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'))
      ],
    );
  }
}

class _StaffDetailError extends StatelessWidget {
  const _StaffDetailError({required this.label, required this.onRetry});
  final String label;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [Text(label), TextButton(onPressed: onRetry, child: const Text('Retry'))],
      ));
}
