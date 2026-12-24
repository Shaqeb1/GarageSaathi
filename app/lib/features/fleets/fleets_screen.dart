import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/classic_state_card.dart';

class FleetsScreen extends ConsumerStatefulWidget {
  const FleetsScreen({super.key});
  @override
  ConsumerState<FleetsScreen> createState() => _FleetsScreenState();
}

class _FleetsScreenState extends ConsumerState<FleetsScreen> {
  List<Map<String, dynamic>> _fleets = const [];
  Object? _error;
  String? _loadedShop, _loadingShop;
  bool _loading = false;
  String _search = '';

  int _loadGeneration = 0;

  Future<void> _load(String shopId) async {
    if (!mounted || ref.read(selectedShopProvider) != shopId) return;
    final generation = ++_loadGeneration;
    final client = ref.read(apiClientProvider);
    _loadingShop = shopId;
    setState(() {
      _loading = true;
      _error = null;
      if (_loadedShop != shopId) _fleets = const [];
    });
    bool current() => mounted && generation == _loadGeneration &&
        ref.read(selectedShopProvider) == shopId && ref.read(apiClientProvider) == client;
    try {
      final data = await client.readStaff('fleets', query: {'shop_id': shopId});
      if (!current()) return;
      final rows = (data['fleets'] as List).cast<Map<String, dynamic>>().toList();
      setState(() {
        _fleets = rows;
        _loadedShop = shopId;
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        _error = error;
        if (error is ApiException && (error.isPermissionError || error.isUnsupported)) {
          _fleets = const [];
        }
        _loadedShop = shopId;
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loadingShop = null;
          _loading = false;
        });
      }
    }
  }

  Future<void> _create(String shopId) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _FleetDialog(onSave: (draft, key) async {
      await ref.read(apiClientProvider).writeStaff('fleets', body: {
        'shopId': shopId, 'name': draft.name, 'contactName': draft.contactName,
        'phone': draft.phone, 'vehicleRegistrations': draft.vehicleRegistrations,
      }, idempotencyKey: key);
    }));
    if (saved == true && mounted) await _load(shopId);
  }

  Future<void> _linkVehicle(Map<String, dynamic> fleet) async {
    final shopId = fleet['shopId'] as String;
    final client = ref.read(apiClientProvider);
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _FleetLinkDialog(
      fleetName: fleet['name'] as String? ?? 'Fleet',
      onSearch: (query) async {
        final data = await client.readStaff('vehicles', query: {'shopId': shopId, 'q': query, 'limit': '50'});
        return (data['vehicles'] as List<dynamic>).cast<Map<String, dynamic>>();
      },
      onLink: (registration, key) async {
        await client.writeStaff('fleets/${fleet['id']}/vehicles',
          body: {'registration': registration}, idempotencyKey: key);
      },
    ));
    if (saved == true && mounted) await _load(ref.read(selectedShopProvider));
  }

  Future<void> _contacts(Map<String, dynamic> fleet) async {
    await showDialog<void>(context: context, builder: (_) => _FleetContactsDialog(
      client: ref.read(apiClientProvider), fleet: fleet,
    ));
  }

  Future<void> _profile(Map<String, dynamic> fleet) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FleetProfileDialog(client: ref.read(apiClientProvider), fleet: fleet));
    if (saved == true && mounted) await _load(ref.read(selectedShopProvider));
  }

  Future<void> _profileHistory(Map<String, dynamic> fleet) async {
    await showDialog<void>(context: context, builder: (_) => _FleetProfileHistoryDialog(
      client: ref.read(apiClientProvider), fleetId: fleet['id'] as String));
  }
  Future<void> _unlinkVehicle(Map<String, dynamic> fleet, Map<String, dynamic> vehicle) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FleetUnlinkDialog(client: ref.read(apiClientProvider), fleet: fleet, vehicle: vehicle));
    if (saved == true && mounted) await _load(ref.read(selectedShopProvider));
  }
  Future<void> _vehicleHistory(Map<String, dynamic> fleet) async {
    await showDialog<void>(context: context, builder: (_) => _FleetVehicleHistoryDialog(
      client: ref.read(apiClientProvider), fleetId: fleet['id'] as String));
  }
  Future<void> _manualNotes(Map<String, dynamic> fleet) async {
    await showDialog<void>(context: context, builder: (_) => _FleetManualNotesDialog(
      client: ref.read(apiClientProvider), fleet: fleet));
  }

  @override
  Widget build(BuildContext context) {
    final shopId = ref.watch(selectedShopProvider);
    if (_loadedShop != shopId && _loadingShop != shopId) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _loadedShop != shopId && _loadingShop != shopId) _load(shopId); });
    }
    final bootstrap = ref.watch(bootstrapProvider).value;
    final isOwner = bootstrap?.actor.isOwner ?? false;
    final canCreate = shopId != 'all';
    final loadedFleets = _loadedShop == shopId ? _fleets : const <Map<String, dynamic>>[];
    final needle = _search.trim().toLowerCase();
    final visibleFleets = loadedFleets.where((fleet) {
      if (needle.isEmpty) return true;
      final vehicles = (fleet['vehicles'] as List<dynamic>? ?? const []).whereType<Map<dynamic, dynamic>>();
      return '${fleet['name'] ?? ''} ${fleet['contactName'] ?? ''}'.toLowerCase().contains(needle) ||
          vehicles.any((vehicle) => '${vehicle['registration'] ?? ''} ${vehicle['makeModel'] ?? ''}'.toLowerCase().contains(needle));
    }).toList();
    return RefreshIndicator(onRefresh: () => _load(shopId), child: ListView(padding: ClassicSpacing.page(context), children: [
      ClassicPageHeader(
        eyebrow: shopId == 'all' ? 'All branches' : shopId.replaceAll('_', ' ').toUpperCase(),
        title: 'Fleet accounts',
        subtitle: 'Find company contacts and service records for their vehicles.',
        area: ClassicArea.customers,
        action: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: ClassicColors.customerAccent,
            foregroundColor: Colors.white,
          ),
          onPressed: canCreate ? () => _create(shopId) : null,
          icon: const Icon(Icons.add),
          label: const Text('New fleet'),
        ),
        bottomSpacing: 8,
      ),
      TextField(
        onChanged: (value) => setState(() => _search = value),
        decoration: const InputDecoration(labelText: 'Find a fleet or linked vehicle',
          prefixIcon: Icon(Icons.search), hintText: 'Fleet, contact, registration or model'),
      ),
      const SizedBox(height: 12),
      if (!canCreate) const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Select one branch to create a fleet account.', style: TextStyle(color: ClassicColors.muted))),
      if (_loading && loadedFleets.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator())),
      if (_error != null && _loadedShop == shopId) ClassicStateCard.loadFailure(
          error: _error!,
          title: _fleets.isNotEmpty ? 'Showing last-loaded fleet accounts' : 'Could not load fleet accounts',
          area: ClassicArea.customers,
          stale: _fleets.isNotEmpty,
          onRetry: _loading ? null : () => _load(shopId),
        ),
      if (_error == null && !_loading && visibleFleets.isEmpty && _loadedShop == shopId)
        Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(loadedFleets.isEmpty
          ? 'No fleet accounts in this branch yet.' : 'No fleets match this search.'))),
      for (final fleet in visibleFleets) _FleetCard(fleet: fleet, showBranch: shopId == 'all', onLinkVehicle: () => _linkVehicle(fleet), onContacts: () => _contacts(fleet), onProfile: () => _profile(fleet), onHistory: () => _profileHistory(fleet), onUnlinkVehicle: (vehicle) => _unlinkVehicle(fleet, vehicle), onVehicleHistory: () => _vehicleHistory(fleet), onManualNotes: () => _manualNotes(fleet)),
      if (!isOwner && shopId == 'all') const SizedBox.shrink(),
    ]));
  }
}

