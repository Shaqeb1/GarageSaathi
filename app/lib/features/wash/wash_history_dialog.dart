import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/reverse_payment_dialog.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/garage_summary.dart';
import '../../core/theme/classic_theme.dart';
import 'wash_guide.dart';

class WashPaymentsDialog extends ConsumerStatefulWidget {
  const WashPaymentsDialog({super.key, required this.client, required this.wash});
  final ClassicApiClient client;
  final WashOrder wash;

  @override
  ConsumerState<WashPaymentsDialog> createState() => _WashPaymentsDialogState();
}

class _WashPaymentsDialogState extends ConsumerState<WashPaymentsDialog> {
  late Future<List<Map<String, dynamic>>> _payments;

  @override
  void initState() {
    super.initState();
    _payments = widget.client.fetchWashPayments(widget.wash.id);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.wash.registrationDisplay,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 21)),
          Text('Wash receipts · ${formatPaiseInr(widget.wash.amountPaise)} total',
              style: const TextStyle(
                  fontSize: 15, color: ClassicColors.muted, fontWeight: FontWeight.w600))
        ]),
        content: SizedBox(
          width: 380,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _payments,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Text('Could not load receipts. Close and retry.');
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              if (snapshot.data!.isEmpty) {
                return Text(widget.wash.amountPaise == 0
                    ? 'No charge for this wash.'
                    : 'No recorded receipts.');
              }
              return SingleChildScrollView(
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                children: snapshot.data!
                    .map((payment) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              '${paymentModeDisplay(payment['mode'] as String? ?? '', AppLocalizations.of(context))} · ${formatPaiseInr((payment['amountPaise'] as num).toInt())}${payment['isReversed'] == 1 || payment['isReversed'] == true ? ' · Reversed' : ''}'),
                          subtitle: Text(
                            '${DateTime.tryParse(payment['collectedAt'].toString())?.toLocal().toString().split('.').first ?? payment['collectedAt']}'
                            '${(payment['reference'] as String? ?? '').isEmpty ? '' : '\nReference ${payment['reference']}'}'
                            '${payment['isReversed'] == 1 || payment['isReversed'] == true ? '\nReversal reason: ${payment['reversalReason'] ?? 'Not recorded'}' : ''}',
                          ),
                          trailing: payment['id'] != null &&
                                  payment['isReversed'] != 1 &&
                                  payment['isReversed'] != true &&
                                  ref.watch(bootstrapProvider).value?.actor.isOwner == true
                              ? TextButton(
                                  style: TextButton.styleFrom(
                                      foregroundColor: Theme.of(context).colorScheme.error),
                                  onPressed: () async {
                                    final saved = await showDialog<bool>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (_) => ReversePaymentDialog(
                                            client: widget.client,
                                            kind: 'wash',
                                            paymentId: payment['id'] as String,
                                            amountPaise: (payment['amountPaise'] as num).toInt(),
                                            mode: payment['mode'] as String,
                                            businessDate:
                                                ref.read(bootstrapProvider).value!.businessDate));
                                    if (!mounted) return;
                                    ref.invalidate(bootstrapProvider);
                                    if (saved != true) return;
                                    ref.invalidate(washesProvider);
                                    ref.invalidate(cashSummaryProvider);
                                    ref.invalidate(overviewProvider);
                                    setState(() => _payments =
                                        widget.client.fetchWashPayments(widget.wash.id));
                                  },
                                  child: const Text('Reverse'))
                              : null,
                        ))
                    .toList(),
              ));
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      );
}

class WashHistoryDialog extends StatefulWidget {
  const WashHistoryDialog({super.key, required this.client, required this.shopId});
  final ClassicApiClient client;
  final String shopId;

  @override
  State<WashHistoryDialog> createState() => _WashHistoryDialogState();
}

class _WashHistoryDialogState extends State<WashHistoryDialog> {
  late Future<List<WashOrder>> _history = widget.client.fetchWashHistory(shopId: widget.shopId);
  String _term = '';

  Future<void> _receipts(WashOrder wash) async {
    await showDialog<void>(
        context: context, builder: (_) => WashPaymentsDialog(client: widget.client, wash: wash));
    // A reversed receipt may have reopened the balance.
    if (mounted) setState(() => _history = widget.client.fetchWashHistory(shopId: widget.shopId));
  }

  @override
  Widget build(BuildContext context) {
    final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
    return AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: Text(hi ? 'पूरी हुई धुलाई' : 'Completed washes',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                      onChanged: (v) => setState(() => _term = normalizePlate(v)),
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: hi ? 'गाड़ी नंबर खोजें' : 'Search vehicle number')),
                  const SizedBox(height: 8),
                  Text(hi ? 'पिछली 50 धुलाई तक' : 'Up to 50 recent washes',
                      style: const TextStyle(fontSize: 13, color: ClassicColors.muted)),
                  Flexible(
                      child: FutureBuilder<List<WashOrder>>(
                          future: _history,
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return TextButton(
                                  onPressed: () => setState(() => _history =
                                      widget.client.fetchWashHistory(shopId: widget.shopId)),
                                  child: const Text('Try loading washes again'));
                            }
                            if (!snapshot.hasData) return const LinearProgressIndicator();
                            final matches = snapshot.data!.where(
                                (w) => normalizePlate(w.registrationDisplay).contains(_term));
                            if (matches.isEmpty) {
                              return Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: Text(_term.isEmpty
                                      ? 'No completed washes.'
                                      : 'No matching vehicle.'));
                            }
                            return SingleChildScrollView(
                                child: Column(children: [
                              for (final wash in matches)
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    onTap: () => _receipts(wash),
                                    title: Text(wash.registrationDisplay,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700, fontSize: 17)),
                                    subtitle: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                              '${wash.packageName} · ${formatPaiseInr(wash.amountPaise)}'),
                                          Text(
                                              [
                                                if (wash.businessDate != null)
                                                  garageDate(wash.businessDate!),
                                                wash.shopId.replaceAll('shop_', 'Shop '),
                                                if (wash.repairJobId != null)
                                                  'Repair #${wash.repairJobNumber ?? ''} · Separate bill'
                                              ].join(' · '),
                                              style: const TextStyle(
                                                  fontSize: 13, color: ClassicColors.muted)),
                                          const SizedBox(height: 5),
                                          StatusBadge(
                                              label: wash.paymentLabel(hi),
                                              tone: wash.balanceDuePaise > 0
                                                  ? StatusTone.amber
                                                  : StatusTone.teal)
                                        ]),
                                    trailing: IconButton(
                                        tooltip: hi ? 'रसीद देखें' : 'View receipts',
                                        icon: const Icon(Icons.receipt_long_outlined),
                                        onPressed: () => _receipts(wash)))
                            ]));
                          }))
                ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(hi ? 'हो गया' : 'Done'))
        ]);
  }
}
