import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';
import '../jobs/job_detail_sheet.dart';
import '../../widgets/garage_summary.dart';

class DeferredWorkScreen extends ConsumerStatefulWidget {
  const DeferredWorkScreen({super.key});
  @override
  ConsumerState<DeferredWorkScreen> createState() => _DeferredWorkScreenState();
}

class _DeferredWorkScreenState extends ConsumerState<DeferredWorkScreen> {
  int _revision = 0;
  int _tab = 0;
  String _search = '';
  String? _loadKey;
  ClassicApiClient? _loadedApi;
  Future<List<Map<String, dynamic>>>? _loadedRows;
  final List<Map<String, dynamic>> _extraRows = [];
  int _offset = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _moreError;
  void _refresh() => setState(() => _revision++);

  Future<List<Map<String, dynamic>>> _load(ClassicApiClient api, String shop) async {
    final data = await api.readStaff('deferred-work', query: {
      if (shop != 'all') 'shop_id': shop,
      'limit': '100',
      'offset': '0',
    });
    final items = (data['items'] as List? ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final page = data['page'];
    _offset = page is Map && page['nextOffset'] is num
        ? (page['nextOffset'] as num).toInt()
        : items.length;
    _hasMore = page is Map && page['hasMore'] == true;
    return items;
  }

  Future<void> _loadMore(ClassicApiClient api, String shop) async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final data = await api.readStaff('deferred-work', query: {
        if (shop != 'all') 'shop_id': shop,
        'limit': '100',
        'offset': '$_offset',
      });
      if (!mounted ||
          api != ref.read(apiClientProvider) ||
          shop != ref.read(selectedShopProvider)) {
        return;
      }
      final items = (data['items'] as List? ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final page = data['page'];
      setState(() {
        _extraRows.addAll(items);
        _offset = page is Map && page['nextOffset'] is num
            ? (page['nextOffset'] as num).toInt()
            : _offset + items.length;
        _hasMore = page is Map && page['hasMore'] == true;
      });
    } catch (_) {
      if (mounted) setState(() => _moreError = 'Could not load more repairs. Try again.');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final api = ref.watch(apiClientProvider);
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.customers);
    final loadKey = '$shop-$_revision';
    if (_loadKey != loadKey || _loadedApi != api) {
      _loadKey = loadKey;
      _loadedApi = api;
      _extraRows.clear();
      _offset = 0;
      _hasMore = false;
      _moreError = null;
      _loadedRows = _load(api, shop);
    }
    return ListView(padding: ClassicSpacing.page(context), children: [
      ClassicPageHeader(
        eyebrow: 'CUSTOMER CARE',
        title: 'Repairs for later',
        subtitle: 'Work the customer put off. Check this list when the vehicle comes back.',
        area: ClassicArea.customers,
        bottomSpacing: 8,
        action:
            IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ),
      const ClassicSectionCard(
          area: ClassicArea.customers,
          tinted: true,
          child: Text(
              'For example, the customer chose to change the tyres next time. Select “Do later” on the estimate to save the item here.')),
      const SizedBox(height: 12),
      TextField(
          onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
          decoration: const InputDecoration(
              labelText: 'Vehicle, customer or repair',
              prefixIcon: Icon(Icons.search),
              helperText: 'Search the visits loaded below.')),
      const SizedBox(height: 12),
      FutureBuilder<List<Map<String, dynamic>>>(
          key: ValueKey((loadKey, api)),
          future: _loadedRows,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ClassicStateCard.loadFailure(
                error: snapshot.error!,
                title: 'Could not load repairs',
                onRetry: _refresh,
              );
            }
            if (!snapshot.hasData) {
              return const Padding(
                  padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()));
            }
            final rows = [...snapshot.data!, ..._extraRows];

            if (rows.isEmpty) {
              return const ClassicStateCard(
                  icon: Icons.task_alt_outlined,
                  title: 'No repairs saved for later',
                  message: 'Items marked “Do later” will appear here.');
            }
            int group(Map<String, dynamic> row) => row['linkedJobId'] != null
                ? 1
                : row['isLatestRevision'] == true
                    ? 0
                    : 2;
            final visible = rows.where((row) {
              if (_tab != group(row)) return false;
              if (_search.isEmpty) return true;
              final line = row['line'] is Map
                  ? Map<String, dynamic>.from(row['line'] as Map)
                  : <String, dynamic>{};
              final fields = [
                row['registrationDisplay'],
                row['customerName'],
                row['jobNumber'],
                line['description'],
                line['name'],
                line['label']
              ];
              return fields
                  .any((value) => value?.toString().toLowerCase().contains(_search) ?? false);
            }).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              GarageTabs(labels: [
                for (final (i, label)
                    in const ['To check', 'Linked visits', 'Old estimates'].indexed)
                  '$label  ${rows.where((r) => group(r) == i).length}'
              ], index: _tab, color: areaStyle.accent, onSelect: (i) => setState(() => _tab = i)),
              if (_tab == 2)
                const Text(
                    'These estimates were revised. Check the latest job card before calling the customer.'),
              if (_tab == 1)
                const Text(
                    'A linked visit shows where to check the repair. Confirm the work on that job card.'),
              if (visible.isEmpty) const Text('No matching repairs in this group.'),
              ...visible.map((row) => _DeferredCard(
                  row: row,
                  onLink: row['linkedJobId'] == null ? () => _linkToVisit(api, row) : null,
                  onChangeLink: row['linkedJobId'] != null && row['linkedJobLinkId'] is String
                      ? () => _removeLink(api, row)
                      : null,
                  onOpen: () async {
                    final job = _jobFrom(row);
                    await showJobDetailSheet(context, ref, job: job);
                  })),
              if (_moreError != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Expanded(
                          child: Text(_moreError!,
                              style: const TextStyle(color: ClassicColors.danger))),
                      TextButton(
                          onPressed: _loadingMore ? null : () => _loadMore(api, shop),
                          child: const Text('Retry')),
                    ])),
              if (_hasMore || _loadingMore)
                Semantics(
                    liveRegion: true,
                    child: Center(
                        child: TextButton.icon(
                      onPressed: _loadingMore ? null : () => _loadMore(api, shop),
                      icon: _loadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.expand_more),
                      label: Text(_loadingMore ? 'Loading…' : 'Show older repairs'),
                    ))),
            ]);
          }),
    ]);
  }

  Future<void> _linkToVisit(ClassicApiClient api, Map<String, dynamic> row) async {
    try {
      final data =
          await api.readStaff('deferred-work/${row['estimateId']}/${row['lineIndex']}/candidates');
      if (!mounted) return;
      final candidates = (data['candidates'] as List? ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map((job) => Map<String, dynamic>.from(job))
          .toList();
      final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _DeferredLinkDialog(
                row: row,
                candidates: candidates,
                onSave: (jobId, key) => api.writeStaff(
                    'deferred-work/${row['estimateId']}/${row['lineIndex']}/link',
                    body: {'jobId': jobId},
                    idempotencyKey: key),
              ));
      if (saved == true && mounted) _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is ApiException
              ? error.message
              : 'Could not load later visits. Refresh and try again.')));
    }
  }

  Future<void> _removeLink(ClassicApiClient api, Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
              title: const Text('Change or remove this link?'),
              content: Text(
                  'Remove the link to job #${row['linkedJobNumber']}? You can choose another visit later. The old link stays in history.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false), child: const Text('Keep link')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true), child: const Text('Remove link'))
              ],
            ));
    if (confirmed != true || !mounted) return;
    final linkId = row['linkedJobLinkId'] as String;
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _DeferredUnlinkDialog(
              onRemove: (key) => api.writeStaff(
                  'deferred-work/${row['estimateId']}/${row['lineIndex']}/link/remove',
                  body: {'expectedLinkId': linkId},
                  idempotencyKey: key),
            ));
    if (saved == true && mounted) _refresh();
  }
}