class _FleetCard extends StatelessWidget {
  const _FleetCard({required this.fleet, required this.showBranch, required this.onLinkVehicle, required this.onContacts, required this.onProfile, required this.onHistory, required this.onUnlinkVehicle, required this.onVehicleHistory, required this.onManualNotes});
  final Map<String, dynamic> fleet;
  final bool showBranch;
  final VoidCallback onLinkVehicle;
  final VoidCallback onContacts;
  final VoidCallback onProfile, onHistory;
  final void Function(Map<String, dynamic>) onUnlinkVehicle;
  final VoidCallback onVehicleHistory, onManualNotes;
  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.customers);
    final vehicles = (fleet['vehicles'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Expanded(child: Text(fleet['name'] as String? ?? 'Fleet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: areaStyle.accent))), if (showBranch) Chip(chipAnimationStyle: ClassicMotion.chipAnimationStyle(context), label: Text((fleet['shopId'] as String? ?? '').replaceAll('_', ' ')))]),
      Text('Contact: ${fleet['contactName'] ?? 'Not recorded'}  ·  ${fleet['phone'] ?? 'Phone not provided'}', style: const TextStyle(color: ClassicColors.muted)),
      const SizedBox(height: 12),
      Text('Linked vehicles · ${vehicles.length}', style: TextStyle(fontWeight: FontWeight.w700, color: areaStyle.accent)),
      if (vehicles.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('No linked vehicles yet.', style: TextStyle(color: ClassicColors.muted))),
      for (final vehicle in vehicles) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.directions_car_outlined),
        title: Text('${vehicle['registration']} · ${vehicle['makeModel']}'),
        subtitle: Text('${vehicle['serviceVisits']} branch service visits · Last service ${vehicle['lastServiceDate'] ?? 'not available'}\n'
          'Linked ${vehicle['linkedAt']?.toString().split('T').first ?? 'date unavailable'} by ${vehicle['linkedByName'] ?? 'unknown'}'),
        trailing: IconButton(tooltip: 'Remove current fleet link', icon: const Icon(Icons.link_off), onPressed: () => onUnlinkVehicle(vehicle))),
      Align(alignment: Alignment.centerRight, child: Wrap(spacing: 4, children: [
        TextButton.icon(onPressed: onContacts, icon: const Icon(Icons.contacts_outlined), label: const Text('Contacts')),
        TextButton.icon(onPressed: onProfile, icon: const Icon(Icons.edit_outlined), label: const Text('Edit profile')),
        TextButton.icon(onPressed: onHistory, icon: const Icon(Icons.history), label: const Text('Profile history')),
        TextButton.icon(onPressed: onVehicleHistory, icon: const Icon(Icons.history), label: const Text('Vehicle link history')),
        TextButton.icon(onPressed: onManualNotes, icon: const Icon(Icons.description_outlined), label: const Text('Terms & responsibility')),
        TextButton.icon(onPressed: onLinkVehicle, icon: const Icon(Icons.add_link), label: const Text('Link existing vehicle')),
      ])),
      const Text('Service visits include all recorded branch visits, including those before the fleet link. A linked vehicle does not establish who owes an invoice.', style: TextStyle(fontSize: 12, color: ClassicColors.muted)),
    ])));
  }
}

