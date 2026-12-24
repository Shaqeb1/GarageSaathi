import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';
import '../jobs/job_detail_sheet.dart';
import 'customer_contact_dialog.dart';
import 'communication_preferences_dialog.dart';
import 'odometer_history_panel.dart';
import 'ownership_panel.dart';
import 'profile_edit_dialog.dart';
import '../../core/format/indian_format.dart';
import '../../data/models.dart';
import '../../widgets/garage_summary.dart';
import '../../widgets/responsive_sheet.dart';
import '../cash/collect_outstanding.dart';
import '../followups/followups_screen.dart';

part 'customer_profile.dart';
part 'customer_payments.dart';

const _purple = ClassicColors.customerAccent;
const _quiet = TextStyle(color: ClassicColors.muted, fontSize: 13);
const _strong = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
String _tr(BuildContext context, String en, String hi) =>
    AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;
String _shop(String id) => id == 'all' ? 'All shops' : id.replaceAll('shop_', 'Shop ');
String _lastVisit(Map<String, dynamic> row) {
  final count = _count(row['totalVisits']);
  final date = row['lastVisitDate'] as String?;
  return [
    '$count ${count == "1" ? "visit" : "visits"}',
    if (date != null) 'Last ${garageDate(date)}'
  ].join(' · ');
}

/// Customer and vehicle directory. Read and write access follows the
/// branch-scoped directory and owner-only profile edit rules.
class CustomerScreen extends ConsumerStatefulWidget {
  const CustomerScreen({super.key});

  @override
  ConsumerState<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends ConsumerState<CustomerScreen> {
  final _search = TextEditingController();
  int _revision = 0;
  bool _vehicles = true;
  int _tab = 0;
  Timer? _debounce;
  String _query = '';
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _find(String value) {
    _debounce?.cancel();
    void apply() {
      setState(() => _query = value.trim());
    }

    if (value.trim().isEmpty) {
      apply();
    } else {
      _debounce = Timer(const Duration(milliseconds: 220), apply);
    }
  }

  void _refresh() {
    ref.invalidate(udharDuesProvider);
    ref.invalidate(callbacksProvider);
    ref.invalidate(cashSummaryProvider);
    setState(() => _revision++);
  }

  void _select(int index) {
    if (_tab == index) return;
    _debounce?.cancel();
    _search.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = index;
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final api = ref.watch(apiClientProvider);
    String tr(String en, String hi) => _tr(context, en, hi);
    final dues = ref.watch(udharDuesProvider);
    final callbacks = ref.watch(callbacksProvider);
    final body = switch (_tab) {
      1 => _PaymentList(query: _query, dues: dues),
      2 =>
        FollowupsScreen(key: ValueKey((shop, _revision)), embedded: true, onCustomer: openCustomer),
      _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(
                    _query.isEmpty
                        ? (_vehicles
                            ? tr('Recent vehicles', 'हाल की गाड़ियाँ')
                            : tr('Customers', 'ग्राहक'))
                        : (_vehicles ? tr('Vehicles', 'गाड़ियाँ') : tr('Customers', 'ग्राहक')),
                    style: _strong)),
            TextButton.icon(
                onPressed: () => setState(() => _vehicles = !_vehicles),
                icon: Icon(_vehicles ? Icons.people_outline : Icons.directions_car_outlined,
                    size: 19),
                label: Text(
                    _vehicles ? tr('By customer', 'ग्राहक से') : tr('By vehicle', 'गाड़ी से'))),
          ]),
          if (dues.hasError || callbacks.hasError)
            TextButton(
                onPressed: _refresh,
                child: const Text('Some balances or reminders could not load. Retry')),
          _DirectoryResults(
              key: ValueKey((shop, api, _vehicles, _revision, _query)),
              client: api,
              shopId: shop,
              vehicles: _vehicles,
              query: _query,
              onOpen: (row) =>
                  _openProfile(context, ref, row['id'] as String, _vehicles, changed: _refresh)),
        ]),
    };
    return RefreshIndicator(
        onRefresh: () async {
          _refresh();
        },
        child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: ClassicSpacing.page(context),
            children: [
              ClassicPageHeader(
                  title: tr('Customers', 'ग्राहक'),
                  eyebrow: _shop(shop).toUpperCase(),
                  area: ClassicArea.customers,
                  bottomSpacing: 12,
                  action: IconButton(
                      tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh))),
              GarageTabs(labels: [
                tr('Find', 'खोजें'),
                tr('Payments', 'भुगतान'),
                tr('Follow-ups', 'फ़ॉलो-अप')
              ], index: _tab, onSelect: _select, color: _purple),
              if (_tab != 2)
                TextField(
                    controller: _search,
                    onChanged: _find,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (v) {
                      _debounce?.cancel();
                      setState(() => _query = v.trim());
                    },
                    decoration: InputDecoration(
                        hintText: _tab == 1
                            ? tr('Name, vehicle or job number', 'नाम, गाड़ी या जॉब नंबर')
                            : _vehicles
                                ? tr('Name, plate, model or last 4',
                                    'नाम, गाड़ी, मॉडल या अंतिम 4 अंक')
                                : tr('Name, plate or last 4 digits',
                                    'नाम, गाड़ी या फ़ोन के अंतिम 4 अंक'),
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: ValueListenableBuilder(
                            valueListenable: _search,
                            builder: (context, value, _) => value.text.isEmpty
                                ? const SizedBox.shrink()
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      _search.clear();
                                      _find('');
                                    },
                                    icon: const Icon(Icons.close))))),
              if (_tab == 1) const SizedBox(height: 14),
              AnimatedSwitcher(
                  duration: ClassicMotion.effective(context, ClassicMotion.selection),
                  child: KeyedSubtree(key: ValueKey(_tab), child: body)),
            ]));
  }
}

