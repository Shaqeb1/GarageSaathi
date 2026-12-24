import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/brand_mark.dart';

class _NavItem {
  const _NavItem({
    required this.route,
    required this.labelKey,
    required this.icon,
    this.ownerOnly = false,
  });

  final String route;
  final String labelKey;
  final IconData icon;
  final bool ownerOnly;
}

const List<_NavItem> _primaryNav = [
  _NavItem(route: '/today', labelKey: 'today', icon: Icons.grid_view_rounded),
  _NavItem(route: '/jobs', labelKey: 'jobs', icon: Icons.assignment_outlined),
  _NavItem(route: '/wash', labelKey: 'wash', icon: Icons.water_drop_outlined),
  _NavItem(route: '/stock', labelKey: 'stock', icon: Icons.inventory_2_outlined),
  _NavItem(route: '/counter-sale', labelKey: 'counterSale', icon: Icons.point_of_sale_outlined),
  _NavItem(route: '/cash', labelKey: 'cashClose', icon: Icons.payments_outlined),
  _NavItem(route: '/staff', labelKey: 'staff', icon: Icons.people_outline),
  _NavItem(route: '/customers', labelKey: 'customers', icon: Icons.contacts_outlined),
  _NavItem(route: '/followups', labelKey: 'followups', icon: Icons.notifications_none),
  _NavItem(route: '/appointments', labelKey: 'appointments', icon: Icons.event_outlined),
  _NavItem(route: '/tools', labelKey: 'tools', icon: Icons.handyman_outlined),
  _NavItem(route: '/reports', labelKey: 'reports', icon: Icons.bar_chart, ownerOnly: true),
  _NavItem(route: '/wash-catalog', labelKey: 'washCatalog', icon: Icons.price_change_outlined),
  _NavItem(route: '/deferred-work', labelKey: 'deferredWork', icon: Icons.pending_actions_outlined),
  _NavItem(
      route: '/customer-duplicates',
      labelKey: 'customerDuplicates',
      icon: Icons.group_outlined,
      ownerOnly: true),
  _NavItem(route: '/suppliers', labelKey: 'suppliers', icon: Icons.storefront_outlined),
  _NavItem(route: '/system', labelKey: 'settings', icon: Icons.settings_outlined),
];

final _navByRoute = {for (final item in _primaryNav) item.route: item};
const _mainRoutes = ['/today', '/jobs', '/wash', '/cash'];
const _sideRoutes = [..._mainRoutes, '/stock', '/customers', '/reports'];
const _groups = {
  'desk': ['/customers', '/appointments', '/followups', '/deferred-work', '/customer-duplicates'],
  'supplies': ['/stock', '/counter-sale', '/suppliers', '/tools', '/wash-catalog'],
  'manage': ['/reports', '/staff', '/system'],
};

void _navigate(BuildContext context, WidgetRef ref, String route) {
  if (route == '/jobs') ref.read(jobFilterProvider.notifier).setFilter('all');
  context.go(route);
}

