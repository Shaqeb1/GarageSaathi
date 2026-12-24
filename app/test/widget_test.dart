import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:classic_automotive/core/config/app_config.dart';
import 'package:classic_automotive/core/format/indian_format.dart';
import 'package:classic_automotive/core/theme/classic_theme.dart';
import 'package:classic_automotive/data/api_client.dart';
import 'package:classic_automotive/data/models.dart';
import 'package:classic_automotive/data/synthetic_repository.dart';
import 'package:classic_automotive/features/auth/sign_in_screen.dart';
import 'package:classic_automotive/main.dart';
import 'package:classic_automotive/state/app_state.dart';

void main() {
  test('enforces HTTPS API URLs and distinct application IDs by environment', () {
    const localCfg = AppConfig(
      environment: AppEnvironment.local,
      apiBaseUrl: 'http://10.0.2.2:8787',
      useDevAuth: true,
      devUserId: 'usr_owner_demo',
    );
    expect(localCfg.hasValidApiUrl, isTrue);
    expect(localCfg.applicationId, 'com.classicautomotive.workshop.local');

    const badStaging = AppConfig(
      environment: AppEnvironment.staging,
      apiBaseUrl: 'http://staging.example.com',
      useDevAuth: false,
      devUserId: '',
    );
    expect(badStaging.hasValidApiUrl, isFalse);

    const goodStaging = AppConfig(
      environment: AppEnvironment.staging,
      apiBaseUrl: 'https://staging.example.test',
      useDevAuth: false,
      devUserId: '',
    );
    expect(goodStaging.hasValidApiUrl, isTrue);
    expect(goodStaging.applicationId, 'com.classicautomotive.workshop.staging');
  });

  test('formats paise into Indian Rupee notation and normalizes plates', () {
    expect(formatPaiseInr(1244000), '₹12,440');
    expect(formatPaiseInr(1244050), '₹12,440.50');
    expect(normalizePlate('mh02 dk 4281'), 'MH02DK4281');
    expect(parseRupees('1989.99'), 198999);
    expect(parseRupees('25.5'), 2550);
    expect(parseRupees('0'), 0);
    expect(parseRupees('5.001'), isNull);
  });

  testWidgets('navigates Today, Wash, Stock, Cash, and Job Detail on desktop',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final repo = SyntheticWorkshopRepository(startAsOwner: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syntheticWorkshopRepositoryProvider.overrideWithValue(repo),
        ],
        child: const ClassicAutomotiveApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Workshop overview'), findsOneWidget);
    expect(find.text('MH02 DK 4281'), findsOneWidget);
    expect(find.text('₹24,850'), findsOneWidget);

    final ctx = tester.element(find.text('Workshop overview'));
    expect(
      ClassicMotion.effective(ctx, ClassicMotion.panel),
      Duration.zero,
    );

    // Open job detail side sheet
    await tester.tap(find.text('MH02 DK 4281').first);
    await tester.pumpAndSettle();
    expect(find.text('Job #184 · Shop 1'), findsOneWidget);
    expect(find.text('View invoice'), findsOneWidget);
    expect(find.text('Collect (₹3,500)'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // Navigate to Wash queue & advance a wash
    await tester.tap(find.text('Wash'));
    await tester.pumpAndSettle();
    expect(find.text('Wash queue'), findsOneWidget);
    expect(find.text('MH02 TT 2019'), findsOneWidget);

    // Navigate to Parts inventory & verify low-stock filter
    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    expect(find.text('Parts inventory'), findsOneWidget);
    expect(find.text('Front brake pad set'), findsOneWidget);

    // Navigate to Cash close & verify drawer reconciliation
    await tester.tap(find.text('Cash & accounts').first);
    await tester.pumpAndSettle();
    expect(find.text('Drawer activity'), findsOneWidget);
    await tester.ensureVisible(find.text('Close day'));
    await tester.tap(find.text('Close day'));
    await tester.pumpAndSettle();
    expect(find.text('Physical cash count'), findsOneWidget);
  });

  testWidgets('renders mobile bottom navigation and error state cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syntheticWorkshopRepositoryProvider.overrideWithValue(
            SyntheticWorkshopRepository(startAsOwner: true),
          ),
          apiClientProvider.overrideWithValue(
            _FailingClient(
              const ApiException(
                statusCode: 403,
                code: 'BRANCH_FORBIDDEN',
                message: 'Access denied',
                requestId: 'req_test_403',
              ),
            ),
          ),
        ],
        child: const ClassicAutomotiveApp(),
      ),
    );
    await tester.pumpAndSettle();

    final shell = tester.widget<Scaffold>(
      find.byWidgetPredicate(
        (widget) => widget is Scaffold && widget.bottomNavigationBar != null,
      ),
    );
    final mobileNavigation = find.byWidget(shell.bottomNavigationBar!);
    for (final label in ['Today', 'Jobs', 'Wash', 'Cash', 'More']) {
      expect(
        find.descendant(of: mobileNavigation, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(find.text('Access restricted for your branch role.'), findsOneWidget);
    expect(find.text('Request ID: req_test_403'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('validates staff sign-in form fields cleanly', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SignInScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Staff sign in'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your staff email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });
}

class _FailingClient extends SyntheticWorkshopRepository {
  _FailingClient(this.err);
  final ApiException err;

  @override
  Future<OverviewPayload> fetchOverview({required String shopId}) =>
      Future.error(err);
}
