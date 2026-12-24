import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/models.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/responsive_sheet.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';
import 'stock_count_dialog.dart';
import 'stock_movement_dialog.dart';
import 'stock_reconciliation_dialog.dart';
import 'stock_transfers_screen.dart';

import 'package:go_router/go_router.dart';
import '../../widgets/garage_summary.dart';
import '../../core/l10n/app_localizations.dart';
import '../jobs/job_parts_panel.dart';
import 'stock_quantity.dart';
import 'repair_parts.dart';
import 'suppliers_screen.dart';

part 'stock_dialogs.dart';
part 'part_detail_sheet.dart';

const _gold = ClassicColors.stockAccent;
const _hint = TextStyle(color: ClassicColors.muted, fontSize: 13);
const _bold = TextStyle(fontWeight: FontWeight.w700);
String _shop(String id) => id.replaceAll('_', ' ').toUpperCase();
String _tr(BuildContext context, String en, String hi) =>
    AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;

Future<void> _orders(BuildContext context) => Navigator.of(context).push<void>(MaterialPageRoute(
    builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Supplier orders')),
        body: const SuppliersScreen(embedded: true))));

class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key});

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  int _tab = 0;
  bool _reservedOnly = false;
  bool _dueOnly = false;
  PartStockItem? _forJob;
  final _scroll = ScrollController();
  String _search = '';
  final _searchController = TextEditingController();

  void _showWriteConfirmation(String message) {
    if (!mounted) return;
    _showStockWriteConfirmation(ScaffoldMessenger.maybeOf(context), message);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _select(int tab, {PartStockItem? part}) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _tab = tab;
      _forJob = part;
      _search = '';
      _searchController.clear();
    });
  }

  void _refresh() {
    ref.invalidate(stockProvider);
    ref.invalidate(externalPurchasesProvider);
    ref.invalidate(openJobsProvider);
    ref.invalidate(repairPartsProvider);
    ref.invalidate(overviewProvider);
  }

  Future<void> _record(Widget dialog, String message, {bool purchase = false}) async {
    final saved =
        await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => dialog);
    if (saved != true || !mounted) return;
    if (purchase) {
      ref.invalidate(externalPurchasesProvider);
      ref.invalidate(cashSummaryProvider);
    } else {
      ref.invalidate(stockProvider);
    }
    ref.invalidate(overviewProvider);
    _showWriteConfirmation(message);
  }

  Future<void> _part(PartStockItem part, bool owner) async {
    final action = await showResponsiveSheet<String>(
        context: context,
        dismissible: false,
        builder: (_) => _PartDetailSheet(part: part, isOwner: owner));
    if (!mounted) return;
    if (action == 'repair') _select(2, part: part);
    if (action == 'held') {
      _select(2);
      setState(() {
        _searchController.text = part.sku;
        _search = part.sku.toLowerCase();
      });
    }
    if (action == 'orders') await _orders(context);
  }

  Future<void> _job(JobItem job, PartStockItem? part) async {
    final client = ref.read(apiClientProvider);
    if (part != null) {
      final saved = await showJobPartMovement(context, job: job, client: client, itemId: part.id);
      if (!mounted || !saved) return;
      ref.invalidate(stockProvider);
      ref.invalidate(overviewProvider);
      ref.invalidate(repairPartsProvider);
      _select(2);
    }
    if (!mounted) return;
    await showResponsiveSheet<void>(
        context: context,
        builder: (ctx) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SafeArea(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Row(children: [
                    Expanded(
                        child: Text(job.registrationDisplay,
                            style: Theme.of(ctx).textTheme.titleLarge)),
                    IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close))
                  ]),
                  Text('${job.makeModel} · #${job.jobNumber}', style: _hint),
                  const Divider(height: 26),
                  JobPartsPanel(job: job, client: client),
                ]))));
  }

  Widget _searchBox(String label) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
          decoration: InputDecoration(
              hintText: label,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _search = '');
                      }))));

  Widget _list(List<Widget> top, int count, IndexedWidgetBuilder row, String empty) {
    return ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: ClassicSpacing.page(context),
        itemCount: top.length + (count == 0 ? 1 : count),
        itemBuilder: (ctx, index) {
          if (index < top.length) return top[index];
          if (count == 0) {
            return Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(_search.isEmpty ? empty : 'No matches. Try another search.',
                    textAlign: TextAlign.center, style: _hint));
          }
          return Padding(
              padding: const EdgeInsets.only(bottom: 10), child: row(ctx, index - top.length));
        });
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final all = shop == 'all';
    final bootstrap = ref.watch(bootstrapProvider).value;
    final owner = bootstrap?.actor.isOwner == true;
    final client = ref.watch(apiClientProvider);
    final low = ref.watch(stockLowOnlyProvider);
    final target = _forJob;
    String tr(String en, String hi) => _tr(context, en, hi);
    ref.listen(selectedShopProvider, (_, next) {
      if (_forJob != null) _select(2);
    });
    final top = <Widget>[
      ClassicPageHeader(
          title: tr('Parts inventory', 'पार्ट्स स्टॉक'),
          eyebrow: all ? tr('All shops', 'सभी दुकानें') : _shop(shop),
          area: ClassicArea.stock,
          bottomSpacing: 10,
          action: PopupMenuButton<String>(
              tooltip: tr('Stock tools', 'स्टॉक विकल्प'),
              onSelected: (action) {
                switch (action) {
                  case 'orders':
                    _orders(context);
                  case 'sale':
                    context.push('/counter-sale');
                  case 'import':
                    _record(_InventoryImportDialog(client: client, shopId: shop),
                        'Catalogue imported.');
                  case 'ledger':
                    showDialog<void>(
                        context: context,
                        builder: (_) => StockReconciliationDialog(client: client, shopId: shop));
                  case 'transfer':
                    Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                            builder: (_) => Scaffold(
                                appBar: AppBar(title: const Text('Branch transfers')),
                                body: ListView(padding: const EdgeInsets.all(16), children: [
                                  StockTransfersScreen(
                                      client: client,
                                      branches: bootstrap?.branches ?? const [],
                                      shopId: shop,
                                      canManage: owner,
                                      onChanged: () {
                                        if (!mounted) return;
                                        ref.invalidate(stockProvider);
                                        ref.invalidate(overviewProvider);
                                        _showWriteConfirmation('Stock transfer updated.');
                                      })
                                ]))));
                }
              },
              itemBuilder: (_) =>
                  const [
                    PopupMenuItem(value: 'orders', child: Text('Supplier orders')),
                    PopupMenuItem(value: 'sale', child: Text('Counter sale')),
                    PopupMenuItem(value: 'transfer', child: Text('Branch transfers')),
                    PopupMenuItem(value: 'ledger', child: Text('Check stock ledger')),
                  ] +
                  [
                    if (owner && !all)
                      const PopupMenuItem(value: 'import', child: Text('Import catalogue JSON'))
                  ])),
      GarageTabs(
          labels: [tr('Parts', 'पार्ट्स'), tr('Purchases', 'खरीद'), tr('Repairs', 'मरम्मत')],
          index: _tab,
          onSelect: _select,
          color: _gold),
    ];
    Widget pending() => ListView(
        controller: _scroll,
        padding: ClassicSpacing.page(context),
        children: [...top, const LinearProgressIndicator()]);
    Widget error(Object e, StackTrace st) =>
        ListView(controller: _scroll, padding: ClassicSpacing.page(context), children: [
          ...top,
          const Text('Could not load records.'),
          TextButton(onPressed: _refresh, child: const Text('Retry'))
        ]);
    final Widget body;
    if (_tab == 0) {
      body = ref.watch(stockProvider).when(
          loading: pending,
          error: error,
          data: (items) {
            final shortage = items.where((p) => p.isLow || p.isOut).length;
            final held = items.where((p) => p.reserved > 0).length;
            final parts = items
                .where((p) =>
                    (!low || p.isLow || p.isOut) &&
                    (low || !_reservedOnly || p.reserved > 0) &&
                    [p.name, p.sku, p.rack, p.brand, p.category, p.fitment, p.barcode]
                        .join(' ')
                        .toLowerCase()
                        .contains(_search))
                .toList();
            int rank(PartStockItem p) => p.isOut
                ? 0
                : p.isLow
                    ? 1
                    : p.available <= 0
                        ? 2
                        : 3;
            parts.sort((a, b) =>
                rank(a) == rank(b) ? a.name.compareTo(b.name) : rank(a).compareTo(rank(b)));
            top.addAll([
              _searchBox(tr('Name, code, rack or vehicle', 'नाम, कोड, रैक या गाड़ी')),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final (i, label, n) in [
                  (0, tr('All', 'सभी'), items.length),
                  (1, tr('Low stock', 'कम स्टॉक'), shortage),
                  (2, tr('Reserved', 'आरक्षित'), held)
                ])
                  ChoiceChip(
                      label: Text('$label  $n'),
                      showCheckmark: false,
                      selected: i ==
                          (low
                              ? 1
                              : _reservedOnly
                                  ? 2
                                  : 0),
                      chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                      selectedColor: ClassicColors.stockTint,
                      labelStyle:
                          const TextStyle(color: _gold, fontSize: 13, fontWeight: FontWeight.w600),
                      onSelected: (_) {
                        setState(() => _reservedOnly = i == 2);
                        ref.read(stockLowOnlyProvider.notifier).setLowOnly(i == 1);
                      }),
              ]),
              Row(children: [
                Expanded(
                    child: Text(
                        low
                            ? tr('Refill these first', 'पहले ये भरें')
                            : _reservedOnly
                                ? tr('Held for jobs', 'काम के लिए रखे')
                                : tr('On the shelf', 'दुकान में'),
                        style: _bold)),
                if (owner && !all)
                  TextButton.icon(
                      onPressed: () =>
                          _record(_NewStockDialog(client: client, shopId: shop), 'Part added.'),
                      icon: const Icon(Icons.add),
                      label: Text(tr('Add part', 'पार्ट जोड़ें')))
              ]),
              const SizedBox(height: 6),
            ]);
            return _list(
                top,
                parts.length,
                (_, i) =>
                    _PartCard(part: parts[i], showShop: all, onTap: () => _part(parts[i], owner)),
                low
                    ? 'No parts are low or out of stock.'
                    : _reservedOnly
                        ? 'No parts reserved for repairs.'
                        : 'No parts here yet.');
          });
    } else if (_tab == 1) {
      body = ref.watch(externalPurchasesProvider).when(
          loading: pending,
          error: error,
          data: (items) {
            final due = items.fold<int>(0, (sum, p) => sum + (p.vendorDuePaise ?? 0));
            final purchases = items
                .where((p) =>
                    (!owner || !_dueOnly || (p.vendorDuePaise ?? 0) > 0) &&
                    [p.vendorName, p.jobPlate, p.partName, p.buyerName]
                        .join(' ')
                        .toLowerCase()
                        .contains(_search))
                .toList();
            top.addAll([
              Card(
                  color: ClassicColors.stockTint,
                  child: ListTile(
                      onTap: () => _orders(context),
                      leading: const Icon(Icons.storefront_outlined, color: _gold),
                      title: Text(tr('Supplier orders', 'सप्लायर ऑर्डर'), style: _bold),
                      subtitle: Text(
                          tr('Order parts and receive stock', 'ऑर्डर करें और स्टॉक में जोड़ें')),
                      trailing: const Icon(Icons.chevron_right))),
              const SizedBox(height: 16),
              Text(tr('Bought for a vehicle', 'गाड़ी के लिए खरीदा'),
                  style: Theme.of(context).textTheme.titleMedium),
              Text(
                  tr('Direct purchases stay off the shelf. Check the customer bill separately.',
                      'ये पार्ट्स स्टॉक में नहीं जुड़ते। ग्राहक का बिल अलग जाँचें।'),
                  style: _hint),
              const SizedBox(height: 10),
              if (owner && !all)
                FilledButton.icon(
                    onPressed: () => _record(
                        _ExternalPurchaseDialog(client: client, shopId: shop), 'Purchase recorded.',
                        purchase: true),
                    icon: const Icon(Icons.add),
                    label: Text(tr('Buy for a vehicle', 'गाड़ी के लिए खरीदें'))),
              if (owner && (due > 0 || _dueOnly))
                Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                        selected: _dueOnly,
                        label: Text('Supplier udhar · ${formatPaiseInr(due)}'),
                        onSelected: (v) => setState(() => _dueOnly = v))),
              const SizedBox(height: 10),
              _searchBox(tr('Part, vehicle or supplier', 'पार्ट, गाड़ी या सप्लायर')),
            ]);
            return _list(top, purchases.length, (_, i) {
              final p = purchases[i];
              return Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.partName, style: _bold),
                        Text([p.jobPlate, p.vendorName, if (all) _shop(p.shopId)].join(' · ')),
                        Text('${_humanizeStockTag(p.conditionTag)} · ${p.buyerName}', style: _hint),
                        if ((p.warrantyNote ?? '').isNotEmpty) Text(p.warrantyNote!, style: _hint),
                        const Divider(),
                        Text(
                            'Customer ${formatPaiseInr(p.billPricePaise)}${owner && p.costPaise != null ? ' · Cost ${formatPaiseInr(p.costPaise!)}' : ''}',
                            style: _bold),
                        if (owner && (p.vendorDuePaise ?? 0) > 0)
                          OutlinedButton(
                              onPressed: () => _record(
                                  _VendorSettlementDialog(client: client, purchase: p),
                                  'Supplier payment recorded.',
                                  purchase: true),
                              child:
                                  Text('Pay supplier · ${formatPaiseInr(p.vendorDuePaise!)} due'))
                        else
                          Text(
                              p.paymentStatus == 'VENDOR_UDHAR' && p.vendorDuePaise == 0
                                  ? 'Supplier paid'
                                  : _humanizeStockTag(p.paymentStatus),
                              style: _hint),
                      ])));
            }, _dueOnly ? 'No supplier dues.' : 'No direct purchases yet.');
          });
    } else {
      final usage = ref.watch(repairPartsProvider);
      List<RepairPart> summary(JobItem job) => usage.value?[job.id] ?? const [];
      body = ref.watch(openJobsProvider).when(
          loading: pending,
          error: error,
          data: (items) {
            final jobs = items
                .where((j) =>
                    (target == null || target.shopId == j.shopId) &&
                    [
                      j.registrationDisplay,
                      j.makeModel,
                      j.customerName,
                      j.jobNumber,
                      for (final item in summary(j)) '${item.name} ${item.sku}'
                    ]
                        .join(' ')
                        .toLowerCase()
                        .replaceAll(' ', '')
                        .contains(_search.replaceAll(' ', '')))
                .toList();
            top.addAll([
              if (target != null)
                Card(
                    color: ClassicColors.stockTint,
                    child: ListTile(
                        title: Text(target.name, style: _bold),
                        subtitle: const Text('Choose a repair to issue or reserve this part.'),
                        trailing: IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Clear part',
                            onPressed: () => _select(2))))
              else
                Text(
                    tr('Pick a repair to issue parts, mark them used or take back extras.',
                        'पार्ट देने, इस्तेमाल दर्ज करने या वापस लेने के लिए गाड़ी चुनें।'),
                    style: _hint),
              const SizedBox(height: 12),
              _searchBox(tr('Vehicle, customer, job or part', 'गाड़ी, ग्राहक, जॉब या पार्ट')),
            ]);
            if (usage.isLoading) top.add(const LinearProgressIndicator());
            if (usage.hasError) {
              top.add(TextButton(
                  onPressed: () => ref.invalidate(repairPartsProvider),
                  child: const Text('Part totals unavailable. Retry')));
            }
            return _list(top, jobs.length, (_, i) {
              final j = jobs[i];
              return Card(
                  child: ListTile(
                      onTap: () => _job(j, target),
                      title: Text(j.registrationDisplay, style: _bold),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text([
                          j.makeModel,
                          j.customerName,
                          '#${j.jobNumber}',
                          if (all) _shop(j.shopId)
                        ].join(' · ')),
                        for (final item in summary(j))
                          Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(item.description,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: item.held > 0 || item.withStaff > 0
                                          ? _gold
                                          : ClassicColors.financeAccent))),
                      ]),
                      trailing: const Icon(Icons.chevron_right)));
            }, 'No open repairs for this shop.');
          });
    }
    return RefreshIndicator(
        onRefresh: () async {
          _refresh();
        },
        child: AnimatedSwitcher(
            duration: ClassicMotion.effective(context, ClassicMotion.selection),
            child: KeyedSubtree(key: ValueKey(_tab), child: body)));
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard({required this.part, required this.showShop, required this.onTap});
  final PartStockItem part;
  final bool showShop;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = part;
    final short = p.isOut || p.isLow;
    final held = p.available <= 0 && !p.isOut;
    final color = p.isOut
        ? ClassicColors.danger
        : p.isLow
            ? _gold
            : held
                ? ClassicColors.blue
                : ClassicColors.financeAccent;
    String tr(String en, String hi) => _tr(context, en, hi);
    return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap,
            child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                        child: Text(p.name,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                    const Icon(Icons.chevron_right, color: ClassicColors.muted)
                  ]),
                  Text(
                      [
                        p.sku,
                        if (p.rack.isNotEmpty) '${tr("Rack", "रैक")} ${p.rack}',
                        if (showShop) _shop(p.shopId)
                      ].join(' · '),
                      style: _hint),
                  const SizedBox(height: 10),
                  Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${stockAmount(p.available, p.unit)} ${tr("available", "उपलब्ध")}',
                            style:
                                TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
                        if (short || held)
                          StatusBadge(
                              label: p.isOut
                                  ? tr('Out of stock', 'खत्म')
                                  : p.isLow
                                      ? tr('Low stock', 'कम स्टॉक')
                                      : tr('All reserved', 'सब आरक्षित'),
                              tone: p.isOut
                                  ? StatusTone.red
                                  : p.isLow
                                      ? StatusTone.amber
                                      : StatusTone.blue),
                      ]),
                  if (p.reserved > 0 || short)
                    Text(
                        [
                          if (p.reserved > 0)
                            '${stockUnits(p.reserved)} ${tr("reserved", "आरक्षित")}',
                          if (short) '${tr("Minimum", "न्यूनतम")} ${stockUnits(p.minimum)}',
                          if (p.quantity < p.minimum)
                            '${tr("Short by", "कमी")} ${stockAmount(p.minimum - p.quantity, p.unit)}'
                        ].join(' · '),
                        style: _hint),
                ]))));
  }
}

void _showStockWriteConfirmation(ScaffoldMessengerState? messenger, String message) {
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _humanizeStockTag(String tag) => switch (tag) {
      'GENUINE_OEM' => 'Genuine OEM',
      'USED_SECOND_HAND' => 'Used part',
      'VENDOR_UDHAR' => 'Supplier credit',
      'PAID_CASH' => 'Paid in cash',
      'PAID_UPI' => 'Paid by UPI',
      'PAID_BANK' => 'Paid by bank',
      _ => tag
          .toLowerCase()
          .split('_')
          .map((part) => part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}')
          .join(' '),
    };
