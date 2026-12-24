import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/garage_summary.dart';
import 'service_followups.dart';

part 'callback_dialogs.dart';

String _day(DateTime value) => value.toIso8601String().substring(0, 10);
DateTime _today(WidgetRef ref) {
  final date = ref.watch(overviewProvider).value?.businessDate;
  return DateTime.tryParse(date ?? '') ??
      (ref.watch(appConfigProvider).useSyntheticData ? DateTime(2026, 12, 12) : DateTime.now());
}

final callbacksProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final shop = ref.watch(selectedShopProvider);
  final api = ref.watch(apiClientProvider);
  final rows = <Map<String, dynamic>>[];
  while (true) {
    final result = await api.readStaff('followups',
        query: {if (shop != 'all') 'shop_id': shop, 'offset': '${rows.length}'});
    final page = (result['followups'] as List).cast<Map<String, dynamic>>();
    rows.addAll(page);
    if (result['hasMore'] != true || page.isEmpty) break;
  }
  return rows;
});

class CallbackSeed {
  const CallbackSeed(
      {this.name = '',
      this.phone = '',
      this.registration = '',
      this.customerId,
      this.vehicleId,
      this.reason = ''});
  final String name, phone, registration, reason;
  final String? customerId, vehicleId;
}

Future<void> newCallback(BuildContext context, WidgetRef ref,
    {CallbackSeed seed = const CallbackSeed()}) async {
  final shop = ref.read(selectedShopProvider);
  if (shop == 'all') return;
  final today = DateTime.tryParse(ref.read(overviewProvider).value?.businessDate ?? '') ??
      (ref.read(appConfigProvider).useSyntheticData ? DateTime(2026, 12, 12) : DateTime.now());
  final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateDialog(
          api: ref.read(apiClientProvider), shop: shop, initialDate: today, seed: seed));
  if (!context.mounted || saved != true) return;
  ref.invalidate(callbacksProvider);
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Follow-up saved')));
}

typedef OpenCustomer = Future<void> Function(BuildContext, WidgetRef, String);

class FollowupsScreen extends ConsumerStatefulWidget {
  const FollowupsScreen({super.key, this.embedded = false, this.onCustomer});
  final OpenCustomer? onCustomer;
  final bool embedded;
  @override
  ConsumerState<FollowupsScreen> createState() => _FollowupsScreenState();
}

class _FollowupsScreenState extends ConsumerState<FollowupsScreen> {
  int _tab = 0, _revision = 0;
  int _filter = 0;
  final _query = TextEditingController();
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(callbacksProvider);
    setState(() => _revision++);
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final api = ref.watch(apiClientProvider);
    final today = _today(ref);
    final color = ClassicAreaStyle.forArea(ClassicArea.customers).accent;
    final content = <Widget>[
      if (!widget.embedded)
        ClassicPageHeader(
            title: 'Follow-ups',
            area: ClassicArea.customers,
            eyebrow: shop == 'all' ? 'All shops' : shop.replaceAll('_', ' ').toUpperCase(),
            action: IconButton(
                tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh))),
      Row(children: [
        for (final (i, label) in ['Callbacks', 'Service due'].indexed)
          Expanded(
              child: TextButton(
                  style: TextButton.styleFrom(
                      backgroundColor:
                          i == _tab ? ClassicAreaStyle.forArea(ClassicArea.customers).tint : null,
                      foregroundColor: i == _tab ? color : ClassicColors.muted),
                  onPressed: () => setState(() => _tab = i),
                  child: Text(label))),
      ]),
      const SizedBox(height: 12),
      if (_tab == 1)
        ServiceFollowups(
            key: ValueKey((shop, api, _revision)),
            api: api,
            shop: shop,
            today: today,
            demo: ref.watch(appConfigProvider).useSyntheticData)
      else ...[
        if (shop != 'all')
          FilledButton.icon(
              onPressed: () => newCallback(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('New follow-up'))
        else
          const Text('Choose a shop to add a callback.'),
        const SizedBox(height: 12),
        TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Name, vehicle or reminder',
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_query.clear)))),
        const SizedBox(height: 8),
        ref.watch(callbacksProvider).when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => ClassicStateCard.loadFailure(
                error: e, title: 'Could not load callbacks', onRetry: _refresh),
            data: (items) {
              final search = _query.text.trim().toLowerCase().replaceAll(' ', '');
              final rows = items
                  .where((r) => [r['customerName'], r['registration'], r['note'], r['phoneLast4']]
                      .whereType<String>()
                      .join(' ')
                      .toLowerCase()
                      .replaceAll(' ', '')
                      .contains(search))
                  .toList();
              final day = _day(today);
              final active = rows.where((r) => r['status'] == 'OPEN').toList();
              final due =
                  active.where((r) => (r['dueDate'] as String).compareTo(day) <= 0).toList();
              final upcoming =
                  active.where((r) => (r['dueDate'] as String).compareTo(day) > 0).toList();
              final done = rows.where((r) => r['status'] == 'DONE').toList()
                ..sort((a, b) => '${b['completedAt']}'.compareTo('${a['completedAt']}'));
              final visible = [active, due, upcoming, done][_filter];
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 6, children: [
                  for (final (i, label) in [
                    'Open ${active.length}',
                    'Due now ${due.length}',
                    'Later',
                    'Done'
                  ].indexed)
                    ChoiceChip(
                        label: Text(label),
                        selected: _filter == i,
                        showCheckmark: false,
                        chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                        onSelected: (_) => setState(() => _filter = i))
                ]),
                const SizedBox(height: 8),
                if (visible.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No callbacks in this view.', textAlign: TextAlign.center)),
                for (final row in visible)
                  CallbackCard(key: ValueKey(row['id']), row: row, onCustomer: widget.onCustomer),
              ]);
            })
      ],
    ];
    if (widget.embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: content);
    }
    return RefreshIndicator(
        onRefresh: () async {
          _refresh();
        },
        child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: ClassicSpacing.page(context),
            children: content));
  }
}