class _FleetManualNotesDialog extends StatefulWidget {
  const _FleetManualNotesDialog({required this.client, required this.fleet});
  final ClassicApiClient client;
  final Map<String, dynamic> fleet;
  @override State<_FleetManualNotesDialog> createState() => _FleetManualNotesDialogState();
}

class _FleetManualNotesDialogState extends State<_FleetManualNotesDialog> {
  late Future<Map<String, dynamic>> _notes;
  @override void initState() { super.initState(); _load(); }
  void _load() => _notes = widget.client.readStaff('fleets/${widget.fleet['id']}/manual-notes');
  Future<void> _add() async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FleetManualNoteEntryDialog(client: widget.client, fleetId: widget.fleet['id'] as String));
    if (saved == true && mounted) setState(_load);
  }
  Future<void> _void(Map<String, dynamic> row) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FleetManualNoteVoidDialog(client: widget.client, fleetId: widget.fleet['id'] as String, row: row));
    if (saved == true && mounted) setState(_load);
  }
  String _category(Object? value) => value == 'INVOICE_RESPONSIBILITY' ? 'Invoice responsibility note' : 'Negotiated terms note';
  @override Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.fleet['name']} manual notes'),
    content: SizedBox(width: 500, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Align(alignment: Alignment.centerLeft, child: Text('Manual reference history only. These notes do not assign invoice liability, create statements or ageing, or post accounting.', style: TextStyle(color: ClassicColors.muted))),
      const SizedBox(height: 10),
      Flexible(child: FutureBuilder<Map<String, dynamic>>(future: _notes, builder: (context, snapshot) {
        if (snapshot.hasError) return Column(children: [const Text('Unable to load manual notes.'), TextButton(onPressed: () => setState(_load), child: const Text('Retry'))]);
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final rows = (snapshot.data!['notes'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (rows.isEmpty) return const Padding(padding: EdgeInsets.all(18), child: Text('No manual terms or invoice-responsibility notes recorded.'));
        return ListView(shrinkWrap: true, children: rows.map((row) {
          final voidId = row['voidId'];
          return ListTile(dense: true, title: Text('${voidId == null ? '' : 'VOIDED · '}${_category(row['category'])}'),
            subtitle: Text('${row['createdAt']} · ${row['createdByName'] ?? 'Staff'}\n${row['note']}${voidId == null ? '' : '\nCorrected ${row['voidAt']} by ${row['voidByName'] ?? 'Staff'} · ${row['voidReason']}'}'),
            trailing: voidId == null ? TextButton(onPressed: () => _void(row), child: const Text('Correct')) : null);
        }).toList());
      })),
    ])),
    actions: [TextButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add note')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _FleetManualNoteEntryDialog extends StatefulWidget {
  const _FleetManualNoteEntryDialog({required this.client, required this.fleetId});
  final ClassicApiClient client;
  final String fleetId;
  @override State<_FleetManualNoteEntryDialog> createState() => _FleetManualNoteEntryDialogState();
}
class _FleetManualNoteEntryDialogState extends State<_FleetManualNoteEntryDialog> {
  final _note = TextEditingController();
  String _category = 'COMMERCIAL_TERMS';
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false;
  @override void dispose() { _note.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_body == null) {
      if (_note.text.trim().isEmpty) { setState(() => _error = 'Enter the manual note.'); return; }
      _body = {'category': _category, 'note': _note.text.trim()}; _key = newOperationKey();
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('fleets/${widget.fleetId}/manual-notes', body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || error.statusCode >= 500;
      setState(() { _saving = false; _uncertain = uncertain; _error = uncertain ? 'Save outcome unconfirmed. Retry the same note.' : error.message;
        if (!uncertain) { _body = null; _key = null; } });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: const Text('Add manual fleet note'), scrollable: true,
    content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Record the wording supplied or agreed by staff. This is a reference note, not a billing or liability decision.'),
      DropdownButtonFormField<String>(initialValue: _category, items: const [
        DropdownMenuItem(value: 'COMMERCIAL_TERMS', child: Text('Negotiated terms')),
        DropdownMenuItem(value: 'INVOICE_RESPONSIBILITY', child: Text('Invoice responsibility')),
      ], onChanged: _saving || _uncertain ? null : (value) { if (value != null) setState(() { _category = value; _body = null; _key = null; }); }, decoration: const InputDecoration(labelText: 'Note category')),
      TextField(controller: _note, enabled: !_saving && !_uncertain, minLines: 3, maxLines: 7, maxLength: 1000, decoration: const InputDecoration(labelText: 'Manual note')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same note' : 'Save note'))],
  ));
}

class _FleetManualNoteVoidDialog extends StatefulWidget {
  const _FleetManualNoteVoidDialog({required this.client, required this.fleetId, required this.row});
  final ClassicApiClient client;
  final String fleetId;
  final Map<String, dynamic> row;
  @override State<_FleetManualNoteVoidDialog> createState() => _FleetManualNoteVoidDialogState();
}
class _FleetManualNoteVoidDialogState extends State<_FleetManualNoteVoidDialog> {
  final _reason = TextEditingController();
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _stale = false;
  @override void dispose() { _reason.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_body == null) { if (_reason.text.trim().isEmpty) { setState(() => _error = 'Enter a reason for the correction.'); return; } _body = {'reason': _reason.text.trim()}; _key = newOperationKey(); }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('fleets/${widget.fleetId}/manual-notes/${widget.row['id']}/void', body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || error.statusCode >= 500;
      setState(() { _saving = false; _uncertain = uncertain; _stale = !uncertain && error.statusCode == 409;
        _error = uncertain ? 'Correction outcome unconfirmed. Retry the same correction.' : _stale ? 'This note changed. Reload the history.' : error.message;
        if (!uncertain && !_stale) { _body = null; _key = null; } });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: const Text('Correct manual fleet note'), scrollable: true,
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('The original note remains visible in history and is marked void. No financial record is changed.'),
      TextField(controller: _reason, enabled: !_saving && !_uncertain && !_stale, maxLength: 500, decoration: const InputDecoration(labelText: 'Reason for correction')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, _stale), child: Text(_stale ? 'Reload history' : 'Cancel')),
      FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same correction' : 'Void note'))],
  ));
}