class _DirectoryResults extends StatefulWidget {
  const _DirectoryResults(
      {super.key,
      required this.client,
      required this.shopId,
      required this.vehicles,
      required this.query,
      required this.onOpen});
  final ClassicApiClient client;
  final String shopId;
  final bool vehicles;
  final String query;
  final ValueChanged<Map<String, dynamic>> onOpen;
  @override
  State<_DirectoryResults> createState() => _DirectoryResultsState();
}

class _DirectoryResultsState extends State<_DirectoryResults> {
  static const _pageSize = 25;
  final List<Map<String, dynamic>> _rows = [];
  int _offset = 0;
  int _generation = 0;
  bool _loading = false;
  bool _hasMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadPage(reset: true);
  }

  Future<void> _loadPage({bool reset = false}) async {
    if (_loading && !reset) return;
    final generation = reset ? ++_generation : _generation;
    final offset = reset ? 0 : _offset;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _rows.clear();
        _offset = 0;
        _hasMore = false;
      }
    });
    try {
      final resource = widget.vehicles ? 'vehicles' : 'customers';
      final data = await widget.client.readStaff(resource, query: {
        'q': widget.query,
        'limit': '$_pageSize',
        'offset': '$offset',
        if (widget.shopId != 'all') 'shopId': widget.shopId,
      });
      if (!mounted || generation != _generation) return;
      final rawRows = data[resource];
      final pageRows = rawRows is List
          ? rawRows
              .whereType<Map<dynamic, dynamic>>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
          : <Map<String, dynamic>>[];
      final page = data['page'];
      setState(() {
        _rows.addAll(pageRows);
        _offset += pageRows.length;
        _hasMore = page is Map ? page['hasMore'] == true : pageRows.length == _pageSize;
      });
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty && _loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_rows.isEmpty && _error != null) {
      return ClassicStateCard.loadFailure(
        error: _error!,
        title: 'Could not load the directory',
        onRetry: _loading ? null : () => _loadPage(reset: true),
      );
    }
    if (_rows.isEmpty) {
      return ClassicStateCard(
        icon: widget.vehicles ? Icons.directions_car_outlined : Icons.person_search_outlined,
        title: widget.query.isEmpty ? 'No records in this view' : 'No matches found',
        message: widget.query.isEmpty
            ? 'Records appear here when permitted service history is available.'
            : 'Try the number plate or last 4 phone digits. Switch to customer view for previous owners.',
      );
    }
    return Column(children: [
      for (final row in _rows)
        _DirectoryTile(vehicle: widget.vehicles, row: row, onTap: () => widget.onOpen(row)),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              const Expanded(
                  child: Text(
                      'Could not load the next page. The records already shown are still available.')),
              TextButton(onPressed: _loading ? null : _loadPage, child: const Text('Retry')),
            ])),
      if (_hasMore || _loading)
        Semantics(
            liveRegion: true,
            child: Center(
                child: TextButton.icon(
              onPressed: _loading ? null : _loadPage,
              icon: _loading
                  ? const SizedBox(
                      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.expand_more),
              label: Text(_loading ? 'Loading…' : 'Load more records'),
            ))),
      if (!_hasMore && !_loading)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${_rows.length} records loaded',
                style: const TextStyle(color: ClassicColors.muted, fontSize: 12))),
    ]);
  }
}