class CallbackCard extends ConsumerWidget {
  const CallbackCard({super.key, required this.row, this.onCustomer, this.inProfile = false});
  final bool inProfile;
  final OpenCustomer? onCustomer;
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _today(ref);
    final due = row['dueDate'] as String;
    final done = row['status'] == 'DONE';
    final overdue = !done && due.compareTo(_day(today)) < 0;
    final color = done
        ? ClassicColors.financeAccent
        : overdue
            ? ClassicColors.danger
            : ClassicColors.jobsAccent;
    final status = done
        ? 'Done'
        : overdue
            ? 'Overdue'
            : due == _day(today)
                ? 'Due today'
                : 'Upcoming';
    final api = ref.watch(apiClientProvider);
    final shop = ref.watch(selectedShopProvider);
    Future<void> update(bool move) async {
      final changed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => move
              ? _RescheduleDialog(
                  api: api, id: row['id'] as String, oldDueDate: due, businessToday: today)
              : _CompleteDialog(api: api, id: row['id'] as String));
      if (context.mounted && changed == true) ref.invalidate(callbacksProvider);
    }

    final extra = [
      if (row['registration'] != null) row['registration'],
      if (row['phoneLast4'] != null) '•• ${row['phoneLast4']}',
      if (shop == 'all') '${row["shopId"]}'.replaceAll('_', ' ')
    ].join(' · ');
    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('$status · ${garageDate(due)}',
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              if (!inProfile)
                InkWell(
                    onTap: row['customerId'] == null || onCustomer == null
                        ? null
                        : () => onCustomer!(context, ref, row['customerId'] as String),
                    child: Row(children: [
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${row["customerName"]}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        if (extra.isNotEmpty)
                          Text(extra,
                              style: const TextStyle(color: ClassicColors.muted, fontSize: 13)),
                      ])),
                      if (row['customerId'] != null && onCustomer != null)
                        const Icon(Icons.chevron_right, color: ClassicColors.muted),
                    ]))
              else if (extra.isNotEmpty)
                Text(extra, style: const TextStyle(color: ClassicColors.muted, fontSize: 13)),
              const SizedBox(height: 8),
              Text('${row["note"]}'),
              if (done)
                Text(
                    [
                      switch (row['outcome']) {
                        'CONTACTED' => 'Contacted',
                        'NO_ANSWER' => 'No answer',
                        'DECLINED' => 'Declined',
                        'RESCHEDULED' => 'Rescheduled (no new reminder)',
                        _ => 'Other'
                      },
                      if (row['outcomeNote'] != null) row['outcomeNote']
                    ].join(' · '),
                    style: const TextStyle(
                        color: ClassicColors.financeAccent, fontWeight: FontWeight.w600))
              else ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, children: [
                  FilledButton(onPressed: () => update(false), child: const Text('Log result')),
                  TextButton(onPressed: () => update(true), child: const Text('Reschedule')),
                ]),
              ]
            ])));
  }
}
