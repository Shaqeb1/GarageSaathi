import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/models.dart';

/// The guide reads the full job detail. Queue rows omit the workshop records.
enum RepairStep {
  inspect(1, Icons.search_rounded),
  estimate(2, Icons.request_quote_outlined),
  approval(2, Icons.forum_outlined),
  revise(2, Icons.edit_note_rounded),
  start(3, Icons.build_outlined),
  parts(3, Icons.inventory_2_outlined),
  work(3, Icons.build_outlined),
  check(4, Icons.fact_check_outlined),
  recheck(4, Icons.error_outline),
  ready(4, Icons.check_circle_outline),
  bill(5, Icons.receipt_long_outlined),
  collect(5, Icons.payments_outlined),
  handover(6, Icons.key_rounded),
  close(6, Icons.task_alt_rounded),
  done(6, Icons.check_circle_rounded);

  const RepairStep(this.phase, this.icon);
  final int phase;
  final IconData icon;
}

extension RepairJourney on JobItem {
  bool get closed => stage == 'DELIVERED_AND_CLOSED';
  bool get hasBalance => invoice != null && balanceDuePaise > 0;
  bool get passedCheck {
    final checks = qualityChecks.firstOrNull?['checks'];
    return checks is List &&
        checks.isNotEmpty &&
        checks.every((c) => c is Map && c['passed'] == true);
  }

  int get approvedAmount => (estimates.firstOrNull?['approvedTotalPaise'] as num?)?.toInt() ?? 0;
  bool get pendingApproval => estimates.isNotEmpty && estimates.first['decisions'] == null;
  bool get noCharge => estimates.isNotEmpty && !pendingApproval && approvedAmount == 0;
  List<String> get approvedWork {
    final latest = estimates.firstOrNull;
    final choices = latest?['decisions'] as List?;
    final lines = latest?['lines'] as List?;
    if (choices == null || lines == null) return const [];
    return [
      for (final (i, line) in lines.indexed)
        if (i < choices.length && choices[i] == 'ACCEPTED' && line is Map)
          '${line["description"]}${line["quantity"] == 1 ? "" : " × ${line["quantity"]}"}'
    ];
  }

  RepairStep get nextStep {
    if (closed) return RepairStep.done;
    if (handover != null) {
      if (!passedCheck) return RepairStep.recheck;
      return RepairStep.close;
    }
    final early =
        const {'CHECKED_IN', 'INSPECTION_AND_ESTIMATE', 'WAITING_APPROVAL'}.contains(stage);
    final finishing = stage == 'QUALITY_CHECK_AND_WASH' || stage == 'READY_FOR_DELIVERY';
    if (invoice == null) {
      if (pendingApproval) return RepairStep.approval;
      if (noCharge && !finishing && approvedWork.isEmpty) return RepairStep.revise;
      if (early && estimates.isEmpty) {
        if (stage == 'CHECKED_IN' && inspections.isEmpty) return RepairStep.inspect;
        return RepairStep.estimate;
      }
    }
    if (stage == 'WAITING_FOR_PARTS') return RepairStep.parts;
    if (early) return RepairStep.start;
    if (!finishing) return RepairStep.work;
    if (!passedCheck) return qualityChecks.isEmpty ? RepairStep.check : RepairStep.recheck;
    if (stage != 'READY_FOR_DELIVERY') return RepairStep.ready;
    if (invoice == null && !noCharge) return RepairStep.bill;
    if (hasBalance) return RepairStep.collect;
    return RepairStep.handover;
  }
}

class RepairGuide extends StatelessWidget {
  const RepairGuide(
      {super.key, required this.job, required this.onNext, required this.alternatives});
  final JobItem job;
  final VoidCallback onNext;
  final List<Widget> alternatives;

