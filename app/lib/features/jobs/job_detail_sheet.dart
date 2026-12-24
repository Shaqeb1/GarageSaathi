import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/invoice_preview_dialog.dart';
import '../../widgets/responsive_sheet.dart';
import '../../widgets/reverse_payment_dialog.dart';
import '../../widgets/status_badge.dart';
import 'billing_dialog.dart';
import 'repair_guide.dart';
import 'workshop_record_dialog.dart';
import 'inspection_dialog.dart';
import 'job_tasks_panel.dart';
import 'job_parts_panel.dart';
import 'warranty_panel.dart';
import 'job_message_dialog.dart';
import 'photo_vault_dialog.dart';
import '../wash/wash_screen.dart';

const List<String> allJobStages = [
  'CHECKED_IN',
  'INSPECTION_AND_ESTIMATE',
  'WAITING_APPROVAL',
  'WORK_IN_PROGRESS',
  'WAITING_FOR_PARTS',
  'QUALITY_CHECK_AND_WASH',
  'READY_FOR_DELIVERY',
  'DELIVERED_AND_CLOSED',
];

Future<bool?> showJobDetailSheet(
  BuildContext context,
  WidgetRef ref, {
  required JobItem job,
  bool justCreated = false,
}) {
  return showResponsiveSheet<bool>(
    context: context,
    dismissible: false,
    builder: (_) => _JobDetailSheet(job: job, justCreated: justCreated),
  );
}

class _JobDetailSheet extends ConsumerStatefulWidget {
  const _JobDetailSheet({required this.job, required this.justCreated});
  final bool justCreated;

  final JobItem job;

  @override
  ConsumerState<_JobDetailSheet> createState() => _JobDetailSheetState();
}

