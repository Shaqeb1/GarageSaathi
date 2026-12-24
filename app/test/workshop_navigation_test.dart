import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<SyntheticWorkshopRepository> launch(WidgetTester tester,
      {bool owner = true, double width = 390, double scale = 1}) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = SyntheticWorkshopRepository(startAsOwner: owner);
    await tester.pumpWidget(ProviderScope(
        overrides: [syntheticWorkshopRepositoryProvider.overrideWithValue(repo)],
        child: const ClassicAutomotiveApp()));
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> hit(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder tab(String name) =>
      find.descendant(of: find.byType(NavigationBar), matching: find.text(name));

  testWidgets('Today opens the right queue, payment details and wash filters', (tester) async {
    await launch(tester);
    expect(find.text('Udhar pending'), findsNothing);
    await hit(tester, find.text('UPI'));
    expect(find.text('Udhar pending'), findsOneWidget);
    await hit(tester, find.text('Late'));
    expect(find.text('MH02 DK 4281'), findsOneWidget);
    expect(find.text('MH02 BP 1642'), findsNothing);
    await hit(tester, tab('Jobs'));
    expect(find.text('MH02 BP 1642'), findsOneWidget);
    await hit(tester, find.byTooltip('Filter jobs'));
    await hit(tester, find.byType(CheckedPopupMenuItem<int>).at(4));
    expect(find.text('MH02 DK 4281'), findsNothing);
    expect(find.text('MH03 CJ 9056'), findsOneWidget);
    await hit(tester, tab('Wash'));
    await hit(tester, find.byTooltip('Filter washes'));
    await hit(tester, find.byType(CheckedPopupMenuItem<int>).at(3));
    expect(find.textContaining('Waiting  '), findsOneWidget);
    await hit(tester, tab('Cash'));
    expect(find.text('Cash drawer'), findsOneWidget);
  });

  testWidgets('A walk-in job can be saved with the optional section closed', (tester) async {
    final repo = await launch(tester);
    await hit(tester, find.text('New job'));
    expect(find.text('Items left in the vehicle'), findsNothing);
    final inputs = find.byType(TextFormField);
    await tester.enterText(inputs.at(0), 'MH02 ZZ 7409');
    await tester.enterText(inputs.at(1), 'Suzuki Swift');
    await tester.enterText(inputs.at(3), 'Check headlights');
    await hit(tester, find.text('1/2'));
    await hit(tester, find.text('Create job card'));
    expect(find.text('Job card saved'), findsOneWidget);
    final results = await repo.searchJobs(shopId: 'shop_1', query: '7409');
    expect(results.single.complaintSummary, 'Check headlights');
    expect(results.single.estimatedTotalPaise, 0);
  });

  testWidgets('Invalid optional details are revealed on submit', (tester) async {
    await launch(tester);
    await hit(tester, find.text('New job'));
    await hit(tester, find.text('More details'));
    final meter = find.widgetWithText(TextFormField, 'Meter reading (km)');
    await tester.enterText(meter, '-5');
    await hit(tester, find.text('More details'));
    await hit(tester, find.text('Create job card'));
    expect(find.text('Enter a valid meter reading.'), findsOneWidget);
  });

  for (final owner in [true, false]) {
    testWidgets('More respects access and opens Settings for ${owner ? "owners" : "managers"}',
        (tester) async {
      await launch(tester, owner: owner);
      await hit(tester, tab('More'));
      expect(find.text('Check duplicate names'), owner ? findsOneWidget : findsNothing);
      await tester.drag(find.byKey(const ValueKey('/appointments')), const Offset(0, -510));
      await tester.pumpAndSettle();
      expect(find.text('Reports'), owner ? findsOneWidget : findsNothing);
      await hit(tester, find.text('Settings'));
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Page and tab accents'), findsNothing);
      await hit(tester, find.text('हिन्दी'));
      await hit(tester, tab('आज'));
      expect(find.text('चालू जॉब'), findsOneWidget);
    });
  }

  testWidgets('Daily actions remain accessible with large text on a small phone', (tester) async {
    await launch(tester, width: 320, scale: 1.5);
    await hit(tester, find.text('New job'));
    expect(find.text('New job card'), findsOneWidget);
    await hit(tester, find.byTooltip('Close'));
    await hit(tester, tab('Jobs'));
    expect(find.byTooltip('Filter jobs'), findsOneWidget);
  });
}
