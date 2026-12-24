import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../state/app_state.dart';
import 'demo_scenario_controls.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';

class DesignSystemScreen extends ConsumerWidget {
  const DesignSystemScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final isOwner = ref.watch(demoOwnerRoleProvider);
    final managerShop = ref.watch(demoManagerShopProvider);
    final locale = ref.watch(localeProvider);
    ref.watch(demoWorkspaceRevisionProvider);
    final demoRepository = ref.watch(syntheticWorkshopRepositoryProvider);
    final persistenceError = ref.watch(demoPersistenceErrorProvider);
    final l10n = AppLocalizations.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;

    const areaSwatches = <(String, ClassicArea)>[
      ('Today', ClassicArea.today),
      ('Jobs', ClassicArea.jobs),
      ('Wash', ClassicArea.wash),
      ('Stock & tools', ClassicArea.stock),
      ('Customers', ClassicArea.customers),
      ('Cash & reports', ClassicArea.finance),
      ('Staff', ClassicArea.staff),
      ('Settings', ClassicArea.utility),
    ];

    const swatches = [
      ('Ink', '#152F31', ClassicColors.ink),
      ('Cream', '#F6F7ED', ClassicColors.cream),
      ('Blush', '#F7EDED', ClassicColors.blush),
      ('Soft gray', '#F0F5F3', ClassicColors.softGray),
      ('Paper white', '#FFFFFF', ClassicColors.surface),
    ];

