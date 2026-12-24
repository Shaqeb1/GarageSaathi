import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/garage_summary.dart';
import '../jobs/job_detail_sheet.dart';
import '../jobs/new_job_sheet.dart';
import 'workshop_car.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key, this.jobsOnly = false});
  final bool jobsOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(selectedShopProvider);
    final branches = ref.watch(bootstrapProvider).value?.branches ?? const <BranchSummary>[];
    final overview = jobsOnly ? null : ref.watch(overviewProvider);
    final jobs = jobsOnly ? ref.watch(openJobsProvider) : null;
    final date = DateTime.tryParse(overview?.value?.businessDate ?? '');
    final l10n = AppLocalizations.of(context);
    final heading = _Header(
        title: jobsOnly ? l10n.text('jobCards') : l10n.text('workshopOverview'),
        subtitle: jobsOnly
            ? l10n.text('vehiclesInWorkshop')
            : date == null
                ? l10n.text('today')
                : DateFormat('EEE, d MMM yyyy', l10n.locale.languageCode).format(date),
        newJob: branches.isEmpty
            ? null
            : () async {
                await showNewJobSheet(context, ref, initialShopId: shop, branches: branches);
              });
    return RefreshIndicator(
        onRefresh: () async {
          try {
            if (jobsOnly) {
              ref.invalidate(openJobsProvider);
              await ref.read(openJobsProvider.future);
            } else {
              ref.invalidate(overviewProvider);
              await ref.read(overviewProvider.future);
            }
          } catch (_) {
            // The watched provider shows the retry action in place.
          }
        },
        child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                  padding: ClassicSpacing.page(context).copyWith(bottom: 16),
                  sliver: SliverToBoxAdapter(child: heading)),
              SliverPadding(
                  padding: ClassicSpacing.page(context).copyWith(top: 0),
                  sliver: jobsOnly
                      ? jobs!.when(
                          loading: () => const SliverToBoxAdapter(child: _LoadingStateCard()),
                          error: (e, _) => SliverToBoxAdapter(
                              child: _ErrorStateCard(
                                  error: e, onRetry: () => ref.invalidate(openJobsProvider))),
                          data: (items) =>
                              _JobList(key: ValueKey(shop), jobs: items, showShop: shop == 'all'),
                        )
                      : SliverToBoxAdapter(
                          child: overview!.when(
                          loading: () => const _LoadingStateCard(),
                          error: (e, _) => _ErrorStateCard(
                              error: e, onRetry: () => ref.invalidate(overviewProvider)),
                          data: (data) => _Dashboard(overview: data, showShop: shop == 'all'),
                        ))),
            ]));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.subtitle, required this.newJob});
  final String title, subtitle;
  final VoidCallback? newJob;
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(subtitle,
          style: const TextStyle(
              fontSize: 14, fontWeight: FontWeight.w600, color: ClassicColors.jobsAccent)),
      Text(title,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -.7))
    ]);
    final actions = _Pair(
        first: FilledButton.icon(
            onPressed: newJob,
            icon: const Icon(Icons.add, size: 21),
            label: Text(l10n.text('newJob')),
            style: FilledButton.styleFrom(
                backgroundColor: ClassicColors.jobsAccent,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 50),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12))),
        second: OutlinedButton.icon(
            onPressed: () => context.go('/appointments'),
            icon: const Icon(Icons.event_outlined, size: 20),
            label: Text(l10n.text('appointments')),
            style: OutlinedButton.styleFrom(
                backgroundColor: ClassicColors.surface,
                foregroundColor: ClassicColors.jobsAccent,
                minimumSize: const Size(0, 50),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12))));
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 740 && MediaQuery.textScalerOf(context).scale(16) <= 20) {
        return Row(children: [Expanded(child: heading), SizedBox(width: 364, child: actions)]);
      }
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [heading, const SizedBox(height: 12), actions]);
    });
  }
}