Future<void> _more(BuildContext context, WidgetRef ref, String currentPath,
    {bool desktop = false}) async {
  final l = AppLocalizations.of(context).text;
  final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: ClassicColors.surface,
      sheetAnimationStyle: AnimationStyle(
          duration: ClassicMotion.effective(context, ClassicMotion.panel),
          reverseDuration: ClassicMotion.effective(context, ClassicMotion.feedback)),
      builder: (sheet) => Consumer(builder: (context, ref, _) {
            final owner = ref.watch(bootstrapProvider).value?.actor.isOwner ?? false;
            final items = {
              for (final item in _primaryNav)
                if ((!item.ownerOnly || owner) &&
                    (!desktop || (!_sideRoutes.contains(item.route) && item.route != '/system')))
                  item.route: item
            };
            return SafeArea(
                top: false,
                child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .78),
                    child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text(l('more'),
                                    style: const TextStyle(
                                        fontSize: 25, fontWeight: FontWeight.w700))),
                            IconButton(
                                tooltip: MaterialLocalizations.of(sheet).closeButtonTooltip,
                                onPressed: () => Navigator.pop(sheet),
                                icon: const Icon(Icons.close))
                          ]),
                          for (final group in _groups.entries) ...[
                            Padding(
                                padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
                                child: Text(l(group.key),
                                    style: const TextStyle(
                                        color: ClassicColors.muted,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600))),
                            for (final route in group.value)
                              if (items[route] case final item?)
                                ListTile(
                                    key: ValueKey(route),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14)),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                                    leading: Icon(item.icon, color: ClassicColors.jobsAccent),
                                    title: Text(l(item.labelKey),
                                        style: const TextStyle(fontWeight: FontWeight.w600)),
                                    trailing: Icon(
                                        currentPath == route
                                            ? Icons.check_rounded
                                            : Icons.chevron_right_rounded,
                                        size: 20),
                                    selected: currentPath == route,
                                    selectedTileColor: ClassicColors.jobsTint,
                                    onTap: () => Navigator.pop(sheet, route)),
                          ]
                        ])));
          }));
  if (result != null && context.mounted) _navigate(context, ref, result);
}

class AdaptiveWorkshopShell extends ConsumerWidget {
  const AdaptiveWorkshopShell({
    super.key,
    required this.currentPath,
    required this.child,
    this.onOpenSearch,
  });

  final String currentPath;
  final Widget child;
  final VoidCallback? onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final bootstrapAsync = ref.watch(bootstrapProvider);
    final selectedShop = ref.watch(selectedShopProvider);
    final config = ref.watch(appConfigProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 760;

    final currentTitle = l10n.text(_navByRoute[currentPath]?.labelKey ?? 'today');

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): () {
          onOpenSearch?.call();
        },
      },
      child: Focus(
        autofocus: false,
        child: Scaffold(
          backgroundColor: ClassicColors.surface,
          body: SafeArea(
            bottom: isWide,
            child: Row(
              children: [
                if (isWide)
                  _DesktopSidebar(
                    currentPath: currentPath,
                    bootstrapAsync: bootstrapAsync,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (bootstrapAsync.hasError)
                        _ServiceUnavailableBanner(
                          onRetry: () => ref.invalidate(bootstrapProvider),
                        ),
                      _TopToolbar(
                        isWide: isWide,
                        environment: config.environment == AppEnvironment.prod
                            ? null
                            : l10n.text(config.useSyntheticData
                                ? 'demoEnvironment'
                                : config.environment == AppEnvironment.staging
                                    ? 'stagingEnvironment'
                                    : 'localEnvironment'),
                        currentTitle: currentTitle,
                        selectedShop: selectedShop,
                        bootstrapAsync: bootstrapAsync,
                        onBranchChanged: (value) {
                          if (value != null) {
                            ref.read(selectedShopProvider.notifier).setShop(value);
                          }
                        },
                        onSearchTap: onOpenSearch,
                      ),
                      // The shell owns one persistent Navigator. Animate its pages.
                      Expanded(child: child),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: isWide ? null : _MobileNavigation(currentPath: currentPath),
        ),
      ),
    );
  }
}

class _MobileNavigation extends ConsumerWidget {
  const _MobileNavigation({required this.currentPath});

  final String currentPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final index = _mainRoutes.indexOf(currentPath);
    return DecoratedBox(
        decoration: const BoxDecoration(
            color: ClassicColors.surface,
            border: Border(top: BorderSide(color: ClassicColors.line))),
        child: SafeArea(
            top: false,
            child: NavigationBarTheme(
                data: NavigationBarThemeData(
                  backgroundColor: ClassicColors.surface,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  height: 70,
                  indicatorColor: ClassicColors.jobsTint,
                  iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
                      size: 24,
                      color: states.contains(WidgetState.selected)
                          ? ClassicColors.jobsAccent
                          : ClassicColors.muted)),
                  labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
                      fontSize: 13,
                      fontWeight:
                          states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
                      color: states.contains(WidgetState.selected)
                          ? ClassicColors.jobsAccent
                          : ClassicColors.muted)),
                ),
                child: NavigationBar(
                    animationDuration: ClassicMotion.effective(context, ClassicMotion.page),
                    selectedIndex: index < 0 ? 4 : index,
                    onDestinationSelected: (i) {
                      if (i == 4) {
                        _more(context, ref, currentPath);
                        return;
                      }
                      _navigate(context, ref, _mainRoutes[i]);
                    },
                    destinations: [
                      for (final route in _mainRoutes)
                        NavigationDestination(
                            icon: Icon(_navByRoute[route]!.icon),
                            label: l10n
                                .text(route == '/cash' ? 'collect' : _navByRoute[route]!.labelKey)),
                      NavigationDestination(
                          icon: const Icon(Icons.more_horiz_rounded), label: l10n.text('more')),
                    ]))));
  }
}