class _DirectoryTile extends ConsumerWidget {
  const _DirectoryTile({required this.vehicle, required this.row, required this.onTap});
  final bool vehicle;
  final Map<String, dynamic> row;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = row['id'] as String;
    final title =
        vehicle ? _text(row['registrationDisplay'], 'Vehicle') : _text(row['name'], 'Customer');
    final phone = _text(row['phoneLast4'], '');
    final sub =
        '${_count(row["vehicleCount"])} ${row["vehicleCount"] == 1 ? "vehicle" : "vehicles"}';
    final customerId = vehicle ? row['customerId'] : id;
    final pending = ref
            .watch(udharDuesProvider)
            .asData
            ?.value
            .where((item) => item.customerId == customerId && (!vehicle || item.vehicleId == id))
            .fold<int>(0, (total, item) => total + item.duePaise) ??
        0;
    final reminders = ref.watch(callbacksProvider).asData?.value.where((item) =>
        item['status'] == 'OPEN' &&
        item['customerId'] == customerId &&
        (!vehicle || item['vehicleId'] == id));
    final next = reminders?.firstOrNull;
    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap,
            child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                            color: ClassicColors.customerTint,
                            borderRadius: BorderRadius.circular(14)),
                        child: Icon(vehicle ? Icons.directions_car_outlined : Icons.person_outline,
                            color: _purple)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: _strong),
                      Text(
                          [
                            if (vehicle) _text(row['makeModel'], 'Model unavailable') else sub,
                            if (!vehicle && phone.isNotEmpty) '•• $phone'
                          ].join(' · '),
                          style: _quiet),
                    ])),
                    const Icon(Icons.chevron_right, color: ClassicColors.muted),
                  ]),
                  const SizedBox(height: 9),
                  if (vehicle)
                    Text(
                        [
                          _text(row['customerName'], 'Customer unavailable'),
                          if (phone.isNotEmpty) '•• $phone'
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(_lastVisit(row), style: _quiet),
                  if (pending > 0 || next != null) ...[
                    const SizedBox(height: 9),
                    Wrap(spacing: 7, runSpacing: 5, children: [
                      if (pending > 0)
                        StatusBadge(
                            label: '${formatPaiseInr(pending)} pending', tone: StatusTone.amber),
                      if (next != null)
                        StatusBadge(
                            label: 'Call · ${garageDate(next["dueDate"] as String)}',
                            tone: StatusTone.blue),
                    ]),
                  ],
                ]))));
  }
}

String _text(Object? value, String fallback) => value is num
    ? value.toString()
    : value is String && value.trim().isNotEmpty
        ? value
        : fallback;
String _count(Object? value) => value is num ? value.toInt().toString() : '0';
