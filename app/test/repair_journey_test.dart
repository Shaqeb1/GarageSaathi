import 'package:classic_automotive/data/models.dart';
import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/features/jobs/repair_guide.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Simulate a lost response after the server has committed the change.
class _LostResponseRepository extends SyntheticWorkshopRepository {
  _LostResponseRepository() : super(startAsOwner: false);
  final attempts = <String>[];

  @override
  Future<void> updateJobStage(
      {required String jobId,
      required String stage,
      String? note,
      int? expectedRevision,
      required String idempotencyKey}) async {
    attempts.add(idempotencyKey);
    await super.updateJobStage(
        jobId: jobId,
        stage: stage,
        note: note,
        expectedRevision: expectedRevision,
        idempotencyKey: idempotencyKey);
    if (attempts.length == 1) throw Exception('Response lost');
  }
}

void main() {
  const job = JobItem(
      id: 'job',
      jobNumber: 1,
      shopId: 'shop_1',
      stage: 'CHECKED_IN',
      complaintSummary: 'Light',
      promisedAt: '',
      isOverdue: false,
      estimatedTotalPaise: 50000,
      businessDate: '2026-12-12',
      registrationDisplay: 'MH02 ZZ 8030',
      makeModel: 'Swift',
      customerName: 'Anil');
  const passed = [
    {
      'checks': [
        {'passed': true}
      ]
    }
  ];
  const invoice = JobInvoice(
      invoiceNumber: '1',
      shopName: 'Shop',
      customerName: 'Anil',
      registration: 'MH02 ZZ 8030',
      vehicleName: 'Swift',
      description: 'Headlight',
      totalPaise: 50000,
      businessDate: '2026-12-12');

  test('Uses latest records and only lists approved items', () {
    final quote = job.copyWith(stage: 'WAITING_APPROVAL', estimates: [
      {
        'lines': [
          {'description': 'Light', 'quantity': 1},
          {'description': 'Tyres', 'quantity': 2}
        ],
        'decisions': ['ACCEPTED', 'DEFERRED'],
        'approvedTotalPaise': 50000
      }
    ]);
    expect(quote.approvedWork, ['Light']);
    expect(quote.nextStep, RepairStep.start);
    expect(
        quote.copyWith(estimates: [
          {'decisions': null},
          ...quote.estimates
        ]).nextStep,
        RepairStep.approval);
    expect(
        quote.copyWith(estimates: [
          {
            'decisions': ['DECLINED'],
            'approvedTotalPaise': 0
          }
        ]).nextStep,
        RepairStep.revise);
    expect(
        job.copyWith(stage: 'READY_FOR_DELIVERY', qualityChecks: [
          {
            'checks': [
              {'passed': false}
            ]
          },
          ...passed
        ]).nextStep,
        RepairStep.recheck);
  });

  test('Separates balances, physical delivery, and job closure', () {
    final ready =
        job.copyWith(stage: 'READY_FOR_DELIVERY', qualityChecks: passed, invoice: invoice);
    expect(ready.nextStep, RepairStep.collect);
    expect(ready.copyWith(paidPaise: 25000).nextStep, RepairStep.collect);
    expect(ready.copyWith(paidPaise: 50000).nextStep, RepairStep.handover);
    final handed = ready.copyWith(handover: {'recipient': 'Anil'});
    expect(handed.nextStep, RepairStep.close);
    expect(handed.hasBalance, isTrue);
    expect(handed.copyWith(stage: 'DELIVERED_AND_CLOSED').nextStep, RepairStep.done);
  });

  testWidgets('Retry after a lost response advances the job only once', (tester) async {
    final repo = _LostResponseRepository();
    await tester.pumpWidget(ProviderScope(
        overrides: [syntheticWorkshopRepositoryProvider.overrideWithValue(repo)],
        child: const ClassicAutomotiveApp()));
    await tester.pumpAndSettle();
    Future<void> hit(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final before = (await repo.fetchJobDetail('job_demo_184')).job;
    await hit(find.text('Late'));
    await hit(find.text(before.registrationDisplay));
    await hit(find.byKey(const ValueKey('repair-next')));
    expect(find.byKey(const ValueKey('repair-next')), findsNothing);
    await hit(find.text('Retry status update'));
    expect(repo.attempts, [repo.attempts.first, repo.attempts.first]);
    expect(find.text('Repairs finished'), findsOneWidget);
    final after = (await repo.fetchJobDetail(before.id)).job;
    expect(after.stageRevision, before.stageRevision + 1);
    expect(after.stage, 'WORK_IN_PROGRESS');
  });

  testWidgets('Check in, inspect, quote, approve, pause, repair, recheck, pay and deliver',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = SyntheticWorkshopRepository(startAsOwner: true);
    await tester.pumpWidget(ProviderScope(
        overrides: [syntheticWorkshopRepositoryProvider.overrideWithValue(repo)],
        child: const ClassicAutomotiveApp()));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6));
    final action = find.byKey(const ValueKey('repair-next'));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 6));
      await tester.tap(finder);
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 6));
    }

    Future<void> pick(String label) => tap(find.text(label).last);
    Future<void> fill(String label, String text) async {
      final field = find.widgetWithText(TextField, label).last;
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 6));
    }

    Future<void> next(String label) async {
      expect(find.descendant(of: action, matching: find.text(label)), findsOneWidget,
          reason: label);
      await tap(action);
    }

    await pick('New job');
    await fill('Vehicle number *', job.registrationDisplay);
    await fill('Make and model *', job.makeModel);
    await fill('Customer name (optional)', job.customerName);
    await fill('Work needed *', 'Replace headlight');
    await pick('1/2');
    await pick('Create job card');
    final id = (await repo.searchJobs(shopId: 'shop_1', query: '8030')).single.id;
    Future<JobItem> current() async => (await repo.fetchJobDetail(id)).job;
    await next('Inspect vehicle');
    await tap(find.byKey(const ValueKey('Front body condition')));
    await pick('OK');
    await pick('Save inspection');
    expect((await current()).stage, 'INSPECTION_AND_ESTIMATE');
    await next('Create estimate');
    await fill('Work or part', 'Headlight fitting');
    await fill('Unit price (₹)', '500');
    await pick('Save estimate');
    expect((await current()).stage, 'WAITING_APPROVAL');
    await next('Record customer decision');
    await pick('Approve');
    await pick('Save decision');
    await next('Start repairs');
    await pick('Staff work & parts');
    await pick('Back to job');
    await pick('Waiting for parts');
    expect((await current()).stage, 'WAITING_FOR_PARTS');
    await next('Parts received · Resume work');
    await next('Repairs finished');
    await next('Record final check');
    await fill('What did you check?', 'Beam alignment');
    await pick('Failed');
    await pick('Save result');
    await next('Check again');
    await fill('What did you check?', 'Adjusted and tested');
    await pick('Passed');
    await pick('Save result');
    await next('Mark ready for pickup');
    await next('Make bill');
    await tap(find.ancestor(of: find.text('Make bill'), matching: find.byType(FilledButton)).last);
    expect((await current()).invoice?.totalPaise, 50000);
    await next('Collect (₹500)');
    await fill('Cash amount (₹)', '200');
    await pick('Save receipt · ₹200');
    expect((await current()).balanceDuePaise, 30000);
    await next('Collect (₹300)');
    await pick('UPI');
    await pick('Save receipt · ₹300');
    expect((await current()).balanceDuePaise, 0);
    await next('Record delivery');
    await pick('Use Anil');
    await pick('Not applicable');
    await pick('Confirm delivery');
    expect((await current()).handover?['recipient'], 'Anil');
    await next('Close job');
    expect((await current()).stage, 'DELIVERED_AND_CLOSED');
    expect(find.text('Job closed'), findsOneWidget);
    expect(find.byKey(const ValueKey('repair-next')), findsNothing);
    await pick('Done');
    expect(find.text('Job closed'), findsNothing);
    expect((await repo.fetchOverview(shopId: 'shop_1')).jobs.any((item) => item.id == id), isFalse);
  });
}