class _FleetUnlinkDialog extends StatefulWidget {
  const _FleetUnlinkDialog({required this.client, required this.fleet, required this.vehicle});
  final ClassicApiClient client;
  final Map<String, dynamic> fleet, vehicle;
  @override State<_FleetUnlinkDialog> createState() => _FleetUnlinkDialogState();
}
class _FleetUnlinkDialogState extends State<_FleetUnlinkDialog> {
  final _reason = TextEditingController();
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _stale = false;
  @override void dispose() { _reason.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_body == null && _reason.text.trim().isEmpty) { setState(() => _error = 'Enter a reason for removing this link.'); return; }
    _body ??= {'reason': _reason.text.trim()};
    _key ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('fleets/${widget.fleet['id']}/vehicles/${widget.vehicle['linkId']}/unlink',
        body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && error.code != 'NOT_IMPLEMENTED');
      setState(() { _saving = false; _uncertain = uncertain; _stale = error is ApiException && error.statusCode == 409;
        _error = uncertain ? 'Result unknown. Retry the same request.' : _stale ? 'This link has changed. Reload the fleet list.'
            : error.message;
        if (!uncertain) { _body = null; _key = null; }
      });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: const Text('Remove fleet vehicle link'), scrollable: true,
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Remove ${widget.vehicle['registration']} from ${widget.fleet['name']}? The prior link is kept in history. Existing visits and invoices are not reassigned.'),
      TextField(controller: _reason, enabled: !_saving && !_uncertain && !_stale, maxLength: 300,
        decoration: const InputDecoration(labelText: 'Reason for removing link')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, _stale), child: Text(_stale ? 'Reload list' : 'Cancel')),
      FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same request' : 'Remove link'))],
  ));
}

