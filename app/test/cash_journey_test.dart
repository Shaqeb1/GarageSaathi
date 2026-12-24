import 'package:classic_automotive/data/models.dart';
import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LostClose extends SyntheticWorkshopRepository {
  _LostClose() : super(startAsOwner: true);
  final attempts = <(String, int, String?)>[];
  @override
  Future<void> saveCashClosing(
      {required String shopId,
      required String businessDate,
      required int countedPaise,
      String? note,
      required String idempotencyKey}) async {
    attempts.add((idempotencyKey, countedPaise, note));
    await super.saveCashClosing(
        shopId: shopId,
        businessDate: businessDate,
        countedPaise: countedPaise,
        note: note,
        idempotencyKey: idempotencyKey);
    if (attempts.length == 1) throw Exception('Response lost');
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
    await pick('Cash');
  }

  Future<CashRegisterSummary> current() => repo.fetchCashSummary(shopId: 'shop_1');

  testWidgets('Record expenses, owner pickup, cash and UPI udhar, reconcile and close', (t) async {
    await launch(t);
    final initial = await current();
    expect(find.text('₹24,850'), findsOneWidget);
    expect(find.text('₹16,940'), findsOneWidget);
    await pick('Add expense');
    await fill('Amount (₹)', '120');
    await pick('Tea');
    await pick('Save expense · ₹120');
    await pick('Add expense');
    await pick('Owner pickup');
    await fill('Amount (₹)', '1000');
    await pick('Save pickup · ₹1,000');
    final spent = await current();
    expect(spent.cashExpensesPaise, initial.cashExpensesPaise + 12000);
    expect(spent.ownerPickupPaise, 100000);
    expect(spent.expectedDrawerPaise, 1582000);
    await pick('Cash expenses');
    expect(find.text('Tea'), findsOneWidget);
    await pick('Done');
    await pick('Udhar pending');
    await fill('Name, vehicle or job number', 'Meera');
    await pick('Collect ₹800');
    await fill('Cash amount (₹)', '300');
    await pick('Save receipt · ₹300');
    expect(find.text('Collect ₹500'), findsOneWidget);
    expect((await current()).expectedDrawerPaise, 1612000);
    await fill('Name, vehicle or job number', '8810');
    await pick('Collect ₹3,200');
    await pick('UPI');
    await pick('Save receipt · ₹3,200');
    final paid = await current();
    expect(paid.expectedDrawerPaise, 1612000);
    expect(paid.upiCollectedPaise, initial.upiCollectedPaise + 320000);
    expect(paid.pendingDuesPaise, initial.pendingDuesPaise - 350000);
    await pick('Back to accounts');
    await pick('Today’s collections');
    expect(find.textContaining('Meera Desai'), findsWidgets);
    await pick('Done');
    await pick('Drawer activity');
    await pick('Close day');
    await fill('Cash counted (₹)', '16100');
    expect(find.text('Short by ₹20'), findsOneWidget);
    await pick('Review totals');
    expect((await current()).closedAt, isNull);
    await pick('Edit count');
    await fill('Cash counted (₹)', '16120');
    expect(find.text('Cash matches'), findsOneWidget);
    await pick('Review totals');
    await pick('Confirm day close');
    expect((await current()).countedClosingPaise, 1612000);
    expect(find.text('Day closed'), findsOneWidget);
    expect(find.text('Add expense'), findsNothing);
    expect(find.text('Close day'), findsNothing);
    await pick('Udhar pending');
    expect(find.textContaining('Collect ₹'), findsNothing);
  });

  testWidgets('A changed drawer returns to count before closing and a lost close retries safely',
      (t) async {
    final lost = _LostClose();
    await launch(t, repository: lost);
    await pick('Close day');
    await fill('Cash counted (₹)', '16940');
    await pick('Review totals');
    await repo.logCashExpense(
        shopId: 'shop_1',
        amountPaise: 1000,
        description: 'Tea',
        isOwnerPickup: false,
        idempotencyKey: 'other-staff');
    await pick('Confirm day close');
    expect(find.textContaining('The drawer changed'), findsOneWidget);
    expect(lost.attempts, isEmpty);
    await fill('Cash counted (₹)', '16930');
    await fill('Note (optional)', 'Recounted');
    await pick('Review totals');
    await pick('Confirm day close');
    await pick('Retry same close');
    expect(lost.attempts, [lost.attempts.first, lost.attempts.first]);
    expect((await current()).countedClosingPaise, 1693000);
    expect(find.text('Recounted'), findsOneWidget);
  });

  testWidgets(
      'Managers have no owner pickup, owner receipts or old balance creation on small phones',
      (t) async {
    await launch(t,
        repository: SyntheticWorkshopRepository(startAsOwner: false), width: 320, scale: 1.3);
    await pick('Today’s collections');
    expect(find.text('Daily receipts'), findsNothing);
    await pick('Add expense');
    expect(find.text('Owner pickup'), findsNothing);
    await fill('Amount (₹)', '0');
    await pick('Save expense · ₹0');
    expect(find.textContaining('Enter a description'), findsOneWidget);
    await tap(find.byTooltip('Close').last);
    await pick('Udhar pending');
    expect(find.text('Add old udhar'), findsNothing);
  });

  testWidgets('Combined shops show totals without an active drawer', (t) async {
    await launch(t);
    await pick('Shop 1');
    await pick('All shops');
    expect(find.text('Add expense'), findsNothing);
    expect(find.text('Close day'), findsNothing);
    expect(find.textContaining('Choose a shop above'), findsOneWidget);
    await pick('Udhar pending');
    expect(find.textContaining('Collect ₹'), findsNothing);
    expect(find.text('Add old udhar'), findsNothing);
    expect(find.textContaining('Select a shop to collect'), findsOneWidget);
  });

  testWidgets('An old balance without registration can be found by name and collected', (t) async {
    await launch(t);
    final initial = await current();
    await pick('Udhar pending');
    await pick('Add old udhar');
    await fill('Customer name', 'Neel');
    await fill('Amount due (₹)', '175');
    await pick('Save udhar');
    expect((await current()).pendingDuesPaise, initial.pendingDuesPaise + 17500);
    await fill('Name, vehicle or job number', 'Neel');
    await pick('Collect ₹175');
    expect(find.text('Neel'), findsWidgets);
    await pick('Bank transfer');
    await pick('Save receipt · ₹175');
    expect((await current()).bankCollectedPaise, initial.bankCollectedPaise + 17500);
    expect((await current()).pendingDuesPaise, initial.pendingDuesPaise);
    expect((await current()).expectedDrawerPaise, initial.expectedDrawerPaise);
  });
}
