import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/status_badge.dart';
import '../jobs/job_detail_sheet.dart';
import '../../widgets/garage_summary.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _tab = 0;
  late DateTime _from;
  late DateTime _to;
  Map<String, dynamic>? _report;
  Object? _error;
  String? _loadedKey, _loadingKey;
  ClassicApiClient? _loadedClient, _loadingClient;
  int _loadGeneration = 0;
  bool _loading = false;
  bool _exporting = false;
  String? _openingJobId;
  int _invoicePage = 1;
  int _collectionPage = 1;
  int _duePage = 1;
  int _closurePage = 1;
  static const int _detailPageSize = 50;

  DateTime get _businessToday =>
      ref.read(appConfigProvider).useSyntheticData ? DateTime(2026, 12, 12) : DateTime.now();

  @override
  void initState() {
    super.initState();
    _to = _businessToday;
    _from = _to.subtract(const Duration(days: 29));
  }

  String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  String _requestKey(String shopId) {
    final scenario = ref.read(appConfigProvider).useSyntheticData
        ? ref.read(syntheticWorkshopRepositoryProvider).demoPresetName
        : 'connected';
    return '$shopId|$scenario|${_day(_from)}|${_day(_to)}|$_invoicePage|$_collectionPage|$_duePage|$_closurePage';
  }

  Future<void> _openInvoiceJob(Map<String, dynamic> row) async {
    final jobId = row['jobId'] as String?;
    if (jobId == null || _openingJobId != null) return;
    final client = ref.read(apiClientProvider);
    final shop = ref.read(selectedShopProvider);
    if (shop != row['shopId']) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Select this invoice’s branch before opening its job.'),
      ));
      return;
    }
    setState(() => _openingJobId = jobId);
    try {
      final detail = await client.fetchJobDetail(jobId);
      if (!mounted ||
          ref.read(apiClientProvider) != client ||
          ref.read(selectedShopProvider) != shop) {
        return;
      }
      await showJobDetailSheet(context, ref, job: detail.job);
      if (mounted &&
          ref.read(apiClientProvider) == client &&
          ref.read(selectedShopProvider) == shop) {
        await _load(shop);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not open the job. Check your connection and try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _openingJobId = null);
    }
  }

  Future<void> _load(String shopId) async {
    if (!mounted || ref.read(selectedShopProvider) != shopId) return;
    final key = _requestKey(shopId);
    final client = ref.read(apiClientProvider);
    final generation = ++_loadGeneration;
    _loadingKey = key;
    _loadingClient = client;
    setState(() {
      _loading = true;
      _error = null;
      if (_loadedKey != key || _loadedClient != client) _report = null;
    });
    try {
      final data = await client.readStaff('reports/owner', query: {
        'shop_id': shopId,
        'from': _day(_from),
        'to': _day(_to),
        'page_size': '$_detailPageSize',
        'invoice_page': '$_invoicePage',
        'collection_page': '$_collectionPage',
        'due_page': '$_duePage',
        'closure_page': '$_closurePage',
      });
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(apiClientProvider) != client ||
          _loadingClient != client ||
          ref.read(selectedShopProvider) != shopId ||
          key != _requestKey(shopId)) {
        return;
      }
      setState(() {
        _report = data;
        _loadedKey = key;
        _loadedClient = client;
      });
    } catch (error) {
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(apiClientProvider) != client ||
          _loadingClient != client ||
          ref.read(selectedShopProvider) != shopId ||
          key != _requestKey(shopId)) {
        return;
      }
      setState(() {
        _error = error;
        if (error is ApiException && (error.isPermissionError || error.isUnsupported)) {
          _report = null;
        }
        _loadedKey = key;
        _loadedClient = client;
      });
    } finally {
      if (mounted &&
          generation == _loadGeneration &&
          _loadingKey == key &&
          _loadingClient == client) {
        _loadingKey = null;
        _loadingClient = null;
        if (ref.read(selectedShopProvider) == shopId && ref.read(apiClientProvider) == client) {
          setState(() => _loading = false);
        }
      }
    }
  }

  Future<void> _chooseDates() async {
    final selected = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: _businessToday.add(const Duration(days: 1)),
        initialDateRange: DateTimeRange(start: _from, end: _to));
    if (selected == null || !mounted) return;
    _setDates(selected.start, selected.end);
  }

  void _setDates(DateTime from, DateTime to) {
    setState(() {
      _from = from;
      _to = to;
      _invoicePage = 1;
      _collectionPage = 1;
      _duePage = 1;
      _closurePage = 1;
      _report = null;
      _loadedKey = null;
    });
  }

  void _changeDetailPage(String section, int delta) {
    final current = switch (section) {
      'invoicing' => _invoicePage,
      'collections' => _collectionPage,
      'customerDues' => _duePage,
      'cashClosures' => _closurePage,
      _ => 1,
    };
    final next = current + delta;
    if (next < 1 || _loading) return;
    setState(() {
      switch (section) {
        case 'invoicing':
          _invoicePage = next;
          break;
        case 'collections':
          _collectionPage = next;
          break;
        case 'customerDues':
          _duePage = next;
          break;
        case 'cashClosures':
          _closurePage = next;
          break;
        default:
          return;
      }
      _report = null;
      _loadedKey = null;
    });
  }

  bool _hasMore(Map<String, dynamic> report, String section) {
    final value = report[section];
    if (value is! Map) return false;
    final pagination = value['pagination'];
    return pagination is Map && pagination['hasMore'] == true;
  }

  Widget _pageControl(String section, int page, Map<String, dynamic> report) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          IconButton(
            onPressed: page > 1 && !_loading ? () => _changeDetailPage(section, -1) : null,
            icon: const Icon(Icons.chevron_left, color: ClassicColors.financeAccent),
            tooltip: 'Previous $section page',
            visualDensity: VisualDensity.compact,
          ),
          Text('Page $page', style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          IconButton(
            onPressed:
                _hasMore(report, section) && !_loading ? () => _changeDetailPage(section, 1) : null,
            icon: const Icon(Icons.chevron_right, color: ClassicColors.financeAccent),
            tooltip: 'Next $section page',
            visualDensity: VisualDensity.compact,
          ),
        ],
      );

  Future<void> _exportLoadedRows(Map<String, dynamic> report) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final scope = report['scope'] as Map<String, dynamic>;
      final invoiceRows =
          ((report['invoicing'] as Map<String, dynamic>)['invoices'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final collectionRows =
          ((report['collections'] as Map<String, dynamic>)['events'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final dueRows = ((report['customerDues'] as Map<String, dynamic>)['items'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      const headers = [
        'row_type',
        'shop_id',
        'business_date',
        'document',
        'customer',
        'registration',
        'kind',
        'payment_mode',
        'amount_paise',
        'balance_paise',
        'is_reversal',
        'reason',
        'range_from',
        'range_to',
      ];
      final rows = <List<Object?>>[headers];
      for (final row in invoiceRows) {
        rows.add([
          'INVOICE_PREVIEW',
          row['shopId'],
          row['businessDate'],
          row['invoiceNumber'],
          row['customerName'],
          row['registration'],
          '',
          '',
          row['totalPaise'],
          null,
          '',
          row['description'],
          scope['from'],
          scope['to'],
        ]);
      }
      for (final row in collectionRows) {
        rows.add([
          'COLLECTION_EVENT_PREVIEW',
          row['shopId'],
          row['businessDate'],
          row['documentNumber'],
          row['customerName'],
          row['registration'],
          row['kind'],
          row['mode'],
          row['amountPaise'],
          null,
          row['reversed'] == 1 ? 'YES' : 'NO',
          row['reversed'] == 1 ? row['reversalReason'] : row['reference'],
          scope['from'],
          scope['to'],
        ]);
      }
      for (final row in dueRows) {
        rows.add([
          'DUE_PREVIEW',
          row['shopId'],
          row['businessDate'],
          row['documentNumber'],
          row['customerName'],
          row['registration'],
          '',
          '',
          null,
          row['balancePaise'],
          '',
          '',
          scope['from'],
          scope['to'],
        ]);
      }
      final csv = '${rows.map((row) => row.map(_csvCell).join(',')).join('\r\n')}\r\n';
      final path = await FilePicker.saveFile(
        fileName: 'classic-automotive-report-row-previews.csv',
        bytes: Uint8List.fromList(utf8.encode('\uFEFF$csv')),
        mimeType: 'text/csv',
        allowedExtensions: ['csv'],
      );
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
          'CSV saved: loaded previews only (the current page from each detail section). This is not a complete accountant export.',
        )));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not export the loaded report rows.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _csvCell(Object? value) {
    if (value == null) return '""';
    final text = value.toString();
    // Keep numeric values as numeric CSV cells. Text is apostrophe-prefixed if
    // its first non-control/whitespace character could start a spreadsheet formula.
    final numeric = value is num && value.toString().isNotEmpty;
    final protected =
        !numeric && RegExp(r'^[\s\x00-\x1f]*[=+\-@]').hasMatch(text) ? "'$text" : text;
    return '"${protected.replaceAll('"', '""')}"';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(demoWorkspaceRevisionProvider);
    final shopId = ref.watch(selectedShopProvider);
    final client = ref.watch(apiClientProvider);
    final bootstrap = ref.watch(bootstrapProvider).value;
    final owner = bootstrap?.actor.isOwner ?? false;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.finance);
    final requestKey = _requestKey(shopId);
    final today = DateTime.tryParse(bootstrap?.businessDate ?? '') ?? _businessToday;
    if (owner &&
        (_loadedKey != requestKey || _loadedClient != client) &&
        (_loadingKey != requestKey || _loadingClient != client)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref.read(selectedShopProvider) == shopId &&
            ref.read(apiClientProvider) == client &&
            (_loadedKey != requestKey || _loadedClient != client) &&
            (_loadingKey != requestKey || _loadingClient != client)) {
          _load(shopId);
        }
      });
    }
    if (!owner) {
      return const Center(
          child: Card(
              color: ClassicColors.utilityTint,
              child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('Owner access is required for reports.'))));
    }
    final branches = bootstrap?.branches ?? const [];
    final branchLabel = shopId == 'all'
        ? 'All branches'
        : branches
                .where((branch) => branch.id == shopId)
                .map((branch) => branch.name)
                .firstOrNull ??
            'Selected branch';
    final reportReady = _loadedKey == requestKey && _loadedClient == client ? _report : null;
    final invoicing = reportReady?['invoicing'] as Map<String, dynamic>?;
    final collections = reportReady?['collections'] as Map<String, dynamic>?;
    final dues = reportReady?['customerDues'] as Map<String, dynamic>?;
    final ageing = dues?['ageing'] as Map<String, dynamic>?;
    final outflows = reportReady?['outflows'] as Map<String, dynamic>?;
    final wash = reportReady?['washOrders'] as Map<String, dynamic>?;
    final cashClosures = reportReady?['cashClosures'] as Map<String, dynamic>?;
    final branchComparisons = reportReady?['branchComparisons'] as Map<String, dynamic>?;
    final reportScope = reportReady?['scope'] as Map<String, dynamic>?;

    final comparisons =
        (branchComparisons?['branches'] as List? ?? const []).cast<Map<String, dynamic>>();
    List<(String, Object?)> modes(String key) => [
          for (final row in (collections?[key] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              paymentModeDisplay(row['mode'] as String? ?? '', AppLocalizations.of(context)),
              row['amountPaise']
            )
        ];
    return RefreshIndicator(
        onRefresh: () => _load(shopId),
        child: ListView(padding: ClassicSpacing.page(context), children: [
          ClassicPageHeader(
            eyebrow: 'OWNER VIEW',
            title: 'Reports',
            area: ClassicArea.finance,
            bottomSpacing: 8,
            action: IconButton(
                onPressed: _loading ? null : () => _load(shopId),
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh report'),
          ),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 40),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration:
                  BoxDecoration(color: areaStyle.tint, borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.storefront_outlined, size: 18, color: areaStyle.accent),
                const SizedBox(width: 8),
                Flexible(
                    child: Text(branchLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w600))),
              ]),
            ),
            OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)),
                onPressed: _chooseDates,
                icon: const Icon(Icons.calendar_today),
                label: Text('${garageDate(_day(_from))} – ${garageDate(_day(_to))}')),
          ]),
          Wrap(spacing: 6, children: [
            for (final (label, start) in [
              ('Today', today),
              ('Last 7 days', DateTime(today.year, today.month, today.day - 6)),
              ('This month', DateTime(today.year, today.month)),
            ])
              TextButton(
                  onPressed: () => _setDates(start, today),
                  child: Text(label, style: TextStyle(color: areaStyle.accent))),
          ]),
          const SizedBox(height: 12),
          GarageTabs(
              labels: const ['Overview', 'Payments', 'Udhar', 'Cash out', 'Shops', 'Records'],
              index: _tab,
              color: areaStyle.accent,
              onSelect: (i) => setState(() => _tab = i)),
          if (_loading && reportReady == null)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 14), child: LinearProgressIndicator()),
          if (_error != null)
            ClassicStateCard.loadFailure(
              error: _error!,
              title: reportReady != null ? 'Showing last-loaded reports' : 'Could not load reports',
              area: ClassicArea.finance,
              stale: reportReady != null,
              onRetry: _loading ? null : () => _load(shopId),
            ),
          if (reportReady != null) ...[
            if (_tab == 0) ...[
              GarageHero('Money received', _money(collections?['overallNetPaise']),
                  'After payment reversals · All payment methods'),
              GarageStats([
                stat('Repair bills', _money(invoicing?['issuedPaise'])),
                stat('Wash charges', _money(wash?['chargesPaise']), ClassicColors.teal,
                    ClassicColors.tealPale),
                stat('Udhar pending', _money(dues?['outstandingPaise']), ClassicColors.amber,
                    ClassicColors.amberPale),
                stat('Cash expenses', _money(outflows?['expensesPaise']), ClassicColors.danger,
                    ClassicColors.dangerPale)
              ]),
              _MoneyChart('Where money came from', [
                ('Repair bills', collections?['invoiceNetPaise']),
                ('Wash', collections?['washNetPaise']),
                ('Counter sales', collections?['counterSaleNetPaise']),
                ('Old udhar', collections?['openingDueNetPaise'])
              ]),
              _PaymentMix(modes('overallByMode')),
              Text(
                  '${invoicing?['invoiceCount'] ?? 0} repair bills · ${wash?['count'] ?? 0} washes delivered. Collections can include old bills. Udhar excludes wash balances.'),
              ClassicSectionCard(
                  area: ClassicArea.finance,
                  tinted: true,
                  padding: EdgeInsets.zero,
                  margin: const EdgeInsets.only(top: 8),
                  child: ExpansionTile(
                    leading: Icon(Icons.info_outline, color: areaStyle.accent),
                    title: Text('How to read these totals',
                        style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700)),
                    subtitle: const Text(
                        'Use these figures to check daily activity. Profit is excluded.'),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      const Text(
                          'Amounts use business dates. Invoices, collections, open balances and recorded outflows are separate measures. Each detail section pages independently at $_detailPageSize rows. The CSV includes only loaded preview rows; tax, payables, settlements and costing rules remain gated.')
                    ],
                  )),
            ],
            if (_tab == 1) ...[
              GarageHero('Money received', _money(collections?['overallNetPaise']),
                  'Reversals are deducted on the day they are recorded.'),
              _MoneyChart('All payments', modes('overallByMode')),
              _MoneyChart('Repair payments', modes('invoiceByMode')),
              _MoneyChart('Counter payments', modes('counterSaleByMode')),
              _Section(
                  title: 'Payments and returns',
                  pagination: collections == null
                      ? null
                      : _pageControl('collections', _collectionPage, reportReady),
                  footer:
                      'Collection rows are paged; reversals are dated when recorded and carry their reason. Invoice events can open their repair job; values are event movements, not original-receipt restatements.',
                  child: _simpleList(
                    (collections?['events'] as List<dynamic>? ?? const [])
                        .cast<Map<String, dynamic>>(),
                    (r) =>
                        '${r['businessDate']} · ${_collectionKind('${r['kind']}')} · ${r['customerName'] ?? 'Walk-in customer'} · ${r['registration'] ?? ''}  |  ${r['reversed'] == 1 ? 'Reversal · ${r['reversalReason'] ?? 'No reason recorded'}' : paymentModeDisplay(r['mode'] as String? ?? '', AppLocalizations.of(context))} ${_money(r['amountPaise'])}',
                    onOpen: _openingJobId == null ? _openInvoiceJob : null,
                  )),
            ],
            if (_tab == 2) ...[
              GarageHero('Udhar pending', _money(dues?['outstandingPaise']),
                  'At ${garageDate(_day(_to))} · Excludes wash balances'),
              if (ageing != null)
                _MoneyChart('How old are unpaid bills?', [
                  ('Up to 30 days', ageing['age0To30Paise']),
                  ('31–60 days', ageing['age31To60Paise']),
                  ('61–90 days', ageing['age61To90Paise']),
                  ('Over 90 days', ageing['ageOver90Paise']),
                  if ((ageing['ageUnknownPaise'] as num? ?? 0) > 0)
                    ('Date missing', ageing['ageUnknownPaise'])
                ]),
              _Section(
                  title: 'Customer dues',
                  pagination:
                      dues == null ? null : _pageControl('customerDues', _duePage, reportReady),
                  footer:
                      'Due rows are paged; the total above includes open repair, counter-sale and opening balances as of ${dues?['asOf'] ?? _day(_to)}. Select a repair invoice row to inspect its job. Wash balances are excluded.',
                  child: _simpleList(
                    (dues?['items'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>(),
                    (r) =>
                        '${r['customerName']} · ${r['registration'] ?? ''}  |  ${r['documentNumber']} · ${_money(r['balancePaise'])}',
                    onOpen: _openingJobId == null ? _openInvoiceJob : null,
                  )),
            ],
            if (_tab == 3) ...[
              _MoneyChart('Cash taken out', [
                ('Expenses', outflows?['expensesPaise']),
                ('Owner pickups', outflows?['ownerPickupPaise'])
              ]),
              _Section(
                  title: 'Recorded cash outflows',
                  footer:
                      'Expense rows include recorded cash vendor purchases and settlements. Owner pickups are separate. Non-cash vendor settlements and payroll cash movements are excluded.',
                  child: _simpleList(
                      (outflows?['entries'] as List<dynamic>? ?? const [])
                          .cast<Map<String, dynamic>>(),
                      (r) =>
                          '${r['shopId']} · ${r['kind'] == 'OWNER_PICKUP' ? 'Owner pickup' : 'Expense'}  |  ${_money(r['amountPaise'])} · ${r['count']} entries')),
              _Section(
                  title: 'Recorded cash closes',
                  pagination: cashClosures == null
                      ? null
                      : _pageControl('cashClosures', _closurePage, reportReady),
                  footer: cashClosures?['basis'] as String?,
                  child: _simpleList(
                      (cashClosures?['rows'] as List<dynamic>? ?? const [])
                          .cast<Map<String, dynamic>>(),
                      (r) =>
                          '${r['shopName']} · ${r['businessDate']}\nExpected ${_money(r['expectedPaise'])} · counted ${_money(r['countedPaise'])} · variance ${_money(r['variancePaise'])}\nClosed by ${r['closedByName']} · ${r['closedAt']}')),
            ],
            if (_tab == 4) ...[
              _MoneyChart('Money received by shop',
                  [for (final row in comparisons) ('${row['name']}', row['netCollectionsPaise'])]),
              _MoneyChart('Pending udhar by shop',
                  [for (final row in comparisons) ('${row['name']}', row['outstandingPaise'])]),
              _Section(
                title: 'Compare shops',
                footer:
                    '${branchComparisons?['basis'] ?? ''} ${branchComparisons?['exclusions'] ?? ''} These are separately read summaries, not a snapshot-consistent comparison.',
                child: _simpleList(
                  (branchComparisons?['branches'] as List<dynamic>? ?? const [])
                      .cast<Map<String, dynamic>>(),
                  (r) => '${r['name']}\n'
                      'Invoices ${_money(r['invoicedPaise'])} (${r['invoiceCount']}) · net collections ${_money(r['netCollectionsPaise'])}\n'
                      'Dues as of ${_day(_to)} ${_money(r['outstandingPaise'])} (${r['dueCount']} open repair, counter-sale and opening balances)\n'
                      'Recorded expenses ${_money(r['expensesPaise'])} · owner pickups ${_money(r['ownerPickupPaise'])}\n'
                      'Delivered wash charges ${_money(r['deliveredWashPaise'])} (${r['deliveredWashCount']} orders)',
                ),
              ),
            ],
            if (_tab == 5) ...[
              Text('Figures up to ${garageDate(reportScope?['asOf'] as String? ?? _day(_to))}'),
              Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: areaStyle.accent,
                        side: BorderSide(color: areaStyle.accent)),
                    onPressed: _exporting ? null : () => _exportLoadedRows(reportReady),
                    icon: _exporting
                        ? const SizedBox(
                            width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.download_outlined),
                    label: Text(_exporting ? 'Preparing CSV…' : 'Save loaded rows (CSV)'),
                  )),
              _Section(
                  title: 'Recent invoices',
                  pagination: invoicing == null
                      ? null
                      : _pageControl('invoicing', _invoicePage, reportReady),
                  footer:
                      'Select the invoice branch, then open a row to view its repair job. Invoice totals include the full period.',
                  child: _ExpandableReportRows(
                    rows: (invoicing?['invoices'] as List<dynamic>? ?? const [])
                        .cast<Map<String, dynamic>>(),
                    label: (r) =>
                        '${r['customerName']} · ${r['registration']}  |  ${r['invoiceNumber']} · ${_money(r['totalPaise'])} · ${r['businessDate']}',
                    onOpen: _openingJobId == null ? _openInvoiceJob : null,
                  )),
              _Section(
                  title: 'Check totals',
                  footer: ((reportReady['reconciliation'] as Map<String, dynamic>?)?['exclusions']
                          as String?) ??
                      'Recorded-source diagnostics only.',
                  child: _simpleList(
                    ((reportReady['reconciliation'] as Map<String, dynamic>?)?['checks']
                                as List<dynamic>? ??
                            const [])
                        .cast<Map<String, dynamic>>(),
                    (r) => '${r['label']}  ·  ${_money(r['amountPaise'])}\nSource: ${r['source']}',
                  )),
              const _Section(
                  title: 'Accountant export',
                  footer:
                      'The server marks this export as preview-only and lists its source tables. No tax, payable, settlement or margin rule is inferred.',
                  child: Text(
                      'A complete accountant export is not enabled yet. The CSV above is a loaded-row preview only; GST treatment, approved columns, numbering, opening balances and costing rules must be supplied by the accountant before export can be treated as authoritative.')),
            ],
          ],
        ]));
  }

  String _money(Object? value) => formatPaiseInr((value as num?)?.toInt() ?? 0);
  String _collectionKind(String value) => switch (value) {
        'INVOICE' => 'Repair invoice',
        'COUNTER_SALE' => 'Counter sale',
        'OPENING' => 'Opening balance',
        'WASH' => 'Wash',
        'REVERSAL' => 'Reversal',
        _ => value
      };
}