class _FleetVehicleHistoryDialog extends StatelessWidget {
  const _FleetVehicleHistoryDialog({required this.client, required this.fleetId});
  final ClassicApiClient client;
  final String fleetId;
  @override Widget build(BuildContext context) => AlertDialog(title: const Text('Removed vehicle links'),
    content: SizedBox(width: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: client.readStaff('fleets/$fleetId/vehicle-history'), builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load link history.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final history = (snapshot.data!['history'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (history.isEmpty) return const Text('No removed links recorded.');
        return ListView(shrinkWrap: true, children: history.map((row) => ListTile(
          title: Text('${row['registration']} · ${row['makeModel']} (at removal)'),
          subtitle: Text('Linked by ${row['linkedByName']} · ${row['linkedAt']}\nRemoved by ${row['unlinkedByName']} · ${row['unlinkedAt']}\nReason: ${row['reason']}'),
        )).toList());
      },
    )), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))]);
}

class _FleetProfileDialog extends StatefulWidget {
  const _FleetProfileDialog({required this.client, required this.fleet});
  final ClassicApiClient client;
  final Map<String, dynamic> fleet;
  @override State<_FleetProfileDialog> createState() => _FleetProfileDialogState();
}

class _FleetProfileDialogState extends State<_FleetProfileDialog> {
  final _name = TextEditingController(), _contact = TextEditingController(), _phone = TextEditingController(), _reason = TextEditingController();
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _stale = false;
  @override void initState() {
    super.initState();
    _name.text = widget.fleet['name'] as String? ?? '';
    _contact.text = widget.fleet['contactName'] as String? ?? '';
    _phone.text = widget.fleet['phone'] as String? ?? '';
  }
  @override void dispose() { _name.dispose(); _contact.dispose(); _phone.dispose(); _reason.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_body == null && (_name.text.trim().length < 2 || _contact.text.trim().length < 2 || _reason.text.trim().isEmpty)) {
      setState(() => _error = 'Enter a fleet name, primary contact and reason.'); return;
    }
    _key ??= newOperationKey();
    _body ??= { 'name': _name.text.trim(), 'contactName': _contact.text.trim(), 'phone': _phone.text.trim(),
      'reason': _reason.text.trim(), 'expectedRevision': (widget.fleet['profileRevision'] as num).toInt() };
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('fleets/${widget.fleet['id']}/profile', body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && error.code != 'NOT_IMPLEMENTED');
      setState(() {
        _saving = false; _uncertain = uncertain; _stale = error is ApiException && error.statusCode == 409;
        _error = uncertain ? 'Result unknown. Retry the same change to confirm it.'
            : _stale ? 'The fleet may have changed or the name is already in use. Reload the list before editing again.'
            : error.message;
        if (!uncertain) { _body = null; _key = null; }
      });
    }
  }
  @override Widget build(BuildContext context) {
    final locked = _saving || _uncertain || _stale;
    return PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
      title: const Text('Edit fleet profile'), scrollable: true,
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('This corrects the account and primary contact. It does not grant work authorization or change invoice responsibility.'),
        TextField(controller: _name, enabled: !locked, maxLength: 100, decoration: const InputDecoration(labelText: 'Fleet name')),
        TextField(controller: _contact, enabled: !locked, maxLength: 100, decoration: const InputDecoration(labelText: 'Primary contact')),
        TextField(controller: _phone, enabled: !locked, maxLength: 20, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
        TextField(controller: _reason, enabled: !locked, maxLength: 300, decoration: const InputDecoration(labelText: 'Reason for change')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ])),
      actions: [
        if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, _stale), child: Text(_stale ? 'Reload list' : 'Cancel')),
        FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same change' : 'Save change')),
      ],
    ));
  }
}

