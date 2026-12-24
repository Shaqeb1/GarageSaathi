import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/responsive_sheet.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/reverse_payment_dialog.dart';
import 'collect_outstanding.dart';
import '../../widgets/garage_summary.dart';

part 'cash_activity.dart';
part 'cash_entry.dart';
part 'udhar.dart';

String _shopName(String id) => id == 'all' ? 'All shops' : id.replaceAll('shop_', 'Shop ');
String _tr(BuildContext context, String en, String hi) =>
    AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;

extension _Drawer on CashRegisterSummary {
  int get collected => cashCollectedPaise + upiCollectedPaise + bankCollectedPaise;
  bool get single => shopId != 'all';
}

class CashScreen extends ConsumerStatefulWidget {
  const CashScreen({super.key});

  @override
  ConsumerState<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends ConsumerState<CashScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final Set<String> _collecting = {};
  bool _udhar = false;
  bool _oldest = true;

  String tr(String en, String hi) => _tr(context, en, hi);

  void _viewDues(bool value) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _udhar = value;
      _search.clear();
      _oldest = true;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(cashSummaryProvider);
    ref.invalidate(udharDuesProvider);
    ref.invalidate(overviewProvider);
  }

  Future<void> _entry(CashRegisterSummary cash, {bool close = false}) async {
    if (!cash.single || cash.closed) return;
    final saved = await showResponsiveSheet<String>(
        context: context,
        dismissible: false,
        builder: (_) => close ? _ClosingSheet(cash: cash) : _ExpenseSheet(cash: cash));
    if (!mounted) return;
    _refresh();
    if (saved != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(saved)));
    }
  }

  void _activity(CashRegisterSummary cash, {bool expenses = false}) {
    showResponsiveSheet<void>(
        context: context,
        builder: (_) =>
            _ActivitySheet(cash: cash, client: ref.read(apiClientProvider), expenses: expenses));
  }

  Future<void> _collectDue(UdharDueItem due) async {
    setState(() => _collecting.add(due.id));
    try {
      await collectOutstanding(context, ref, due);
    } finally {
      if (mounted) setState(() => _collecting.remove(due.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedShopProvider, (_, __) => _viewDues(false));
    final cashAsync = ref.watch(cashSummaryProvider);
    final owner = ref.watch(bootstrapProvider).value?.actor.isOwner == true;
    final selected = ref.watch(selectedShopProvider);
    final dues = ref.watch(udharDuesProvider);
    return PopScope(
        canPop: !_udhar,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && _udhar) _viewDues(false);
        },
        child: RefreshIndicator(
            onRefresh: () async {
              _refresh();
              try {
                await Future.wait<Object>(
                    [ref.read(cashSummaryProvider.future), ref.read(udharDuesProvider.future)]);
              } catch (_) {/* Provider errors are displayed below. */}
            },
            child: ListView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: ClassicSpacing.page(context),
                children: [
                  if (_udhar)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            onPressed: () => _viewDues(false),
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: Text(tr('Back to accounts', 'खाते पर लौटें')))),
                  ClassicPageHeader(
                      eyebrow: [
                        _shopName(selected).toUpperCase(),
                        if (cashAsync.value?.shopId == selected)
                          garageDate(cashAsync.value!.businessDate)
                      ].join(' · '),
                      title: _udhar
                          ? tr('Customer udhar', 'ग्राहक उधार')
                          : tr('Cash & accounts', 'कैश और खाते'),
                      area: ClassicArea.finance,
                      bottomSpacing: 14,
                      action: owner && !_udhar
                          ? IconButton(
                              tooltip: tr('Owner reports', 'रिपोर्ट'),
                              onPressed: () => context.go('/reports'),
                              icon: const Icon(Icons.bar_chart_rounded))
                          : null),
                  if (_udhar)
                    dues.when(
                        skipLoadingOnReload: false,
                        loading: () => const LinearProgressIndicator(),
                        error: (_, __) => TextButton(
                            onPressed: _refresh, child: const Text('Reload customer balances')),
                        data: (items) => _dueList(
                            items,
                            selected,
                            owner,
                            cashAsync.value?.closed == false &&
                                !cashAsync.isLoading &&
                                !cashAsync.hasError &&
                                cashAsync.value?.shopId == selected))
                  else
                    cashAsync.when(
                        skipLoadingOnRefresh: false,
                        skipLoadingOnReload: false,
                        loading: () => const LinearProgressIndicator(),
                        error: (_, __) => TextButton(
                            onPressed: _refresh,
                            child: const Text('Could not load accounts. Try again')),
                        data: (cash) => _overview(cash, owner))
                ])));
  }

  Widget _overview(CashRegisterSummary cash, bool owner) {
    final edit = cash.single && !cash.closed;
    final hero = _Collections(cash: cash, onTap: owner ? () => _activity(cash) : null);
    final tiles = LayoutBuilder(builder: (context, c) {
      final pair = c.maxWidth >= MediaQuery.textScalerOf(context).scale(285);
      final width = pair ? (c.maxWidth - 10) / 2 : c.maxWidth;
      return Wrap(spacing: 10, runSpacing: 10, children: [
        SizedBox(
            width: width,
            child: _TotalTile(
                label: tr('Cash expenses', 'नकद खर्च'),
                amount: cash.cashExpensesPaise,
                icon: Icons.receipt_long_outlined,
                color: ClassicColors.amber,
                onTap: owner ? () => _activity(cash, expenses: true) : null)),
        SizedBox(
            width: width,
            child: _TotalTile(
                label: tr('Udhar pending', 'बकाया उधार'),
                amount: cash.pendingDuesPaise,
                icon: Icons.people_outline_rounded,
                color: ClassicColors.jobsAccent,
                onTap: () => _viewDues(true))),
      ]);
    });
    final actions = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      hero,
      const SizedBox(height: 12),
      tiles,
      if (edit) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () => _entry(cash),
            label: Text(tr('Add expense', 'खर्च जोड़ें')),
            icon: const Icon(Icons.add_rounded)),
      ],
      if (!cash.single) ...[
        const SizedBox(height: 12),
        Text(tr('Choose a shop above to record cash, collect udhar or close the day.',
            'खर्च, वसूली या दिन बंद करने के लिए ऊपर शाखा चुनें।'))
      ],
    ]);
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      final drawer = _DrawerCard(
          cash: cash, wide: wide, onClose: edit ? () => _entry(cash, close: true) : null);
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: actions),
          const SizedBox(width: 18),
          Expanded(child: drawer)
        ]);
      }
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [actions, const SizedBox(height: 14), drawer]);
    });
  }

  Widget _dueList(List<UdharDueItem> dues, String shop, bool owner, bool available) {
    final term = _search.text.trim().toLowerCase();
    final plate = normalizePlate(term);
    final filtered = dues
        .where((item) =>
            term.isEmpty ||
            item.customerName.toLowerCase().contains(term) ||
            (plate.isNotEmpty && normalizePlate(item.plate).contains(plate)) ||
            (!item.isOpening && item.jobNumber.toString().contains(term)))
        .toList()
      ..sort((a, b) =>
          _oldest ? b.daysOverdue.compareTo(a.daysOverdue) : b.duePaise.compareTo(a.duePaise));
    final total = dues.fold<int>(0, (sum, d) => sum + d.duePaise);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GarageHero(
          tr('Total udhar pending', 'कुल बकाया'),
          formatPaiseInr(total),
          tr('Repair bills and old balances · ${dues.length} open',
              'मरम्मत के बिल और पुराने उधार · ${dues.length} बाकी')),
      if (shop == 'all')
        Text(tr('Select a shop to collect a payment.', 'भुगतान लेने के लिए शाखा चुनें।'))
      else if (!available)
        Text(tr('Collections need an open cash drawer.', 'भुगतान के लिए खुला कैश ड्रॉअर चाहिए।')),
      if (owner)
        Wrap(spacing: 6, children: [
          if (shop != 'all')
            TextButton.icon(
                onPressed: () async {
                  final saved = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) =>
                          _OpeningDueDialog(client: ref.read(apiClientProvider), shopId: shop));
                  if (saved == true && mounted) _refresh();
                },
                icon: const Icon(Icons.add_rounded, size: 19),
                label: Text(tr('Add old udhar', 'पुराना उधार जोड़ें'))),
          TextButton.icon(
              onPressed: () async {
                await showDialog<void>(
                    context: context,
                    builder: (_) =>
                        _OpeningHistoryDialog(client: ref.read(apiClientProvider), shopId: shop));
                if (mounted) _refresh();
              },
              icon: const Icon(Icons.history_rounded, size: 19),
              label: Text(tr('Old udhar history', 'पुराने उधार का विवरण')))
        ]),
      if (dues.isEmpty)
        Padding(
            padding: const EdgeInsets.all(20),
            child: Text(tr('All customer balances are clear.', 'सभी उधार चुकाए गए हैं।')))
      else ...[
        const SizedBox(height: 8),
        TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: tr('Name, vehicle or job number', 'नाम, गाड़ी या जॉब नंबर'),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: term.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_search.clear)))),
        const SizedBox(height: 6),
        GarageTabs(
            labels: [tr('Oldest first', 'पुराना पहले'), tr('Largest first', 'बड़ी रकम पहले')],
            index: _oldest ? 0 : 1,
            onSelect: (index) => setState(() => _oldest = index == 0),
            color: ClassicColors.financeAccent),
        if (filtered.isEmpty) Text(tr('No matching balances.', 'कोई बकाया नहीं मिला।')),
        for (final due in filtered)
          Card(
              key: ValueKey(due.id),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(due.customerName,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                          StatusBadge(
                              label: due.daysOverdue <= 0
                                  ? tr('Today', 'आज')
                                  : tr('${due.daysOverdue} days old',
                                      '${due.daysOverdue} दिन पुराने'),
                              tone: due.daysOverdue >= 15 ? StatusTone.red : StatusTone.amber)
                        ]),
                    const SizedBox(height: 5),
                    Text([
                      if (shop == 'all') _shopName(due.shopId),
                      due.isOpening ? tr('Old udhar', 'पुराना उधार') : 'Job #${due.jobNumber}',
                      if (due.plate.isNotEmpty) due.plate
                    ].join(' · ')),
                    const SizedBox(height: 5),
                    Text(
                        tr('Total ${formatPaiseInr(due.totalPaise)}   ·   Paid ${formatPaiseInr(due.paidPaise)}',
                            'कुल ${formatPaiseInr(due.totalPaise)} · मिले ${formatPaiseInr(due.paidPaise)}'),
                        style: const TextStyle(color: ClassicColors.muted)),
                    const SizedBox(height: 12),
                    if (shop == due.shopId && available)
                      FilledButton(
                          onPressed: _collecting.isEmpty ? () => _collectDue(due) : null,
                          child: Text(_collecting.contains(due.id)
                              ? tr('Opening…', 'कृपया रुकें…')
                              : tr('Collect ${formatPaiseInr(due.duePaise)}',
                                  '${formatPaiseInr(due.duePaise)} लें')))
                    else
                      Text(
                          tr('Due ${formatPaiseInr(due.duePaise)}',
                              '${formatPaiseInr(due.duePaise)} बाकी'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ])))
      ],
      TextButton.icon(
          onPressed: () => context.go('/wash'),
          icon: const Icon(Icons.local_car_wash_outlined),
          label: Text(tr('View wash balances separately', 'धुलाई का बकाया अलग देखें'))),
    ]);
  }
}