// Keep adjacent actions and totals lined up, but stack them at large text sizes.
class _Pair extends StatelessWidget {
  const _Pair({required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 20) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: 10), second]);
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Expanded(child: first), const SizedBox(width: 10), Expanded(child: second)],
          ),
        );
      });
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.overview, required this.showShop});
  final OverviewPayload overview;
  final bool showShop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = overview.kpis;
    final t = AppLocalizations.of(context).text;
    void jobs(String filter) {
      ref.read(jobFilterProvider.notifier).setFilter(filter);
      context.go('/jobs');
    }

    final metrics = [
      (
        t('openJobs'),
        k.openJobsCount,
        Icons.directions_car_outlined,
        StatusTone.blue,
        () => jobs('all')
      ),
      (t('lateJobs'), k.overdueCount, Icons.schedule_rounded, StatusTone.red, () => jobs('late')),
      (
        t('readyJobs'),
        k.readyForDeliveryCount,
        Icons.check_circle_outline_rounded,
        StatusTone.green,
        () => jobs('ready')
      ),
      (
        t('openWash'),
        k.washQueueCount,
        Icons.water_drop_outlined,
        StatusTone.teal,
        () => context.go('/wash')
      ),
    ];
    final priorities = _prioritise(overview.jobs).take(4);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, c) {
        final unit = MediaQuery.textScalerOf(context).scale(14);
        final wide = c.maxWidth >= unit * 55;
        final money = _Collections(kpis: k);
        final stats = LayoutBuilder(builder: (context, c) {
          final columns = c.maxWidth < unit * 17
              ? 1
              : wide || c.maxWidth < unit * 34
                  ? 2
                  : 4;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (label, count, icon, tone, action) in metrics)
              SizedBox(
                  width: (c.maxWidth - 10 * (columns - 1)) / columns,
                  child: _Metric(
                      label: label,
                      value: count,
                      icon: icon,
                      tone: tone,
                      onTap: action,
                      large: wide))
          ]);
        });
        return wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 11, child: money),
                const SizedBox(width: 16),
                Expanded(flex: 10, child: stats)
              ])
            : Column(children: [money, const SizedBox(height: 12), stats]);
      }),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
            child: Text(t('workshopQueue'),
                style: const TextStyle(
                    fontSize: 20, letterSpacing: -.35, fontWeight: FontWeight.w700))),
        TextButton.icon(
            onPressed: () => jobs('all'),
            label: Text(t('showAll')),
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18))
      ]),
      if (priorities.isEmpty)
        Card(child: Padding(padding: const EdgeInsets.all(20), child: Text(t('emptyQueue')))),
      for (final (i, job) in priorities.indexed)
        TweenAnimationBuilder<double>(
          key: ValueKey(job.id),
          tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0, end: 1),
          duration: ClassicMotion.effective(context, ClassicMotion.reveal),
          curve: Interval(i * .1, 1, curve: ClassicMotion.easeOut),
          builder: (context, value, child) => Transform.translate(
              offset: Offset(0, (1 - value) * 12), child: Opacity(opacity: value, child: child)),
          child: _JobCard(job: job, showShop: showShop, compact: true),
        ),
      const SizedBox(height: 6),
      _Pair(
          first: OutlinedButton.icon(
              icon: const Icon(Icons.people_outline),
              onPressed: () => context.go('/customers'),
              label: Text(t('customers'))),
          second: OutlinedButton.icon(
              icon: const Icon(Icons.phone_in_talk_outlined),
              onPressed: () => context.go('/followups'),
              label: Text(t('followups')))),
    ]);
  }
}