JobItem _jobFrom(Map<String, dynamic> row) => JobItem(
      id: row['jobId'] as String,
      jobNumber: (row['jobNumber'] as num).toInt(),
      shopId: row['shopId'] as String,
      stage: row['stage'] as String,
      complaintSummary: row['complaintSummary'] as String? ?? '',
      promisedAt: 'To be confirmed',
      isOverdue: false,
      estimatedTotalPaise: 0,
      businessDate: row['businessDate'] as String? ?? '',
      registrationDisplay: row['registrationDisplay'] as String? ?? 'Vehicle',
      makeModel: row['makeModel'] as String? ?? '',
      customerName: row['customerName'] as String? ?? 'Customer',
    );

class _DeferredCard extends StatelessWidget {
  const _DeferredCard({required this.row, required this.onOpen, this.onLink, this.onChangeLink});
  final Map<String, dynamic> row;
  final VoidCallback onOpen;
  final VoidCallback? onLink;
  final VoidCallback? onChangeLink;
  @override
  Widget build(BuildContext context) {
    final line = Map<String, dynamic>.from(row['line'] as Map? ?? const {});
    final title = (line['description'] ?? line['name'] ?? line['label'] ?? '').toString().trim();
    final quantity = line['quantity'];
    final suffix = quantity == null ? '' : ' · Qty $quantity';

    return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title.isEmpty ? 'Repair item' : title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Text("${row['registrationDisplay']} · ${row['makeModel']}"),
              Text("${row['customerName']} · ${garageDate(row['businessDate'] as String? ?? '')}"),
              Text('Estimate #${row['estimateRevision']}$suffix',
                  style: const TextStyle(color: ClassicColors.muted)),
              if (row['linkedJobId'] != null)
                Text(
                    "Later job #${row['linkedJobNumber']} · ${stageDisplay(row['linkedJobStage'] as String? ?? '', AppLocalizations.of(context)).label}",
                    style: const TextStyle(color: ClassicColors.green)),
              Wrap(spacing: 8, children: [
                OutlinedButton(onPressed: onOpen, child: Text("Open job #${row['jobNumber']}")),
                if (onLink != null)
                  TextButton(onPressed: onLink, child: const Text('Link next visit')),
                if (onChangeLink != null)
                  TextButton(onPressed: onChangeLink, child: const Text('Change linked visit')),
              ])
            ])));
  }
}

