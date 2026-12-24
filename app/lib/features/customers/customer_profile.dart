part of 'customer_screen.dart';

Future<void> openCustomer(BuildContext context, WidgetRef ref, String id) =>
    _openProfile(context, ref, id, false);

Future<void> _openJob(BuildContext context, WidgetRef ref, String id) async {
  try {
    final shop = ref.read(selectedShopProvider);
    final client = ref.read(apiClientProvider);
    final detail = await client.fetchJobDetail(id);
    if (!context.mounted ||
        ref.read(selectedShopProvider) != shop ||
        ref.read(apiClientProvider) != client) {
      return;
    }
    await showJobDetailSheet(context, ref, job: detail.job);
    if (context.mounted) ref.invalidate(udharDuesProvider);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              error is ApiException ? error.message : 'Could not open this repair. Try again.')));
    }
  }
}

Future<void> _openProfile(BuildContext context, WidgetRef ref, String id, bool vehicle,
    {VoidCallback? changed}) async {
  FocusScope.of(context).unfocus();
  final shop = ref.read(selectedShopProvider);
  final client = ref.read(apiClientProvider);
  final owner = ref.read(bootstrapProvider).value?.actor.isOwner ?? false;
  var edited = false;
  await showResponsiveSheet<void>(
      context: context,
      builder: (_) => _ProfileSheet(
          id: id,
          vehicle: vehicle,
          shop: shop,
          client: client,
          owner: owner,
          changed: () => edited = true));
  if (context.mounted && edited) changed?.call();
}