class _FleetProfileHistoryDialog extends StatelessWidget {
  const _FleetProfileHistoryDialog({required this.client, required this.fleetId});
  final ClassicApiClient client;
  final String fleetId;
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Fleet profile history'),
    content: SizedBox(width: 480, child: FutureBuilder<Map<String, dynamic>>(
      future: client.readStaff('fleets/$fleetId/profile-history'), builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load profile history.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final history = (snapshot.data!['history'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (history.isEmpty) return const Text('No profile corrections recorded.');
        return ListView(shrinkWrap: true, children: history.map((event) {
          final before = jsonDecode(event['previousJson'] as String) as Map<String, dynamic>;
          final after = jsonDecode(event['updatedJson'] as String) as Map<String, dynamic>;
          return ListTile(title: Text('${before['name']} → ${after['name']}'),
            subtitle: Text('Primary contact: ${before['contactName']} → ${after['contactName']}\nPhone: ${before['phone']} → ${after['phone']}\nReason: ${event['reason']}\n${event['actorName']} · ${event['createdAt']}'));
        }).toList());
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _FleetContactsDialog extends StatefulWidget {
  const _FleetContactsDialog({required this.client, required this.fleet});
  final ClassicApiClient client;
  final Map<String, dynamic> fleet;
  @override State<_FleetContactsDialog> createState() => _FleetContactsDialogState();
}
class _FleetContactsDialogState extends State<_FleetContactsDialog> {
  late Future<Map<String, dynamic>> _contacts;
  @override void initState() { super.initState(); _load(); }
  void _load() => _contacts = widget.client.readStaff('fleets/${widget.fleet['id']}/contacts');
  Future<void> _add() async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FleetContactEntryDialog(client: widget.client, fleetId: widget.fleet['id'] as String));
    if (saved == true && mounted) setState(_load);
  }
  @override Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.fleet['name']} contacts'),
    content: SizedBox(width: 440, child: FutureBuilder<Map<String, dynamic>>(
      future: _contacts, builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load fleet contacts.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final rows = (snapshot.data!['contacts'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (rows.isEmpty) return const Text('No additional contacts recorded. The primary account contact remains listed on the fleet.');
        return ListView(shrinkWrap: true, children: rows.map((row) => ListTile(
          leading: Icon(row['canAuthorizeWork'] == 1 ? Icons.verified_user_outlined : Icons.person_outline),
          title: Text(row['contactName'] as String),
          subtitle: Text('${row['active'] == 1 ? '' : 'INACTIVE · '}${row['roleTitle'] == '' ? 'Contact' : row['roleTitle']} · ${row['phone'] == '' ? 'No phone' : row['phone']}\n${row['canAuthorizeWork'] == 1 ? 'Can authorize work · ${row['authorizationNote']}' : 'No work authorization recorded'}'),
          isThreeLine: true,
          trailing: PopupMenuButton<String>(onSelected: (action) async {
            if (action == 'edit' && row['active'] == 1) {
              final saved = await showDialog<bool>(context: context, barrierDismissible: false,
                builder: (_) => _FleetContactEntryDialog(client: widget.client, fleetId: widget.fleet['id'] as String, contact: row));
              if (saved == true && mounted) setState(_load);
            } else if (action == 'history') {
              await showDialog<void>(context: context, builder: (_) => _FleetContactHistoryDialog(client: widget.client,
                fleetId: widget.fleet['id'] as String, contactId: row['id'] as String));
            }
          }, itemBuilder: (_) => [
            if (row['active'] == 1) const PopupMenuItem(value: 'edit', child: Text('Edit / revoke / deactivate')),
            const PopupMenuItem(value: 'history', child: Text('View change history')),
          ]),
        )).toList());
      },
    )),
    actions: [TextButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add contact')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _FleetContactEntryDialog extends StatefulWidget {
  const _FleetContactEntryDialog({required this.client, required this.fleetId, this.contact});
  final ClassicApiClient client;
  final String fleetId;
  final Map<String, dynamic>? contact;
  @override State<_FleetContactEntryDialog> createState() => _FleetContactEntryDialogState();
}
class _FleetContactEntryDialogState extends State<_FleetContactEntryDialog> {
  final _name = TextEditingController(), _role = TextEditingController(), _phone = TextEditingController(), _evidence = TextEditingController();
  bool _authorized = false, _busy = false, _uncertain = false;
  bool _active = true;
  String? _key, _error;
  Map<String, Object?>? _body;
  @override void initState() {
    super.initState();
    final contact = widget.contact;
    if (contact != null) {
      _name.text = contact['contactName'] as String? ?? '';
      _role.text = contact['roleTitle'] as String? ?? '';
      _phone.text = contact['phone'] as String? ?? '';
      _evidence.text = contact['authorizationNote'] as String? ?? '';
      _authorized = contact['canAuthorizeWork'] == 1;
      _active = contact['active'] == 1;
    }
  }
  @override void dispose() { _name.dispose(); _role.dispose(); _phone.dispose(); _evidence.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_body == null) {
      if (_name.text.trim().length < 2 || (_authorized && _evidence.text.trim().isEmpty)) {
        setState(() => _error = 'Enter a contact name and record how authorization was confirmed.'); return;
      }
      _body = {'contactName': _name.text.trim(), 'roleTitle': _role.text.trim(), 'phone': _phone.text.trim(),
        'canAuthorizeWork': _authorized, 'authorizationNote': _evidence.text.trim(),
        if (widget.contact != null) 'active': _active,
        if (widget.contact != null) 'expectedRevision': (widget.contact!['revision'] as num).toInt()};
      _key = newOperationKey();
    }
    setState(() { _busy = true; _error = null; });
    try {
      final path = widget.contact == null ? 'fleets/${widget.fleetId}/contacts'
        : 'fleets/${widget.fleetId}/contacts/${widget.contact!['id']}/update';
      await widget.client.writeStaff(path, body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false; _uncertain = error is! ApiException || error.statusCode == 0 || error.statusCode >= 500;
        _error = error is ApiException ? error.message : 'Check the connection and retry.';
        if (!_uncertain) { _key = null; _body = null; }
      });
    }
  }
  @override Widget build(BuildContext context) {
    final locked = _busy || _uncertain;
    return PopScope(canPop: !locked, child: AlertDialog(
      title: Text(widget.contact == null ? 'Add fleet contact' : 'Edit fleet contact'), scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _name, enabled: !locked, decoration: const InputDecoration(labelText: 'Contact name')),
        TextField(controller: _role, enabled: !locked, decoration: const InputDecoration(labelText: 'Role / title (optional)')),
        TextField(controller: _phone, enabled: !locked, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
        CheckboxListTile(value: _authorized, onChanged: locked ? null : (value) => setState(() { _authorized = value ?? false; _key = null; _body = null; }),
          contentPadding: EdgeInsets.zero, title: const Text('Can authorize work'), subtitle: const Text('Record this only after the fleet confirms it.'), controlAffinity: ListTileControlAffinity.leading),
        if (_authorized) TextField(controller: _evidence, enabled: !locked, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'How was authorization confirmed?')),
        if (widget.contact != null) CheckboxListTile(value: _active, onChanged: locked ? null : (value) => setState(() { _active = value ?? true; if (!_active) _authorized = false; _key = null; _body = null; }),
          contentPadding: EdgeInsets.zero, title: const Text('Contact is active'), subtitle: const Text('Deactivate this contact to remove access going forward.'), controlAffinity: ListTileControlAffinity.leading),
        if (_error != null) Text(_uncertain ? 'Save outcome unconfirmed. Retry the same request.' : _error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [TextButton(onPressed: locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same save' : widget.contact == null ? 'Save contact' : 'Save changes'))],
    ));
  }
}

class _FleetContactHistoryDialog extends StatelessWidget {
  const _FleetContactHistoryDialog({required this.client, required this.fleetId, required this.contactId});
  final ClassicApiClient client;
  final String fleetId, contactId;
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Fleet contact history'),
    content: SizedBox(width: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: client.readStaff('fleets/$fleetId/contacts/$contactId/history'),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load contact history.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final events = (snapshot.data!['history'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (events.isEmpty) return const Text('No contact changes recorded.');
        return ListView(shrinkWrap: true, children: events.map((event) {
          final data = jsonDecode(event['snapshotJson'] as String) as Map<String, dynamic>;
          return ListTile(dense: true, title: Text('${event['action']} · ${data['contactName']}'),
            subtitle: Text('${event['createdAt']} · ${event['actorName']}\n${data['active'] == true ? 'Active' : 'Inactive'} · ${data['canAuthorizeWork'] == true ? 'Can authorize work' : 'No authorization'}${data['authorizationNote'] == '' ? '' : ' · ${data['authorizationNote']}'}'));
        }).toList());
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
  );
}

class _FleetDraft {
  const _FleetDraft({required this.name, required this.contactName, required this.phone, required this.vehicleRegistrations});
  final String name, contactName, phone;
  final List<String> vehicleRegistrations;
}

class _FleetDialog extends StatefulWidget {
  const _FleetDialog({required this.onSave});
  final Future<void> Function(_FleetDraft draft, String key) onSave;
  @override State<_FleetDialog> createState() => _FleetDialogState();
}

class _FleetDialogState extends State<_FleetDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _contact = TextEditingController(), _phone = TextEditingController(), _plates = TextEditingController();
  bool _saving = false, _uncertain = false;
  String? _key, _message;
  _FleetDraft? _draft;
  @override void dispose() { _name.dispose(); _contact.dispose(); _phone.dispose(); _plates.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (!_uncertain && !_form.currentState!.validate()) return;
    _draft ??= _FleetDraft(name: _name.text.trim(), contactName: _contact.text.trim(), phone: _phone.text.trim(),
      vehicleRegistrations: _plates.text.split(RegExp(r'[,\n]')).map((s) => s.trim().toUpperCase()).where((s) => s.isNotEmpty).toSet().toList());
    _key ??= newOperationKey();
    setState(() { _saving = true; _message = null; });
    try { await widget.onSave(_draft!, _key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500);
        _message = e.statusCode == 501 ? 'Fleet accounts are unavailable in this workspace.' : (_uncertain ? 'The save outcome is unclear. Retry this same fleet request to confirm it.' : e.message);
        if (!_uncertain) { _draft = null; _key = null; }
      });
    } catch (_) { if (mounted) setState(() { _uncertain = true; _message = 'The save outcome is unclear. Retry this same fleet request to confirm it.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_uncertain && !_saving, child: AlertDialog(
    title: const Text('Create fleet account'),
    content: SizedBox(width: 460, child: Form(key: _form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      _field(_name, 'Fleet name'), _field(_contact, 'Contact name'), _field(_phone, 'Phone (optional)', required: false, keyboard: TextInputType.phone),
      TextFormField(controller: _plates, enabled: !_uncertain && !_saving, maxLines: 3, decoration: const InputDecoration(labelText: 'Existing vehicle registrations (optional)', helperText: 'Comma or line separated. Vehicles must have service history at this branch.'),),
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!, style: const TextStyle(color: ClassicColors.muted))),
    ])))),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')),
      FilledButton(onPressed: _saving ? null : _submit, child: Text(_uncertain ? 'Retry same save' : 'Save fleet'))],
  ));

  Widget _field(TextEditingController controller, String label, {bool required = true, TextInputType keyboard = TextInputType.text}) => Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(controller: controller, enabled: !_uncertain && !_saving, keyboardType: keyboard, decoration: InputDecoration(labelText: label), validator: (value) => required && (value == null || value.trim().length < 2) ? 'Enter at least 2 characters' : null));
}

