import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/responsive_sheet.dart';
import 'wash_guide.dart';
import 'new_wash_sheet.dart';
import '../../core/l10n/app_localizations.dart';
import 'wash_payment_dialog.dart';
import 'wash_assignment_dialog.dart';
import 'wash_history_dialog.dart';
import '../../widgets/garage_summary.dart';

/// Creates a wash for the same branch and vehicle as a repair, with its own
/// wash receipt. It does not add a charge to the repair invoice.
Future<bool?> showRepairWashSheet(BuildContext context, JobItem job) async =>
    await showResponsiveSheet<WashOrder>(
      context: context,
      dismissible: false,
      builder: (_) => NewWashSheet(initialShopId: job.shopId, branches: const [], repairJob: job),
    ) !=
    null;

class WashScreen extends ConsumerStatefulWidget {
  const WashScreen({super.key});

  @override
  ConsumerState<WashScreen> createState() => _WashScreenState();
}

class _WashScreenState extends ConsumerState<WashScreen> {
  final Set<String> _updating = {};
  final Map<String, ({String key, int stage})> _pending = {};
  String? _recent;
  final _scroll = ScrollController();
  final _search = TextEditingController();

  int _tab = 0;
  void _clear() {
    _search.clear();
    _tab = 0;
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String tr(String en, String hi) =>
      AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final washesAsync = ref.watch(washesProvider);
    final bootstrapAsync = ref.watch(bootstrapProvider);
    final selectedShop = ref.watch(selectedShopProvider);

    ref.listen(
        selectedShopProvider,
        (_, __) => setState(() {
              _recent = null;
              _clear();
            }));
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.wash);