class _PaymentMix extends StatelessWidget {
  const _PaymentMix(this.rows);
  final List<(String, Object?)> rows;

  @override
  Widget build(BuildContext context) {
    final values = [for (final r in rows) (r.$2 as num?)?.toInt() ?? 0];
    final total = values.fold<int>(0, (a, b) => a + b);
    // A reversal can exceed receipts for one method. A pie cannot represent a negative share.
    if (total <= 0 || values.any((n) => n < 0)) return _MoneyChart('How customers paid', rows);
    final shares = [for (final amount in values) amount / total];
    final ring = ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
            duration: ClassicMotion.effective(context, ClassicMotion.panel),
            curve: ClassicMotion.easeOut,
            tween: Tween(begin: 0.0, end: 1.0),
            builder: (context, progress, child) => CustomPaint(
                size: const Size.square(128), painter: _ReceiptRing(shares, progress))));
    final legend = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < rows.length; i++)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(Icons.circle,
                  size: 11, color: _MoneyChart.colors[i % _MoneyChart.colors.length]),
              const SizedBox(width: 9),
              Expanded(
                  child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, children: [
                Text('${rows[i].$1} · ${(shares[i] * 100).toStringAsFixed(1)}%'),
                Text(formatPaiseInr(values[i]), style: const TextStyle(fontWeight: FontWeight.w700))
              ])),
            ]))
    ]);
    return _Section(
        title: 'How customers paid',
        child: LayoutBuilder(builder: (context, c) {
          if (c.maxWidth < 480) return Column(children: [ring, const SizedBox(height: 10), legend]);
          return Row(children: [ring, const SizedBox(width: 26), Expanded(child: legend)]);
        }));
  }
}

