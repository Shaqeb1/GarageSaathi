import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../data/api_client.dart';
import '../data/demo_journal_store.dart';
import '../data/models.dart';
import '../data/synthetic_repository.dart';

final appConfigProvider = Provider<AppConfig>((ref) => AppConfig.fromEnvironment());

final firebaseUserProvider = StreamProvider<User?>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useSyntheticData || config.useDevAuth) {
    return Stream.value(null);
  }
  return FirebaseAuth.instance.authStateChanges();
});

class DemoOwnerRoleNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void setOwner(bool isOwner) {
    if (state == isOwner) return;
    state = isOwner;
    ref.read(syntheticWorkshopRepositoryProvider).setOwnerRole(isOwner);
    if (!isOwner) {
      ref.read(selectedShopProvider.notifier).setShop(ref.read(demoManagerShopProvider));
    }
    ref.invalidate(bootstrapProvider);
    ref.invalidate(overviewProvider);
    ref.invalidate(openJobsProvider);
    ref.invalidate(washesProvider);
    ref.invalidate(stockProvider);
    ref.invalidate(externalPurchasesProvider);
    ref.invalidate(cashSummaryProvider);
    ref.invalidate(udharDuesProvider);
    ref.read(demoWorkspaceRevisionProvider.notifier).bump();
  }

  void restore(bool isOwner) => state = isOwner;
}

final demoOwnerRoleProvider =
    NotifierProvider<DemoOwnerRoleNotifier, bool>(DemoOwnerRoleNotifier.new);

final demoJournalStoreProvider = Provider<DemoJournalStore>((ref) => DemoJournalStore());

class DemoPersistenceErrorNotifier extends Notifier<Object?> {
  @override
  Object? build() => null;

  void setError(Object? error) => state = error;
}

final demoPersistenceErrorProvider =
    NotifierProvider<DemoPersistenceErrorNotifier, Object?>(DemoPersistenceErrorNotifier.new);

final syntheticWorkshopRepositoryProvider = Provider<SyntheticWorkshopRepository>((ref) {
  return SyntheticWorkshopRepository(
    startAsOwner: true,
    persistenceStore: ref.watch(demoJournalStoreProvider),
    onPersistenceErrorChanged: (error) =>
        ref.read(demoPersistenceErrorProvider.notifier).setError(error),
  );
});

class DemoManagerShopNotifier extends Notifier<String> {
  @override
  String build() => ref.read(syntheticWorkshopRepositoryProvider).managerShopId;

  void setShop(String shopId) {
    ref.read(syntheticWorkshopRepositoryProvider).setManagerShopId(shopId);
    if (state == shopId) return;
    state = shopId;
    if (!ref.read(demoOwnerRoleProvider)) {
      ref.read(selectedShopProvider.notifier).setShop(shopId);
      ref.invalidate(bootstrapProvider);
      ref.invalidate(overviewProvider);
      ref.invalidate(openJobsProvider);
      ref.invalidate(washesProvider);
      ref.invalidate(stockProvider);
      ref.invalidate(externalPurchasesProvider);
      ref.invalidate(cashSummaryProvider);
      ref.invalidate(udharDuesProvider);
      ref.read(demoWorkspaceRevisionProvider.notifier).bump();
    }
  }

  void restore(String shopId) => state = shopId;
}

/// Selects which branch the simulated manager is assigned to.
final demoManagerShopProvider =
    NotifierProvider<DemoManagerShopNotifier, String>(DemoManagerShopNotifier.new);

class DemoWorkspaceRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Causes the active route to reload after a local branch, role, or data reset.
final demoWorkspaceRevisionProvider = NotifierProvider<DemoWorkspaceRevisionNotifier, int>(
  DemoWorkspaceRevisionNotifier.new,
);

