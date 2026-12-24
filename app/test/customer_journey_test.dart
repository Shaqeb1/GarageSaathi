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
    await pick('Customers');
  }

  Future<List<dynamic>> calls() async =>
      (await repo.readStaff('followups', query: {'shop_id': 'shop_1'}))['followups'] as List;
  const search = 'Name, plate, model or last 4';

  testWidgets('Live search, service history and customer details stay together', (t) async {
    await launch(t);
    await fill(search, '7124');
    expect(find.text('MH02 EF 7124'), findsOneWidget);
    expect(find.text('MH02 DK 4281'), findsNothing);
    await fill(search, 'mh02dk4281');
    await pick('MH02 DK 4281');
    expect(find.textContaining('Service history ·'), findsOneWidget);
    expect(find.textContaining('· #184'), findsOneWidget);
    await tap(find.widgetWithText(ListTile, 'Ravi Mehta (Demo)').last);
    expect(find.text('Phone ending 4281'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    await tap(find.byTooltip('Back').last);
    await tap(find.textContaining('· #184').last);
    expect(find.text('Payments & job history'), findsOneWidget);
  });

  testWidgets('Plan, move and close a linked vehicle callback', (t) async {
    await launch(t);
    await fill(search, 'Swift');
    await pick('MH02 DK 4281');
    await pick('Follow up');
    await pick('Check repair');
    await pick('Tomorrow');
    await pick('Save follow-up');
    final created = (await calls()).firstWhere((r) => r['note'] == 'Check repair');
    expect(created['registration'], 'MH02 DK 4281');
    expect(created['vehicleId'], 'demo-vehicle-job_demo_184');
    expect(created['customerId'], isNotNull);
    expect(created['dueDate'], '2026-12-13');
    expect(find.text('Check repair'), findsOneWidget);
    await tap(find.byTooltip('Close profile').last);
    await pick('Follow-ups');
    await fill('Name, vehicle or reminder', 'Check repair');
    await pick('Reschedule');
    await pick('Next week');
    await pick('Reschedule');
    expect((await calls()).firstWhere((r) => r['id'] == created['id'])['dueDate'], '2026-12-19');
    await pick('Log result');
    await pick('Contacted');
    await pick('Save outcome');
    expect((await calls()).firstWhere((r) => r['id'] == created['id'])['status'], 'DONE');
    await pick('Done');
    expect(find.text('Contacted'), findsOneWidget);
  });

  testWidgets('Pay part of a repair bill and keep old udhar separate', (t) async {
    await launch(t);
    final before = await repo.fetchCashSummary(shopId: 'shop_1');
    await fill(search, '8810');
    await pick('MH02 AN 8810');
    expect(find.textContaining('#174'), findsWidgets);
    await pick('Collect payment');
    await fill('Cash amount (₹)', '1200');
    await pick('Save receipt · ₹1,200');
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise,
        before.expectedDrawerPaise + 120000);
    expect(find.text('₹2,000 pending'), findsWidgets);
    await tap(find.byTooltip('Close profile').last);
    await pick('Payments');
    await fill('Name, vehicle or job number', 'Meera');
    await pick('Collect payment');
    await pick('UPI');
    await pick('Save receipt · ₹800');
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).pendingDuesPaise,
        before.pendingDuesPaise - 200000);
  });
  testWidgets('Manager on a small phone can find customers and plan a call without owner editing',
      (t) async {
    await launch(t,
        repository: SyntheticWorkshopRepository(startAsOwner: false), width: 350, scale: 1.15);
    await pick('By customer');
    await fill('Name, plate or last 4 digits', 'Ravi');
    await pick('Ravi Mehta (Demo)');
    expect(find.text('Edit profile'), findsNothing);
    await pick('Follow up');
    await fill('Reminder / reason', 'Check pickup');
    await pick('Save follow-up');
    expect(find.text('Check pickup'), findsOneWidget);
  });

  testWidgets('A new owner sees the service history without inheriting old bills or callbacks',
      (t) async {
    final shop = SyntheticWorkshopRepository(startAsOwner: true);
    await shop.writeStaff('vehicles/demo-vehicle-job_demo_184/ownership',
        body: {
          'shopId': 'shop_1',
          'expectedRevision': 0,
          'newOwnerName': 'Nisha Shah',
          'effectiveDate': '2026-12-12',
          'reason': 'Vehicle sold'
        },
        idempotencyKey: 'directory-ownership-test');
    await launch(t, repository: shop);
    await fill(search, 'MH02DK4281');
    expect(find.text('Nisha Shah'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing);
    await pick('MH02 DK 4281');
    expect(find.textContaining('· #184'), findsOneWidget);
    expect(find.text('Collect payment'), findsNothing);
    expect(find.text('Open follow-ups'), findsNothing);
    await tap(find.byTooltip('Close profile'));
    await pick('By customer');
    await fill('Name, plate or last 4 digits', 'Ravi');
    await pick('Ravi Mehta (Demo)');
    expect(find.text('Collect payment'), findsOneWidget);
    expect(find.text('Open follow-ups'), findsOneWidget);
  });
  testWidgets('A callback links to its contact and the service reminder list is accessible',
      (t) async {
    await launch(t);
    await pick('Follow-ups');
    await pick('Due now 1');
    await pick('Ravi Mehta (Demo)');
    expect(find.text('Phone ending 4281'), findsOneWidget);
    await tap(find.byTooltip('Close profile'));
    await pick('Service due');
    expect(find.widgetWithText(TextField, 'Customer or vehicle number'), findsOneWidget);
  });
}
