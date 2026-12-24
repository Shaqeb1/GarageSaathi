import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config/app_config.dart';
import 'core/l10n/app_localizations.dart';
import 'core/theme/classic_theme.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/cash/cash_screen.dart';
import 'features/customers/customer_screen.dart';
import 'features/followups/followups_screen.dart';
import 'features/appointments/appointments_screen.dart';
import 'features/tools/tools_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/wash/wash_catalog_screen.dart';
import 'features/followups/deferred_work_screen.dart';
import 'features/customers/customer_duplicates_screen.dart';
import 'features/stock/suppliers_screen.dart';
import 'features/jobs/job_detail_sheet.dart';
import 'features/shell/adaptive_shell.dart';
import 'features/stock/stock_screen.dart';
import 'features/stock/counter_sale_screen.dart';
import 'features/system/design_system_screen.dart';
import 'features/today/today_screen.dart';
import 'features/wash/wash_screen.dart';
import 'features/staff/staff_screen.dart';
import 'state/app_state.dart';
import 'state/auth_state.dart';
import 'widgets/quick_search.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment();
  if (!config.useSyntheticData && !config.useDevAuth) {
    await Firebase.initializeApp();
  }
  runApp(const ProviderScope(child: ClassicAutomotiveApp()));
}

class ClassicAutomotiveApp extends ConsumerWidget {
  const ClassicAutomotiveApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final config = ref.watch(appConfigProvider);
    final requiresSignIn = ref.watch(requiresSignInProvider);