    return ListView(
      padding: ClassicSpacing.page(context),
      children: [
        ClassicPageHeader(title: l10n.text('settings'), area: ClassicArea.utility),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l10n.text('language'),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('English (IN)')),
                      ButtonSegment(value: 'hi', label: Text('हिन्दी')),
                    ],
                    selected: {locale.languageCode},
                    onSelectionChanged: (sel) =>
                        ref.read(localeProvider.notifier).setLocale(Locale(sel.first, 'IN')),
                  ),
                  if (!config.useSyntheticData && !config.useDevAuth) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await FirebaseAuth.instance.signOut();
                        ref.invalidate(bootstrapProvider);
                        ref.invalidate(overviewProvider);
                      },
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text('Sign out'),
                    ),
                  ],
                ]))),
        const SizedBox(height: 16),
        if (config.useSyntheticData)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Demo workspace',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose a role. Managers see their assigned branch and cannot view purchase costs.',
                    style: TextStyle(fontSize: 12, color: ClassicColors.muted),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: true, label: Text('Owner')),
                          ButtonSegment(value: false, label: Text('Branch manager')),
                        ],
                        selected: {isOwner},
                        onSelectionChanged: (sel) =>
                            ref.read(demoOwnerRoleProvider.notifier).setOwner(sel.first),
                      ),
                      if (!isOwner)
                        SizedBox(
                          width: compact ? double.infinity : 260,
                          child: DropdownButtonFormField<String>(
                            initialValue: managerShop,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Assigned manager branch',
                              prefixIcon: Icon(Icons.storefront_outlined),
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'shop_1', child: Text('Shop 1 · Main Workshop')),
                              DropdownMenuItem(value: 'shop_2', child: Text('Shop 2 · East Bay')),
                              DropdownMenuItem(
                                  value: 'shop_3', child: Text('Shop 3 · Express Wash')),
                            ],
                            onChanged: (shopId) {
                              if (shopId != null) {
                                ref.read(demoManagerShopProvider.notifier).setShop(shopId);
                              }
                            },
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => _confirmDemoReset(context, ref, l10n),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ClassicColors.danger,
                          side: const BorderSide(color: ClassicColors.danger),
                        ),
                        icon: const Icon(Icons.restart_alt),
                        label: Text(l10n.text('resetDemoData')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (config.useSyntheticData) ...[
          const SizedBox(height: 12),
          if (persistenceError != null)
            _DemoPersistenceErrorCard(key: ValueKey(persistenceError), error: persistenceError),
          ExpansionTile(
              title: const Text('Demo scenarios'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StatefulBuilder(
                  builder: (context, setPanelState) => DemoScenarioControls(
                    selectedFailureMode:
                        ref.watch(syntheticWorkshopRepositoryProvider).nextDemoFailure,
                    onFailureModeChanged: (mode) {
                      ref.read(syntheticWorkshopRepositoryProvider).setNextDemoFailure(mode);
                      setPanelState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  color: ClassicColors.cream,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Seeded demo scenarios',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        const Text(
                          'Choose a branch context for the bundled records. Your edits are preserved. Hide sample job removes the example from Shop 3 queue and search only. Reset demo data restores the starting set.',
                          style: TextStyle(color: ClassicColors.muted, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Active preset: ${_demoPresetLabel(demoRepository.demoPresetName)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, color: ClassicColors.utilityAccent),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.directions_car_outlined),
                              label: const Text('Workshop day · Shop 1'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(ref,
                                  presetName: 'workshop_day', shopId: 'shop_1'),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.swap_horiz),
                              label: const Text('Branch handover · Shop 1 → Shop 2'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(
                                ref,
                                presetName: 'branch_handover',
                                shopId: 'shop_1',
                                managerShopId: 'shop_2',
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.bar_chart),
                              label: const Text('Report pagination · Shop 1'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(ref,
                                  presetName: 'report_pagination', shopId: 'shop_1'),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.water_drop_outlined),
                              label: const Text('Lower volume · Shop 3'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(ref,
                                  presetName: 'lower_volume', shopId: 'shop_3'),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.inbox_outlined),
                              label: const Text('Hide sample job · Shop 3'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () =>
                                  _applyDemoPreset(ref, presetName: 'no_data', shopId: 'shop_3'),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.lock_outline),
                              label: const Text('Branch denial · Shop 2 manager'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(
                                ref,
                                presetName: 'branch_denied',
                                shopId: 'shop_2',
                                managerShopId: 'shop_2',
                                asOwner: false,
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.replay_outlined),
                              label: const Text('Lost save acknowledgement · once'),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              onPressed: () => _applyDemoPreset(
                                ref,
                                presetName: 'lost_save_ack',
                                shopId: 'shop_1',
                                failureMode: DemoScenarioControls.lostSaveAcknowledgement,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ]),
        ],
        const SizedBox(height: 16),
        _LocalRecoveryCard(l10n: l10n),
        const SizedBox(height: 16),
        ExpansionTile(
            title: Text(l10n.text('designSystem')),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Page and tab accents',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      const Text(
                        'Each area uses one accent for navigation, focus and its main action. Status colors still describe record state.',
                        style: TextStyle(fontSize: 13, color: ClassicColors.muted),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: areaSwatches
                            .map((area) => _AreaTokenCard(
                                  label: area.$1,
                                  area: area.$2,
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: ClassicColors.jobsAccent,
                            ),
                            onPressed: () {},
                            icon: const Icon(Icons.assignment_outlined),
                            label: const Text('Primary action'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: ClassicColors.stockAccent,
                              side: const BorderSide(color: ClassicColors.stockAccent),
                            ),
                            onPressed: () {},
                            icon: const Icon(Icons.inventory_2_outlined),
                            label: const Text('Secondary action'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: ClassicColors.danger,
                              side: const BorderSide(color: ClassicColors.danger),
                            ),
                            onPressed: () {},
                            icon: const Icon(Icons.undo),
                            label: const Text('Reverse with reason'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const _MotionPreviewCard(),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Base palette',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Ink, cream, blush and soft gray form the shared surface palette.',
                        style: TextStyle(fontSize: 12, color: ClassicColors.muted),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: swatches
                            .map(
                              (s) => SizedBox(
                                width: 120,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      height: 54,
                                      decoration: BoxDecoration(
                                        color: s.$3,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: ClassicColors.ink.withValues(alpha: 0.14),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      s.$1,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      s.$2,
                                      style: const TextStyle(
                                        color: ClassicColors.muted,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                      const Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatusBadge(label: 'In progress', tone: StatusTone.blue),
                          StatusBadge(label: 'Waiting for parts', tone: StatusTone.amber),
                          StatusBadge(label: 'Ready', tone: StatusTone.green),
                          StatusBadge(label: 'Overdue', tone: StatusTone.red),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ClassicSectionCard(
                        area: ClassicArea.customers,
                        tinted: true,
                        child: ClassicPageHeader(
                          eyebrow: 'CUSTOMER CARE',
                          title: 'Shared page header',
                          subtitle: 'The action wraps below the title on narrow layouts.',
                          area: ClassicArea.customers,
                          bottomSpacing: 0,
                          action: OutlinedButton.icon(
                            onPressed: null,
                            icon: const Icon(Icons.add),
                            label: const Text('Example action'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 12),
                      const Text(
                        'Motion, tokens & build',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Motion: 100ms press · 160ms feedback · 280ms sheet · Reduced motion honored\n'
                        'Button touch targets: >= 48dp · Radii: 14px control, 22px card, 24px sheet\n'
                        'Env: ${config.environment.name} · App ID: ${config.applicationId}\n'
                        'Version: ${config.buildVersion} · Commit: ${config.commitSha}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: ClassicColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ]),
        const SizedBox(height: 12),
        ExpansionTile(
            title: const Text('Connection details'),
            children: [_ServiceDiagnostic(config: config)]),
      ],
    );
  }
}

void _applyDemoPreset(
  WidgetRef ref, {
  required String presetName,
  required String shopId,
  String? managerShopId,
  bool asOwner = true,
  String failureMode = DemoScenarioControls.none,
}) {
  ref.read(demoOwnerRoleProvider.notifier).setOwner(asOwner);
  ref.read(demoManagerShopProvider.notifier).setShop(managerShopId ?? 'shop_1');
  ref.read(selectedShopProvider.notifier).setShop(shopId);
  final repository = ref.read(syntheticWorkshopRepositoryProvider);
  repository.setDemoPresetName(presetName);
  repository.setNextDemoFailure(failureMode);
  ref.invalidate(jobFilterProvider);
  ref.invalidate(overviewProvider);
  ref.invalidate(openJobsProvider);
  ref.read(demoWorkspaceRevisionProvider.notifier).bump();
}

String _demoPresetLabel(String presetName) => switch (presetName) {
      'branch_handover' => 'Branch handover',
      'report_pagination' => 'Report pagination',
      'lower_volume' => 'Lower volume',
      'no_data' => 'Hide sample job',
      'branch_denied' => 'Branch denial',
      'lost_save_ack' => 'Lost save acknowledgement',
      _ => 'Workshop day',
    };

Future<void> _confirmDemoReset(
  BuildContext context,
  WidgetRef ref,
  AppLocalizations l10n,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.text('resetDemoConfirm')),
      content: Text(l10n.text('resetDemoExplanation')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.text('cancel')),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: ClassicColors.danger),
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.restart_alt),
          label: Text(l10n.text('resetNow')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final repository = ref.read(syntheticWorkshopRepositoryProvider);
  try {
    await repository.resetDemoData();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not reset the demo. Check device storage and retry.')));
    }
    return;
  }
  if (!context.mounted) return;
  ref.read(demoOwnerRoleProvider.notifier).restore(repository.isOwner);
  ref.read(demoManagerShopProvider.notifier).restore(repository.managerShopId);
  ref.read(selectedShopProvider.notifier).restore(repository.demoSelectedShopId);
  ref.invalidate(jobFilterProvider);
  ref.invalidate(stockLowOnlyProvider);
  ref.invalidate(bootstrapProvider);
  ref.invalidate(overviewProvider);
  ref.invalidate(openJobsProvider);
  ref.invalidate(washesProvider);
  ref.invalidate(stockProvider);
  ref.invalidate(externalPurchasesProvider);
  ref.invalidate(cashSummaryProvider);
  ref.invalidate(udharDuesProvider);
  ref.read(demoWorkspaceRevisionProvider.notifier).bump();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(l10n.text('resetDemoDone'))),
  );
}

class _DemoPersistenceErrorCard extends ConsumerStatefulWidget {
  const _DemoPersistenceErrorCard({super.key, required this.error});

  final Object error;

  @override
  ConsumerState<_DemoPersistenceErrorCard> createState() => _DemoPersistenceErrorCardState();
}

class _DemoPersistenceErrorCardState extends ConsumerState<_DemoPersistenceErrorCard> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await ref.read(syntheticWorkshopRepositoryProvider).retryDemoPersistence();
      ref.read(demoWorkspaceRevisionProvider.notifier).bump();
    } catch (_) {
      ref.read(demoWorkspaceRevisionProvider.notifier).bump();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        color: ClassicColors.dangerPale,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.cloud_off_outlined, color: ClassicColors.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Demo changes could not be saved',
                        style: TextStyle(fontWeight: FontWeight.w700, color: ClassicColors.danger)),
                    const SizedBox(height: 4),
                    Text('${widget.error}', style: const TextStyle(color: ClassicColors.muted)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _retrying ? null : _retry,
                      icon: _retrying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.refresh),
                      label: Text(_retrying ? 'Saving…' : 'Retry save'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _AreaTokenCard extends StatelessWidget {
  const _AreaTokenCard({required this.label, required this.area});

  final String label;
  final ClassicArea area;

  @override
  Widget build(BuildContext context) {
    final style = ClassicAreaStyle.forArea(area);
    return Container(
      width: 142,
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: style.tint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: style.accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 40,
            decoration: BoxDecoration(
              color: style.accent,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: style.accent,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MotionPreviewCard extends StatefulWidget {
  const _MotionPreviewCard();

  @override
  State<_MotionPreviewCard> createState() => _MotionPreviewCardState();
}

class _MotionPreviewCardState extends State<_MotionPreviewCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Motion preview',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text(
                'This transition follows the system reduced-motion setting.',
                style: TextStyle(fontSize: 13, color: ClassicColors.muted),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  AnimatedContainer(
                    duration: ClassicMotion.effective(context, ClassicMotion.panel),
                    curve: ClassicMotion.easeOut,
                    width: _expanded ? 168 : 52,
                    height: 48,
                    decoration: BoxDecoration(
                      color: _expanded ? ClassicColors.jobsTint : ClassicColors.jobsAccent,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Icon(
                      _expanded ? Icons.check_circle_outline : Icons.circle_outlined,
                      color: _expanded ? ClassicColors.jobsAccent : Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _expanded ? 'Saved state confirmed' : 'Ready for an action',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: const Icon(Icons.play_arrow),
                label: Text(_expanded ? 'Replay transition' : 'Preview transition'),
              ),
            ],
          ),
        ),
      );
}

class _LocalRecoveryCard extends StatelessWidget {
  const _LocalRecoveryCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.phone_android_outlined, color: ClassicColors.ink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.text('localRecovery'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  StatusBadge(label: l10n.text('deviceOnly'), tone: StatusTone.steel),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.text('deviceOnlyRecovery'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.text('recoveryGuidance'),
                style: const TextStyle(color: ClassicColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _RecoveryBoundary(
                    icon: Icons.description_outlined,
                    label: l10n.text('draftRecovery'),
                    detail: l10n.text('draftRecoveryDetail'),
                  ),
                  _RecoveryBoundary(
                    icon: Icons.photo_library_outlined,
                    label: l10n.text('photoRecovery'),
                    detail: l10n.text('photoRecoveryDetail'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _RecoveryBoundary extends StatelessWidget {
  const _RecoveryBoundary({required this.icon, required this.label, required this.detail});

  final IconData icon;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: '$label. $detail',
        child: Container(
          constraints: const BoxConstraints(minWidth: 240, maxWidth: 440),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ClassicColors.softGray,
            borderRadius: BorderRadius.circular(ClassicRadii.control),
            border: Border.all(color: ClassicColors.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: ClassicColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(detail, style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _ServiceDiagnostic extends StatefulWidget {
  const _ServiceDiagnostic({required this.config});
  final AppConfig config;

  @override
  State<_ServiceDiagnostic> createState() => _ServiceDiagnosticState();
}

class _ServiceDiagnosticState extends State<_ServiceDiagnostic> {
  bool _checking = false;
  String? _result;
  String? _requestId;
  int _generation = 0;

  @override
  void didUpdateWidget(covariant _ServiceDiagnostic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.apiBaseUrl != widget.config.apiBaseUrl ||
        oldWidget.config.useSyntheticData != widget.config.useSyntheticData ||
        oldWidget.config.environment != widget.config.environment) {
      _generation++;
      _checking = false;
      _result = null;
      _requestId = null;
    }
  }

  Future<void> _check() async {
    if (_checking || widget.config.useSyntheticData) return;
    if (!widget.config.hasValidApiUrl) {
      setState(() => _result = 'The API address is not configured for this build.');
      return;
    }
    final generation = ++_generation;
    setState(() {
      _checking = true;
      _result = null;
      _requestId = null;
    });
    final base = Uri.parse(widget.config.apiBaseUrl);
    final uri = base.replace(
        userInfo: '',
        path: '${base.path.replaceAll(RegExp(r'/$'), '')}/health',
        query: '',
        fragment: '');
    try {
      final response = await http
          .get(uri, headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 10));
      final decoded = jsonDecode(response.body);
      if (!mounted || generation != _generation) return;
      final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
      final healthy = response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['status'] == 'ok' &&
          data['database'] == 'connected';
      final expectedEnvironment = widget.config.environment == AppEnvironment.prod
          ? 'production'
          : widget.config.environment.name;
      final environmentMatches =
          data is Map<String, dynamic> && data['environment'] == expectedEnvironment;
      setState(() {
        _requestId = response.headers['x-request-id'];
        _result = !healthy
            ? 'The health check did not report a successful database read. Retry or contact support.'
            : !environmentMatches
                ? 'The API responded, but its reported environment does not match this build. Contact support before recording work.'
                : 'API responded and its database answered a simple read at this check.';
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() =>
            _result = 'No valid health response was received. Check the connection and retry.');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
          child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Service check', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
              widget.config.useSyntheticData
                  ? 'Synthetic preview uses local demo data; no API check is performed.'
                  : 'Check whether the API responds and its database answers a simple read. This does not check sign-in, writes, backups or recovery.',
              style: const TextStyle(color: ClassicColors.muted)),
          if (!widget.config.useSyntheticData) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _checking ? null : _check,
              icon: _checking
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              label: Text(_checking ? 'Checking…' : 'Check service'),
            ),
          ],
          if (_result != null)
            Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_result!),
                )),
          if (_requestId != null && _requestId!.isNotEmpty)
            SelectableText('Request ID: $_requestId',
                style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
        ]),
      ));
}