class _JobDetailSheetState extends ConsumerState<_JobDetailSheet> {
  late Future<JobDetailPayload> _detailFuture;
  final _scroll = ScrollController();
  ({String target, String note, String key, int revision})? _pending;
  bool _saving = false;
  bool _changed = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _detailFuture = ref.read(apiClientProvider).fetchJobDetail(widget.job.id);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _refresh({String? message, String? error}) {
    if (!mounted) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _error = error;
      _notice = message;
      _detailFuture = ref.read(apiClientProvider).fetchJobDetail(widget.job.id);
    });
  }

  void _updated() {
    _changed = true;
    ref.invalidate(overviewProvider);
    ref.invalidate(openJobsProvider);
  }

  Future<void> _saveStage(JobItem job, String stage, {String note = ''}) async {
    if (_saving) return;
    final request = _pending ??=
        (target: stage, note: note, key: newOperationKey(), revision: job.stageRevision);
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await ref.read(apiClientProvider).updateJobStage(
          jobId: job.id,
          stage: request.target,
          note: request.note,
          expectedRevision: request.revision,
          idempotencyKey: request.key);
      if (!mounted) return;
      _pending = null;
      _updated();
      _refresh();
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.statusCode >= 400 && error.statusCode < 500) {
        _pending = null;
        _refresh(error: error.message);
      } else {
        setState(() => _error = 'Could not confirm the status change. Retry the same update.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openBilling(JobItem job, {required bool issueInvoice}) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => JobBillingDialog(
            client: ref.read(apiClientProvider), job: job, issueInvoice: issueInvoice));
    if (!mounted) return;
    if (saved == true) {
      _updated();
      ref.invalidate(cashSummaryProvider);
      ref.invalidate(udharDuesProvider);
    }
    _refresh(message: saved == true ? (issueInvoice ? 'Bill issued' : 'Payment recorded') : null);
  }

  Future<void> _openWorkshopRecord(JobItem job, String kind) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => WorkshopRecordDialog(
            job: job,
            client: ref.read(apiClientProvider),
            kind: kind,
            canManagePrices: ref.read(bootstrapProvider).value?.actor.isOwner ?? false));
    if (!mounted) return;
    if (saved == true) {
      _updated();
      // A record and a status are separate requests. Only the status is retried
      // if its acknowledgement is lost after the record has been saved.
      if (kind == 'estimate' &&
          const {'CHECKED_IN', 'INSPECTION_AND_ESTIMATE'}.contains(job.stage)) {
        await _saveStage(job, 'WAITING_APPROVAL');
        return;
      }
    }
    _refresh(
        message: saved != true
            ? null
            : switch (kind) {
                'decision' => 'Customer decision saved',
                'quality' => 'Final check saved',
                'handover' => 'Delivery recorded',
                _ => 'Estimate saved'
              });
  }

  Future<void> _openInspection(JobItem job) async {
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InspectionDialog(job: job, client: ref.read(apiClientProvider)));
    if (!mounted || saved != true) return;
    _updated();
    if (job.stage == 'CHECKED_IN') {
      await _saveStage(job, 'INSPECTION_AND_ESTIMATE');
    } else {
      _refresh(message: 'Inspection saved');
    }
  }

  Future<bool> _work(JobItem job, {String? reason, bool allowContinue = false}) async {
    final client = ref.read(apiClientProvider);
    final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                insetPadding: const EdgeInsets.all(14),
                title: const Text('Staff work & parts'),
                scrollable: true,
                content: SizedBox(
                    width: 460,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (reason != null)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(reason,
                                style: const TextStyle(
                                    color: ClassicColors.danger, fontWeight: FontWeight.w600))),
                      JobTasksPanel(job: job, client: client),
                      const Divider(height: 28),
                      JobPartsPanel(job: job, client: client)
                    ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back to job')),
                  if (allowContinue)
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Continue to final check'))
                ]));
    if (!mounted) return false;
    if (proceed != true) _refresh();
    return proceed == true;
  }

  // Check the job-specific lists immediately before a handoff. The database
  // still enforces reservations and the latest quality result on close.
  Future<bool> _reviewWork(JobItem job, {bool finishingRepairs = false}) async {
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    String? reason;
    try {
      final client = ref.read(apiClientProvider);
      if (finishingRepairs) {
        final data = await client.readStaff('jobs/${job.id}/tasks');
        final open =
            (data['tasks'] as List<dynamic>).where((item) => item['status'] == 'OPEN').length;
        if (open > 0) {
          reason =
              'Review $open unfinished ${open == 1 ? 'task' : 'tasks'}. Only mark completed work as done.';
        }
      } else {
        final data = await client.readStaff('jobs/${job.id}/parts');
        if ((data['reservations'] as List<dynamic>)
            .any((item) => (item['reservedMilli'] as num) > 0)) {
          reason = 'Issue the parts used and release any unused reservations to finish this job.';
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not check tasks and reserved parts. Check the connection and try again.');
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return false;
    if (reason != null) {
      return _work(job, reason: reason, allowContinue: finishingRepairs);
    }
    return true;
  }

  Future<void> _advance(JobItem job) async {
    if (_saving || _pending != null) return;
    switch (job.nextStep) {
      case RepairStep.inspect:
        await _openInspection(job);
      case RepairStep.estimate:
      case RepairStep.revise:
        await _openWorkshopRecord(job, 'estimate');
      case RepairStep.approval:
        await _openWorkshopRecord(job, 'decision');
      case RepairStep.start:
      case RepairStep.parts:
        await _saveStage(job, 'WORK_IN_PROGRESS');
      case RepairStep.work:
        if (await _reviewWork(job, finishingRepairs: true)) {
          await _saveStage(job, 'QUALITY_CHECK_AND_WASH');
        }
      case RepairStep.check:
      case RepairStep.recheck:
        await _openWorkshopRecord(job, 'quality');
      case RepairStep.ready:
        await _saveStage(job, 'READY_FOR_DELIVERY');
      case RepairStep.bill:
        await _openBilling(job, issueInvoice: true);
      case RepairStep.collect:
        await _openBilling(job, issueInvoice: false);
      case RepairStep.handover:
        await _deliver(job);
      case RepairStep.close:
        if (await _reviewWork(job)) await _saveStage(job, 'DELIVERED_AND_CLOSED');
      case RepairStep.done:
        return;
    }
  }

  Future<void> _deliver(JobItem job) async {
    if (!job.passedCheck || job.handover != null || job.closed) return;
    if (await _reviewWork(job)) await _openWorkshopRecord(job, 'handover');
  }

  Future<void> _changeStage(JobItem job) async {
    String? stage;
    String note = '';
    final result = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, update) {
              final l10n = AppLocalizations.of(context);
              return AlertDialog(
                  scrollable: true,
                  title: const Text('Change job status'),
                  content: SizedBox(
                      width: 380,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        const Text(
                            'Use this to correct the job status. Saved checks and payments stay on file.'),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                            isExpanded: true,
                            itemHeight: null,
                            decoration: const InputDecoration(labelText: 'New status'),
                            items: [
                              for (final target in allJobStages)
                                if (target != job.stage &&
                                    target != 'DELIVERED_AND_CLOSED' &&
                                    (target != 'READY_FOR_DELIVERY' || job.passedCheck))
                                  DropdownMenuItem(
                                      value: target, child: Text(stageDisplay(target, l10n).label))
                            ],
                            onChanged: (value) => update(() => stage = value)),
                        const SizedBox(height: 12),
                        TextField(
                            onChanged: (value) => note = value,
                            decoration: const InputDecoration(labelText: 'Note (optional)'))
                      ])),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                    FilledButton(
                        onPressed: stage == null ? null : () => Navigator.pop(ctx, stage),
                        child: const Text('Save status'))
                  ]);
            }));
    if (mounted && result != null) await _saveStage(job, result, note: note);
  }

  Widget _next(JobItem job) {
    final step = job.nextStep;
    final hi = AppLocalizations.of(context).locale.languageCode == 'hi';
    return TweenAnimationBuilder<double>(
        key: ValueKey(step),
        tween: Tween(begin: 0, end: 1),
        duration: ClassicMotion.effective(context, ClassicMotion.page),
        curve: ClassicMotion.easeOut,
        builder: (context, value, child) => Transform.translate(
              offset: Offset(0, 8 * (1 - value)),
              child: Opacity(opacity: 0.65 + 0.35 * value, child: child),
            ),
        child: RepairGuide(job: job, onNext: () => _advance(job), alternatives: [
          if (step == RepairStep.done)
            FilledButton.icon(
                onPressed: () => Navigator.pop(context, _changed),
                icon: const Icon(Icons.done),
                label: Text(hi ? 'हो गया' : 'Done')),
          if (step == RepairStep.work || step == RepairStep.parts || step == RepairStep.start)
            TextButton(
                onPressed: () => _work(job),
                child: Text(hi ? 'काम और पार्ट्स' : 'Staff work & parts')),
          if (step == RepairStep.work || step == RepairStep.start)
            TextButton(
                onPressed: () => _saveStage(job, 'WAITING_FOR_PARTS'),
                child: Text(hi ? 'पार्ट्स का इंतज़ार' : 'Waiting for parts')),
          if (step == RepairStep.revise)
            TextButton(
                onPressed: () => _saveStage(job, 'QUALITY_CHECK_AND_WASH'),
                child: Text(hi ? 'बिना मरम्मत लौटाएं' : 'Return without repairs')),
          if (step == RepairStep.collect)
            TextButton(
                onPressed: () => _deliver(job),
                child: Text(hi ? 'उधार पर डिलीवरी' : 'Deliver with udhar')),
          if (step == RepairStep.bill &&
              job.estimates.isEmpty &&
              job.estimatedTotalPaise == 0 &&
              job.paidPaise == 0)
            TextButton(
                onPressed: () => _deliver(job),
                child: Text(hi ? 'बिना शुल्क के डिलीवरी' : 'Deliver without charge')),
          if (step == RepairStep.approval)
            TextButton(
                onPressed: () => _openWorkshopRecord(job, 'estimate'),
                child: Text(hi ? 'अनुमान बदलें' : 'Revise estimate')),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final l10n = AppLocalizations.of(context);

    final isDemo = ref.watch(appConfigProvider).useSyntheticData;
    final actor = ref.watch(bootstrapProvider).value?.actor;
    final notice = _notice ??
        (widget.justCreated && !_changed && _error == null ? l10n.text('jobSaved') : null);
    final locked = _saving || _pending != null;
    return PopScope(
        canPop: !locked,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
          child: FutureBuilder<JobDetailPayload>(
            future: _detailFuture,
            builder: (context, snapshot) {
              final activeJob = snapshot.data?.job ?? widget.job;
              final ready = snapshot.hasData && snapshot.connectionState == ConnectionState.done;
              final delivered = activeJob.handover != null || activeJob.closed;
              final badgeInfo = stageDisplay(activeJob.stage, l10n);

              final staff = activeJob.assignedStaffName?.trim() ?? '';
              final bill = activeJob.invoice;
              final latest = activeJob.estimates.firstOrNull;
              final estimate =
                  (latest?['totalPaise'] as num?)?.toInt() ?? activeJob.estimatedTotalPaise;

              return SingleChildScrollView(
                controller: _scroll,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: ClassicColors.canvas,
                        borderRadius: BorderRadius.circular(ClassicRadii.card),
                        border: Border.all(color: ClassicColors.line),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Job #${activeJob.jobNumber} · ${activeJob.shopId.replaceAll('shop_', 'Shop ')}',
                                  style: const TextStyle(
                                    color: ClassicColors.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  activeJob.registrationDisplay,
                                  style: const TextStyle(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w800,
                                    color: ClassicColors.ink,
                                  ),
                                ),
                                Text(activeJob.makeModel,
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(activeJob.customerName),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    StatusBadge(
                                      label: delivered && !activeJob.closed
                                          ? (l10n.locale.languageCode == 'hi'
                                              ? 'डिलीवरी हो गई'
                                              : 'Delivered')
                                          : badgeInfo.label,
                                      tone: badgeInfo.tone,
                                    ),
                                    if (!delivered && activeJob.isOverdue)
                                      const StatusBadge(label: 'Overdue', tone: StatusTone.red),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: locked ? null : () => Navigator.of(context).pop(_changed),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.hasError)
                      Card(
                          child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          const Expanded(
                              child: Text(
                                  'Could not load the latest job details. Refresh before recording a change.')),
                          TextButton(
                              onPressed: () => setState(() => _detailFuture =
                                  ref.read(apiClientProvider).fetchJobDetail(widget.job.id)),
                              child: const Text('Retry')),
                        ]),
                      )),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(),
                    if (_error != null)
                      Semantics(
                          liveRegion: true,
                          child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(_error!,
                                  style: const TextStyle(
                                      color: ClassicColors.danger, fontWeight: FontWeight.w700)))),
                    if (_pending != null && !_saving)
                      FilledButton(
                          onPressed: () => _saveStage(activeJob, _pending!.target),
                          child: const Text('Retry status update')),
                    if (_saving) const LinearProgressIndicator(),
                    if (ready && !locked) ...[
                      if (notice != null)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(notice,
                                    style: const TextStyle(
                                        color: ClassicColors.green, fontWeight: FontWeight.w700)))),
                      _next(activeJob),
                      const SizedBox(height: 16),
                    ],
                    const Text(
                      'Requested work',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activeJob.complaintSummary,
                      style: const TextStyle(color: ClassicColors.ink),
                    ),
                    const SizedBox(height: 8),
                    if (!delivered)
                      Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text(staff.isEmpty ? 'Staff not assigned' : 'Staff · $staff',
                                style: const TextStyle(
                                    color: ClassicColors.jobsAccent, fontWeight: FontWeight.w600)),
                            Text('Delivery · ${activeJob.promisedAt}',
                                style: TextStyle(
                                    color: activeJob.isOverdue
                                        ? ClassicColors.danger
                                        : ClassicColors.ink,
                                    fontWeight: FontWeight.w600)),
                          ]),
                    const SizedBox(height: 18),
                    if (ready) ...[
                      if (!locked) ...[
                        if (bill != null) ...[
                          Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                  color: ClassicColors.financeTint,
                                  borderRadius: BorderRadius.circular(16)),
                              child:
                                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                    activeJob.hasBalance
                                        ? 'Balance due  ${formatPaiseInr(activeJob.balanceDuePaise)}'
                                        : 'Paid in full',
                                    style: const TextStyle(
                                        color: ClassicColors.financeAccent,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    'Bill ${formatPaiseInr(bill.totalPaise)}  ·  Paid ${formatPaiseInr(activeJob.paidPaise)}'),
                                const SizedBox(height: 8),
                                Wrap(spacing: 8, runSpacing: 6, children: [
                                  OutlinedButton.icon(
                                      onPressed: () => showIssuedInvoice(context, activeJob),
                                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                                      label: const Text('View invoice')),
                                  if (activeJob.hasBalance &&
                                      activeJob.nextStep != RepairStep.collect)
                                    OutlinedButton(
                                        onPressed: () =>
                                            _openBilling(activeJob, issueInvoice: false),
                                        child: Text(
                                            'Collect (${formatPaiseInr(activeJob.balanceDuePaise)})')),
                                ])
                              ])),
                        ] else if (!delivered &&
                            estimate > 0 &&
                            (latest == null || activeJob.pendingApproval))
                          Text('Estimate  ${formatPaiseInr(estimate)}',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          TextButton.icon(
                            onPressed: !ready
                                ? null
                                : () => showDialog<void>(
                                      context: context,
                                      barrierDismissible: false,
                                      builder: (_) => JobMessageDialog(
                                          job: activeJob, client: ref.read(apiClientProvider)),
                                    ),
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Message customer'),
                          ),
                          if (!activeJob.closed && activeJob.handover == null)
                            TextButton.icon(
                              onPressed: !ready
                                  ? null
                                  : () async {
                                      final added = await showRepairWashSheet(context, activeJob);
                                      if (added == true && context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                                            content: Text('Separate wash added to the queue.')));
                                      }
                                    },
                              icon: const Icon(Icons.local_car_wash_outlined),
                              label: const Text('Add wash (extra bill)'),
                            ),
                        ]),
                        _JobSection(
                            icon: Icons.request_quote_outlined,
                            title: 'Estimate & customer approval',
                            children: [
                              if (activeJob.estimates.isEmpty)
                                const Text('No item-wise estimate yet.')
                              else ...[
                                Text(
                                    'Estimate #${activeJob.estimates.first['revision']} · ${formatPaiseInr((activeJob.estimates.first['totalPaise'] as num).toInt())}'),
                                if (activeJob.estimates.first['decisions'] != null)
                                  Text(
                                      'Approved ${formatPaiseInr((activeJob.estimates.first['approvedTotalPaise'] as num).toInt())} · ${activeJob.estimates.first['customerName']}'),
                                for (final line
                                    in (activeJob.estimates.first['lines'] as List<dynamic>))
                                  Text(
                                      '${(line as Map<String, dynamic>)['description']} · ${line['quantity']} × ${formatPaiseInr((line['unitPaise'] as num).toInt())}${((line['discountPaise'] as num?)?.toInt() ?? 0) > 0 ? ' · Discount ${formatPaiseInr((line['discountPaise'] as num).toInt())}' : ''}'),
                              ],
                              Wrap(spacing: 8, children: [
                                if (isDemo && bill == null)
                                  TextButton(
                                      onPressed: () =>
                                          showInvoicePreviewDialog(context, job: activeJob),
                                      child: const Text('See estimate')),
                                if (!activeJob.closed &&
                                    activeJob.handover == null &&
                                    activeJob.invoice == null)
                                  TextButton(
                                      onPressed: () => _openWorkshopRecord(activeJob, 'estimate'),
                                      child: const Text('New estimate')),
                                if (!activeJob.closed &&
                                    activeJob.handover == null &&
                                    activeJob.invoice == null &&
                                    activeJob.estimates.isNotEmpty &&
                                    activeJob.estimates.first['decisions'] == null)
                                  TextButton(
                                      onPressed: () => _openWorkshopRecord(activeJob, 'decision'),
                                      child: const Text('Mark approved work')),
                              ]),
                              if (activeJob.lineItems.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                const Text(
                                  'Estimate & parts',
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                                const SizedBox(height: 6),
                                ...activeJob.lineItems.map(
                                  (li) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${li.title} (${li.quantityLabel})'
                                            '${li.costPaise != null ? ' · Cost ${formatPaiseInr(li.costPaise!)}' : ''}',
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Text(
                                          formatPaiseInr(li.totalPaise),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                            fontFeatures: [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              if (activeJob.estimates.isNotEmpty)
                                ExpansionTile(
                                  title: const Text('Estimate history'),
                                  children: activeJob.estimates.map((estimate) {
                                    final lines = estimate['lines'] as List<dynamic>;
                                    final decisions = estimate['decisions'] as List<dynamic>?;
                                    return ListTile(
                                      title: Text(
                                          'Estimate #${estimate['revision']} · ${formatPaiseInr((estimate['totalPaise'] as num).toInt())}'),
                                      subtitle: Text([
                                        for (var i = 0; i < lines.length; i++)
                                          '${(lines[i] as Map<String, dynamic>)['description']} · ${decisions == null ? 'Awaiting decision' : _displayCode(decisions[i])}${lines[i]['overrideReason'] == null ? '' : ' · Override: ${lines[i]['overrideReason']}'}${lines[i]['discountReason'] == null ? '' : ' · Discount: ${lines[i]['discountReason']}'}',
                                        if (estimate['customerName'] != null)
                                          'Recorded for ${estimate['customerName']}',
                                      ].join('\n')),
                                    );
                                  }).toList(),
                                ),
                            ]),
                        if (!{RepairStep.work, RepairStep.parts, RepairStep.start}
                            .contains(activeJob.nextStep))
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.build_outlined,
                                  color: ClassicColors.jobsAccent, size: 21),
                              title: const Text('Staff work & parts',
                                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _work(activeJob)),
                        _JobSection(
                            icon: Icons.fact_check_outlined,
                            title: 'Vehicle checks & delivery',
                            children: [
                              _DetailLine(
                                label: 'Meter reading / fuel',
                                value:
                                    '${activeJob.odometerKm != null ? '${activeJob.odometerKm} km' : '—'} · ${activeJob.fuelLevel}',
                              ),
                              _DetailLine(
                                label: 'Items in vehicle',
                                value: !activeJob.intakeRecorded
                                    ? 'Not recorded'
                                    : activeJob.belongings.isEmpty
                                        ? 'None recorded'
                                        : activeJob.belongings.join(', '),
                              ),
                              Wrap(spacing: 8, children: [
                                if (!activeJob.closed && activeJob.handover == null)
                                  TextButton(
                                      onPressed: () => _openInspection(activeJob),
                                      child: const Text('Vehicle inspection')),
                                TextButton(
                                    onPressed: actor?.id == null
                                        ? null
                                        : () => showDialog<void>(
                                            context: context,
                                            builder: (_) => PhotoVaultDialog(
                                                jobId: activeJob.id,
                                                environment:
                                                    ref.read(appConfigProvider).environment.name,
                                                ownerId: actor!.id)),
                                    child: const Text('Photos on phone')),
                                if (!activeJob.closed)
                                  TextButton(
                                      onPressed: () => _openWorkshopRecord(activeJob, 'quality'),
                                      child: const Text('Final check')),
                              ]),
                              if (activeJob.inspections.isNotEmpty)
                                ExpansionTile(
                                  title: const Text('Inspection history'),
                                  children: activeJob.inspections
                                      .map((inspection) => ListTile(
                                            title: Text(
                                                '${inspection['inspectedBy']} · ${inspection['inspectedAt']}'),
                                            subtitle: Text([
                                              for (final item
                                                  in (inspection['items'] as List<dynamic>)) ...[
                                                '${(item as Map<String, dynamic>)['name']} · ${item['result'] == 'URGENT' ? 'URGENT' : item['result'] == 'ATTENTION' ? 'Needs attention' : item['result'] == 'NOT_APPLICABLE' ? 'Not applicable' : 'OK'}',
                                                if ((item['note'] as String?)?.isNotEmpty == true)
                                                  '  ${item['note']}',
                                              ],
                                              if ((inspection['note'] as String).isNotEmpty)
                                                inspection['note'] as String,
                                            ].join('\n')),
                                          ))
                                      .toList(),
                                ),
                              if (activeJob.qualityChecks.isNotEmpty)
                                ...activeJob.qualityChecks.map((record) => Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        for (final check in (record['checks'] as List<dynamic>))
                                          Text(
                                              '${(check as Map<String, dynamic>)['description']} · ${check['passed'] == true ? 'Passed' : 'Failed'}'),
                                        if ((record['note'] as String).isNotEmpty)
                                          Text(record['note'] as String),
                                        Text(record['checkedAt'] as String,
                                            style: const TextStyle(
                                                fontSize: 11, color: ClassicColors.muted)),
                                      ],
                                    )),
                              if (activeJob.handover != null)
                                Text(
                                    'Handed over to ${activeJob.handover!['recipient']} · ${_displayCode(activeJob.handover!['oldPartsOutcome'])}'),
                            ]),
                        _JobSection(
                            icon: Icons.verified_user_outlined,
                            title: 'Warranty',
                            children: [
                              JobWarrantyPanel(job: activeJob, client: ref.read(apiClientProvider)),
                            ]),
                        _JobSection(
                            icon: Icons.history,
                            title: 'Payments & job history',
                            children: [
                              if (ready && activeJob.payments.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                const Text('Payment history',
                                    style: TextStyle(fontWeight: FontWeight.w700)),
                                for (final payment in activeJob.payments)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                        '${paymentModeDisplay(payment.mode, l10n)} · ${formatPaiseInr(payment.amountPaise)}${payment.isReversed ? ' · Reversed' : ''}'),
                                    subtitle: Text(payment.isReversed &&
                                            payment.reversalReason != null
                                        ? '${payment.collectedAt}\nReversal reason: ${payment.reversalReason}'
                                        : payment.collectedAt),
                                    trailing: !payment.isReversed && actor?.isOwner == true
                                        ? TextButton(
                                            style: TextButton.styleFrom(
                                                foregroundColor:
                                                    Theme.of(context).colorScheme.error),
                                            onPressed: () async {
                                              final saved = await showDialog<bool>(
                                                  context: context,
                                                  barrierDismissible: false,
                                                  builder: (_) => ReversePaymentDialog(
                                                      client: ref.read(apiClientProvider),
                                                      kind: 'invoice',
                                                      paymentId: payment.id,
                                                      amountPaise: payment.amountPaise,
                                                      mode: payment.mode,
                                                      businessDate: ref
                                                          .read(bootstrapProvider)
                                                          .value!
                                                          .businessDate));
                                              if (!mounted) return;
                                              ref.invalidate(bootstrapProvider);
                                              if (saved != true) return;
                                              ref.invalidate(cashSummaryProvider);
                                              ref.invalidate(openJobsProvider);
                                              ref.invalidate(overviewProvider);
                                              ref.invalidate(udharDuesProvider);
                                              setState(() => _detailFuture = ref
                                                  .read(apiClientProvider)
                                                  .fetchJobDetail(activeJob.id));
                                            },
                                            child: const Text('Reverse'))
                                        : null,
                                  ),
                              ],
                              if (!activeJob.closed && activeJob.handover == null)
                                OutlinedButton.icon(
                                    onPressed: () => _changeStage(activeJob),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('Change job status')),
                              const SizedBox(height: 16),
                              const Text(
                                'Job status changes',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              const SizedBox(height: 6),
                              if ((snapshot.data?.stageHistory ?? const []).isEmpty)
                                const Text(
                                  'No changes yet.',
                                  style: TextStyle(fontSize: 12, color: ClassicColors.muted),
                                )
                              else
                                ...snapshot.data!.stageHistory.map(
                                  (entry) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${stageDisplay(entry.toStage, l10n).label} · ${entry.changedByName}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (entry.note != null && entry.note!.isNotEmpty)
                                          Flexible(
                                            child: Text(
                                              entry.note!,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: ClassicColors.muted,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                            ]),
                      ],
                    ],
                  ],
                ),
              );
            },
          ),
        ));
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ClassicColors.line)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(label, style: const TextStyle(color: ClassicColors.muted, fontSize: 13)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        ],
      ),
    );
  }
}

String _displayCode(Object? value) => value?.toString().toLowerCase().replaceAll('_', ' ') ?? '';

class _JobSection extends StatelessWidget {
  const _JobSection({required this.icon, required this.title, required this.children});
  final IconData icon;
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ExpansionTile(
      key: PageStorageKey(title),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      leading: Icon(icon, color: ClassicColors.jobsAccent, size: 21),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      children: children);
}