  @override
  Widget build(BuildContext context) {
    final step = job.nextStep;
    final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
    String tr(String en, String hindi) => hi ? hindi : en;
    final due = formatPaiseInr(job.balanceDuePaise);
    final price = formatPaiseInr(job.approvedAmount);
    final total = formatPaiseInr((job.estimates.firstOrNull?['totalPaise'] as num?)?.toInt() ?? 0);
    final names = hi
        ? ['जाँच', 'अनुमान', 'मरम्मत', 'अंतिम जाँच', 'भुगतान', 'डिलीवरी']
        : ['Inspection', 'Estimate', 'Repairs', 'Final check', 'Billing', 'Delivery'];
    final (button, hint) = switch (step) {
      RepairStep.inspect => (
          tr('Inspect vehicle', 'गाड़ी जाँचें'),
          tr('Check the reported problem. Record only what you inspected.',
              'बताई गई समस्या जाँचें। सिर्फ़ जाँची गई चीज़ें दर्ज करें।')
        ),
      RepairStep.estimate => (
          tr('Create estimate', 'अनुमान बनाएं'),
          tr('List the work and parts with prices for the customer.',
              'ग्राहक को बताने के लिए काम और पार्ट्स की कीमत लिखें।')
        ),
      RepairStep.approval => (
          tr('Record customer decision', 'ग्राहक का जवाब दर्ज करें'),
          tr('Discuss the $total estimate first. Record what the customer accepts, declines or wants later.',
              'पहले $total का अनुमान बताएं। हर काम पर ग्राहक का जवाब दर्ज करें।')
        ),
      RepairStep.revise => (
          tr('Revise estimate', 'अनुमान बदलें'),
          tr('No work approved. Agree on a new estimate or return the vehicle without repairs.',
              'कोई काम मंज़ूर नहीं हुआ। नया अनुमान बनाएं या बिना मरम्मत गाड़ी लौटाएं।')
        ),
      RepairStep.start => (
          tr('Start repairs', 'मरम्मत शुरू करें'),
          tr('Confirm the approved work before starting.',
              'काम शुरू करने से पहले मंज़ूर किए हुए काम देखें।')
        ),
      RepairStep.parts => (
          tr('Parts received · Resume work', 'पार्ट्स मिले · काम शुरू करें'),
          tr('Keep this job on hold until the parts arrive. Record stock in Staff work & parts.',
              'पार्ट्स आने तक रुकें। मिले पार्ट्स नीचे दर्ज करें।')
        ),
      RepairStep.work => (
          tr('Repairs finished', 'मरम्मत पूरी हुई'),
          tr('Finish the agreed work. Check staff tasks and parts used before moving on.',
              'मंज़ूर काम पूरा करें। कर्मचारी के काम और इस्तेमाल हुए पार्ट्स जाँचें।')
        ),
      RepairStep.check => (
          tr('Record final check', 'अंतिम जाँच दर्ज करें'),
          tr('Check the completed work and any remaining issues before delivery.',
              'डिलीवरी से पहले काम और बाकी समस्याएं जाँचें।')
        ),
      RepairStep.recheck => (
          tr('Check again', 'फिर जाँचें'),
          tr('No passing final check on file. Resolve the issue and record a new result.',
              'अंतिम जाँच पास नहीं हुई। समस्या ठीक करके दोबारा जाँचें।')
        ),
      RepairStep.ready => (
          tr('Mark ready for pickup', 'डिलीवरी के लिए तैयार'),
          tr('Final check passed. Confirm the vehicle is ready for the customer.',
              'अंतिम जाँच पास हुई। पुष्टि करें कि गाड़ी तैयार है।')
        ),
      RepairStep.bill => (
          tr('Make bill', 'बिल बनाएं'),
          job.estimates.isEmpty
              ? tr('Review the work and confirm the final amount with the customer.',
                  'काम और अंतिम रकम की पुष्टि ग्राहक से करें।')
              : tr('Review the approved work before issuing the $price bill.',
                  '$price का बिल बनाने से पहले मंज़ूर काम जाँचें।')
        ),
      RepairStep.collect => (
          tr('Collect ($due)', 'भुगतान लें ($due)'),
          tr('Record only the money received. Any unpaid amount stays in customer udhar.',
              'सिर्फ़ मिली रकम दर्ज करें। बाकी रकम उधार में रहेगी।')
        ),
      RepairStep.handover => (
          tr('Record delivery', 'डिलीवरी दर्ज करें'),
          tr('Confirm who received the vehicle, keys, belongings and old parts.',
              'गाड़ी, चाबी, सामान और पुराने पार्ट्स किसने लिए, दर्ज करें।')
        ),
      RepairStep.close => (
          tr('Close job', 'जॉब बंद करें'),
          tr('Delivered to ${job.handover?['recipient']}. Close this job to remove it from the queue.',
              'गाड़ी ${job.handover?['recipient']} को दी गई। जॉब बंद करें।')
        ),
      RepairStep.done => (
          tr('Done', 'पूरा हुआ'),
          tr('Delivery recorded. This job is closed.', 'डिलीवरी दर्ज हुई। जॉब बंद है।')
        ),
    };
    final duration = ClassicMotion.effective(context, ClassicMotion.page);
    final caution = step == RepairStep.recheck || step == RepairStep.revise;
    final accent = caution ? ClassicColors.danger : ClassicColors.jobsAccent;
    final finished = step == RepairStep.done;
    final approved = job.approvedWork;
    final showApproved = approved.isNotEmpty &&
        {RepairStep.start, RepairStep.work, RepairStep.parts, RepairStep.bill}.contains(step);
    return DecoratedBox(
        decoration: BoxDecoration(
            color: caution ? ClassicColors.dangerPale : ClassicColors.jobsTint,
            borderRadius: BorderRadius.circular(20)),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(step.icon, size: 22, color: accent),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(finished ? tr('Job closed', 'जॉब बंद') : names[step.phase - 1],
                        style:
                            TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 19))),
                Text('${step.phase} / 6',
                    style: TextStyle(fontWeight: FontWeight.w600, color: accent))
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (int i = 1; i <= 6; i++)
                  Expanded(
                      child: AnimatedContainer(
                          duration: duration,
                          height: 5,
                          margin: EdgeInsets.only(right: i == 6 ? 0 : 5),
                          decoration: BoxDecoration(
                              color: i <= step.phase ? accent : Colors.white,
                              borderRadius: BorderRadius.circular(4))))
              ]),
              const SizedBox(height: 12),
              Semantics(
                  liveRegion: true,
                  child: Text(hint,
                      style: const TextStyle(
                          fontSize: 15, height: 1.35, fontWeight: FontWeight.w500))),
              if (showApproved) ...[
                const SizedBox(height: 8),
                Text(tr('Approved · $price', 'मंज़ूर · $price'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final line in approved.take(3)) Text('• $line'),
                if (approved.length > 3)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      expandedAlignment: Alignment.centerLeft,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      title: Text(tr('Show ${approved.length - 3} more items',
                          '${approved.length - 3} और काम देखें')),
                      children: [for (final line in approved.skip(3)) Text('• $line')]),
              ],
              if (job.hasBalance && (step == RepairStep.close || finished))
                Text(tr('$due remains in udhar.', '$due उधार बाकी है।'),
                    style:
                        const TextStyle(color: ClassicColors.danger, fontWeight: FontWeight.w700)),
              if (!finished) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                    key: const ValueKey('repair-next'),
                    onPressed: onNext,
                    style: FilledButton.styleFrom(
                        backgroundColor: accent, minimumSize: const Size(0, 50)),
                    label: Text(button,
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 20)),
              ],
              if (finished) const SizedBox(height: 14),
              if (alternatives.isNotEmpty)
                Wrap(alignment: WrapAlignment.center, spacing: 8, children: alternatives)
            ])));
  }
}