class _ReceiptRing extends CustomPainter {
  const _ReceiptRing(this.shares, this.progress);
  final List<double> shares;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(10);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18;
    var start = -math.pi / 2;
    for (var i = 0; i < shares.length; i++) {
      final sweep = shares[i] * 2 * math.pi * progress;
      brush.color = _MoneyChart.colors[i % _MoneyChart.colors.length];
      canvas.drawArc(bounds, start, sweep, false, brush);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_ReceiptRing old) => old.shares != shares || old.progress != progress;
}

class _MoneyChart extends StatelessWidget {
  const _MoneyChart(this.title, this.rows);
  final String title;
  final List<(String, Object?)> rows;
  static const colors = [
    ClassicColors.jobsAccent,
    ClassicColors.teal,
    ClassicColors.customerAccent,
    ClassicColors.stockAccent,
    ClassicColors.staffAccent
  ];
  @override
  Widget build(BuildContext context) {
    final amounts = [for (final row in rows) (row.$2 as num?)?.toInt() ?? 0];
    final max = amounts.fold<int>(0, (a, b) => a > b.abs() ? a : b.abs());
    return _Section(
        title: title,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (rows.isEmpty) const Text('No entries in these dates.'),
          for (var i = 0; i < rows.length; i++) ...[
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
              Text(rows[i].$1),
              Text(formatPaiseInr(amounts[i]), style: const TextStyle(fontWeight: FontWeight.w700))
            ]),
            const SizedBox(height: 6),
            ExcludeSemantics(
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ColoredBox(
                        color: ClassicColors.softGray,
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: AnimatedFractionallySizedBox(
                                duration: ClassicMotion.effective(context, ClassicMotion.panel),
                                curve: ClassicMotion.easeOut,
                                widthFactor: max == 0 ? 0 : amounts[i].abs() / max,
                                child: Container(
                                    height: 10,
                                    decoration: BoxDecoration(
                                        color: amounts[i] < 0
                                            ? ClassicColors.danger
                                            : colors[i % colors.length],
                                        borderRadius: BorderRadius.circular(8)))))))),
            const SizedBox(height: 12),
          ],
          if (amounts.any((a) => a < 0))
            const Text('Red bars show net reductions. Bar length shows the size of each amount.'),
        ]));
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.footer, this.pagination});
  final String title;
  final String? footer;
  final Widget child;
  final Widget? pagination;
  @override
  Widget build(BuildContext context) => Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700, color: ClassicColors.financeAccent)),
            const SizedBox(height: 8),
            child,
            if (pagination != null) Align(alignment: Alignment.centerRight, child: pagination!),
            if (footer != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(footer!,
                      style: const TextStyle(fontSize: 12, color: ClassicColors.muted)))
          ])));
}