class _Collections extends StatelessWidget {
  const _Collections({required this.cash, required this.onTap});
  final CashRegisterSummary cash;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    String tr(String en, String hi) => _tr(context, en, hi);
    final items = [
      (tr('Cash', 'नकद'), cash.cashCollectedPaise),
      ('UPI', cash.upiCollectedPaise),
      (tr('Bank', 'बैंक'), cash.bankCollectedPaise)
    ];
    return Material(
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Ink(
            decoration: const BoxDecoration(gradient: ClassicColors.heroGradient),
            child: InkWell(
                onTap: onTap,
                child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                            child: Text(tr('Today’s collections', 'आज की वसूली'),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600))),
                        if (onTap != null)
                          const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 21)
                      ]),
                      const SizedBox(height: 4),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedSwitcher(
                              duration: ClassicMotion.effective(context, ClassicMotion.page),
                              child: Text(formatPaiseInr(cash.collected),
                                  key: ValueKey(cash.collected),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 34,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.5)))),
                      const Divider(height: 26, color: Colors.white24),
                      Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            for (final (name, amount) in items)
                              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(name,
                                    style: const TextStyle(color: Color(0xffceede5), fontSize: 13)),
                                Text(formatPaiseInr(amount),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 17))
                              ])
                          ])
                    ])))));
  }
}

