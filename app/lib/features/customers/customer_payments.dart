part of 'customer_screen.dart';

class _PaymentList extends StatelessWidget {
  const _PaymentList({required this.query, required this.dues});
  final String query;
  final AsyncValue<List<UdharDueItem>> dues;
  @override
  Widget build(BuildContext context) => dues.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => const Text('Could not load payments. Tap Refresh to try again.'),
      data: (items) {
        final term = query.toLowerCase().replaceAll(' ', '');
        final matches = items
            .where((d) => [d.customerName, d.plate, if (!d.isOpening) '#${d.jobNumber}']
                .any((s) => s.toLowerCase().replaceAll(' ', '').contains(term)))
            .toList()
          ..sort((a, b) => b.daysOverdue.compareTo(a.daysOverdue));
        final total = matches.fold<int>(0, (sum, d) => sum + d.duePaise);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GarageHero(
              query.isEmpty ? 'Pending payments' : 'Matching payments',
              formatPaiseInr(total),
              '${matches.length} open ${matches.length == 1 ? "balance" : "balances"} · Oldest first'),
          if (matches.isEmpty)
            Text(items.isEmpty ? 'No outstanding bills or old udhar.' : 'No matching balances.',
                textAlign: TextAlign.center),
          for (final due in matches) _BillCard(key: ValueKey(due.id), due: due, showProfile: true),
        ]);
      });
}

class _BillCard extends ConsumerStatefulWidget {
  const _BillCard(
      {super.key,
      required this.due,
      this.showProfile = false,
      this.profileCustomer,
      this.currentVehicle});
  final String? profileCustomer, currentVehicle;
  final UdharDueItem due;
  final bool showProfile;
  @override
  ConsumerState<_BillCard> createState() => _BillCardState();
}

class _BillCardState extends ConsumerState<_BillCard> {
  bool _busy = false;
  Future<void> _collect() async {
    setState(() => _busy = true);
    try {
      await collectOutstanding(context, ref, widget.due);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.due;
    final drawer = ref.watch(cashSummaryProvider);
    final shop = ref.watch(selectedShopProvider);
    final canCollect = shop == d.shopId &&
        drawer.asData?.value.closed == false &&
        drawer.asData?.value.shopId == shop;
    final label = d.isOpening ? 'Old udhar' : 'Job #${d.jobNumber}';
    return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.showProfile && d.customerId != null)
                InkWell(
                    onTap: () => _openProfile(context, ref, d.customerId!, false),
                    child: Row(children: [
                      Expanded(child: Text(d.customerName, style: _strong)),
                      const Icon(Icons.chevron_right)
                    ]))
              else if (widget.profileCustomer == null || widget.profileCustomer != d.customerId)
                Text(d.customerName, style: _strong),
              Text(
                  [if (shop == 'all') _shop(d.shopId), label, if (d.plate.isNotEmpty) d.plate]
                      .join(' · '),
                  style: _quiet),
              const SizedBox(height: 10),
              Text('${formatPaiseInr(d.duePaise)} pending',
                  style: const TextStyle(
                      color: ClassicColors.stockAccent, fontSize: 20, fontWeight: FontWeight.w700)),
              Text(
                  [
                    'Bill ${formatPaiseInr(d.totalPaise)}',
                    'Paid ${formatPaiseInr(d.paidPaise)}',
                    if (d.daysOverdue > 0) '${d.daysOverdue}d old'
                  ].join(' · '),
                  style: _quiet),
              const SizedBox(height: 10),
              if (canCollect)
                FilledButton.icon(
                    onPressed: _busy ? null : _collect,
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(_busy ? 'Opening…' : 'Collect payment'))
              else if (shop == 'all')
                Text('Select ${_shop(d.shopId)} to collect this payment.', style: _quiet)
              else if (drawer.isLoading)
                const LinearProgressIndicator()
              else if (drawer.hasError)
                TextButton(
                    onPressed: () => ref.invalidate(cashSummaryProvider),
                    child: const Text('Retry drawer check'))
              else
                const Text('The cash drawer must be open to collect payment.', style: _quiet),
              Wrap(spacing: 4, children: [
                if (!d.isOpening)
                  TextButton(
                      onPressed: () => _openJob(context, ref, d.id),
                      child: const Text('View bill')),
                if (shop == d.shopId)
                  TextButton.icon(
                      onPressed: () => newCallback(context, ref,
                          seed: CallbackSeed(
                              name: d.customerName,
                              registration: d.plate,
                              customerId: d.customerId,
                              vehicleId: widget.currentVehicle,
                              reason: 'Payment reminder · $label · ${formatPaiseInr(d.duePaise)}')),
                      icon: const Icon(Icons.event_outlined, size: 18),
                      label: const Text('Payment reminder')),
              ]),
            ])));
  }
}