class _Metric extends StatelessWidget {
  const _Metric(
      {required this.label,
      required this.value,
      required this.icon,
      required this.tone,
      required this.onTap,
      required this.large});
  final String label;
  final int value;
  final IconData icon;
  final StatusTone tone;
  final VoidCallback onTap;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final color = StatusStyle.forTone(tone);
    return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap,
            child: Padding(
                padding:
                    EdgeInsets.symmetric(horizontal: large ? 16 : 12, vertical: large ? 15 : 10),
                child: Row(children: [
                  Container(
                      width: large ? 42 : 34,
                      height: large ? 42 : 34,
                      decoration: BoxDecoration(
                          color: color.background, borderRadius: BorderRadius.circular(12)),
                      child: Icon(icon, size: large ? 24 : 20, color: color.foreground)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    AnimatedSwitcher(
                        duration: ClassicMotion.effective(context, ClassicMotion.selection),
                        child: Text('$value',
                            key: ValueKey(value),
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: large ? 28 : 22,
                                height: 1.12,
                                color: tone == StatusTone.red && value > 0
                                    ? color.foreground
                                    : ClassicColors.ink))),
                    Text(label,
                        style: const TextStyle(
                            color: ClassicColors.muted, fontSize: 14, fontWeight: FontWeight.w600))
                  ])),
                ]))));
  }
}

class _Collections extends StatefulWidget {
  const _Collections({required this.kpis});
  final OverviewKpis kpis;
  @override
  State<_Collections> createState() => _CollectionsState();
}

class _CollectionsState extends State<_Collections> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final k = widget.kpis;
    final t = AppLocalizations.of(context).text;
    final total = k.cashCollectedPaise + k.upiCollectedPaise + k.bankCollectedPaise;
    final motion = ClassicMotion.effective(context, ClassicMotion.page);
    Widget amount(String label, int value) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  color: Color(0xffc9e9de), fontSize: 13, fontWeight: FontWeight.w500)),
          Text(formatPaiseInr(value),
              style:
                  const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600))
        ]);
    return Material(
        borderRadius: BorderRadius.circular(ClassicRadii.card),
        clipBehavior: Clip.antiAlias,
        child: Ink(
            decoration: const BoxDecoration(gradient: ClassicColors.heroGradient),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                  onTap: () => context.go('/cash'),
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                      child: LayoutBuilder(builder: (context, c) {
                        final showCar =
                            c.maxWidth >= MediaQuery.textScalerOf(context).scale(14) * 20;
                        return Row(children: [
                          Expanded(
                              flex: 6,
                              child:
                                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(t('todaysCollections'),
                                    style: const TextStyle(
                                        color: ClassicColors.mint,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: 3),
                                FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(formatPaiseInr(total),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                            fontSize: 36,
                                            height: 1.15,
                                            letterSpacing: -.9))),
                              ])),
                          if (showCar)
                            const Expanded(
                                flex: 5, child: SizedBox(height: 76, child: WorkshopCar())),
                          const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 20)
                        ]);
                      }))),
              const Divider(height: 1, indent: 18, endIndent: 18, color: Colors.white24),
              Semantics(
                  button: true,
                  expanded: expanded,
                  label: t('breakdown'),
                  child: InkWell(
                      onTap: () => setState(() => expanded = !expanded),
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 10, 14, 13),
                          child: Row(children: [
                            Expanded(
                                child: Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    spacing: 10,
                                    runSpacing: 6,
                                    children: [
                                  amount(t('paymentModeCash'), k.cashCollectedPaise),
                                  amount('UPI', k.upiCollectedPaise),
                                  amount(t('bank'), k.bankCollectedPaise)
                                ])),
                            const SizedBox(width: 10),
                            AnimatedRotation(
                                turns: expanded ? 0.5 : 0,
                                duration: motion,
                                curve: ClassicMotion.easeOut,
                                child: const Icon(Icons.expand_more_rounded, color: Colors.white)),
                          ])))),
              AnimatedSize(
                  duration: motion,
                  curve: ClassicMotion.easeOut,
                  alignment: Alignment.topCenter,
                  child: expanded
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                          child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                amount(t('drawerTotal'), k.expectedDrawerPaise),
                                amount(t('pending'), k.pendingDuesPaise)
                              ]))
                      : const SizedBox.shrink())
            ])));
  }
}