Widget _simpleList(List<Map<String, dynamic>> rows, String Function(Map<String, dynamic>) label,
        {void Function(Map<String, dynamic>)? onOpen}) =>
    _ExpandableReportRows(rows: rows, label: label, onOpen: onOpen);

class _ExpandableReportRows extends StatefulWidget {
  const _ExpandableReportRows({required this.rows, required this.label, this.onOpen});
  final List<Map<String, dynamic>> rows;
  final String Function(Map<String, dynamic>) label;
  final void Function(Map<String, dynamic>)? onOpen;

  @override
  State<_ExpandableReportRows> createState() => _ExpandableReportRowsState();
}

class _ExpandableReportRowsState extends State<_ExpandableReportRows> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(Icons.inbox_outlined, size: 18, color: ClassicColors.muted),
            SizedBox(width: 8),
            Text('No recorded rows for this selection.',
                style: TextStyle(color: ClassicColors.muted))
          ]));
    }
    final visible = _expanded ? widget.rows : widget.rows.take(10);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final row in visible)
        if (widget.onOpen != null && row['jobId'] is String)
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(widget.label(row)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onOpen!(row))
        else
          Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(widget.label(row))),
      if (widget.rows.length > 10)
        TextButton(
          onPressed: () => setState(() => _expanded = !_expanded),
          style: TextButton.styleFrom(foregroundColor: ClassicColors.financeAccent),
          child: Text(_expanded ? 'Show fewer' : 'Show all ${widget.rows.length} loaded rows'),
        ),
    ]);
  }
}
