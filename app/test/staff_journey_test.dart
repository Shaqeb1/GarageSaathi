import 'package:classic_automotive/features/staff/staff_work.dart';
import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late WidgetTester tester;
  late SyntheticWorkshopRepository repo;
  Future<void> settle() async {
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6));
  }

  Future<void> tap(Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) await tester.ensureVisible(finder);
    await settle();
    await tester.tap(finder);
    await settle();
    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      await tester.pump(const Duration(seconds: 5));
      await settle();
    }
  }

  Future<void> pick(String label) => tap(find.text(label).last);
  Future<void> fill(String label, String text) async {
    final field = find.widgetWithText(TextField, label).last;
    if (field.hitTestable().evaluate().isEmpty) await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 250));
    await settle();
  }

  Future<void> launch(WidgetTester t,
      {SyntheticWorkshopRepository? repository, double width = 390, double scale = 1}) async {
    tester = t;
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    repo = repository ?? SyntheticWorkshopRepository(startAsOwner: true);
    await tester.pumpWidget(ProviderScope(
        overrides: [syntheticWorkshopRepositoryProvider.overrideWithValue(repo)],
        child: const ClassicAutomotiveApp()));
    await settle();
    await pick('More');
    await tester.drag(find.byKey(const ValueKey('/customers')), const Offset(0, -510));
    await settle();
    await tap(find.byKey(const ValueKey('/staff')));
  }

  Future<Map<String, dynamic>> payroll() =>
      repo.readStaff('employees/employee_demo_1/payroll', query: {'month': '2026-12'});

  testWidgets('daily attendance, search and correction with a reason', (t) async {
    await launch(t);
    expect(find.text('All 3 marked'), findsOneWidget);
    await tap(find.byTooltip('Previous day'));
    await tap(find.byTooltip('Previous day'));
    await tap(find.byTooltip('Previous day'));
    expect(find.text('2 left to mark'), findsOneWidget);
    await pick('Find staff');
    await fill('Name or role', 'Sara');
    expect(find.text('Imran Shaikh'), findsNothing);
    await pick('Mark present');
    expect(find.text('1 left to mark'), findsOneWidget);
    await pick('Correct');
    await pick('Absent');
    await pick('Save');
    expect(find.text('Add a reason for this correction.'), findsOneWidget);
    await fill('Note / correction reason', 'Entered in error');
    await pick('Save');
    expect(find.text('Entered in error'), findsOneWidget);
    final rows = await repo
        .readStaff('employees/employee_demo_3/attendance/history', query: {'month': '2026-12'});
    expect((rows['history'] as List).where((e) => e['businessDate'] == '2026-12-09'), hasLength(2));
  });

  testWidgets('leave approval hands off to attendance and does not deduct pay', (t) async {
    await launch(t);
    final balance = (await payroll())['remainingPaise'];
    await pick('Leave');
    await pick('Approve');
    await pick('Approve');
    await tap(find.text('Check attendance').first);
    expect(find.text('Leave approved for this day'), findsOneWidget);
    await pick('Mark leave');
    final day =
        await repo.readStaff('employees', query: {'date': '2026-12-15', 'shop_id': 'shop_1'});
    expect((day['employees'] as List).first['attendanceStatus'], 'LEAVE');
    expect((await payroll())['remainingPaise'], balance);
  });

  testWidgets('advance, part salary and full balance reflect saved entries', (t) async {
    await launch(t);
    final original = await payroll();
    final drawer = (await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise;
    await pick('Pay');
    await tap(find.text('Give advance').first);
    await fill('Amount (₹)', '500');
    await tap(find.widgetWithText(ChoiceChip, 'Cash'));
    await pick('Save advance');
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise, drawer - 50000);
    expect((await payroll())['advances'], original['advances'] + 50000);
    await tap(find.text('Pay salary').first);
    await fill('Amount (₹)', '1000');
    await pick('Bank');
    await pick('Save salary');
    expect((await payroll())['remainingPaise'], original['remainingPaise'] - 150000);
    await tap(find.text('Pay salary').first);
    await tap(find.textContaining('Use full balance'));
    await pick('Bank');
    await pick('Save salary');
    expect((await payroll())['remainingPaise'], 0);
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise, drawer - 50000);
    expect(find.text('Paid in full'), findsOneWidget);
  });

  testWidgets('assign and finish a repair from the staff list, with monthly history', (t) async {
    await launch(t);
    await pick('Work');
    expect(find.text('Inspect front brake assembly'), findsOneWidget);
    await tap(find.text('Assign task').first);
    await fill('Vehicle or job number', '184');
    await tap(find.textContaining('Job #184').last);
    await fill('Task', 'Clean front pads');
    await pick('Assign');
    expect(find.text('Clean front pads'), findsOneWidget);
    await tap(find
        .descendant(
            of: find.ancestor(of: find.text('Clean front pads'), matching: find.byType(Card)).first,
            matching: find.text('Finish'))
        .last);
    await pick('Mark done');
    expect(find.text('Clean front pads'), findsNothing);
    final data = await repo.readStaff('jobs/job_demo_184/tasks');
    expect(
        (data['tasks'] as List).firstWhere((t) => t['description'] == 'Clean front pads')['status'],
        'COMPLETED');
    await tap(find.byTooltip('Previous month'));
    expect(find.textContaining('0 done in November'), findsOneWidget);
    expect(find.text('Inspect front brake assembly'), findsOneWidget);
  });

  testWidgets('manager can check work but cannot approve leave or access pay', (t) async {
    await launch(t,
        repository: SyntheticWorkshopRepository(startAsOwner: false), width: 320, scale: 1.25);
    expect(find.text('Pay'), findsNothing);
    await pick('Leave');
    expect(find.text('Approve'), findsNothing);
    await pick('Work');
    expect(find.text('Inspect front brake assembly'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('request a single day and review the pending list', (t) async {
    await launch(t);
    await pick('Leave');
    await pick('Add leave');
    await pick('Employee');
    await pick('Sara Khan · Service advisor');
    await pick('Tomorrow');
    await fill('Reason', 'Family visit');
    await pick('Record request');
    await pick('Pending 2');
    expect(find.text('Family visit'), findsOneWidget);
    final rows = (await repo
        .readStaff('leave-requests', query: {'shop_id': 'shop_1'}))['leaveRequests'] as List;
    final row = rows.firstWhere((r) => r['reason'] == 'Family visit');
    expect(row['startDate'], '2026-12-13');
    expect(row['endDate'], row['startDate']);
    expect(row['status'], 'REQUESTED');
  });

  test('wash and check-in names must be unique within a shop', () {
    final people = <StaffRow>[
      for (final id in ['a', 'b', 'c'])
        {'id': id, 'name': 'Anil Kumar', 'shopId': id == 'c' ? 'shop_2' : 'shop_1'}
    ];
    final results = StaffTeam.work(people, {
      'employees': people,
      'tasks': <StaffRow>[],
      'washes': <StaffRow>[
        {'shopId': 'shop_2', 'staffName': ' ANIL  Kumar ', 'washNumber': 5}
      ],
      'openJobs': <StaffRow>[
        {'shopId': 'shop_1', 'staffName': 'Anil Kumar', 'jobNumber': 9}
      ]
    });
    expect(results.unmatched.single['jobNumber'], 9);
    expect(results.people.first['assigned'], isEmpty);
    expect(results.people.last['assigned'], hasLength(1));
  });
}
