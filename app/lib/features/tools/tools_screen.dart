import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/classic_page_header.dart';
import 'tool_maintenance_dialog.dart';

class ToolsScreen extends ConsumerStatefulWidget {
  const ToolsScreen({super.key});
  @override
  ConsumerState<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends ConsumerState<ToolsScreen> {
  int _revision = 0;
  (ClassicApiClient, String, int)? _loadKey;
  Future<List<Map<String, dynamic>>>? _rows;
  void _refresh() => setState(() => _revision++);
  void _showWriteConfirmation(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _refreshAfterWrite(String message) {
    if (!mounted) return;
    _refresh();
    _showWriteConfirmation(message);
  }

  Future<List<Map<String, dynamic>>> _load(ClassicApiClient api, String shop) async {
    final data = await api.readStaff('tools', query: {if (shop != 'all') 'shop_id': shop});
    return (data['tools'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().map((r) => Map<String, dynamic>.from(r)).toList();
  }
  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final api = ref.watch(apiClientProvider);
    final loadKey = (api, shop, _revision);
    if (loadKey != _loadKey) {
      _loadKey = loadKey;
      _rows = _load(api, shop);
    }
    final bootstrap = ref.watch(bootstrapProvider).value;
    final owner = bootstrap?.actor.isOwner ?? false;
    final branches = bootstrap?.branches ?? const [];
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.stock);
    return ListView(padding: ClassicSpacing.page(context), children: [
      ClassicPageHeader(
        eyebrow: 'WORKSHOP OPERATIONS',
        title: 'Tools register',
        subtitle: 'See who took each tool and when it came back.',
        area: ClassicArea.stock,
        bottomSpacing: 14,
        action: IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ),
      Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: shop == 'all' ? null : () async {
        final saved = await showDialog<bool>(context: context, barrierDismissible: false,
          builder: (_) => _ToolDialog(api: api, shop: shop, mode: 'CREATE'));
        if (saved == true && mounted) _refreshAfterWrite('Tool added to the register.');
      }, style: FilledButton.styleFrom(backgroundColor: areaStyle.accent, foregroundColor: Colors.white), icon: const Icon(Icons.add), label: const Text('Add tool'))),
      if (shop == 'all') const Padding(padding: EdgeInsets.only(top: 6), child: Text('Select one branch to add or update tools.', style: TextStyle(color: ClassicColors.muted))),
      const SizedBox(height: 12),
      FutureBuilder<List<Map<String, dynamic>>>(key: ValueKey(loadKey), future: _rows, builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ClassicStateCard.loadFailure(
            error: snapshot.error!,
            title: 'Could not load the tools register',
            area: ClassicArea.stock,
            onRetry: _refresh,
          );
        }
        if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()));
        final tools = snapshot.data!;
        if (tools.isEmpty) return const ClassicStateCard(area: ClassicArea.stock, icon: Icons.handyman_outlined, title: 'No tools registered', message: 'Add equipment to begin tracking custody.');
        return Column(children: tools.map((tool) => _ToolCard(
          tool: tool,
          api: api,
          writable: shop != 'all',
          owner: owner,
          branches: branches,
          onChanged: _refreshAfterWrite,
        )).toList());
      }),
      ClassicSectionCard(
        area: ClassicArea.stock,
        tinted: true,
        margin: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, color: areaStyle.accent),
          const SizedBox(width: 10),
          const Expanded(child: Text('Custodians are recorded as typed names; these entries do not create or authenticate user accounts.', style: TextStyle(color: ClassicColors.muted, fontSize: 12))),
        ]),
      ),
    ]);
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.tool, required this.api, required this.writable, required this.owner, required this.branches, required this.onChanged});
  final Map<String, dynamic> tool; final ClassicApiClient api; final bool writable, owner; final List<BranchSummary> branches; final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final issued = tool['status'] == 'ISSUED';
    final onHold = tool['availabilityHold'] == 1;
    final id = tool['id'] as String;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.stock);
    return Card(margin: const EdgeInsets.only(bottom: 10), child: ExpansionTile(
      leading: Icon(issued ? Icons.assignment_ind_outlined : Icons.handyman_outlined, color: issued ? ClassicColors.blue : areaStyle.accent),
      title: Text('${tool['name'] ?? 'Tool'}', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${tool['category'] ?? ''}${tool['serialNumber'] == null || tool['serialNumber'] == '' ? '' : ' · S/N ${tool['serialNumber']}'}\n${issued ? 'Issued to ${tool['custodianName'] ?? 'name not recorded'}' : onHold ? 'Unavailable' : 'Available'}${onHold ? ' · Availability hold' : ''}${tool['note'] == null || tool['note'] == '' ? '' : ' · ${tool['note']}'}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, children: [
          if (writable && (issued || !onHold)) FilledButton.tonalIcon(style: FilledButton.styleFrom(backgroundColor: areaStyle.tint, foregroundColor: areaStyle.accent), onPressed: () async {
            final saved = await showDialog<bool>(context: context, barrierDismissible: false,
              builder: (_) => _ToolDialog(api: api, shop: tool['shopId'] as String, mode: issued ? 'RETURN' : 'ISSUE', tool: tool));
            if (saved == true) onChanged(issued ? 'Tool return recorded.' : 'Tool issued.');
          }, icon: Icon(issued ? Icons.assignment_return_outlined : Icons.output_outlined), label: Text(issued ? 'Record return' : 'Issue tool')),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent), onPressed: () => showDialog<void>(context: context, builder: (_) => _ToolHistoryDialog(api: api, id: id)),
            icon: const Icon(Icons.history), label: const Text('History')),
          if (writable) OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)),
            onPressed: () async {
              final saved = await showDialog<bool>(context: context, barrierDismissible: false,
                builder: (_) => ToolMaintenanceDialog(api: api, tool: tool));
              if (saved == true) onChanged('Tool condition record saved.');
            },
            icon: const Icon(Icons.build_outlined), label: const Text('Maintenance / loss'),
          ),
          if (writable) OutlinedButton.icon(onPressed: () async {
            final saved = await showDialog<bool>(context: context, barrierDismissible: false,
              builder: (_) => _ToolAvailabilityDialog(api: api, tool: tool, release: onHold));
            if (saved == true) onChanged(onHold ? 'Tool availability hold released.' : 'Tool placed on availability hold.');
          }, style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)), icon: Icon(onHold ? Icons.check_circle_outline : Icons.block),
            label: Text(onHold ? 'Release hold' : 'Place availability hold')),
          if (owner && !issued && !onHold) OutlinedButton.icon(onPressed: () async {
            final saved = await showDialog<bool>(context: context, barrierDismissible: false,
              builder: (_) => _ToolTransferDialog(api: api, tool: tool, branches: branches));
            if (saved == true) onChanged('Tool transfer recorded.');
          }, style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)), icon: const Icon(Icons.swap_horiz), label: const Text('Transfer branch')),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: areaStyle.accent, side: BorderSide(color: areaStyle.accent)),
            onPressed: () => showDialog<void>(context: context, builder: (_) => _ToolConditionHistoryDialog(api: api, id: id)),
            icon: const Icon(Icons.receipt_long_outlined), label: const Text('Condition history'),
          ),
        ])),
      ],
    ));
  }
}