class _TotalTile extends StatelessWidget {
  const _TotalTile(
      {required this.label,
      required this.amount,
      required this.icon,
      required this.color,
      this.onTap});
  final String label;
  final int amount;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(13),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(icon, size: 21, color: color),
                  const Spacer(),
                  if (onTap != null)
                    const Icon(Icons.chevron_right_rounded, size: 21, color: ClassicColors.muted)
                ]),
                const SizedBox(height: 7),
                Text(label,
                    style:
                        const TextStyle(fontWeight: FontWeight.w600, color: ClassicColors.muted)),
                Text(formatPaiseInr(amount),
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: color))
              ]))));
}

class _DrawerCard extends StatelessWidget {
  const _DrawerCard({required this.cash, required this.wide, required this.onClose});
  final CashRegisterSummary cash;
  final bool wide;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    String tr(String en, String hi) => _tr(context, en, hi);
    final counted = cash.countedClosingPaise;
    return Card(
        margin: EdgeInsets.zero,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 5, spacing: 6, children: [
                Text(tr('Cash drawer', 'कैश ड्रॉअर'),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                if (cash.single)
                  StatusBadge(
                      label: cash.closed ? tr('Day closed', 'दिन बंद') : tr('Open', 'खुला'),
                      tone: cash.closed ? StatusTone.steel : StatusTone.green)
              ]),
              const SizedBox(height: 8),
              Text(tr('Expected cash', 'अपेक्षित नकद'),
                  style: const TextStyle(color: ClassicColors.muted)),
              Text(formatPaiseInr(cash.expectedDrawerPaise),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 26)),
              if (counted != null) ...[
                _CashLine(
                    label: tr('Counted cash', 'गिना नकद'),
                    value: formatPaiseInr(counted),
                    isLast: true),
                _Variance(difference: counted - cash.expectedDrawerPaise),
                if ((cash.closingNote ?? '').isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(cash.closingNote!)),
              ],
              ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: wide,
                  title: Text(tr('Drawer activity', 'नकद का हिसाब'),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  children: [
                    _CashLine(
                        label: tr('Opening cash', 'शुरुआती नकद'),
                        value: formatPaiseInr(cash.openingPaise)),
                    _CashLine(
                        label: tr('Cash collected', 'नकद मिला'),
                        value: formatPaiseInr(cash.cashCollectedPaise)),
                    _CashLine(
                        label: tr('Cash expenses', 'नकद खर्च'),
                        value: formatPaiseInr(-cash.cashExpensesPaise)),
                    _CashLine(
                        label: tr('Owner pickups', 'मालिक ने निकाला'),
                        value: formatPaiseInr(-cash.ownerPickupPaise)),
                    _CashLine(
                        label: tr('Expected cash', 'अपेक्षित नकद'),
                        value: formatPaiseInr(cash.expectedDrawerPaise),
                        highlight: true,
                        isLast: true)
                  ]),
              if (onClose != null) ...[
                const SizedBox(height: 5),
                FilledButton.icon(
                    onPressed: onClose,
                    icon: const Icon(Icons.lock_outline_rounded, size: 19),
                    label: Text(tr('Close day', 'दिन बंद करें'))),
              ]
            ])));
  }
}

class _CashLine extends StatelessWidget {
  const _CashLine({
    required this.label,
    required this.value,
    this.highlight = false,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool highlight;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: isLast
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: ClassicColors.line)),
            ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: highlight ? 16 : 14,
                fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
                color: highlight ? ClassicColors.teal : ClassicColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: highlight ? 16 : 14,
                fontWeight: FontWeight.w800,
                color: highlight ? ClassicColors.teal : ClassicColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