int _priority(JobItem job) {
  if (job.isOverdue) return 0;
  if (job.stage == 'READY_FOR_DELIVERY') return 1;
  if (job.stage == 'WAITING_APPROVAL' || job.stage == 'WAITING_FOR_PARTS') return 2;
  return 3;
}

List<JobItem> _prioritise(Iterable<JobItem> jobs) => jobs.toList()
  ..sort((a, b) {
    final rank = _priority(a).compareTo(_priority(b));
    return rank != 0 ? rank : b.jobNumber.compareTo(a.jobNumber);
  });

const _filters = {
  'all': 'allJobs',
  'late': 'lateJobs',
  'ready': 'readyJobs',
  'working': 'workingJobs',
  'approval': 'approvalJobs',
  'parts': 'partsJobs'
};
bool _matchesFilter(JobItem job, String filter) => switch (filter) {
      'late' => job.isOverdue,
      'ready' => job.stage == 'READY_FOR_DELIVERY',
      'working' => const {
          'CHECKED_IN',
          'INSPECTION_AND_ESTIMATE',
          'WORK_IN_PROGRESS',
          'QUALITY_CHECK_AND_WASH'
        }.contains(job.stage),
      'approval' => job.stage == 'WAITING_APPROVAL',
      'parts' => job.stage == 'WAITING_FOR_PARTS',
      _ => true,
    };

class _JobList extends ConsumerStatefulWidget {
  const _JobList({super.key, required this.jobs, required this.showShop});
  final List<JobItem> jobs;
  final bool showShop;
  @override
  ConsumerState<_JobList> createState() => _JobListState();
}

class _JobListState extends ConsumerState<_JobList> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context).text;
    final selected = ref.watch(jobFilterProvider);
    final query = _search.text.trim().toLowerCase();
    final plate = normalizePlate(query);
    final matches = widget.jobs
        .where((job) =>
            query.isEmpty ||
            (plate.isNotEmpty && normalizePlate(job.registrationDisplay).contains(plate)) ||
            [job.makeModel, job.customerName, '#${job.jobNumber}', job.assignedStaffName ?? '']
                .any((item) => item.toLowerCase().contains(query)))
        .toList();
    final visible = _prioritise(matches.where((job) => _matchesFilter(job, selected)));
    void filter(String name) => ref.read(jobFilterProvider.notifier).setFilter(name);
    return SliverList.builder(
        itemCount: visible.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) {
            final job = visible[index - 1];
            return _JobCard(key: ValueKey(job.id), job: job, showShop: widget.showShop);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: t('findJobs'),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: t('clearSearch'),
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_search.clear)))),
            const SizedBox(height: 12),
            GarageTabs(
                primaryCount: 3,
                filterLabel: t('filterJobs'),
                color: ClassicColors.jobsAccent,
                labels: [
                  for (final entry in _filters.entries)
                    '${t(entry.value)}  ${matches.where((job) => _matchesFilter(job, entry.key)).length}'
                ],
                index: _filters.keys.toList().indexOf(selected),
                onSelect: (index) => filter(_filters.keys.elementAt(index))),
            if (visible.isEmpty) ...[
              Text(widget.jobs.isEmpty ? t('emptyQueue') : t('noMatches')),
              if (selected != 'all' || query.isNotEmpty)
                TextButton(
                    onPressed: () {
                      setState(_search.clear);
                      filter('all');
                    },
                    child: Text(t('resetSearch'))),
            ]
          ]);
        });
  }
}