class _ProfileSheet extends ConsumerStatefulWidget {
  const _ProfileSheet(
      {required this.id,
      required this.vehicle,
      required this.shop,
      required this.client,
      required this.owner,
      required this.changed});
  final String id, shop;
  final bool vehicle, owner;
  final ClassicApiClient client;
  final VoidCallback changed;
  @override
  ConsumerState<_ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends ConsumerState<_ProfileSheet> {
  late Future<Map<String, dynamic>> _request;
  final _stack = <(String, bool)>[];
  String get id => _stack.last.$1;
  bool get vehicle => _stack.last.$2;
  String get shop => widget.shop;
  String get resource => vehicle ? 'vehicles' : 'customers';
  @override
  void initState() {
    super.initState();
    _stack.add((widget.id, widget.vehicle));
    _load();
  }

  void _load() {
    _request = widget.client.readStaff('$resource/$id',
        query: {if (shop != 'all') 'shopId': shop, if (vehicle) 'visitLimit': '10'});
  }

  void _show(String target, bool isVehicle) {
    final index = _stack.indexOf((target, isVehicle));
    setState(() {
      if (index == -1) {
        _stack.add((target, isVehicle));
      } else {
        _stack.removeRange(index + 1, _stack.length);
      }
      _load();
    });
  }

  void _back() {
    setState(() {
      _stack.removeLast();
      _load();
    });
  }

  void _edited() {
    widget.changed();
    setState(_load);
  }

  Future<void> _edit(Map<String, dynamic> profile) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ProfileEditDialog(
            client: widget.client,
            profile: profile,
            shopId: shop,
            vehicle: vehicle,
            ownerAdmin: widget.owner));
    if (mounted && saved == true) _edited();
  }

  Future<void> _phone() async {
    final saved = await showCustomerContactDialog(
        context: context, client: widget.client, customerId: id, shopId: shop);
    if (mounted && saved == true) _edited();
  }

  @override
  Widget build(BuildContext context) {
    final back = _stack.length > 1;
    if (ref.watch(selectedShopProvider) != shop || ref.watch(apiClientProvider) != widget.client) {
      return SafeArea(
          child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Shop changed. Close profile')));
    }
    final dues = ref.watch(udharDuesProvider);
    final calls = ref.watch(callbacksProvider);
    return PopScope(
        canPop: !back,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && back) _back();
        },
        child: SafeArea(
            child: SingleChildScrollView(
                key: ValueKey((id, vehicle)),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        if (back)
                          IconButton(
                              tooltip: 'Back',
                              onPressed: _back,
                              icon: const Icon(Icons.arrow_back)),
                        Expanded(
                            child: Text('${vehicle ? "Vehicle" : "Customer"} · ${_shop(shop)}',
                                style:
                                    const TextStyle(fontWeight: FontWeight.w700, color: _purple))),
                        IconButton(
                            tooltip: 'Close profile',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close)),
                      ]),
                      FutureBuilder<Map<String, dynamic>>(
                          future: _request,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState != ConnectionState.done) {
                              return const LinearProgressIndicator();
                            }
                            if (snapshot.hasError) {
                              return ClassicStateCard.loadFailure(
                                  error: snapshot.error!,
                                  title: 'Could not open profile',
                                  onRetry: () => setState(_load));
                            }
                            final raw = snapshot.data?[vehicle ? 'vehicle' : 'customer'];
                            if (raw is! Map<String, dynamic>) {
                              return const Text('Profile unavailable for this shop.');
                            }
                            return _details(raw, dues, calls);
                          }),
                    ]))));
  }

  Widget _details(Map<String, dynamic> p, AsyncValue<List<UdharDueItem>> dues,
      AsyncValue<List<Map<String, dynamic>>> calls) {
    final customerId = vehicle ? p['customerId'] as String? : id;
    final name = _text(p[vehicle ? 'customerName' : 'name'], 'Customer');
    final phone = _text(p['phoneLast4'], '');
    final plate = _text(p['registrationDisplay'], '');
    final bills = dues.asData?.value
            .where((d) => d.customerId == customerId && (!vehicle || d.vehicleId == id))
            .toList() ??
        [];
    final active = calls.asData?.value
            .where((r) =>
                r['status'] == 'OPEN' &&
                r['customerId'] == customerId &&
                (!vehicle || r['vehicleId'] == id))
            .toList() ??
        [];
    final cars = (p['vehicles'] as List? ?? []).cast<Map<String, dynamic>>();
    final visits = (p['visits'] as List? ?? []).cast<Map<String, dynamic>>();
    final single = shop != 'all';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(vehicle ? plate : name,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      if (vehicle) Text(_text(p['makeModel'], 'Model unavailable'), style: _strong),
      if (vehicle)
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(
                backgroundColor: ClassicColors.customerTint,
                child: Icon(Icons.person_outline, color: _purple)),
            title: Text(name),
            subtitle:
                Text(phone.isEmpty ? 'Customer details' : 'Phone ending $phone', style: _quiet),
            trailing: const Icon(Icons.chevron_right),
            onTap: customerId == null ? null : () => _show(customerId, false))
      else
        Text(phone.isEmpty ? 'No phone on file' : 'Phone ending $phone', style: _quiet),
      const SizedBox(height: 8),
      if (single)
        Wrap(spacing: 8, runSpacing: 5, children: [
          FilledButton.icon(
              style:
                  FilledButton.styleFrom(backgroundColor: _purple, foregroundColor: Colors.white),
              onPressed: () => newCallback(context, ref,
                  seed: CallbackSeed(
                      name: name,
                      phone: phone,
                      registration: plate,
                      customerId: customerId,
                      vehicleId: vehicle ? id : null)),
              icon: const Icon(Icons.add),
              label: const Text('Follow up')),
          if (!vehicle)
            OutlinedButton.icon(
                onPressed: _phone,
                icon: const Icon(Icons.phone_outlined),
                label: const Text('Phone')),
        ])
      else
        const Text('Choose a shop to edit details or add a follow-up.', style: _quiet),
      const SizedBox(height: 14),
      if (dues.hasError)
        TextButton(
            onPressed: () => ref.invalidate(udharDuesProvider),
            child: const Text('Retry balance check'))
      else if (dues.isLoading)
        const LinearProgressIndicator()
      else if (bills.isEmpty)
        Row(children: [
          const Icon(Icons.check_circle_outline, size: 18, color: ClassicColors.financeAccent),
          const SizedBox(width: 6),
          Expanded(
              child: Text(
                  vehicle ? 'No repair bills due from current owner' : 'No pending repair bills',
                  style: const TextStyle(
                      color: ClassicColors.financeAccent, fontWeight: FontWeight.w600)))
        ])
      else
        for (final bill in bills)
          _BillCard(
              key: ValueKey(bill.id),
              due: bill,
              profileCustomer: customerId,
              currentVehicle: vehicle ? id : null),
      const SizedBox(height: 14),
      if (vehicle) ...[
        Text('Service history · ${_count(p['totalVisits'])}', style: _strong),
        if (p['lastOdometerKm'] != null)
          Text('Last reading ${p['lastOdometerKm']} km', style: _quiet),
        const SizedBox(height: 8),
        if (visits.isEmpty) const Text('No service visits recorded here.'),
        for (final visit in visits) _Visit(visit),
        _VehicleVisitPager(profile: p, client: widget.client, shopId: shop, vehicleId: id),
      ] else ...[
        Text('Vehicles · ${cars.length}', style: _strong),
        const SizedBox(height: 8),
        if (cars.isEmpty) const Text('No vehicles in this shop.'),
        for (final car in cars)
          Card(
              child: ListTile(
                  title: Text(_text(car['registrationDisplay'], 'Vehicle'), style: _strong),
                  subtitle: Text([
                    _text(car['makeModel'], 'Model unavailable'),
                    _lastVisit(car),
                    if (car['isCurrentOwner'] != true && car['isCurrentOwner'] != 1)
                      'Previous customer · now owned by ${_text(car['currentOwnerName'], 'unknown')}'
                  ].join('\n')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _show(car['id'] as String, true))),
      ],
      if (calls.hasError)
        TextButton(
            onPressed: () => ref.invalidate(callbacksProvider),
            child: const Text('Retry callbacks')),
      if (active.isNotEmpty) ...[
        const SizedBox(height: 16),
        const Text('Open follow-ups', style: _strong),
        const SizedBox(height: 8),
        for (final row in active) CallbackCard(row: row, key: ValueKey(row['id']), inProfile: true),
      ],
      const SizedBox(height: 12),
      if (vehicle)
        ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Vehicle details & ownership'),
            children: [
              Text(
                  ['segment', 'fuelType', 'transmission']
                      .map((key) => _text(p[key], '').replaceAll('_', ' '))
                      .where((v) => v.isNotEmpty)
                      .join(' · '),
                  style: _quiet),
              OdometerHistoryPanel(client: widget.client, vehicleId: id, shopId: shop),
              VehicleOwnershipPanel(
                  client: widget.client,
                  vehicleId: id,
                  shopId: shop,
                  ownerAdmin: widget.owner,
                  onSaved: _edited),
            ])
      else if (single)
        TextButton.icon(
            icon: const Icon(Icons.tune),
            label: const Text('Communication preferences'),
            onPressed: () => showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => CommunicationPreferencesDialog(
                    client: widget.client, customerId: id, shopId: shop))),
      if (single && widget.owner)
        TextButton.icon(
            onPressed: () => _edit(p),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile')),
    ]);
  }
}