final apiClientProvider = Provider<ClassicApiClient>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useSyntheticData) {
    return ref.watch(syntheticWorkshopRepositoryProvider);
  }
  final user = config.useDevAuth ? null : ref.watch(firebaseUserProvider).value;
  final client = HttpClassicApiClient(
    config: config,
    authTokenProvider: user?.getIdToken,
  );
  ref.onDispose(client.close);
  return client;
});

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() => const Locale('en', 'IN');

  void setLocale(Locale locale) {
    state = locale;
    if (ref.read(appConfigProvider).useSyntheticData) {
      ref.read(syntheticWorkshopRepositoryProvider).setDemoLocaleCode(locale.languageCode);
    }
  }

  void restore(Locale locale) => state = locale;
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);

class SelectedShopNotifier extends Notifier<String> {
  @override
  String build() => 'shop_1';

  void setShop(String shopId) {
    if (state == shopId) return;
    if (ref.read(appConfigProvider).useSyntheticData) {
      ref.read(syntheticWorkshopRepositoryProvider).setDemoSelectedShopId(shopId);
    }
    state = shopId;
    ref.read(demoWorkspaceRevisionProvider.notifier).bump();
  }

  void restore(String shopId) => state = shopId;
}

final selectedShopProvider =
    NotifierProvider<SelectedShopNotifier, String>(SelectedShopNotifier.new);

/// Rehydrates the local synthetic demo before its routes become interactive.
/// Real API data and authentication are never loaded through this journal.
final demoScenarioRestoreProvider = FutureProvider<void>((ref) async {
  if (!ref.watch(appConfigProvider).useSyntheticData) return;
  final repository = ref.watch(syntheticWorkshopRepositoryProvider);
  await repository.restoreDemoState();
  ref.read(demoOwnerRoleProvider.notifier).restore(repository.isOwner);
  ref.read(demoManagerShopProvider.notifier).restore(repository.managerShopId);
  ref.read(selectedShopProvider.notifier).restore(repository.demoSelectedShopId);
  ref.read(localeProvider.notifier).restore(Locale(repository.demoLocaleCode, 'IN'));
});

class JobFilterNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(selectedShopProvider);
    return 'all';
  }

  void setFilter(String filter) {
    state = filter;
  }
}

final jobFilterProvider = NotifierProvider<JobFilterNotifier, String>(JobFilterNotifier.new);

class StockLowOnlyNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setLowOnly(bool lowOnly) {
    state = lowOnly;
  }
}

final stockLowOnlyProvider = NotifierProvider<StockLowOnlyNotifier, bool>(StockLowOnlyNotifier.new);

final bootstrapProvider = FutureProvider<BootstrapPayload>((ref) async {
  final client = ref.watch(apiClientProvider);
  final payload = await client.fetchBootstrap();
  if (!payload.canSelectAllBranches && payload.branches.isNotEmpty) {
    final current = ref.read(selectedShopProvider);
    final allowed = payload.branches.any((b) => b.id == current);
    if (!allowed) {
      ref.read(selectedShopProvider.notifier).setShop(payload.branches.first.id);
    }
  }
  return payload;
});

final overviewProvider = FutureProvider<OverviewPayload>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchOverview(shopId: shopId);
});

final openJobsProvider = FutureProvider<List<JobItem>>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  final jobs = await client.searchJobs(shopId: shopId);
  return jobs.where((job) => job.stage != 'DELIVERED_AND_CLOSED').toList();
});

final washesProvider = FutureProvider<List<WashOrder>>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchWashes(shopId: shopId);
});

final stockProvider = FutureProvider<List<PartStockItem>>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchStock(shopId: shopId);
});

final externalPurchasesProvider = FutureProvider<List<ExternalPurchaseItem>>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchExternalPurchases(shopId: shopId);
});

final cashSummaryProvider = FutureProvider<CashRegisterSummary>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchCashSummary(shopId: shopId);
});

final udharDuesProvider = FutureProvider<List<UdharDueItem>>((ref) async {
  final client = ref.watch(apiClientProvider);
  final shopId = ref.watch(selectedShopProvider);
  return client.fetchUdharDues(shopId: shopId);
});
