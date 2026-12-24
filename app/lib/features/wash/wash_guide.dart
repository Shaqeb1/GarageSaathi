import 'package:material_ui/material_ui.dart';

import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/models.dart';
import '../../widgets/status_badge.dart';

enum WashStep { start, finish, collect, deliver, done }

enum WashAction { advance, pay, deliver, assign, receipts, retry }

extension WashJourney on WashOrder {
  WashStep get nextStep {
    if (stageIndex == 0) return WashStep.start;
    if (stageIndex == 1) return WashStep.finish;
    if (balanceDuePaise > 0) return WashStep.collect;
    return stageIndex == 2 ? WashStep.deliver : WashStep.done;
  }

  bool get needsStaff =>
      stageIndex < 3 &&
      (assignedWasher.trim().isEmpty || assignedWasher.trim().toLowerCase() == 'unassigned');

  String paymentLabel(bool hi) {
    if (paymentMode == 'PUNCH_CARD') {
      return hi
          ? 'पंच कार्ड · ${punchRemaining ?? 0} बाकी'
          : 'Punch card · ${punchRemaining ?? 0} left';
    }
    if (amountPaise == 0) return hi ? 'निःशुल्क' : 'No charge';
    if (balanceDuePaise == 0) return hi ? 'भुगतान पूरा' : 'Paid in full';
    return hi
        ? '${formatPaiseInr(balanceDuePaise)} बाकी'
        : 'Due ${formatPaiseInr(balanceDuePaise)}';
  }
}

class WashGuide extends StatelessWidget {
  const WashGuide(
      {super.key,
      required this.wash,
      required this.onAction,
      required this.busy,
      required this.retry,
      required this.showShop});
  final WashOrder wash;
  final ValueChanged<WashAction> onAction;
  final bool busy, retry, showShop;

