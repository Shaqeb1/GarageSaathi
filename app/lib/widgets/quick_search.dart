import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/theme/classic_theme.dart';
import '../core/l10n/app_localizations.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import 'status_badge.dart';

class QuickSearchDialog extends StatefulWidget {
  const QuickSearchDialog({
    super.key,
    required this.shopId,
    required this.client,
    required this.compact,
    required this.onSelectJob,
  });

  final String shopId;
  final ClassicApiClient client;
  final bool compact;
  final ValueChanged<JobItem> onSelectJob;

  @override
  State<QuickSearchDialog> createState() => _QuickSearchDialogState();
}

class _QuickSearchDialogState extends State<QuickSearchDialog> {
  String _query = '';
  late Future<List<JobItem>> _results;
  final _queryController = TextEditingController();
  final _queryFocus = FocusNode();
  Timer? _debounce;
  int _searchRevision = 0;

  @override
  void initState() {
    super.initState();
    _results = _search(_query, _searchRevision);
  }

  @override
  void didUpdateWidget(covariant QuickSearchDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId || oldWidget.client != widget.client) {
      _debounce?.cancel();
      final revision = ++_searchRevision;
      _results = _search(_query, revision);
    }
  }

  Future<List<JobItem>> _search(String query, int revision) async {
    try {
      final results = await widget.client.searchJobs(
        shopId: widget.shopId,
        query: query,
      );
      if (!mounted || revision != _searchRevision) return const [];
      return results;
    } catch (_) {
      if (!mounted || revision != _searchRevision) return const [];
      rethrow;
    }
  }

  void _onQueryChanged(String value) {
    _query = value;
    final revision = ++_searchRevision;
    _debounce?.cancel();
    final pending = Completer<List<JobItem>>();
    setState(() => _results = pending.future);
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _search(value, revision).then(pending.complete, onError: pending.completeError);
    });
  }

  void _retry() {
    _debounce?.cancel();
    final revision = ++_searchRevision;
    setState(() => _results = _search(_query, revision));
  }

  void _submitSearch(String value) {
    _query = value;
    _debounce?.cancel();
    final revision = ++_searchRevision;
    setState(() => _results = _search(value, revision));
    FocusScope.of(context).unfocus();
  }

  void _clearSearch() {
    _queryController.clear();
    _onQueryChanged('');
    FocusScope.of(context).requestFocus(_queryFocus);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchRevision++;
    _queryController.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final l10n = AppLocalizations.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight =
            constraints.maxHeight.isFinite ? constraints.maxHeight : media.size.height * 0.9;
        final targetHeight = widget.compact
            ? (keyboardOpen ? availableHeight : math.min(availableHeight, media.size.height * 0.84))
            : math.min(availableHeight, media.size.height * 0.82);
        final short = targetHeight < 220 * media.textScaler.scale(14) / 14;
        return Align(
          heightFactor: 1,
          widthFactor: 1,
          alignment: widget.compact ? Alignment.bottomCenter : Alignment.center,
          child: SizedBox(
            width: widget.compact ? double.infinity : 560,
            height: targetHeight,
            child: Material(
              color: ClassicColors.surface,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(widget.compact ? 24 : 20),
                bottom: Radius.circular(widget.compact ? 0 : 20),
              ),
              child: SafeArea(
                top: !widget.compact,
                bottom: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!short)
                        Row(
                          children: [
                            if (widget.compact)
                              const Icon(Icons.search, color: ClassicColors.customerAccent),
                            if (widget.compact) const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.text('findVehicle'),
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                              ),
                            ),
                            IconButton(
                              tooltip: l10n.text('closeSearch'),
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      TextField(
                        controller: _queryController,
                        focusNode: _queryFocus,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        onChanged: _onQueryChanged,
                        onSubmitted: _submitSearch,
                        decoration: InputDecoration(
                          labelText: short ? null : l10n.text('searchPlateModelJob'),
                          hintText: l10n.text('searchExample'),
                          prefixIcon: short
                              ? IconButton(
                                  tooltip: l10n.text('closeSearch'),
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: const Icon(Icons.arrow_back),
                                )
                              : const Icon(Icons.search),
                        ).copyWith(
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: l10n.text('clearSearch'),
                                  onPressed: _clearSearch,
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: FutureBuilder<List<JobItem>>(
                          future: _results,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState == ConnectionState.waiting) {
                              return Semantics(
                                label: l10n.text('searchingVehiclesAndJobs'),
                                child: const Center(child: CircularProgressIndicator()),
                              );
                            }
                            if (snapshot.hasError) {
                              return _SearchMessage(
                                icon: Icons.cloud_off_outlined,
                                color: ClassicColors.danger,
                                message: l10n.text('searchError'),
                                action: TextButton.icon(
                                  onPressed: _retry,
                                  icon: const Icon(Icons.refresh),
                                  label: Text(l10n.text('retrySearch')),
                                ),
                              );
                            }
                            final items = snapshot.data ?? const [];
                            if (items.isEmpty) {
                              return _SearchMessage(
                                icon: Icons.search_off,
                                color: ClassicColors.muted,
                                message: _query.trim().isEmpty
                                    ? l10n.text('noJobsThisBranch')
                                    : l10n
                                        .text('noSearchMatches')
                                        .replaceFirst('{query}', _query.trim()),
                                detail: _query.trim().isEmpty ? null : l10n.text('searchShorter'),
                              );
                            }
                            return ListView.separated(
                              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: items.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (_, index) {
                                final job = items[index];
                                final stage = stageDisplay(job.stage, l10n);
                                final stageLabel = stage.label;
                                final promise =
                                    job.isOverdue ? l10n.text('overdue') : job.promisedAt;
                                return Semantics(
                                  button: true,
                                  excludeSemantics: true,
                                  onTap: () => widget.onSelectJob(job),
                                  label:
                                      '${job.registrationDisplay}, ${job.makeModel}, ${job.customerName}, ${l10n.text('jobNumber')} ${job.jobNumber}, $stageLabel, $promise',
                                  child: ListTile(
                                    contentPadding:
                                        const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                                    minLeadingWidth: 36,
                                    onTap: () => widget.onSelectJob(job),
                                    leading: const CircleAvatar(
                                      radius: 20,
                                      backgroundColor: ClassicColors.customerTint,
                                      child: Icon(Icons.directions_car_outlined,
                                          color: ClassicColors.customerAccent, size: 20),
                                    ),
                                    title: Text(
                                      job.registrationDisplay,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                    subtitle: Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${job.makeModel} · ${job.customerName}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            '${l10n.text('jobNumber')}${job.jobNumber} · $promise',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 4),
                                          StatusBadge(label: stageLabel, tone: stage.tone),
                                        ],
                                      ),
                                    ),
                                    trailing: const Icon(Icons.chevron_right, size: 20),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({
    required this.icon,
    required this.color,
    required this.message,
    this.detail,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String message;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 10),
                Text(message, textAlign: TextAlign.center),
                if (detail != null) ...[
                  const SizedBox(height: 6),
                  Text(detail!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: ClassicColors.muted, fontSize: 13)),
                ],
                if (action != null) action!,
              ],
            ),
          ),
        ),
      );
}
