import 'package:classic_automotive/data/models.dart';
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
    await pick('Stock');
  }

  Future<PartStockItem> part(String id) async =>
      (await repo.fetchStock(shopId: 'shop_1')).firstWhere((p) => p.id == id);
  testWidgets('Find a part by rack, receive and check the low list', (t) async {
    await launch(t);
    expect(find.text('Parts inventory'), findsOneWidget);
    final before = await part('stk_1');
    await tap(find.textContaining('Low stock  ').first);
    await fill('Name, code, rack or vehicle', before.rack);
    await pick(before.name);
    await pick('Receive stock');
    await fill('Quantity received (${before.unit})', '2.5');
    await pick('Add to stock');
    expect((await part('stk_1')).quantity, before.quantity + 2.5);
    expect(find.text(before.name), findsNothing);
  });
  testWidgets('Issue oil, mark used once and return the rest', (t) async {
    await launch(t);
    final oil = await part('stk_2');
    await fill('Name, code, rack or vehicle', oil.sku);
    await pick(oil.name);
    await pick('Issue or reserve for repair');
    final job = (await repo.searchJobs(shopId: 'shop_1')).firstWhere((j) => j.id == 'job_demo_184');
    await pick(job.registrationDisplay);
    await fill('Quantity (${oil.unit})', '1.75');
    await pick('Issue part');
    expect((await part(oil.id)).quantity, oil.quantity - 1.75);
    await pick('Mark used');
    await fill('Quantity (${oil.unit})', '1.25');
    await pick('Mark used');
    expect((await part(oil.id)).quantity, oil.quantity - 1.75);
    await pick('Return unused');
    await pick('All');
    await pick('Return unused');
    expect((await part(oil.id)).quantity, oil.quantity - 1.25);
  });

  testWidgets('Reorder the shortage, receive in two steps and return to supplier', (t) async {
    await launch(t);
    final pads = await part('stk_1');
    await pick(pads.name);
    await pick('Plan reorder');
    await pick('Supplier');
    await pick('Sharma Auto Spares');
    await pick('Create draft');
    await pick(pads.name);
    await pick('Mark ordered');
    await pick('Receive parts');
    expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Quantity received (${pads.unit})'))
            .controller!
            .text,
        '2');
    await fill('Quantity received (${pads.unit})', '1.25');
    await pick('Save receipt');
    expect((await part(pads.id)).quantity, pads.quantity);
    await pick('Review & add to stock');
    await pick('Add to stock');
    expect((await part(pads.id)).quantity, pads.quantity + 1.25);
    await pick('Return to supplier');
    await fill('Quantity to return (${pads.unit})', '0.25');
    await fill('Reason', 'Damaged');
    await pick('Continue');
    expect((await part(pads.id)).quantity, pads.quantity + 1);
  });
  testWidgets('Reserve, issue and use from the repair list', (t) async {
    await launch(t);
    final oil = await part('stk_2');
    await pick('Repairs');
    final job = (await repo.searchJobs(shopId: 'shop_1')).firstWhere((j) => j.id == 'job_demo_184');
    await pick(job.registrationDisplay);
    await pick('Issue or reserve');
    await fill('Find a part', oil.sku);
    await pick(oil.name);
    await pick('Reserve');
    await fill('Quantity (${oil.unit})', '2');
    await pick('Reserve');
    expect((await part(oil.id)).quantity, oil.quantity);
    expect((await part(oil.id)).available, oil.available - 2);
    await pick('Issue reserved');
    await pick('All');
    await pick('Issue reserved');
    expect((await part(oil.id)).quantity, oil.quantity - 2);
    expect((await part(oil.id)).reserved, oil.reserved);
  });
  testWidgets('Manager can find parts but cannot see costs or owner actions', (t) async {
    await launch(t,
        repository: SyntheticWorkshopRepository(startAsOwner: false), width: 350, scale: 1.15);
    expect(find.text('Parts inventory'), findsOneWidget);
    expect(find.text('Add part'), findsNothing);
    await fill('Name, code, rack or vehicle', 'BP-SWIFT-F');
    await pick('Front brake pad set');
    expect(find.textContaining('Cost '), findsNothing);
    await tap(find.byTooltip('Close').last);
    await pick('Purchases');
    expect(find.text('Buy for a vehicle'), findsNothing);
    expect(find.textContaining('Pay supplier'), findsNothing);
  });

  testWidgets('Add liquid stock and find it by vehicle', (t) async {
    await launch(t);
    await pick('Add part');
    await fill('Part name', 'Coolant');
    await fill('SKU / part number', 'CLT-1234');
    await fill('Unit (pcs, set, L)', 'L');
    await fill('Opening quantity', '1.25');
    await fill('Minimum quantity', '2');
    await fill('Selling price (₹)', '325.50');
    await pick('Rack, barcode & fitment');
    await fill('Vehicle fitment', 'Eeco van');
    await pick('Save');
    await fill('Name, code, rack or vehicle', 'Eeco');
    expect(find.text('Coolant'), findsOneWidget);
    expect(find.text('1.25 L available'), findsOneWidget);
    final added = (await repo.fetchStock(shopId: 'shop_1')).firstWhere((p) => p.sku == 'CLT-1234');
    expect(added.sellingPricePaise, 32550);
  });

  testWidgets('See which open repair holds a reserved part', (t) async {
    await launch(t);
    await pick('Front brake pad set');
    await pick('See related repairs');
    expect(find.textContaining('Front brake pad set · 1 set reserved'), findsOneWidget);
    expect(find.textContaining('0W-20 engine oil'), findsNothing);
  });
  testWidgets('Buying on supplier udhar and paying cash keeps the shelf separate', (t) async {
    await launch(t);
    final before = await repo.fetchCashSummary(shopId: 'shop_1');
    final count = (await repo.fetchStock(shopId: 'shop_1')).length;
    await pick('Purchases');
    await pick('Buy for a vehicle');
    await fill('Vehicle registration', 'MH02 DK 4281');
    await fill('Part name', 'Door handle');
    await fill('Vendor', 'City Parts');
    await fill('Bought by', 'Ravi');
    await fill('Purchase cost (₹)', '420');
    await fill('Customer price (₹)', '580');
    await pick('Save');
    await fill('Part, vehicle or supplier', 'City Parts');
    expect(find.text('Door handle'), findsOneWidget);
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise,
        before.expectedDrawerPaise);
    await tap(find.textContaining('Pay supplier ·').first);
    await fill('Amount (₹)', '120');
    await pick('Record payment');
    final orders = await repo.fetchExternalPurchases(shopId: 'shop_1');
    expect(orders.firstWhere((p) => p.vendorName == 'City Parts').vendorDuePaise, 30000);
    expect((await repo.fetchCashSummary(shopId: 'shop_1')).expectedDrawerPaise,
        before.expectedDrawerPaise - 12000);
    expect((await repo.fetchStock(shopId: 'shop_1')).length, count);
  });

  testWidgets('Order an existing part using litres and rupees', (t) async {
    await launch(t);
    await pick('Purchases');
    await pick('Supplier orders');
    await pick('New purchase order');
    await pick('Supplier *');
    await pick('Sharma Auto Spares');
    await pick('Stock part');
    await pick('0W-20 engine oil · OIL-0W20');
    await fill('Quantity (L)', '3.5');
    await fill('Unit cost (₹, optional)', '650.25');
    await pick('Create draft');
    final list = await repo.readStaff('purchase-orders', query: {'shop_id': 'shop_1'});
    final id = (list['purchaseOrders'] as List).first['id'];
    final data = await repo.readStaff('purchase-orders/$id', query: {'shop_id': 'shop_1'});
    final line = (data['purchaseOrder']['lines'] as List).single;
    expect(line['orderedQuantityMilli'], 3500);
    expect(line['unitCostPaise'], 65025);
    expect(line['sku'], 'OIL-0W20');
  });
}