  @override
  Widget build(BuildContext context) {
    final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
    String tr(String en, String hindi) => hi ? hindi : en;
    final step = wash.nextStep;
    final due = formatPaiseInr(wash.balanceDuePaise);
    final delivered = wash.stageIndex == 3;
    final (status, tone) = switch (wash.stageIndex) {
      0 => (tr('Waiting', 'कतार में'), StatusTone.steel),
      1 => (tr('Washing', 'धुलाई जारी'), StatusTone.blue),
      2 => (tr('Ready', 'तैयार'), StatusTone.green),
      _ => (tr('Delivered', 'डिलीवरी हो गई'), StatusTone.amber),
    };
    final (label, hint, icon, action) = switch (step) {
      WashStep.start => (
          tr('Start wash', 'धुलाई शुरू करें'),
          tr('Start when the vehicle is in the wash bay.', 'गाड़ी वॉश बे में आने पर शुरू करें।'),
          Icons.local_car_wash_outlined,
          WashAction.advance
        ),
      WashStep.finish => (
          tr('Mark ready', 'तैयार दर्ज करें'),
          tr('Finish washing and drying. Check the vehicle.', 'धुलाई के बाद गाड़ी सुखाकर जाँचें।'),
          Icons.task_alt_rounded,
          WashAction.advance
        ),
      WashStep.collect => (
          tr('Collect $due', '$due लें'),
          delivered
              ? tr('Already delivered. Collect the remaining balance.',
                  'डिलीवरी हो गई। बाकी रकम लें।')
              : tr('Collect the balance before handing over the keys.',
                  'चाबी देने से पहले बाकी रकम लें।'),
          Icons.payments_outlined,
          WashAction.pay
        ),
      WashStep.deliver => (
          tr('Record delivery', 'डिलीवरी दर्ज करें'),
          tr('Hand over the vehicle and keys to the customer.', 'गाड़ी और चाबी ग्राहक को दें।'),
          Icons.key_rounded,
          WashAction.deliver
        ),
      WashStep.done => (
          tr('View receipts', 'रसीद देखें'),
          tr('Delivery complete.', 'डिलीवरी पूरी हुई।'),
          Icons.receipt_long_outlined,
          WashAction.receipts
        ),
    };
    final duration = ClassicMotion.effective(context, ClassicMotion.page);
    final assigned = wash.assignedWasher.trim();
    final money = wash.balanceDuePaise > 0;
    return Card(
        margin: EdgeInsets.zero,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                    child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                      Text(wash.registrationDisplay,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                      StatusBadge(label: status, tone: tone),
                    ])),
                PopupMenuButton<WashAction>(
                    tooltip: tr('Wash options', 'धुलाई के विकल्प'),
                    enabled: !busy && !retry,
                    onSelected: onAction,
                    icon: const Icon(Icons.more_horiz_rounded),
                    itemBuilder: (_) => [
                          if (!delivered)
                            PopupMenuItem(
                                value: WashAction.assign,
                                child: Text(tr('Assign staff', 'कर्मचारी चुनें'))),
                          if (money && wash.stageIndex < 2)
                            PopupMenuItem(
                                value: WashAction.pay,
                                child: Text(tr('Collect now · $due', 'अभी लें · $due'))),
                          PopupMenuItem(
                              value: WashAction.receipts,
                              child: Text(tr('View receipts', 'रसीद देखें'))),
                          if (money && wash.stageIndex == 2)
                            PopupMenuItem(
                                value: WashAction.deliver,
                                child:
                                    Text(tr('Deliver with balance due', 'बकाया रखकर डिलीवरी दें'))),
                        ])
              ]),
              Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${wash.packageName} · ${formatPaiseInr(wash.amountPaise)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    StatusBadge(
                        label: wash.paymentLabel(hi),
                        tone: money ? StatusTone.amber : StatusTone.teal)
                  ]),
              const SizedBox(height: 3),
              Text(
                  [
                    if (showShop) wash.shopId.replaceAll('shop_', 'Shop '),
                    vehicleTypes[wash.segment] ?? wash.segment,
                    if (wash.needsStaff)
                      tr('Staff unassigned', 'कर्मचारी नहीं चुना')
                    else if (assigned.isNotEmpty && assigned != 'Unassigned')
                      assigned,
                    if (wash.repairJobId != null)
                      tr('Job #${wash.repairJobNumber ?? ''} · Separate bill',
                          'जॉब #${wash.repairJobNumber ?? ''} · अलग बिल')
                  ].join(' · '),
                  style: const TextStyle(color: ClassicColors.muted)),
              if (wash.addOns.isNotEmpty)
                Text(
                    wash.addOns
                        .map((item) =>
                            '${tr('Includes', 'शामिल')} ${item['name']} (${formatPaiseInr((item['amountPaise'] as num).toInt())})')
                        .join('  '),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              if (wash.billingChoice == 'COMPLIMENTARY') Text(wash.complimentaryReason ?? ''),
              const SizedBox(height: 12),
              Row(children: [
                for (int i = 0; i < 4; i++)
                  Expanded(
                      child: AnimatedContainer(
                          duration: duration,
                          curve: ClassicMotion.easeOut,
                          height: 5,
                          margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              color:
                                  i <= step.index ? ClassicColors.washAccent : ClassicColors.line)))
              ]),
              const SizedBox(height: 9),
              Semantics(
                  liveRegion: true,
                  child: AnimatedSize(
                      duration: duration,
                      alignment: Alignment.topLeft,
                      child: Text(
                          retry
                              ? tr('Update unconfirmed. Retry the same step.',
                                  'पुष्टि नहीं मिली। वही कदम फिर से करें।')
                              : hint,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: retry ? ClassicColors.danger : ClassicColors.ink)))),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: ValueKey('wash-next-${wash.id}'),
                style: FilledButton.styleFrom(
                    backgroundColor: ClassicColors.washAccent, minimumSize: const Size(0, 48)),
                onPressed: busy ? null : () => onAction(retry ? WashAction.retry : action),
                icon: Icon(retry ? Icons.refresh : icon, size: 21),
                label: AnimatedSwitcher(
                    duration: duration,
                    child: Text(
                        busy
                            ? tr('Updating…', 'कृपया रुकें…')
                            : retry
                                ? tr('Retry update', 'फिर कोशिश करें')
                                : label,
                        key: ValueKey((step, retry, busy, due)),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              ),
            ])));
  }
}

Future<bool> confirmWashDelivery(BuildContext context, WashOrder wash) async {
  final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
  String tr(String en, String hindi) => hi ? hindi : en;
  final due = wash.balanceDuePaise > 0;
  return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  insetPadding: const EdgeInsets.all(16),
                  scrollable: true,
                  title: Text(tr('Hand over vehicle', 'गाड़ी सौंपें'),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  content: SizedBox(
                      width: 360,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(wash.registrationDisplay,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        Text('${wash.packageName} · ${formatPaiseInr(wash.amountPaise)}'),
                        const SizedBox(height: 14),
                        Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                                color: due ? ClassicColors.amberPale : ClassicColors.washTint,
                                borderRadius: BorderRadius.circular(14)),
                            child: Text(
                                due
                                    ? tr(
                                        '${formatPaiseInr(wash.balanceDuePaise)} will stay unpaid. This wash will remain in the queue until collected.',
                                        '${formatPaiseInr(wash.balanceDuePaise)} बाकी रहेगा। भुगतान तक गाड़ी सूची में रहेगी।')
                                    : wash.paymentLabel(hi),
                                style: TextStyle(
                                    color: due ? ClassicColors.amber : ClassicColors.washAccent,
                                    fontWeight: FontWeight.w700))),
                        const SizedBox(height: 14),
                        Text(tr('Confirm only after returning the vehicle and keys.',
                            'गाड़ी और चाबी लौटाने के बाद ही पुष्टि करें।')),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr('Cancel', 'रद्द करें'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(due
                            ? tr('Deliver with balance due', 'बकाया रखकर डिलीवरी दें')
                            : tr('Confirm delivery', 'डिलीवरी की पुष्टि करें')))
                  ])) ??
      false;
}