class _JobCard extends ConsumerWidget {
  const _JobCard({super.key, required this.job, required this.showShop, this.compact = false});
  final JobItem job;
  final bool showShop, compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final badge = stageDisplay(job.stage, l10n);
    final staff = job.assignedStaffName?.trim() ?? '';
    final t = l10n.text;
    final details = [
      job.makeModel,
      job.customerName,
      if (showShop) job.shopId.replaceAll('shop_', 'Shop ')
    ].where((s) => s.isNotEmpty).join(' · ');
    final identity = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(job.registrationDisplay,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: .15)),
      Text(details, style: const TextStyle(fontSize: 14, color: ClassicColors.muted))
    ]);
    final status =
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 6, children: [
      StatusBadge(label: badge.label, tone: badge.tone),
      Text('${job.isOverdue ? t('lateJobs') : t('delivery')} · ${job.promisedAt}',
          style: TextStyle(
              color: job.isOverdue ? ClassicColors.danger : ClassicColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 13))
    ]);
    final work = Text(job.complaintSummary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500));
    return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17),
                side: const BorderSide(color: ClassicColors.line)),
            child: InkWell(
                onTap: () => showJobDetailSheet(context, ref, job: job),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: LayoutBuilder(builder: (context, c) {
                      final wide = c.maxWidth > MediaQuery.textScalerOf(context).scale(14) * 47;
                      final number = Text('#${job.jobNumber}',
                          style: const TextStyle(
                              color: ClassicColors.muted, fontWeight: FontWeight.w600));
                      const arrow =
                          Icon(Icons.chevron_right_rounded, color: ClassicColors.muted, size: 22);
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (wide)
                          Row(children: [
                            CircleAvatar(
                                backgroundColor: job.isOverdue
                                    ? ClassicColors.dangerPale
                                    : ClassicColors.jobsTint,
                                foregroundColor:
                                    job.isOverdue ? ClassicColors.danger : ClassicColors.jobsAccent,
                                child: Icon(job.isOverdue
                                    ? Icons.schedule_rounded
                                    : Icons.directions_car_rounded)),
                            const SizedBox(width: 14),
                            Expanded(flex: 4, child: identity),
                            const SizedBox(width: 14),
                            Expanded(flex: 3, child: work),
                            const SizedBox(width: 14),
                            Expanded(flex: 4, child: status),
                            const SizedBox(width: 8),
                            number,
                            arrow
                          ])
                        else ...[
                          Row(children: [Expanded(child: identity), number, arrow]),
                          if (!compact) ...[const SizedBox(height: 8), work],
                          const SizedBox(height: 10),
                          status
                        ],
                        if (!compact) ...[
                          const Divider(height: 22),
                          SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: 10,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                        staff.isEmpty
                                            ? t('staffMissing')
                                            : '${t('staff')} · $staff',
                                        style: const TextStyle(
                                            color: ClassicColors.jobsAccent,
                                            fontWeight: FontWeight.w600)),
                                    if (job.estimatedTotalPaise > 0)
                                      Text(
                                          '${t('estimate')} ${formatPaiseInr(job.estimatedTotalPaise)}',
                                          style: const TextStyle(fontWeight: FontWeight.w600))
                                  ]))
                        ]
                      ]);
                    })))));
  }
}

class _LoadingStateCard extends StatelessWidget {
  const _LoadingStateCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(AppLocalizations.of(context).text('loadingJobs'))),
          ],
        ),
      ),
    );
  }
}

class _ErrorStateCard extends StatelessWidget {
  const _ErrorStateCard({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final apiError = error is ApiException ? error as ApiException : null;
    final title = apiError?.isPermissionError == true
        ? l10n.text('permissionDenied')
        : apiError?.isNetworkError == true
            ? l10n.text('offlineBanner')
            : (apiError?.message ?? 'Could not load jobs. Please try again.');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.error_outline, color: ClassicColors.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: ClassicColors.danger,
                    ),
                  ),
                ),
              ],
            ),
            if (apiError?.requestId != null) ...[
              const SizedBox(height: 6),
              Text(
                'Request ID: ${apiError!.requestId}',
                style: const TextStyle(fontSize: 12, color: ClassicColors.muted),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(l10n.text('retry')),
            ),
          ],
        ),
      ),
    );
  }
}