    final branchLabel =
        selectedShop == 'all' ? 'All shops' : selectedShop.replaceAll('_', ' ').toUpperCase();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(overviewProvider);
        ref.invalidate(washesProvider);
        await ref.read(washesProvider.future);
      },
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ClassicSpacing.page(context),
        children: [
          ClassicPageHeader(
            eyebrow: branchLabel,
            title: tr('Wash queue', 'धुलाई की सूची'),
            area: ClassicArea.wash,
            bottomSpacing: 0,
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 6, children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: areaStyle.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final branches = bootstrapAsync.value?.branches ?? const [];
                if (branches.isEmpty && selectedShop == 'all') {
                  ref.invalidate(bootstrapProvider);
                  _message(tr('Loading shops. Try again shortly.',
                      'शाखाएं लोड हो रही हैं। फिर कोशिश करें।'));
                  return;
                }
                final added = await showResponsiveSheet<WashOrder>(
                  context: context,
                  dismissible: false,
                  builder: (_) => NewWashSheet(
                    initialShopId: selectedShop == 'all' && branches.isNotEmpty
                        ? branches.first.id
                        : selectedShop,
                    branches: branches,
                  ),
                );
                if (added != null && context.mounted) {
                  if (selectedShop != 'all' && added.shopId != selectedShop) {
                    ref.read(selectedShopProvider.notifier).setShop(added.shopId);
                  }
                  setState(() {
                    _clear();
                    _recent = added.id;
                  });
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                  _message(tr('${added.registrationDisplay} checked in',
                      '${added.registrationDisplay} दर्ज हुई'));
                }
              },
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('New wash', 'नई धुलाई')),
            ),
            OutlinedButton.icon(
              onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => WashHistoryDialog(
                        client: ref.read(apiClientProvider),
                        shopId: selectedShop,
                      )),
              icon: const Icon(Icons.history),
              label: Text(tr('Wash history', 'पुरानी धुलाई')),
            ),
          ]),
          const SizedBox(height: 12),
          washesAsync.when(
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (err, _) => Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: TextButton(
                    onPressed: () => ref.invalidate(washesProvider),
                    child: const Text('Could not load washes. Try again')),
              ),
            ),
            data: (washes) {
              final term = _search.text.trim().toLowerCase();
              final matching = washes.where((wash) {
                final normalizedTerm = normalizePlate(term);
                final matchesSearch = term.isEmpty ||
                    wash.registrationDisplay.toLowerCase().contains(term) ||
                    (normalizedTerm.isNotEmpty &&
                        normalizePlate(wash.registrationDisplay).contains(normalizedTerm)) ||
                    wash.assignedWasher.toLowerCase().contains(term) ||
                    (wash.repairJobNumber != null &&
                        wash.repairJobNumber.toString().contains(term));

                return matchesSearch;
              }).toList();
              bool fits(WashOrder w, int index) => switch (index) {
                    1 => w.stageIndex == 2,
                    2 => w.balanceDuePaise > 0,
                    3 || 4 => w.stageIndex == index - 3,
                    5 => w.needsStaff,
                    6 => w.repairJobId != null,
                    _ => true,
                  };
              // A wash stays in place as it progresses, so staff can follow the same plate.
              final results = matching.where((w) => fits(w, _tab)).toList();
              final recent = results.indexWhere((w) => w.id == _recent);
              if (recent > 0) results.insert(0, results.removeAt(recent));
              final names = AppLocalizations.of(context).locale.languageCode == 'hi'
                  ? [
                      'सभी',
                      'तैयार',
                      'बकाया',
                      'कतार में',
                      'धुलाई जारी',
                      'बिना कर्मचारी',
                      'मरम्मत के साथ'
                    ]
                  : ['All', 'Ready', 'Unpaid', 'Waiting', 'Washing', 'No staff', 'With repair'];
              final activeWashes = washes.where((wash) => wash.stageIndex < 3).length;
              final duePaise = washes.fold<int>(0, (sum, wash) => sum + wash.balanceDuePaise);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GarageStats([
                    stat(tr('In queue', 'कतार में'), activeWashes, ClassicColors.teal,
                        ClassicColors.tealPale),
                    stat(tr('Payment due', 'बकाया'), formatPaiseInr(duePaise), ClassicColors.amber,
                        ClassicColors.amberPale)
                  ]),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('Search queue', 'गाड़ी खोजें'),
                      hintText: 'Vehicle no., staff or job no.',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  GarageTabs(
                      primaryCount: 3,
                      filterLabel: 'Filter washes',
                      labels: [
                        for (var i = 0; i < names.length; i++)
                          '${names[i]}  ${matching.where((w) => fits(w, i)).length}'
                      ],
                      index: _tab,
                      onSelect: (i) => setState(() => _tab = i),
                      color: areaStyle.accent),
                  if (results.isEmpty)
                    Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(children: [
                          Text(washes.isEmpty
                              ? 'No vehicles waiting for a wash.'
                              : 'No washes match this view.'),
                          if (_tab != 0 || term.isNotEmpty)
                            TextButton(
                                onPressed: () => setState(_clear),
                                child: const Text('Show all washes'))
                        ])),
                  LayoutBuilder(builder: (context, c) {
                    final width = c.maxWidth >= 740 ? (c.maxWidth - 12) / 2 : c.maxWidth;
                    return Wrap(spacing: 12, runSpacing: 12, children: [
                      for (final wash in results)
                        SizedBox(
                            key: ValueKey(wash.id),
                            width: width,
                            child: WashGuide(
                                wash: wash,
                                showShop: selectedShop == 'all',
                                busy: _updating.contains(wash.id) || washesAsync.isLoading,
                                retry: _pending.containsKey(wash.id),
                                onAction: (action) => _handle(wash, action)))
                    ]);
                  }),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: selectedShop == 'all' ? null : () => context.go('/counter-sale'),
                      icon: const Icon(Icons.point_of_sale_outlined),
                      label: const Text('Counter sale'),
                    ),
                    TextButton(
                        onPressed: () => context.go('/wash-catalog'),
                        child: const Text('Wash prices'))
                  ]),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _handle(WashOrder wash, WashAction action) async {
    if (_updating.contains(wash.id)) return;
    final client = ref.read(apiClientProvider);
    switch (action) {
      case WashAction.receipts:
        await showDialog<void>(
            context: context, builder: (_) => WashPaymentsDialog(client: client, wash: wash));
      case WashAction.assign:
        final saved = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => WashAssignmentDialog(wash: wash, client: client));
        if (!mounted) return;
        ref.invalidate(washesProvider);
        if (saved == true) _message(tr('Wash staff updated', 'कर्मचारी दर्ज हुआ'));
      case WashAction.pay:
        final paid = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => WashPaymentDialog(wash: wash, client: client));
        if (!mounted) return;
        ref.invalidate(washesProvider);
        if (paid != true) return;
        ref.invalidate(cashSummaryProvider);
        ref.invalidate(overviewProvider);
        // A partial receipt, a concurrent payment and a delivered wash all have
        // different next actions. Only offer handover from the refreshed queue.
        try {
          final queue = await ref.read(washesProvider.future);
          if (!mounted) return;
          final current = queue.where((item) => item.id == wash.id).firstOrNull;
          if (ModalRoute.of(context)?.isCurrent == true &&
              current != null &&
              current.nextStep == WashStep.deliver &&
              wash.stageIndex == 2) {
            await _handle(current, WashAction.deliver);
          } else if (current != null && current.balanceDuePaise > 0) {
            final due = formatPaiseInr(current.balanceDuePaise);
            _message(tr('Payment saved · $due remaining', 'भुगतान दर्ज हुआ · $due बाकी'));
          } else {
            _message(tr('Payment saved · ${wash.registrationDisplay}',
                'भुगतान दर्ज हुआ · ${wash.registrationDisplay}'));
          }
        } catch (_) {
          if (mounted) {
            _message(
                tr('Payment saved. Refresh the queue.', 'भुगतान दर्ज हुआ। सूची फिर लोड करें।'));
          }
        }
      case WashAction.deliver:
        if (wash.stageIndex != 2 || !await confirmWashDelivery(context, wash) || !mounted) return;
        await _advance(wash);
      case WashAction.advance:
        if (wash.stageIndex < 2) await _advance(wash);
      case WashAction.retry:
        if (_pending.containsKey(wash.id)) await _advance(wash);
    }
  }

  Future<void> _advance(WashOrder wash) async {
    if (_updating.contains(wash.id)) return;
    final request =
        _pending.putIfAbsent(wash.id, () => (key: newOperationKey(), stage: wash.stageIndex));
    setState(() => _updating.add(wash.id));
    try {
      final updated = await ref.read(apiClientProvider).advanceWashStage(wash.id,
          expectedStageIndex: request.stage, idempotencyKey: request.key);
      if (!mounted) return;
      _pending.remove(wash.id);
      ref.invalidate(washesProvider);
      ref.invalidate(overviewProvider);
      final status = switch (updated.stageIndex) {
        1 => tr('Wash started', 'धुलाई शुरू हुई'),
        2 => tr('Ready for pickup', 'डिलीवरी के लिए तैयार'),
        _ => tr('Delivered', 'डिलीवरी हो गई'),
      };
      _message('${wash.registrationDisplay} · $status');
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.statusCode >= 400 && error.statusCode < 500) {
        _pending.remove(wash.id);
        ref.invalidate(washesProvider);
        _message(error.message);
      } else {
        _message(tr('Could not confirm the update. Retry the same step.',
            'पुष्टि नहीं मिली। वही कदम फिर से करें।'));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(wash.id));
    }
  }
}