class _ToolAvailabilityDialog extends StatefulWidget {
  const _ToolAvailabilityDialog({required this.api, required this.tool, required this.release});
  final ClassicApiClient api;
  final Map<String, dynamic> tool;
  final bool release;
  @override
  State<_ToolAvailabilityDialog> createState() => _ToolAvailabilityDialogState();
}

class _ToolAvailabilityDialogState extends State<_ToolAvailabilityDialog> {
  final _reason = TextEditingController();
  bool _busy = false, _uncertain = false;
  String? _error, _key;
  Map<String, Object?>? _body;
  @override
  void dispose() { _reason.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_body == null) {
      if (_reason.text.trim().isEmpty) {
        setState(() => _error = 'Enter a reason for this change.');
        return;
      }
      _body = {'expectedRevision': widget.tool['revision'] as int, 'reason': _reason.text.trim()};
      _key = newOperationKey();
    }
    setState(() { _busy = true; _error = null; });
    try {
      final action = widget.release ? 'release' : 'hold';
      await widget.api.writeStaff('tools/${widget.tool['id']}/$action', idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _errorText(error);
        _uncertain = _isUncertain(error);
        if (!_uncertain) { _key = null; _body = null; }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _busy || _uncertain;
    return PopScope(canPop: !locked, child: AlertDialog(
      title: Text(widget.release ? 'Release availability hold' : 'Place availability hold'),
      content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.release
            ? 'Confirm the tool may be issued or transferred once it is returned.'
            : 'This prevents new issues and transfers. Existing custody is unchanged and the tool can still be returned.'),
        TextField(controller: _reason, enabled: !locked, maxLength: 500, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Reason')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_uncertain) const Text('The save result is unknown. Retry the same request to confirm safely.'),
      ]))),
      actions: [
        TextButton(onPressed: locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same request' : widget.release ? 'Release hold' : 'Place hold')),
      ],
    ));
  }
}