class _DesktopSidebar extends ConsumerWidget {
  const _DesktopSidebar({
    required this.currentPath,
    required this.bootstrapAsync,
  });

  final String currentPath;
  final AsyncValue<BootstrapPayload> bootstrapAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final actor = bootstrapAsync.value?.actor;

    return Container(
      width: 216,
      color: ClassicColors.navy,
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 28),
            child: Semantics(
              button: true,
              label: l10n.text('workshopOverview'),
              onTap: () => context.go('/today'),
              child: InkWell(
                onTap: () => context.go('/today'),
                borderRadius: BorderRadius.circular(ClassicRadii.control),
                child: const ExcludeSemantics(
                  child: ClassicBrandMark(textColor: Color(0xFFFFFFFF)),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final item in _sideRoutes.map((route) => _navByRoute[route]!))
                  if (!item.ownerOnly || actor?.isOwner == true)
                    _SidebarNavTile(
                        icon: item.icon,
                        label: l10n.text(item.labelKey),
                        selected: currentPath == item.route,
                        onTap: () => _navigate(context, ref, item.route)),
                const Divider(height: 28, color: Colors.white24),
                _SidebarNavTile(
                    icon: Icons.more_horiz_rounded,
                    label: l10n.text('more'),
                    selected: !_sideRoutes.contains(currentPath) && currentPath != '/system',
                    onTap: () => _more(context, ref, currentPath, desktop: true)),
              ],
            ),
          ),
          _SidebarNavTile(
            icon: Icons.settings_outlined,
            label: l10n.text('settings'),
            selected: currentPath == '/system',
            onTap: () => context.go('/system'),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(top: 14, left: 6, right: 6),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFF34635F))),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: Color(0xFFB5F3CD),
                  child: Text(
                    'CA',
                    style: TextStyle(
                      color: ClassicColors.navy,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        actor?.displayName ?? 'Owner workspace',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        actor?.role == 'SHOP_MANAGER' ? 'Branch lead' : 'Classic Automotive',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFB9CBD2),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(13),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(13),
              child: AnimatedContainer(
                duration: ClassicMotion.effective(context, ClassicMotion.selection),
                curve: ClassicMotion.easeOut,
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                    color: selected ? ClassicColors.mint : Colors.transparent,
                    borderRadius: BorderRadius.circular(13)),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 21,
                      color: selected ? ClassicColors.navyDeep : ClassicColors.sidebarText,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected ? ClassicColors.navyDeep : ClassicColors.sidebarText,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopToolbar extends StatelessWidget {
  const _TopToolbar({
    required this.environment,
    required this.isWide,
    required this.currentTitle,
    required this.selectedShop,
    required this.bootstrapAsync,
    required this.onBranchChanged,
    this.onSearchTap,
  });

  final String? environment;
  final bool isWide;
  final String currentTitle;
  final String selectedShop;
  final AsyncValue<BootstrapPayload> bootstrapAsync;
  final ValueChanged<String?> onBranchChanged;
  final VoidCallback? onSearchTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final bootstrap = bootstrapAsync.value;
    final branches = bootstrap?.branches ??
        const [
          BranchSummary(
            id: 'shop_1',
            code: 'SHOP-1',
            name: 'Shop 1',
            city: 'Mumbai',
            timezone: 'Asia/Kolkata',
          ),
        ];
    final canAll = bootstrap?.canSelectAllBranches ?? false;
    final expandedToolbar = isWide &&
        MediaQuery.sizeOf(context).width >= 1000 &&
        MediaQuery.textScalerOf(context).scale(14) <= 18;
    final dropdownItems = <DropdownMenuItem<String>>[
      ...branches.map(
        (b) => DropdownMenuItem(
          value: b.id,
          child: Text(
              b.code == 'SHOP-1'
                  ? 'Shop 1'
                  : b.code == 'SHOP-2'
                      ? 'Shop 2'
                      : b.code == 'SHOP-3'
                          ? 'Shop 3'
                          : b.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ),
      if (canAll)
        DropdownMenuItem(
          value: 'all',
          child: Text(l10n.text('allShops')),
        ),
    ];

    final effectiveValue = dropdownItems.any((i) => i.value == selectedShop)
        ? selectedShop
        : dropdownItems.isEmpty
            ? null
            : dropdownItems.first.value;

    final tiny = MediaQuery.sizeOf(context).width < 360;
    final brand = isWide
        ? Text(currentTitle, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18))
        : const ClassicBrandMark(textColor: ClassicColors.navy, compact: true);
    return Container(
        padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 12, vertical: 8),
        decoration: const BoxDecoration(
            color: ClassicColors.surface,
            border: Border(bottom: BorderSide(color: ClassicColors.line))),
        child: Row(children: [
          Expanded(
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        if (!tiny || environment == null)
                          SizedBox(width: !isWide && environment != null ? 76 : null, child: brand),
                        if (environment != null)
                          Container(
                              decoration: BoxDecoration(
                                  color: ClassicColors.amberPale,
                                  borderRadius: BorderRadius.circular(8)),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                              child: Text(environment!,
                                  style: const TextStyle(
                                      color: ClassicColors.amber,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700))),
                      ]))),
          if (expandedToolbar)
            OutlinedButton.icon(
                onPressed: onSearchTap,
                icon: const Icon(Icons.search_rounded),
                label: Text(l10n.text('findVehicle')))
          else
            IconButton(
                tooltip: l10n.text('findVehicle'),
                onPressed: onSearchTap,
                icon: const Icon(Icons.search_rounded)),
          const SizedBox(width: 6),
          Semantics(
              label: l10n.text('branchSelector'),
              child: Container(
                  width: isWide
                      ? 164
                      : tiny
                          ? 104
                          : 114,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                      color: ClassicColors.softGray, borderRadius: BorderRadius.circular(14)),
                  child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                    value: effectiveValue,
                    isExpanded: true,
                    items: dropdownItems,
                    icon: Icon(
                        dropdownItems.length > 1
                            ? Icons.expand_more_rounded
                            : Icons.storefront_outlined,
                        size: 20),
                    onChanged: dropdownItems.length > 1 ? onBranchChanged : null,
                    style: const TextStyle(
                        fontFamily: 'Inter',
                        color: ClassicColors.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 15),
                  )))),
        ]));
  }
}

/// A shell-level, read-only warning makes an unreachable bootstrap visible on
/// every screen. It deliberately does not call this "offline sync": writes
/// remain disabled/uncertain until the API is reachable and the user retries.
class _ServiceUnavailableBanner extends StatelessWidget {
  const _ServiceUnavailableBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: l10n.text('serviceUnavailable'),
      child: Container(
        width: double.infinity,
        color: ClassicColors.dangerPale,
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 18, color: ClassicColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.text('serviceUnavailableHint'),
                style: const TextStyle(color: ClassicColors.danger, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              child: Text(l10n.text('retry')),
            ),
          ],
        ),
      ),
    );
  }
}