class _FleetLinkDialog extends StatefulWidget {
  const _FleetLinkDialog({required this.fleetName, required this.onSearch, required this.onLink});
  final String fleetName;
  final Future<List<Map<String, dynamic>>> Function(String query) onSearch;
  final Future<void> Function(String registration, String key) onLink;
  @override State<_FleetLinkDialog> createState() => _FleetLinkDialogState();
}

class _FleetLinkDialogState extends State<_FleetLinkDialog> {
  final _query = TextEditingController();
  List<Map<String, dynamic>> _vehicles = const [];
  Map<String, dynamic>? _selected;
  String? _error, _key;
  bool _searching = false, _saving = false, _uncertain = false;

  @override void dispose() { _query.dispose(); super.dispose(); }
  Future<void> _search() async {
    setState(() { _searching = true; _error = null; _selected = null; _key = null; });
    try { final rows = await widget.onSearch(_query.text.trim()); if (mounted) setState(() => _vehicles = rows); }
    on ApiException catch (e) { if (mounted) setState(() => _error = e.statusCode == 501 ? 'Vehicle search is unavailable in this workspace.' : e.message); }
    catch (_) { if (mounted) setState(() => _error = 'Could not search vehicles. Check the connection and retry.'); }
    finally { if (mounted) setState(() => _searching = false); }
  }

