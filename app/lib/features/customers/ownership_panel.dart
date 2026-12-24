import 'package:material_ui/material_ui.dart';

import '../../data/api_client.dart';

class VehicleOwnershipPanel extends StatefulWidget {
  const VehicleOwnershipPanel({
    super.key,
    required this.client,
    required this.vehicleId,
    required this.shopId,
    required this.ownerAdmin,
    this.onSaved,
  });

  final ClassicApiClient client;
  final String vehicleId;
  final String shopId;
  final bool ownerAdmin;
  final VoidCallback? onSaved;

  @override
  State<VehicleOwnershipPanel> createState() => _VehicleOwnershipPanelState();
}

class _VehicleOwnershipPanelState extends State<VehicleOwnershipPanel> {
  late Future<Map<String, dynamic>> _future;
  final _name = TextEditingController();
  final _date = TextEditingController();
  final _reason = TextEditingController();
  final List<Map<String, dynamic>> _history = [];
  int _offset = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _historyError;
  bool _saving = false;
  bool _uncertain = false;
  bool _stale = false;
  String? _error;
  String? _requestKey;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _load() async {
    final data = await widget.client.readStaff(
      'vehicles/${widget.vehicleId}/ownership-history',
      query: {
        'shop_id': widget.shopId,
        'limit': '50',
        'offset': '0',
      },
    );
    final rows = data['history'];
    final loaded = rows is List
        ? rows.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)).toList()
        : <Map<String, dynamic>>[];
    final page = data['page'];
    _history
      ..clear()
      ..addAll(loaded);
    _offset = loaded.length;
    _hasMore = page is Map && page['hasMore'] == true;
    _historyError = null;
    return {...data, 'history': _history};
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() { _loadingMore = true; _historyError = null; });
    try {
      final data = await widget.client.readStaff(
        'vehicles/${widget.vehicleId}/ownership-history',
        query: {
          'shop_id': widget.shopId,
          'limit': '50',
          'offset': '$_offset',
        },
      );
      if (!mounted) return;
      final rows = data['history'];
      final next = rows is List
          ? rows.whereType<Map<dynamic, dynamic>>().map((row) => Map<String, dynamic>.from(row)).toList()
          : <Map<String, dynamic>>[];
      final page = data['page'];
      setState(() {
        _history.addAll(next);
        _offset += next.length;
        _hasMore = page is Map && page['hasMore'] == true;
      });
    } catch (_) {
      if (mounted) setState(() => _historyError = 'Could not load more ownership history. Retry to continue.');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _change(int revision) async {
    final form = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(builder: (context, setDialog) {
        final enabled = !_saving && !_uncertain && !_stale;
        return PopScope(canPop: enabled, child: AlertDialog(
          title: const Text('Record ownership change'),
          content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('This creates a new customer record. Existing jobs and branch contacts stay with their recorded customer.'),
              TextField(controller: _name, enabled: enabled, maxLength: 100, decoration: const InputDecoration(labelText: 'New owner name')),
              TextField(controller: _date, enabled: enabled, keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(labelText: 'Effective date (YYYY-MM-DD)')),
              TextField(controller: _reason, enabled: enabled, maxLength: 300, maxLines: 2,
                decoration: const InputDecoration(labelText: 'Reason')),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            ],
          ))),
          actions: [
            if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: Text(_stale ? 'Refresh profile' : 'Cancel')),
            FilledButton(onPressed: _saving || _stale ? null : () async {
              final date = _date.text.trim();
              if (!_uncertain && (_name.text.trim().isEmpty || _reason.text.trim().isEmpty ||
                  !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date))) {
                setDialog(() => _error = 'Enter the new owner, a valid date and a reason.');
                return;
              }
              setDialog(() { _saving = true; _error = null; });
              try {
                _requestKey ??= 'ownership-${DateTime.now().microsecondsSinceEpoch}';
                await widget.client.writeStaff('vehicles/${widget.vehicleId}/ownership',
                  idempotencyKey: _requestKey!, body: {
                    'shopId': widget.shopId,
                    'expectedRevision': revision,
                    'newOwnerName': _name.text.trim(),
                    'effectiveDate': date,
                    'reason': _reason.text.trim(),
                  });
                if (context.mounted) Navigator.pop(context, true);
              } on ApiException catch (error) {
                final uncertain = error.statusCode == 0 || error.isNetworkError || error.statusCode >= 500;
                setDialog(() {
                  _saving = false;
                  _uncertain = uncertain;
                  _stale = error.statusCode == 409;
                  _error = uncertain
                      ? 'The save outcome is unclear. Retry the same ownership change.'
                      : _stale
                          ? 'Ownership changed since this profile loaded. Refresh the profile before recording another change.'
                          : error.message;
                  if (!uncertain) _requestKey = null;
                });
              } catch (_) {
                setDialog(() {
                  _saving = false;
                  _uncertain = true;
                  _error = 'The save outcome is unclear. Retry the same ownership change.';
                });
              }
            }, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same change' : 'Record change')),
          ],
        ));
      }),
    );
    if (form == true && mounted) {
      _name.clear();
      _date.clear();
      _reason.clear();
      _requestKey = null;
      _uncertain = false;
      _stale = false;
      setState(() => _future = _load());
      widget.onSaved?.call();
    } else if (mounted) {
      _name.clear();
      _date.clear();
      _reason.clear();
      _requestKey = null;
      _uncertain = false;
      if (_stale) setState(() => _future = _load());
      _stale = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Ownership history unavailable.'),
          TextButton(onPressed: () => setState(() => _future = _load()), child: const Text('Retry')),
        ]);
        }
        if (!snapshot.hasData) {
          return const Padding(
          padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()),
        );
        }
        final data = snapshot.data!;
        final history = (data['history'] as List?)?.whereType<Map<dynamic, dynamic>>().toList() ?? const [];
        final revision = (data['ownershipRevision'] as num?)?.toInt() ?? 0;
        final canChange = widget.ownerAdmin && widget.shopId != 'all';
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Ownership history', style: TextStyle(fontWeight: FontWeight.w700))),
            if (canChange) TextButton(onPressed: () => _change(revision), child: const Text('Change owner')),
          ]),
          if (widget.ownerAdmin && widget.shopId == 'all')
            const Text('Select a branch to record an ownership change.', style: TextStyle(fontSize: 12)),
          if (widget.shopId == 'all')
            const Text('History includes all branches.', style: TextStyle(fontSize: 12)),
          if (history.isEmpty) const Text('No ownership changes recorded.'),
          for (final event in history)
            ListTile(contentPadding: EdgeInsets.zero, dense: true,
              title: Text('${event['previousOwnerName']} → ${event['nextOwnerName']} · ${event['effectiveDate']}'),
              subtitle: Text('${event['reason']} · recorded by ${event['recordedBy']} on ${event['recordedAt']}')),
          if (_historyError != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_historyError!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_hasMore || _loadingMore)
            Center(child: TextButton.icon(
              onPressed: _loadingMore ? null : _loadMore,
              icon: _loadingMore ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more),
              label: Text(_loadingMore ? 'Loading…' : _historyError == null ? 'Load more changes' : 'Retry'),
            )),
        ]);
      },
    );
  }
}