class _ToolDialog extends StatefulWidget {
  const _ToolDialog({required this.api, required this.shop, required this.mode, this.tool});
  final ClassicApiClient api; final String shop, mode; final Map<String, dynamic>? tool;
  @override
  State<_ToolDialog> createState() => _ToolDialogState();
}
class _ToolDialogState extends State<_ToolDialog> {
  final _name = TextEditingController(), _category = TextEditingController(), _serial = TextEditingController(), _note = TextEditingController(), _person = TextEditingController();
  bool _busy = false, _uncertain = false;
  String? _error, _key;
  Map<String, Object?>? _body;
  bool get _locked => _busy || _uncertain;
  bool get _creating => widget.mode == 'CREATE';
  @override
  void dispose() { _name.dispose(); _category.dispose(); _serial.dispose(); _note.dispose(); _person.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_body == null) {
      if (_creating && _name.text.trim().isEmpty) { setState(() => _error = 'Enter a tool name.'); return; }
      if (!_creating && _person.text.trim().isEmpty) { setState(() => _error = 'Enter the person’s name.'); return; }
      _body = _creating ? {
        'shopId': widget.shop, 'name': _name.text.trim(), 'category': _category.text.trim(),
        'serialNumber': _serial.text.trim(), 'note': _note.text.trim(),
      } : {
        'expectedRevision': widget.tool!['revision'] as int,
        'personName': _person.text.trim(), 'note': _note.text.trim(),
      };
      _key = newOperationKey();
    }
    setState(() { _busy = true; _error = null; });
    final path = _creating ? 'tools' : 'tools/${widget.tool!['id']}/${widget.mode.toLowerCase()}';
    try {
      await widget.api.writeStaff(path, idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false; _error = _errorText(error); _uncertain = _isUncertain(error);
        if (!_uncertain) { _key = null; _body = null; }
      });
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_locked, child: AlertDialog(
    title: Text(_creating ? 'Add tool' : widget.mode == 'ISSUE' ? 'Issue tool' : 'Record return'),
    content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (_creating) ...[
        TextField(controller: _name, enabled: !_locked, decoration: const InputDecoration(labelText: 'Tool name')),
        TextField(controller: _category, enabled: !_locked, decoration: const InputDecoration(labelText: 'Category (optional)')),
        TextField(controller: _serial, enabled: !_locked, decoration: const InputDecoration(labelText: 'Serial number / identifier (optional)')),
      ] else TextField(controller: _person, enabled: !_locked, decoration: InputDecoration(labelText: widget.mode == 'ISSUE' ? 'Issue to (person’s name)' : 'Returned by (person’s name)')),
      TextField(controller: _note, enabled: !_locked, maxLines: 2, decoration: InputDecoration(labelText: _creating ? 'Details (optional)' : 'Note (optional)')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (_uncertain) const Text('The save result is unknown. Retry the exact same request to confirm safely.', style: TextStyle(color: ClassicColors.muted)),
    ]))),
    actions: [TextButton(onPressed: _locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same request' : 'Save'))],
  ));
}

class _ToolHistoryDialog extends StatelessWidget {
  const _ToolHistoryDialog({required this.api, required this.id});
  final ClassicApiClient api; final String id;
  @override
  Widget build(BuildContext context) => AlertDialog(title: const Text('Custody history'), content: SizedBox(width: 460, child: FutureBuilder<Map<String, dynamic>>(
    future: api.readStaff('tools/$id/history'), builder: (context, snapshot) {
      if (snapshot.hasError) return const ClassicStateCard(area: ClassicArea.stock, icon: Icons.cloud_off_outlined, isError: true, title: 'History unavailable', message: 'Check the connection and try again.');
      if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      final timeline = (snapshot.data!['timeline'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().toList();
      if (timeline.isEmpty) return const Text('No custody, transfer, availability or condition activity recorded yet.');
      return ListView(shrinkWrap: true, children: [
        ...timeline.map((event) {
          final type = event['eventType'];
          final action = event['action'];
          final title = switch (type) {
            'CUSTODY' => action == 'ISSUE' ? 'Issued to ${event['personName'] ?? 'Unknown'}' : 'Returned by ${event['personName'] ?? 'Unknown'}',
            'TRANSFER' => 'Transferred ${event['fromShopId']} → ${event['toShopId']} · ${event['personName']}',
            'AVAILABILITY' => action == 'HOLD' ? 'Availability hold placed' : 'Availability hold released',
            'CONDITION' => action == 'LOSS' ? 'Loss report' : 'Maintenance report',
            _ => 'Tool activity',
          };
          final note = (event['note'] as String?) ?? '';
          final recordedAt = (event['createdAt'] as String?) ?? '';
          final eventDate = event['eventDate'] as String?;
          final actor = event['actorName'] as String?;
          final shopId = event['shopId'] as String?;
          final detail = [if (eventDate != null) eventDate, if (shopId != null) 'Branch $shopId', if (actor != null) 'Recorded by $actor', recordedAt, if (note.isNotEmpty) note].join('\n');
          return ListTile(
            leading: Icon(type == 'TRANSFER' ? Icons.swap_horiz : type == 'AVAILABILITY' ? Icons.block : type == 'CONDITION' ? Icons.build_outlined : Icons.history),
            title: Text(title), subtitle: Text(detail),
          );
        }),
        if ((snapshot.data!['timelineLimit'] as num?)?.toInt() == timeline.length)
          const Padding(padding: EdgeInsets.all(8), child: Text('Showing the latest 300 events.', style: TextStyle(color: ClassicColors.muted))),
      ]);
    },
  )), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))]);
}