class _DeferredLinkDialog extends StatefulWidget {
  const _DeferredLinkDialog({required this.row, required this.candidates, required this.onSave});
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> candidates;
  final Future<void> Function(String jobId, String key) onSave;
  @override
  State<_DeferredLinkDialog> createState() => _DeferredLinkDialogState();
}

class _DeferredLinkDialogState extends State<_DeferredLinkDialog> {
  String? _jobId, _key, _message;
  bool _saving = false, _uncertain = false;
  Future<void> _save() async {
    final selected = _jobId;
    if (selected == null) return;
    if (!_uncertain) {
      final job = widget.candidates.firstWhere((candidate) => candidate['id'] == selected);
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('Link this visit?'),
                content: Text(
                    'Keep job #${job['jobNumber']} with this repair for reference. This does not mark the repair as done.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false), child: const Text('Go back')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Confirm link'))
                ],
              ));
      if (confirmed != true || !mounted) return;
    }
    _key ??= newOperationKey();
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.onSave(selected, _key!);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain =
            e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500);
        _message = e.statusCode == 501
            ? 'Linking this repair to another visit is unavailable here.'
            : (_uncertain ? 'Could not confirm the link. Try the same visit again.' : e.message);
        if (!_uncertain) _key = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _message = 'Could not confirm the link. Try the same visit again.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        title: const Text('Link to a later visit'),
        content: SizedBox(
            width: 440,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Choose the job card from the next time this vehicle came in.'),
                  if (widget.candidates.isEmpty)
                    const Text(
                        'No later job visits are available for this vehicle in this branch.'),
                  if (widget.candidates.isNotEmpty)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      itemHeight: null,
                      initialValue: _jobId,
                      decoration: const InputDecoration(labelText: 'Next visit'),
                      items: widget.candidates
                          .map((job) => DropdownMenuItem(
                              value: job['id'] as String,
                              child: Text(
                                  'Job #${job['jobNumber']} · ${stageDisplay(job['stage'] as String? ?? '', AppLocalizations.of(context)).label} · ${job['createdAt']}')))
                          .toList(),
                      onChanged:
                          _uncertain || _saving ? null : (value) => setState(() => _jobId = value),
                    ),
                  if (_message != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_message!, style: const TextStyle(color: ClassicColors.muted))),
                ])),
        actions: [
          if (!_uncertain)
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Back')),
          FilledButton(
              onPressed: _saving || _jobId == null ? null : _save,
              child: Text(_uncertain ? 'Retry same link' : 'Link visit'))
        ],
      ));
}

class _DeferredUnlinkDialog extends StatefulWidget {
  const _DeferredUnlinkDialog({required this.onRemove});
  final Future<void> Function(String key) onRemove;
  @override
  State<_DeferredUnlinkDialog> createState() => _DeferredUnlinkDialogState();
}

class _DeferredUnlinkDialogState extends State<_DeferredUnlinkDialog> {
  String? _key, _message;
  bool _saving = false, _uncertain = false;
  Future<void> _remove() async {
    _key ??= newOperationKey();
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.onRemove(_key!);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500;
        _message =
            _uncertain ? 'Could not confirm removal. Try removing this link again.' : e.message;
        if (!_uncertain) _key = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _message = 'Could not confirm removal. Try removing this link again.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_saving && !_uncertain,
      child: AlertDialog(
        title: const Text('Remove active link'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'You can link a different visit after removing this one. The old link stays in history.'),
              if (_message != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_message!, style: const TextStyle(color: ClassicColors.muted))),
            ]),
        actions: [
          if (!_uncertain)
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
          FilledButton(
              onPressed: _saving ? null : _remove,
              child: Text(_saving
                  ? 'Saving…'
                  : _uncertain
                      ? 'Retry same request'
                      : 'Remove link'))
        ],
      ));
}