    if (config.useSyntheticData) {
      final restoration = ref.watch(demoScenarioRestoreProvider);
      if (restoration.isLoading) {
        return MaterialApp(
          title: 'Classic Automotive',
          debugShowCheckedModeBanner: false,
          theme: ClassicTheme.build(),
          builder: ClassicTheme.motionAwareBuilder,
          home: const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      if (restoration.hasError) {
        return MaterialApp(
          title: 'Classic Automotive',
          debugShowCheckedModeBanner: false,
          theme: ClassicTheme.build(),
          builder: ClassicTheme.motionAwareBuilder,
          home: _DemoJournalRecoveryScreen(error: restoration.error!),
        );
      }
    }

    if (!config.useSyntheticData && !config.useDevAuth) {
      final authAsync = ref.watch(firebaseUserProvider);
      if (authAsync.isLoading) {
        return MaterialApp(
          title: 'Classic Automotive',
          debugShowCheckedModeBanner: false,
          theme: ClassicTheme.build(),
          builder: ClassicTheme.motionAwareBuilder,
          home: const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      if (requiresSignIn) {
        return MaterialApp(
          title: 'Classic Automotive',
          debugShowCheckedModeBanner: false,
          theme: ClassicTheme.build(),
          builder: ClassicTheme.motionAwareBuilder,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const SignInScreen(),
        );
      }
    }

    return _WorkshopApp(locale: locale);
  }
}

class _WorkshopApp extends ConsumerStatefulWidget {
  const _WorkshopApp({required this.locale});
  final Locale locale;

  @override
  ConsumerState<_WorkshopApp> createState() => _WorkshopAppState();
}

class _WorkshopAppState extends ConsumerState<_WorkshopApp> {
  // Keep the route stack across language and accessibility changes.
  late final _router = GoRouter(
    initialLocation: '/today',
    routes: [
      ShellRoute(
        builder: (context, state, child) => AdaptiveWorkshopShell(
          currentPath: state.uri.path,
          onOpenSearch: () => _showQuickSearch(context, ref),
          child: child,
        ),
        routes: [
          _workshopRoute(
            path: '/today',
            builder: (_, __) => const TodayScreen(),
          ),
          _workshopRoute(
            path: '/jobs',
            builder: (_, __) => const TodayScreen(jobsOnly: true),
          ),
          _workshopRoute(
            path: '/wash',
            builder: (_, __) => const WashScreen(),
          ),
          _workshopRoute(
            path: '/stock',
            builder: (_, __) => const StockScreen(),
          ),
          _workshopRoute(
            path: '/counter-sale',
            builder: (_, __) => const CounterSaleScreen(),
          ),
          _workshopRoute(
            path: '/cash',
            builder: (_, __) => const CashScreen(),
          ),
          _workshopRoute(
            path: '/staff',
            builder: (_, __) => const StaffScreen(),
          ),
          _workshopRoute(
            path: '/customers',
            builder: (_, __) => const CustomerScreen(),
          ),
          _workshopRoute(
            path: '/followups',
            builder: (_, __) => const FollowupsScreen(onCustomer:openCustomer),
          ),
          _workshopRoute(
            path: '/appointments',
            builder: (_, __) => const AppointmentsScreen(),
          ),
          _workshopRoute(
            path: '/tools',
            builder: (_, __) => const ToolsScreen(),
          ),
          _workshopRoute(
            path: '/reports',
            builder: (_, __) => const ReportsScreen(),
          ),
          _workshopRoute(
            path: '/wash-catalog',
            builder: (_, __) => const WashCatalogScreen(),
          ),
          _workshopRoute(
            path: '/deferred-work',
            builder: (_, __) => const DeferredWorkScreen(),
          ),
          _workshopRoute(
            path: '/customer-duplicates',
            builder: (_, __) => Consumer(builder: (context, ref, _) {
              final shop = ref.watch(selectedShopProvider);
              return CustomerDuplicatesScreen(
                key: ValueKey(shop),
                api: ref.watch(apiClientProvider),
                shopId: shop,
              );
            }),
          ),
          _workshopRoute(
            path: '/suppliers',
            builder: (_, __) => const SuppliersScreen(),
          ),
          _workshopRoute(
            path: '/staff-leave',
            builder: (_, __) => const StaffScreen(showLeave: true),
          ),
          _workshopRoute(
            path: '/system',
            builder: (_, __) => const DesignSystemScreen(),
          ),
        ],
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Classic Automotive',
      debugShowCheckedModeBanner: false,
      theme: ClassicTheme.build(),
      builder: ClassicTheme.motionAwareBuilder,
      locale: widget.locale,
      routerConfig: _router,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
    );
  }
}

GoRoute _workshopRoute({
  required String path,
  required Widget Function(BuildContext, GoRouterState) builder,
}) =>
    GoRoute(
      path: path,
      pageBuilder: (context, state) {
        final duration = ClassicMotion.effective(context, ClassicMotion.page);
        return CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: duration,
          reverseTransitionDuration: Duration.zero,
          child: Consumer(
            builder: (context, ref, _) => KeyedSubtree(
              key: ValueKey(ref.watch(demoWorkspaceRevisionProvider)),
              child: Material(color: ClassicColors.canvas, child: builder(context, state)),
            ),
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.disableAnimationsOf(context)) return child;
            final progress = animation.drive(CurveTween(curve: ClassicMotion.easeOut));
            return FadeTransition(
              opacity: progress,
              child: SlideTransition(
                position: progress.drive(Tween(begin: const Offset(0, .021), end: Offset.zero)),
                child: child,
              ),
            );
          },
        );
      },
    );

class _DemoJournalRecoveryScreen extends ConsumerWidget {
  const _DemoJournalRecoveryScreen({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.storage_rounded, size: 42, color: ClassicColors.danger),
                    const SizedBox(height: 16),
                    const Text('Local demo data could not be restored',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    const Text(
                        'The demo journal is kept separate from connected workshop data. Reset it to load the bundled starting records.'),
                    const SizedBox(height: 12),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Details'),
                      children: [SelectableText(error.toString())],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () async {
                        try {
                          await ref.read(syntheticWorkshopRepositoryProvider).resetDemoData();
                          ref.invalidate(demoScenarioRestoreProvider);
                        } catch (failure) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Could not reset local demo data: $failure')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset local demo data'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

void _showQuickSearch(BuildContext context, WidgetRef ref) {
  final shopId = ref.read(selectedShopProvider);
  final client = ref.read(apiClientProvider);
  final compact = MediaQuery.sizeOf(context).width < 600;
  final openerFocus = FocusManager.instance.primaryFocus;
  var selectingJob = false;

  void restoreFocus() {
    if (openerFocus != null && openerFocus.context != null && openerFocus.canRequestFocus) {
      openerFocus.requestFocus();
    }
  }

  Widget buildSearch(BuildContext routeContext) => QuickSearchDialog(
        shopId: shopId,
        client: client,
        compact: compact,
        onSelectJob: (job) {
          selectingJob = true;
          Navigator.of(routeContext).pop();
          showJobDetailSheet(context, ref, job: job).whenComplete(restoreFocus);
        },
      );

  if (compact) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      sheetAnimationStyle: AnimationStyle(
        duration: ClassicMotion.effective(context, ClassicMotion.panel),
        reverseDuration: ClassicMotion.effective(context, ClassicMotion.feedback),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: buildSearch(context),
      ),
    ).whenComplete(() {
      if (!selectingJob) restoreFocus();
    });
  } else {
    showDialog<void>(
      context: context,
      animationStyle: AnimationStyle(
        duration: ClassicMotion.effective(context, ClassicMotion.feedback),
        reverseDuration: ClassicMotion.effective(context, ClassicMotion.press),
      ),
      builder: (routeContext) => Dialog(child: buildSearch(routeContext)),
    ).whenComplete(() {
      if (!selectingJob) restoreFocus();
    });
  }
}
