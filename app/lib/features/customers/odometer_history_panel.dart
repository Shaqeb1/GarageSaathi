import 'package:material_ui/material_ui.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';

/// Branch scoped, read only mileage timeline for a vehicle profile.
class OdometerHistoryPanel extends StatefulWidget {
  const OdometerHistoryPanel({
    super.key,
    required this.client,
    required this.vehicleId,
    required this.shopId,
  });

  final ClassicApiClient client;
  final String vehicleId;
  final String shopId;

  @override
  State<OdometerHistoryPanel> createState() => _OdometerHistoryPanelState();
}

class _OdometerHistoryPanelState extends State<OdometerHistoryPanel> {
  int _revision = 0;
  late Future<Map<String, List<Map<String, dynamic>>>> _future;
  int _offset = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _visitMoreError;
  final List<Map<String, dynamic>> _visitRows = [];
  int _correctionOffset = 0;
  bool _correctionsHaveMore = false;
  bool _loadingCorrections = false;
  String? _correctionMoreError;
  final List<Map<String, dynamic>> _correctionRows = [];

  @override
  void initState() { super.initState(); _future = _load(); }

  Future<Map<String, List<Map<String, dynamic>>>> _load() async {
    final data = await widget.client.readStaff(
      'vehicles/${widget.vehicleId}/odometer-history',
      query: {if (widget.shopId != 'all') 'shopId': widget.shopId, 'limit': '100', 'offset': '0'},
    );
    final rows = data['history'];
    final corrections = data['corrections'];
    final loaded = rows is List ? rows.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)).toList() : <Map<String, dynamic>>[];
    _visitRows
      ..clear()
      ..addAll(loaded);
    _offset = loaded.length;
    _hasMore = (data['page'] as Map?)?['hasMore'] == true;
    _visitMoreError = null;
    _correctionRows
      ..clear()
      ..addAll(corrections is List ? corrections.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)) : const <Map<String, dynamic>>[]);
    _correctionOffset = _correctionRows.length;
    _correctionsHaveMore = (data['correctionsPage'] as Map?)?['hasMore'] == true;
    _correctionMoreError = null;
    return {
      'visits': _visitRows,
      'corrections': _correctionRows,
    };
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final data = await widget.client.readStaff('vehicles/${widget.vehicleId}/odometer-history', query: {
        if (widget.shopId != 'all') 'shopId': widget.shopId, 'limit': '100', 'offset': '$_offset',
      });
      final rows = data['history'];
      if (rows is List) _visitRows.addAll(rows.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)));
      final page = data['page'];
      _offset = _visitRows.length;
      _hasMore = page is Map && page['hasMore'] == true;
    } catch (_) {
      _visitMoreError = 'Could not load more visit readings. Your place is saved; retry to continue.';
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _loadMoreCorrections() async {
    if (_loadingCorrections || !_correctionsHaveMore) return;
    setState(() => _loadingCorrections = true);
    try {
      final data = await widget.client.readStaff('vehicles/${widget.vehicleId}/odometer-history', query: {
        if (widget.shopId != 'all') 'shopId': widget.shopId,
        'correctionLimit': '100', 'correctionOffset': '$_correctionOffset',
        'limit': '1', 'offset': '0',
      });
      final rows = data['corrections'];
      if (rows is List) _correctionRows.addAll(rows.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)));
      final page = data['correctionsPage'];
      _correctionOffset = _correctionRows.length;
      _correctionsHaveMore = page is Map && page['hasMore'] == true;
      _correctionMoreError = null;
    } catch (_) {
      _correctionMoreError = 'Could not load more corrections. Your place is saved; retry to continue.';
    } finally {
      if (mounted) setState(() => _loadingCorrections = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        color: ClassicColors.cream,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('Odometer history', style: TextStyle(fontWeight: FontWeight.w700))),
              IconButton(
                tooltip: 'Refresh odometer history',
                onPressed: () => setState(() { _visitRows.clear(); _offset = 0; _hasMore = false; _visitMoreError = null; _correctionRows.clear(); _correctionOffset = 0; _correctionsHaveMore = false; _correctionMoreError = null; _future = _load(); _revision++; }),
                icon: const Icon(Icons.refresh, size: 19),
              ),
            ]),
            FutureBuilder<Map<String, List<Map<String, dynamic>>>>(
              key: ValueKey(_revision),
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Mileage history is unavailable for this branch view.',
                        style: TextStyle(color: ClassicColors.muted, fontSize: 12)),
                  );
                }
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final data = snapshot.data!;
                final rows = data['visits'] ?? const [];
                final corrections = data['corrections'] ?? const [];
                if (rows.isEmpty && corrections.isEmpty && !_hasMore && !_correctionsHaveMore && _visitMoreError == null && _correctionMoreError == null) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No odometer readings recorded on visits yet.',
                        style: TextStyle(color: ClassicColors.muted, fontSize: 12)),
                  );
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 4), child: Text('Visit readings', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                  if(rows.isEmpty) const ListTile(dense:true, contentPadding:EdgeInsets.zero, title:Text('No visit readings recorded.')),
                  for (final row in rows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.speed_outlined),
                      title: Text('${_value(row['odometerKm'])} km'),
                      subtitle: Text([
                        _value(row['recordedAt']).split('T').first,
                        _value(row['shopName']),
                        if (row['jobNumber'] != null) 'Job ${row['jobNumber']}',
                      ].join(' · ')),
                    ),
                  if(corrections.isNotEmpty || _correctionsHaveMore || _correctionMoreError != null) ...[
                    const Divider(),
                    const Text('Profile corrections', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                    for(final row in corrections)
                      ListTile(dense:true, contentPadding:EdgeInsets.zero, leading:const Icon(Icons.edit_note_outlined),
                        title:Text('${_value(row['previousOdometerKm'])} km  →  ${_value(row['correctedOdometerKm'])} km'),
                        subtitle:Text('${_value(row['recordedAt']).split('T').first} · ${_value(row['recordedBy'])} · ${_value(row['reason'])}')),
                    if (_correctionMoreError != null) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_correctionMoreError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))),
                    if (_correctionsHaveMore || _correctionMoreError != null) Align(alignment: Alignment.center, child: TextButton.icon(
                      onPressed: _loadingCorrections ? null : _loadMoreCorrections,
                      icon: _loadingCorrections ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.expand_more),
                      label: Text(_loadingCorrections ? 'Loading…' : _correctionMoreError != null ? 'Retry corrections' : 'Load more corrections'),
                    )),
                  ],
                  if (_visitMoreError != null) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_visitMoreError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))),
                  if (_hasMore || _visitMoreError != null) Align(alignment: Alignment.center, child: TextButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.expand_more),
                    label: Text(_loadingMore ? 'Loading…' : _visitMoreError != null ? 'Retry visit readings' : 'Load more visit readings'),
                  )),
                ]);
              },
            ),
          ]),
        ),
      );

  String _value(Object? value) => value == null || value.toString().isEmpty ? 'Unavailable' : value.toString();
}
