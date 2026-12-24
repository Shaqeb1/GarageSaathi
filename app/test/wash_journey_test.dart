import 'package:classic_automotive/data/models.dart';
import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/features/wash/wash_guide.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LostReceipt extends SyntheticWorkshopRepository {
  _LostReceipt() : super(startAsOwner: false);
  final keys = <String>[];
  @override
  Future<void> recordWashPayment(
      {required String washId,
      required List<PaymentTender> tenders,
      required String idempotencyKey}) async {
    keys.add(idempotencyKey);
    await super.recordWashPayment(washId: washId, tenders: tenders, idempotencyKey: idempotencyKey);
    if (keys.length == 1) throw Exception('Response lost');
  }
}

class _LostStage extends SyntheticWorkshopRepository {
  _LostStage() : super(startAsOwner: false);
  final attempts = <(String, int)>[];
  @override
  Future<WashOrder> advanceWashStage(String washId,
      {required int expectedStageIndex, required String idempotencyKey}) async {
    attempts.add((idempotencyKey, expectedStageIndex));
    final saved = await super.advanceWashStage(washId,
        expectedStageIndex: expectedStageIndex, idempotencyKey: idempotencyKey);
    if (attempts.length == 1) throw Exception('Lost stage response');
    return saved;
  }
}

void main() {
  late WidgetTester tester;
  late SyntheticWorkshopRepository repo;
  Future<void> settle() async {
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6));
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await settle();
    await tester.tap(finder);
    await settle();
    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      await tester.pump(const Duration(seconds: 3));
      await settle();
    }
  }

  Future<void> pick(String label) => tap(find.text(label).first);
  Future<void> fill(String label, String text) async {
    final field = find.widgetWithText(TextField, label).last;
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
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
    await pick('Wash');
  }

  Future<List<WashOrder>> queue() => repo.fetchWashes(shopId: 'shop_1');
  Future<WashOrder> current(String plate) async =>
      (await queue()).singleWhere((item) => item.registrationDisplay == plate);
  Future<void> advance(String id, String label) async {
    final action = find.byKey(ValueKey('wash-next-$id'));
    expect(find.descendant(of: action, matching: find.text(label)), findsOneWidget, reason: label);
    await tap(action);
  }

  testWidgets('Check in with extras, wash, split cash and UPI, confirm handover and find history',
      (t) async {
    await launch(t);
    const plate = 'MH02 ZZ 8123';
    await pick('New wash');
    await fill('Vehicle number *', plate);
    await pick('Exterior wash');
    await pick('Interior vacuum · +₹250');
    await pick('Check in · ₹600');
    final order = await current(plate);
    expect(order.addOns.single['name'], 'Interior vacuum');
    expect(order.amountPaise, 60000);
    expect(order.stageIndex, 0);
    await advance(order.id, 'Start wash');
    expect((await current(plate)).stageIndex, 1);
    await advance(order.id, 'Mark ready');
    expect((await current(plate)).stageIndex, 2);
    await advance(order.id, 'Collect ₹600');
    await pick('Split');
    await fill('Cash (₹)', '200');
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'UPI (₹)')).controller!.text,
        '400.00');
    await pick('Save receipt · ₹600');
    expect((await current(plate)).stageIndex, 2);
    expect((await current(plate)).balanceDuePaise, 0);
    final receipts = await repo.fetchWashPayments(order.id);
    expect(receipts.map((r) => r['amountPaise']), [20000, 40000]);
    expect(receipts.map((r) => r['mode']), ['CASH', 'UPI_SHOP_QR']);
    await pick('Confirm delivery');
    expect((await queue()).any((w) => w.id == order.id), isFalse);
    await tester.drag(find.byType(ListView).last, const Offset(0, 800));
    await settle();
    await pick('Wash history');
    expect(find.text(plate), findsOneWidget);
    await fill('Search vehicle number', '8123');
    await pick(plate);
    expect(find.text('Wash receipts · ₹600 total'), findsOneWidget);
  });

  testWidgets('Pay early without skipping wash or handover and use the sedan shop price',
      (t) async {
    await launch(t);
    const plate = 'MH02 ZA 8802';
    await pick('New wash');
    await fill('Vehicle number *', plate);
    await pick('Hatchback');
    await pick('Sedan');
    await pick('Full wash');
    await pick('Check in · ₹750');
    final order = await current(plate);
    expect(order.segment, 'SEDAN');
    expect(order.amountPaise, 75000);
    await tap(find.descendant(
        of: find.byKey(ValueKey(order.id)), matching: find.byTooltip('Wash options')));
    await pick('Collect now · ₹750');
    await pick('Save receipt · ₹750');
    expect((await current(plate)).nextStep, WashStep.start);
    await advance(order.id, 'Start wash');
    await advance(order.id, 'Mark ready');
    await advance(order.id, 'Record delivery');
    await pick('Confirm delivery');
    expect(await repo.fetchWashPayments(order.id), hasLength(1));
    expect((await queue()).any((w) => w.id == order.id), isFalse);
  });

  testWidgets('Partial cash stays due after handover and can be settled later by UPI', (t) async {
    await launch(t);
    const plate = 'MH02 GK 3217';
    final order = await current(plate);
    await advance(order.id, 'Mark ready');
    await advance(order.id, 'Collect ₹750');
    await fill('Cash (₹)', '250');
    await pick('Save receipt · ₹250');
    expect((await current(plate)).balanceDuePaise, 50000);
    expect(find.text('Confirm delivery'), findsNothing);
    final card = find.byKey(ValueKey(order.id));
    await tap(find.descendant(of: card, matching: find.byTooltip('Wash options')));
    await pick('Deliver with balance due');
    expect(find.textContaining('₹500 will stay unpaid'), findsOneWidget);
    await pick('Deliver with balance due');
    expect((await current(plate)).stageIndex, 3);
    await advance(order.id, 'Collect ₹500');
    await pick('UPI');
    await pick('Save receipt · ₹500');
    expect(find.text('Confirm delivery'), findsNothing);
    expect((await queue()).any((w) => w.id == order.id), isFalse);
  });

  testWidgets('Complimentary check-in requires a reason and skips collection', (t) async {
    await launch(t, width: 320, scale: 1.25);
    const plate = 'MH02 ZZ 8212';
    await pick('New wash');
    await fill('Vehicle number *', plate);
    await pick('More options');
    await pick('Complimentary wash');
    await pick('Check in · No charge');
    expect(find.text('Enter a reason for the free wash.'), findsOneWidget);
    await fill('Reason for free wash *', 'Loyalty reward');
    await pick('Check in · No charge');
    final order = await current(plate);
    expect(order.amountPaise, 0);
    await advance(order.id, 'Start wash');
    await advance(order.id, 'Mark ready');
    await advance(order.id, 'Record delivery');
    await pick('Confirm delivery');
    expect((await repo.fetchWashPayments(order.id)), isEmpty);
    expect((await queue()).any((w) => w.id == order.id), isFalse);
  });

  testWidgets('Unconfirmed wash start can only retry the same stage', (t) async {
    final repository = _LostStage();
    await launch(t, repository: repository);
    const plate = 'MH02 TT 2019';
    final wash = await current(plate);
    await advance(wash.id, 'Start wash');
    await advance(wash.id, 'Retry update');
    expect(repository.attempts, [repository.attempts.first, repository.attempts.first]);
    expect((await current(plate)).stageIndex, 1);
  });

  testWidgets('Retry of a lost receipt never collects twice or confirms handover', (t) async {
    final lost = _LostReceipt();
    await launch(t, repository: lost);
    final order = await current('MH02 GK 3217');
    await advance(order.id, 'Mark ready');
    await advance(order.id, 'Collect ₹750');
    await pick('Save receipt · ₹750');
    await pick('Retry receipt');
    expect(lost.keys, [lost.keys.first, lost.keys.first]);
    await pick('Cancel');
    expect(await repo.fetchWashPayments(order.id), hasLength(1));
    expect((await current(order.registrationDisplay)).nextStep, WashStep.deliver);
  });
}