class _Visit extends ConsumerWidget {
  const _Visit(this.row);
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final number = row['jobNumber'];
    final date = garageDate(_text(row['businessDate'], 'Date unavailable'));
    final stage = stageDisplay(_text(row['stage'], ''), AppLocalizations.of(context));
    final invoice = row['invoicePaise'] as num?;
    final due =
        ref.watch(udharDuesProvider).asData?.value.where((d) => d.id == row['jobId']).firstOrNull;
    return Card(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: () => _openJob(context, ref, row['jobId'] as String),
            child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                        child: Text('$date · #$number',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _purple))),
                    const Icon(Icons.chevron_right, size: 19)
                  ]),
                  const SizedBox(height: 5),
                  Text(
                      _text(row['invoiceDescription'],
                          _text(row['complaintSummary'], 'Service visit')),
                      style: _strong),
                  Text(
                      [
                        if (row['customerName'] != null) row['customerName'],
                        if (row['odometerKm'] != null) '${row["odometerKm"]} km',
                        _text(row['shopName'], _shop('${row["shopId"]}'))
                      ].join(' · '),
                      style: _quiet),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    StatusBadge(label: stage.label, tone: stage.tone),
                    if (invoice != null)
                      Text('Bill ${formatPaiseInr(invoice.toInt())}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (due != null)
                      Text('${formatPaiseInr(due.duePaise)} pending',
                          style: const TextStyle(color: ClassicColors.stockAccent)),
                  ]),
                ]))));
  }
}

class _VehicleVisitPager extends StatefulWidget {
  const _VehicleVisitPager(
      {required this.profile, required this.client, required this.shopId, required this.vehicleId});
  final Map<String, dynamic> profile;
  final ClassicApiClient client;
  final String shopId;
  final String vehicleId;
  @override
  State<_VehicleVisitPager> createState() => _VehicleVisitPagerState();
}

class _VehicleVisitPagerState extends State<_VehicleVisitPager> {
  final List<Map<String, dynamic>> _olderVisits = [];
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final firstPage = (widget.profile['visits'] as List?)?.length ?? 0;
    _hasMore = (widget.profile['visitsPage'] as Map?)?['hasMore'] == true;
    _offset = firstPage;
  }

  late int _offset;

  @override
  void didUpdateWidget(covariant _VehicleVisitPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.profile, widget.profile) ||
        oldWidget.client != widget.client ||
        oldWidget.shopId != widget.shopId ||
        oldWidget.vehicleId != widget.vehicleId) {
      _olderVisits.clear();
      _offset = (widget.profile['visits'] as List?)?.length ?? 0;
      _hasMore = (widget.profile['visitsPage'] as Map?)?['hasMore'] == true;
      _error = null;
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.client.readStaff('vehicles/${widget.vehicleId}', query: {
        if (widget.shopId != 'all') 'shopId': widget.shopId,
        'visitLimit': '50',
        'visitOffset': '$_offset',
      });
      if (!mounted) return;
      final vehicle = data['vehicle'];
      if (vehicle is! Map) throw const FormatException('Vehicle history response is invalid.');
      final rows = vehicle['visits'];
      final page = vehicle['visitsPage'];
      final next = rows is List
          ? rows
              .whereType<Map<dynamic, dynamic>>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _olderVisits.addAll(next);
        _offset += next.length;
        _hasMore = page is Map && page['hasMore'] == true;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load more visits. Retry to continue.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasMore && _olderVisits.isEmpty && _error == null) return const SizedBox.shrink();
    return Column(children: [
      if (_olderVisits.isNotEmpty)
        Align(
            alignment: Alignment.centerLeft,
            child: Text('Older visits · ${_olderVisits.length} loaded',
                style: const TextStyle(color: ClassicColors.muted, fontSize: 12))),
      for (final visit in _olderVisits) _Visit(visit),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_error!, style: const TextStyle(color: ClassicColors.danger))),
      Center(
          child: TextButton.icon(
        onPressed: _loading ? null : _loadMore,
        icon: _loading
            ? const SizedBox(
                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.expand_more),
        label: Text(_loading
            ? 'Loading…'
            : _error == null
                ? 'Load more visits'
                : 'Retry'),
      )),
    ]);
  }
}
