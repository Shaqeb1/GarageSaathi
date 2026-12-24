import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../widgets/classic_page_header.dart';

/// Read-only owner review of exact-name and exact-last-four suggestions.
class CustomerDuplicatesScreen extends StatefulWidget {
  const CustomerDuplicatesScreen({super.key, required this.api, required this.shopId});

  final ClassicApiClient api;
  /// Use `all` for the owner's cross-branch view, or a specific branch id.
  final String shopId;

  @override
  State<CustomerDuplicatesScreen> createState() => _CustomerDuplicatesScreenState();
}

class _CustomerDuplicatesScreenState extends State<CustomerDuplicatesScreen> {
  static const _pageSize = 50;
  int _offset = 0;
  late Future<Map<String, dynamic>> _suggestions;

  @override
  void initState() {
    super.initState();
    _suggestions = _load();
  }

  @override
  void didUpdateWidget(covariant CustomerDuplicatesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId || oldWidget.api != widget.api) {
      _offset = 0;
      _suggestions = _load();
    }
  }

  Future<Map<String, dynamic>> _load() => widget.api.readStaff('customer-duplicates', query: {
    'shop_id': widget.shopId,
    'limit': '$_pageSize',
    'offset': '$_offset',
  });

  void _refresh() => setState(() { _suggestions = _load(); });
  void _page(int offset) => setState(() { _offset = offset; _suggestions = _load(); });

  Future<void> _openSourceProfile(String customerId) => showDialog<void>(
    context: context,
    builder: (_) => _SourceCustomerProfileDialog(
      api: widget.api,
      customerId: customerId,
      shopId: widget.shopId,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
        child: ClassicPageHeader(
          eyebrow: 'OWNER REVIEW',
          title: 'Check duplicate names',
          area: ClassicArea.customers,
          bottomSpacing: 0,
          action: IconButton(
            tooltip: 'Refresh suggestions',
            onPressed: _refresh,
            color: ClassicColors.customerAccent,
            icon: const Icon(Icons.refresh),
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: ClassicSectionCard(
          area: ClassicArea.customers,
          tinted: true,
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            leading: Icon(Icons.info_outline, color: ClassicColors.customerAccent),
            title: Text('Review-only suggestions', style: TextStyle(color: ClassicColors.customerAccent, fontWeight: FontWeight.w700)),
            childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('Suggestions use exact normalized names and/or matching last four phone digits. These partial clues do not confirm identity. No customer records are merged here.'),
            ],
          ),
        ),
      ),
      Expanded(child: FutureBuilder<Map<String, dynamic>>(
        key: ValueKey('${widget.shopId}-$_offset'),
        future: _suggestions,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(child: Semantics(
              liveRegion: true,
              label: 'Loading duplicate suggestions',
              child: const CircularProgressIndicator(),
            ));
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final ownerOnly = error is ApiException && error.statusCode == 403;
            return _StateMessage(
              icon: ownerOnly ? Icons.lock_outline : Icons.cloud_off_outlined,
              title: ownerOnly ? 'Owner access required' : 'Could not load suggestions',
              message: ownerOnly ? 'Only an owner can review cross-customer suggestions.' : 'Check the connection and branch selection, then retry.',
              action: ownerOnly ? null : OutlinedButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('Retry')),
            );
          }
          final rows = (snapshot.data!['suggestions'] as List? ?? const [])
              .whereType<Map<dynamic, dynamic>>().map((item) => Map<String, dynamic>.from(item)).toList();
          final pagination = snapshot.data!['pagination'] is Map
              ? Map<String, dynamic>.from(snapshot.data!['pagination'] as Map) : <String, dynamic>{};
          final hasMore = pagination['hasMore'] == true;
          if (rows.isEmpty && _offset == 0) {
            return const _StateMessage(icon: Icons.verified_user_outlined,
              title: 'No suggestions on this page', message: 'No matching names or last four phone digits at this shop.');
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            for (final row in rows)
              _SuggestionCard(
                row: row,
                onOpenProfile: _openSourceProfile,
              ),
            Semantics(liveRegion: true, child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(rows.isEmpty
                ? 'No suggestions on this page.'
                : 'Showing ${_offset + 1}–${_offset + rows.length}. Results are capped at offset 500.',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
            )),
            Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
              if (_offset > 0) OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: ClassicAreaStyle.forArea(ClassicArea.customers).accent),
                onPressed: () => _page((_offset - _pageSize).clamp(0, 500)),
                icon: const Icon(Icons.chevron_left), label: const Text('Previous page'),
              ),
              if (hasMore && _offset < 500) OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: ClassicAreaStyle.forArea(ClassicArea.customers).accent),
                onPressed: () => _page(_offset + _pageSize),
                icon: const Icon(Icons.chevron_right), label: const Text('Next page'),
              ),
            ]),
            if (!hasMore || _offset >= 500)
              const Center(child: Text('End of the available suggestion window.', style: TextStyle(color: Colors.black54))),
          ]);
        },
      )),
    ]);
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.row, required this.onOpenProfile});
  final Map<String, dynamic> row;
  final ValueChanged<String> onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final reason = switch (row['matchReason']) {
      'EXACT_NAME_AND_LAST4' => 'Exact normalized name and same last four digits',
      'EXACT_NAME' => 'Exact normalized name',
      'SAME_LAST4' => 'Same last four phone digits',
      _ => 'Potential match',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(Icons.compare_arrows_outlined, color: ClassicAreaStyle.forArea(ClassicArea.customers).accent), const SizedBox(width: 8), Expanded(child: Text(reason, style: TextStyle(fontWeight: FontWeight.w700, color: ClassicAreaStyle.forArea(ClassicArea.customers).accent)))]),
          const Divider(height: 20),
          _customer('Customer A', row['leftId'], row['leftName'], row['leftPhoneLast4']),
          const SizedBox(height: 10),
          _customer('Customer B', row['rightId'], row['rightName'], row['rightPhoneLast4']),
          const SizedBox(height: 8),
          const Text('Suggestion only. Confirm identity using your approved process before making any change.',
            style: TextStyle(color: Colors.black54, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _customer(String label, Object? id, Object? name, Object? last4) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12)),
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: Text(
          name is String ? name : 'Name unavailable',
          style: const TextStyle(fontWeight: FontWeight.w600),
        )),
        if (id is String && id.isNotEmpty)
          TextButton.icon(
            onPressed: () => onOpenProfile(id),
            icon: const Icon(Icons.person_search_outlined, size: 18),
            label: const Text('Open profile'),
          ),
      ]),
      if (last4 is String && last4.isNotEmpty)
        Text('Phone ending $last4', style: const TextStyle(color: Colors.black54, fontSize: 12)),
    ],
  );
}