class _ToolTransferDialog extends StatefulWidget {
  const _ToolTransferDialog({required this.api, required this.tool, required this.branches});
  final ClassicApiClient api;
  final Map<String, dynamic> tool;
  final List<BranchSummary> branches;
  @override
  State<_ToolTransferDialog> createState() => _ToolTransferDialogState();
}

class _ToolTransferDialogState extends State<_ToolTransferDialog> {
  final _person = TextEditingController();
  final _note = TextEditingController();
  String? _toShopId;
  String? _error;
  bool _busy = false, _uncertain = false;
  String? _key;
  Map<String, Object?>? _body;
  @override
  void dispose() { _person.dispose(); _note.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_body == null) {
      if (_toShopId == null || _person.text.trim().isEmpty) { setState(() => _error = 'Choose a branch and enter who is transferring the tool.'); return; }
      _body = {'toShopId': _toShopId, 'expectedRevision': widget.tool['revision'] as int,
        'personName': _person.text.trim(), 'note': _note.text.trim()};
      _key = newOperationKey();
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.api.writeStaff('tools/${widget.tool['id']}/transfer', idempotencyKey: _key!, body: _body!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false; _error = _errorText(error); _uncertain = _isUncertain(error);
        if (!_uncertain) { _key = null; _body = null; }
      });
    }
  }
  @override
  Widget build(BuildContext context) {
    final locked = _busy || _uncertain;
    final choices = widget.branches.where((b) => b.id != widget.tool['shopId']).toList();
    return PopScope(canPop: !locked, child: AlertDialog(
      title: const Text('Transfer tool to another branch'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: _toShopId, decoration: const InputDecoration(labelText: 'Destination branch'),
          items: choices.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
          onChanged: locked ? null : (value) => setState(() { _toShopId = value; _key = null; _body = null; })),
        TextField(controller: _person, enabled: !locked, decoration: const InputDecoration(labelText: 'Transferred by')),
        TextField(controller: _note, enabled: !locked, maxLines: 2, decoration: const InputDecoration(labelText: 'Note (optional)')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (_uncertain) const Text('Result unconfirmed. Retry the same request.'),
      ]),
      actions: [TextButton(onPressed: locked ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy || choices.isEmpty ? null : _save, child: Text(_busy ? 'Saving…' : _uncertain ? 'Retry same request' : 'Transfer'))],
    ));
  }
}

class _ToolConditionHistoryDialog extends StatelessWidget {
  const _ToolConditionHistoryDialog({required this.api, required this.id});
  final ClassicApiClient api;
  final String id;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Maintenance and loss history'),
    content: SizedBox(width: 460, child: FutureBuilder<Map<String, dynamic>>(
      future: api.readStaff('tools/$id/condition-events'),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load condition history.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final events = (snapshot.data!['events'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().toList();
        if (events.isEmpty) return const Text('No maintenance or loss reports recorded.');
        return ListView(shrinkWrap: true, children: events.map((event) => ListTile(
          title: Text('${event['eventType']} · ${event['eventDate']}'),
          subtitle: Text('${event['note']}'),
        )).toList());
      },
    )),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
  );
}


bool _isUncertain(Object error) => error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
String _errorText(Object error) => error is ApiException ? error.message : 'Could not save. Check the connection and retry.';