  Future<void> _submit() async {
    final vehicle = _selected;
    if (vehicle == null && !_uncertain) return;
    final registration = (_uncertain ? _selected! : vehicle!)['registration'] as String;
    _key ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try { await widget.onLink(registration, _key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500);
        _error = e.statusCode == 501 ? 'Vehicle linking is unavailable in this workspace.' : (_uncertain ? 'The link outcome is unclear. Retry this same vehicle to confirm it.' : e.message);
        if (!_uncertain) _key = null;
      });
    } catch (_) { if (mounted) setState(() { _uncertain = true; _error = 'The link outcome is unclear. Retry this same vehicle to confirm it.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_uncertain && !_saving, child: AlertDialog(
    title: Text('Link vehicle to ${widget.fleetName}'),
    content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [Expanded(child: TextField(controller: _query, enabled: !_uncertain && !_saving, decoration: const InputDecoration(labelText: 'Search branch vehicles', hintText: 'Registration, model or customer'), onSubmitted: (_) => _search())), IconButton(onPressed: _uncertain || _saving || _searching ? null : _search, icon: const Icon(Icons.search), tooltip: 'Search')]),
      const Padding(padding: EdgeInsets.only(top: 6), child: Align(alignment: Alignment.centerLeft, child: Text('Only vehicles with existing service history in this fleet’s branch can be linked.', style: TextStyle(fontSize: 12, color: ClassicColors.muted)))),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: ClassicColors.muted))),
      if (_searching) const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator()),
      if (!_searching && _vehicles.isNotEmpty) Flexible(child: ListView(shrinkWrap: true, children: [for (final vehicle in _vehicles) ListTile(
        enabled: !_uncertain && !_saving,
        selected: _selected?['id'] == vehicle['id'],
        leading: const Icon(Icons.directions_car_outlined),
        title: Text('${vehicle['registrationDisplay']} · ${vehicle['makeModel']}'),
        subtitle: Text('${vehicle['customerName']} · ${vehicle['totalVisits']} visits'),
        trailing: _selected?['id'] == vehicle['id'] ? const Icon(Icons.check_circle_outline) : null,
        onTap: () => setState(() { _selected = vehicle; _key = null; _error = null; }),
      )])),
      if (!_searching && _vehicles.isEmpty && _error == null) const Padding(padding: EdgeInsets.all(18), child: Text('Search to find eligible vehicles.', style: TextStyle(color: ClassicColors.muted))),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')),
      FilledButton(onPressed: _saving || (_selected == null && !_uncertain) ? null : _submit, child: Text(_uncertain ? 'Retry same link' : 'Link vehicle'))],
  ));
}