class _SourceCustomerProfileDialog extends StatefulWidget {
  const _SourceCustomerProfileDialog({
    required this.api,
    required this.customerId,
    required this.shopId,
  });

  final ClassicApiClient api;
  final String customerId;
  final String shopId;

  @override
  State<_SourceCustomerProfileDialog> createState() =>
      _SourceCustomerProfileDialogState();
}

class _SourceCustomerProfileDialogState
    extends State<_SourceCustomerProfileDialog> {
  late final Future<Map<String, dynamic>> _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.api.readStaff(
      'customers/${widget.customerId}',
      query: {'shopId': widget.shopId},
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Source customer profile'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: FutureBuilder<Map<String, dynamic>>(
        future: _profile,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Text('This customer profile is unavailable in the selected branch view.');
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final value = snapshot.data!['customer'];
          if (value is! Map) return const Text('No customer profile details were returned.');
          final customer = Map<String, dynamic>.from(value);
          final vehicles = (customer['vehicles'] as List? ?? const [])
              .whereType<Map<dynamic, dynamic>>()
              .map((vehicle) => Map<String, dynamic>.from(vehicle));
          final phoneLast4 = customer['phoneLast4'];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                customer['name'] is String ? customer['name'] as String : 'Customer',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              Text(
                phoneLast4 is String && phoneLast4.isNotEmpty
                    ? 'Phone ending $phoneLast4'
                    : 'Contact details unavailable',
                style: const TextStyle(color: ClassicColors.muted),
              ),
              const Divider(height: 24),
              Text('Vehicles · ${vehicles.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (vehicles.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No vehicles are visible in this branch view.'),
                ),
              for (final vehicle in vehicles)
                Card(
                  color: ClassicColors.customerTint,
                  child: ListTile(
                    leading: const Icon(Icons.directions_car_outlined, color: ClassicColors.customerAccent),
                    title: Text(vehicle['registrationDisplay'] as String? ?? 'Registration unavailable'),
                    subtitle: Text(
                      '${vehicle['makeModel'] ?? 'Model not recorded'} · ${vehicle['totalVisits'] ?? 0} service visits'
                      '${vehicle['lastVisitDate'] == null ? '' : ' · Last ${vehicle['lastVisitDate']}'}',
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                'Only service history permitted for this branch selection is shown.',
                style: TextStyle(color: ClassicColors.muted, fontSize: 12),
              ),
            ],
          );
        },
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Semantics(liveRegion: true, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 34, color: Colors.black45),
      const SizedBox(height: 8), Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
      if (action != null) action!,
    ])),
  )));
}
