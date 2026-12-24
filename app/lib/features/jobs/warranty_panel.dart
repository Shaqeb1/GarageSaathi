import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/status_badge.dart';

/// Append-only warranty notes and manually linked later visits.
class JobWarrantyPanel extends ConsumerStatefulWidget {
  const JobWarrantyPanel({super.key, required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;
  @override
  ConsumerState<JobWarrantyPanel> createState() => _JobWarrantyPanelState();
}

class _JobWarrantyPanelState extends ConsumerState<JobWarrantyPanel> {
  late Future<Map<String, dynamic>> _records;
  late Future<Map<String, dynamic>> _origins;
  @override
  void initState() { super.initState(); _refresh(); }
  @override
  void didUpdateWidget(covariant JobWarrantyPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.job.id != widget.job.id || oldWidget.client != widget.client) _refresh();
  }
  void _refresh() {
    _records = widget.client.readStaff('jobs/${widget.job.id}/warranties');
    _origins = widget.client.readStaff('jobs/${widget.job.id}/warranty-origins');
  }

  Future<void> _add() async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _WarrantyRecordDialog(job: widget.job, client: widget.client));
    if (saved == true && mounted) setState(_refresh);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    FutureBuilder<Map<String, dynamic>>(
      future: _origins,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Row(children: [
          Expanded(child: Text(snapshot.error is ApiException && (snapshot.error as ApiException).code == 'NOT_IMPLEMENTED'
              ? 'This workspace does not support linked warranty records.'
              : 'Unable to check linked warranty records for this visit.')),
          TextButton(onPressed: () => setState(_refresh), child: const Text('Retry')),
        ]);
        }
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final origins = (snapshot.data!['origins'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (origins.isEmpty) {
          return const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('No original warranty records are manually linked to this visit.'),
        );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Linked original warranty records', style: TextStyle(fontWeight: FontWeight.w700)),
          const Text('Manually linked to this visit. A link does not confirm coverage or determine billing.'),
          for (final origin in origins)
            Card(child: ListTile(
              title: Text('Original job #${origin['originalJobNumber']} · ${origin['originalBusinessDate']}'),
              subtitle: Text([
                'Recorded coverage: ${origin['coverage']}',
                'Warranty note: ${origin['note']}',
                if ((origin['reference'] as String).isNotEmpty) 'Reference: ${origin['reference']}',
                if ((origin['linkNote'] as String).isNotEmpty) 'Link note: ${origin['linkNote']}',
                'Linked by ${origin['linkedByName']} · ${origin['linkedAt']}',
                if (origin['visitOutcome'] != null) 'Latest outcome for this visit: ${origin['visitOutcome']} · ${origin['visitOutcomeNote']}\n${origin['visitOutcomeBy']} · ${origin['visitOutcomeAt']}',
              ].join('\n')),
              trailing: TextButton(onPressed: () => _recordReturnOutcome(origin), child: const Text('Record outcome')),
            )),
          const SizedBox(height: 12),
        ]);
      },
    ),
    Row(children: [
      const Expanded(child: Text('Warranty records', style: TextStyle(fontWeight: FontWeight.w700))),
      TextButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add record')),
    ]),
    FutureBuilder<Map<String, dynamic>>(
      future: _records,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Unable to load warranty records.');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final records = (snapshot.data!['warranties'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (records.isEmpty) return const Text('No warranty records for this job.');
        return Column(children: records.map((record) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(record['coverage'] as String),
          subtitle: Text([
            record['note'] as String,
            if ((record['reference'] as String).isNotEmpty) 'Reference: ${record['reference']}',
            'Original job #${record['originalJobNumber']} · ${record['createdByName']} · ${record['createdAt']}',
            if (record['latestLinkAction'] == 'LINK')
              'Later visit: #${record['linkedVisitJobNumber']} · ${record['linkedVisitDate']} (manually linked)',
            if (record['latestLinkAction'] == 'UNLINK') 'Later visit link removed; history retained.',
          ].join('\n')),
          trailing: PopupMenuButton<String>(
            tooltip: 'Manage later visit link',
            onSelected: (action) => _manageVisitLink(record, unlink: action == 'unlink'),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'link', child: Text(record['latestLinkAction'] == 'LINK' ? 'Change linked visit' : 'Link later visit')),
              if (record['latestLinkAction'] == 'LINK') const PopupMenuItem(value: 'unlink', child: Text('Remove link')),
            ],
          ),
          children: [
            if (ref.watch(bootstrapProvider).value?.actor.isOwner == true)
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Manual cost observations'),
                subtitle: const Text('Owner-only notes; no accounting or coverage decision.'),
                onTap: () => showDialog<void>(context: context, builder: (_) => _WarrantyCostDialog(
                  client: widget.client, job: widget.job, record: record)),
              ),
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: const Text('Record manual outcome'),
              subtitle: const Text('Append an outcome note; this does not determine coverage or billing.'),
              onTap: () => _recordOutcome(record),
            ),
            for (final event in (record['outcomeHistory'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
              ListTile(
                dense: true,
                leading: const Icon(Icons.history),
                title: Text('${event['voidId'] == null ? '' : 'VOIDED · '}${event['outcome']}${event['visitJobNumber'] == null ? '' : ' · Visit #${event['visitJobNumber']}'}'),
                subtitle: Text('${event['note']}\n${event['createdByName']} · ${event['createdAt']}${event['voidId'] == null ? '' : '\nCorrected by ${event['voidByName']} · ${event['voidAt']}\nReason: ${event['voidReason']}'}'),
                trailing: event['voidId'] == null ? TextButton(onPressed: () => _voidOutcome(record,event), child: const Text('Correct')) : null,
              ),
            for (final event in (record['linkHistory'] as List<dynamic>).cast<Map<String, dynamic>>())
              ListTile(
                dense: true,
                title: Text(event['action'] == 'LINK'
                    ? 'Linked to visit #${event['visitJobNumber']} · ${event['visitDate']}'
                    : 'Link removed'),
                subtitle: Text('${event['createdByName']} · ${event['createdAt']}${'${event['note']}'.isNotEmpty ? ' · ${event['note']}' : ''}'),
              ),
          ],
        )).toList());
      },
    ),
  ]);

  Future<void> _manageVisitLink(Map<String, dynamic> record, {required bool unlink}) async {
    if (unlink) {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Remove later visit link?'),
        content: const Text('This records a correction and retains the earlier link in history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove link')),
        ],
      ));
      if (confirmed != true || !mounted) return;
      final saved = await showDialog<bool>(context: context, barrierDismissible: false,
        builder: (_) => _WarrantyVisitLinkDialog(
          record: record, visits: const [], job: widget.job, client: widget.client, unlink: true,
        ));
      if (saved == true && mounted) setState(_refresh);
      return;
    }
    try {
      final data = await widget.client.readStaff('jobs/${widget.job.id}/warranties/visits');
      if (!mounted) return;
      final visits = (data['visits'] as List<dynamic>).cast<Map<String, dynamic>>();
      if (visits.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No later visits for this vehicle at this branch are available.')));
        return;
      }
      final saved = await showDialog<bool>(context: context, barrierDismissible: false,
        builder: (_) => _WarrantyVisitLinkDialog(
          record: record, visits: visits, job: widget.job, client: widget.client,
        ));
      if (saved == true && mounted) setState(_refresh);
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _recordOutcome(Map<String, dynamic> record) async {
    try {
      final data = await widget.client.readStaff('jobs/${widget.job.id}/warranties/visits');
      if (!mounted) return;
      final visits = (data['visits'] as List<dynamic>).cast<Map<String, dynamic>>();
      final saved = await showDialog<bool>(context: context, barrierDismissible: false,
        builder: (_) => _WarrantyOutcomeDialog(record: record, visits: visits, originalJobId: widget.job.id, client: widget.client));
      if (saved == true && mounted) setState(_refresh);
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _recordReturnOutcome(Map<String, dynamic> origin) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _WarrantyOutcomeDialog(
        record: {'id':origin['warrantyRecordId'], 'coverage':origin['coverage']},
        visits: const [], originalJobId:origin['originalJobId'] as String, client:widget.client,
        fixedVisitId:widget.job.id, fixedVisitNumber:widget.job.jobNumber,
        contextLinkEventId:origin['linkEventId'] as String,
      ));
    if (saved == true && mounted) setState(_refresh);
  }

  Future<void> _voidOutcome(Map<String, dynamic> record, Map<String, dynamic> event) async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _WarrantyOutcomeVoidDialog(client:widget.client, jobId:widget.job.id,
        recordId:record['id'] as String, eventId:event['id'] as String));
    if (changed == true && mounted) setState(_refresh);
  }
}

class _WarrantyOutcomeVoidDialog extends StatefulWidget {
  const _WarrantyOutcomeVoidDialog({required this.client,required this.jobId,required this.recordId,required this.eventId});
  final ClassicApiClient client;
  final String jobId, recordId, eventId;
  @override State<_WarrantyOutcomeVoidDialog> createState() => _WarrantyOutcomeVoidDialogState();
}
class _WarrantyOutcomeVoidDialogState extends State<_WarrantyOutcomeVoidDialog> {
  final _reason = TextEditingController();
  String? _key, _error;
  Map<String,Object?>? _body;
  bool _saving=false, _uncertain=false, _stale=false;
  @override void dispose() { _reason.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_body == null && _reason.text.trim().isEmpty) { setState(() => _error='Enter a reason for the correction.'); return; }
    _body ??= {'reason':_reason.text.trim()}; _key ??= newOperationKey();
    setState(() { _saving=true; _error=null; });
    try {
      await widget.client.writeStaff('jobs/${widget.jobId}/warranties/${widget.recordId}/outcomes/${widget.eventId}/void',
        body:_body!,idempotencyKey:_key!);
      if (mounted) Navigator.pop(context,true);
    } catch (error) {
      if (!mounted) return;
      final uncertain=error is! ApiException || error.statusCode==0 || (error.statusCode>=500 && error.code!='NOT_IMPLEMENTED');
      setState(() { _saving=false; _uncertain=uncertain; _stale=error is ApiException && error.statusCode==409;
        _error=uncertain ? 'Result unknown. Retry the same correction.' : _stale ? 'This outcome changed. Reload the history.'
          : error.message;
        if (!uncertain) { _body=null; _key=null; }
      });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop:!_saving && !_uncertain,child:AlertDialog(
    title:const Text('Correct warranty outcome'),scrollable:true,
    content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('The original note remains in history and will be marked void. This does not approve or deny warranty coverage.'),
      TextField(controller:_reason,enabled:!_saving && !_uncertain && !_stale,maxLength:500,
        decoration:const InputDecoration(labelText:'Reason for correction')),
      if (_error != null) Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[if (!_uncertain) TextButton(onPressed:_saving ? null : () => Navigator.pop(context,_stale),child:Text(_stale ? 'Reload history' : 'Cancel')),
      FilledButton(onPressed:_saving || _stale ? null : _save,child:Text(_saving ? 'Saving…' : _uncertain ? 'Retry same correction' : 'Void outcome'))],
  ));
}

class _WarrantyCostDialog extends StatefulWidget {
  const _WarrantyCostDialog({required this.client, required this.job, required this.record});
  final ClassicApiClient client;
  final JobItem job;
  final Map<String, dynamic> record;
  @override State<_WarrantyCostDialog> createState() => _WarrantyCostDialogState();
}
class _WarrantyCostDialogState extends State<_WarrantyCostDialog> {
  late Future<Map<String, dynamic>> _notes;
  String get _path => 'jobs/${widget.job.id}/warranties/${widget.record['id']}/cost-notes';
  @override void initState() { super.initState(); _load(); }
  void _load() => _notes = widget.client.readStaff(_path);
  Future<void> _edit({Map<String, dynamic>? entry}) async {
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _WarrantyCostEntryDialog(
      client: widget.client, path: _path, record: widget.record, entry: entry));
    if (saved == true && mounted) setState(_load);
  }
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Manual warranty cost observations'),
    content: SizedBox(width: 500, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Owner-recorded observations only. These do not post to bills, cash, stock or reports, and do not determine coverage or reimbursement.'),
      const SizedBox(height: 8),
      Flexible(child: FutureBuilder<Map<String, dynamic>>(future: _notes, builder: (context, snapshot) {
        if (snapshot.hasError) return TextButton(onPressed: () => setState(_load), child: const Text('Unable to load notes · Retry'));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final rows = (snapshot.data!['costNotes'] as List<dynamic>).cast<Map<String, dynamic>>();
        if (rows.isEmpty) return const Text('No cost observations recorded.');
        return ListView(shrinkWrap: true, children: [for (final row in rows)
          ListTile(
            title: Text('${row['action'] == 'VOID' ? 'Void' : row['isVoided'] == 1 ? 'Voided' : 'Recorded'} · ${row['category']} · ${formatPaiseInr((row['amountPaise'] as num).toInt())}'),
            subtitle: Text('${row['note']}\n${row['visitJobNumber'] == null ? 'No visit selected' : 'Visit #${row['visitJobNumber']}'} · ${row['createdByName']} · ${row['createdAt']}'),
            trailing: row['action'] == 'RECORD' && row['isVoided'] != 1
              ? TextButton(onPressed: () => _edit(entry: row), child: const Text('Void')) : null,
          ),
        ]);
      })),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      FilledButton(onPressed: () => _edit(), child: const Text('Record observation'))],
  );
}

class _WarrantyCostEntryDialog extends StatefulWidget {
  const _WarrantyCostEntryDialog({required this.client, required this.path, required this.record, this.entry});
  final ClassicApiClient client;
  final String path;
  final Map<String, dynamic> record;
  final Map<String, dynamic>? entry;
  @override State<_WarrantyCostEntryDialog> createState() => _WarrantyCostEntryDialogState();
}
class _WarrantyCostEntryDialogState extends State<_WarrantyCostEntryDialog> {
  final _amount = TextEditingController(), _note = TextEditingController();
  String _category = 'PARTS';
  bool _useLinkedVisit = false, _saving = false, _uncertain = false;
  String? _key, _error;
  Map<String, Object?>? _body;
  @override void dispose() { _amount.dispose(); _note.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving) return;
    if (_body == null) {
      final amount = parseRupees(_amount.text);
      if (_note.text.trim().isEmpty || (widget.entry == null && (amount == null || amount <= 0 || amount > 100000000))) {
        setState(() => _error = widget.entry == null ? 'Enter a note and a positive amount up to ₹10,00,000 with up to two decimals.' : 'Enter a reason for the void.'); return;
      }
      _body = widget.entry == null ? {
        'category': _category, 'amountPaise': amount!, 'note': _note.text.trim(),
        if (_useLinkedVisit) 'visitJobId': widget.record['linkedVisitJobId'],
      } : { 'reason': _note.text.trim() };
      _key = newOperationKey();
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff(widget.entry == null ? widget.path : '${widget.path}/${widget.entry!['id']}/void',
        body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && error.code != 'NOT_IMPLEMENTED');
      setState(() { _saving = false; _uncertain = uncertain;
        _error = uncertain ? 'Result unconfirmed. Retry this exact request.' : error.message;
        if (!uncertain) { _body = null; _key = null; }
      });
    }
  }
  @override Widget build(BuildContext context) {
    final locked = _saving || _uncertain;
    return PopScope(canPop: !locked, child: AlertDialog(
      title: Text(widget.entry == null ? 'Record cost observation' : 'Void cost observation'), scrollable: true,
      content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.entry == null) ...[
          const Text('Enter a manual observation. It will not move money or stock, or determine coverage.'),
          DropdownButtonFormField<String>(initialValue: _category, decoration: const InputDecoration(labelText: 'Category'),
            items: const [DropdownMenuItem(value: 'PARTS', child: Text('Parts')), DropdownMenuItem(value: 'LABOUR', child: Text('Labour')),
              DropdownMenuItem(value: 'OUTSIDE', child: Text('Outside work')), DropdownMenuItem(value: 'OTHER', child: Text('Other'))],
            onChanged: locked ? null : (value) { if (value != null) setState(() => _category = value); }),
          TextField(controller: _amount, enabled: !locked, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount (₹)')),
          if (widget.record['latestLinkAction'] == 'LINK') CheckboxListTile(
            value: _useLinkedVisit, onChanged: locked ? null : (value) => setState(() => _useLinkedVisit = value ?? false),
            title: Text('Associate with visit #${widget.record['linkedVisitJobNumber']}')),
        ] else const Text('The original observation remains in the history. Enter the reason for this correction.'),
        TextField(controller: _note, enabled: !locked, maxLength: 500, maxLines: 2,
          decoration: InputDecoration(labelText: widget.entry == null ? 'Observation note' : 'Reason for void')),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ])),
      actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same request' : widget.entry == null ? 'Save' : 'Void observation'))],
    ));
  }
}

class _WarrantyVisitLinkDialog extends StatefulWidget {
  const _WarrantyVisitLinkDialog({required this.record, required this.visits, required this.job, required this.client, this.unlink = false});
  final Map<String, dynamic> record;
  final List<Map<String, dynamic>> visits;
  final JobItem job;
  final ClassicApiClient client;
  final bool unlink;
  @override
  State<_WarrantyVisitLinkDialog> createState() => _WarrantyVisitLinkDialogState();
}

class _WarrantyVisitLinkDialogState extends State<_WarrantyVisitLinkDialog> {
  String? _selectedVisitId;
  String _key = newOperationKey();
  Map<String, Object?>? _pendingBody;
  bool _saving = false;
  bool _uncertain = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    if (_pendingBody == null) {
      if (widget.unlink) {
        _pendingBody = {
          'action': 'UNLINK',
          'expectedEventId': '${widget.record['latestLinkEventId']}',
          'note': '',
        };
      } else {
        if (_selectedVisitId == null) return;
        _pendingBody = {
          'action': 'LINK',
          'expectedEventId': '${widget.record['latestLinkEventId'] ?? ''}',
          'visitJobId': _selectedVisitId!,
          'note': '',
        };
      }
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.job.id}/warranties/${widget.record['id']}/link',
        idempotencyKey: _key, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      final uncertain = error.isNetworkError || error.statusCode == 0 || error.statusCode >= 500;
      setState(() {
        _saving = false;
        _uncertain = uncertain;
        _error = uncertain ? 'Result unconfirmed. Retry this exact link with the same request key.' : error.message;
        if (!uncertain) { _pendingBody = null; _key = newOperationKey(); }
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _uncertain = true;
        _error = 'Result unconfirmed. Retry this exact link change with the same request key.';
      });
      return;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain,
    child: AlertDialog(
      title: Text(widget.unlink ? 'Removing visit link' : widget.record['latestLinkAction'] == 'LINK' ? 'Change linked visit' : 'Link later visit'),
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.unlink)
          const Text('This records a correction and retains the earlier link in history.')
        else ...[
          const Text('Choose an existing later visit for the same vehicle at this branch. This records a manual link only; it does not determine coverage or create a bill.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _selectedVisitId,
            decoration: const InputDecoration(labelText: 'Later visit'),
            items: widget.visits.map((visit) => DropdownMenuItem(
              value: '${visit['id']}',
              child: Text('#${visit['jobNumber']} · ${visit['businessDate']} · ${stageDisplay(visit['stage'] as String? ?? '', AppLocalizations.of(context)).label}'),
            )).toList(),
            onChanged: _saving || _pendingBody != null ? null : (value) => setState(() => _selectedVisitId = value),
          ),
        ],
        if (_saving) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ])),
      actions: [
        if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _saving || (!_uncertain && !widget.unlink && _selectedVisitId == null) ? null : _save,
          child: Text(_uncertain ? 'Retry same request' : _saving ? 'Saving…' : widget.unlink ? 'Remove link' : 'Save link')),
      ],
    ));
}

class _WarrantyOutcomeDialog extends StatefulWidget {
  const _WarrantyOutcomeDialog({required this.record, required this.visits, required this.originalJobId, required this.client,
    this.fixedVisitId, this.fixedVisitNumber, this.contextLinkEventId});
  final Map<String, dynamic> record;
  final List<Map<String, dynamic>> visits;
  final String originalJobId;
  final String? fixedVisitId, contextLinkEventId;
  final int? fixedVisitNumber;
  final ClassicApiClient client;
  @override
  State<_WarrantyOutcomeDialog> createState() => _WarrantyOutcomeDialogState();
}

class _WarrantyOutcomeDialogState extends State<_WarrantyOutcomeDialog> {
  final _note = TextEditingController();
  String _outcome = 'IN_PROGRESS';
  String? _visitId;
  String _key = newOperationKey();
  Map<String, Object?>? _pendingBody;
  String? _error;
  bool _saving = false, _uncertain = false;
  bool _stale = false;
  @override
  void dispose() { _note.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    if (_pendingBody == null) {
      if (_note.text.trim().isEmpty) { setState(() => _error = 'Enter an outcome note.'); return; }
      _pendingBody = {
        'outcome': _outcome,
        'note': _note.text.trim(),
        if (widget.fixedVisitId != null || _visitId != null) 'visitJobId': widget.fixedVisitId ?? _visitId,
        if (widget.contextLinkEventId != null) 'contextLinkEventId': widget.contextLinkEventId,
      };
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.originalJobId}/warranties/${widget.record['id']}/outcomes',
        idempotencyKey: _key, body: _pendingBody!);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      final uncertain = error.isNetworkError || error.statusCode == 0 || error.statusCode >= 500;
      setState(() {
        _saving = false;
        _uncertain = uncertain;
        _stale = !uncertain && error.statusCode == 409;
        _error = uncertain ? 'Result unconfirmed. Retry this exact outcome with the same request key.' : _stale ? '${error.message} Reload the record.' : error.message;
        if (!uncertain) { _pendingBody = null; _key = newOperationKey(); }
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _uncertain = true;
        _error = 'Result unconfirmed. Retry this exact outcome with the same request key.';
      });
      return;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain && !_stale && _pendingBody == null;
    return PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
      title: const Text('Record warranty outcome'),
      scrollable: true,
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Warranty record: ${widget.record['coverage']}'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _outcome,
          decoration: const InputDecoration(labelText: 'Manual status'),
          items: const [
            DropdownMenuItem(value: 'IN_PROGRESS', child: Text('In progress')),
            DropdownMenuItem(value: 'RESOLVED', child: Text('Resolved')),
            DropdownMenuItem(value: 'REFERRED', child: Text('Referred')),
            DropdownMenuItem(value: 'UNRESOLVED', child: Text('Unresolved')),
          ],
          onChanged: enabled ? (value) { if (value != null) setState(() => _outcome = value); } : null,
        ),
        const SizedBox(height: 8),
        if (widget.fixedVisitId != null)
          Text('Outcome is for this linked visit #${widget.fixedVisitNumber}.')
        else DropdownButtonFormField<String>(
          initialValue: _visitId,
          decoration: const InputDecoration(labelText: 'Related later visit (optional)'),
          items: [
            const DropdownMenuItem<String>(value: null, child: Text('No visit linked')),
            ...widget.visits.map((visit) => DropdownMenuItem(value: '${visit['id']}',
              child: Text('#${visit['jobNumber']} · ${visit['businessDate']} · ${stageDisplay(visit['stage'] as String? ?? '', AppLocalizations.of(context)).label}'))),
          ],
          onChanged: enabled ? (value) => setState(() => _visitId = value) : null,
        ),
        const SizedBox(height: 8),
        TextField(controller: _note, enabled: enabled, maxLength: 1000, maxLines: 4,
          decoration: const InputDecoration(labelText: 'Outcome note')),
        const Align(alignment: Alignment.centerLeft, child: Text(
          'This is a staff-recorded history note. It does not approve coverage, create a charge, or determine reimbursement.',
          style: TextStyle(fontSize: 12),
        )),
        if (_saving) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ])),
      actions: [
        if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, _stale), child: Text(_stale ? 'Reload record' : 'Cancel')),
        FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_uncertain ? 'Retry same outcome' : _saving ? 'Saving…' : 'Save outcome')),
      ],
    ));
  }
}

class _WarrantyRecordDialog extends StatefulWidget {
  const _WarrantyRecordDialog({required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;
  @override
  State<_WarrantyRecordDialog> createState() => _WarrantyRecordDialogState();
}

class _WarrantyRecordDialogState extends State<_WarrantyRecordDialog> {
  final _note = TextEditingController();
  final _coverage = TextEditingController();
  final _reference = TextEditingController();
  String _key = newOperationKey();
  String? _error;
  bool _saving = false;
  bool _uncertain = false;
  @override
  void dispose() { _note.dispose(); _coverage.dispose(); _reference.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    if (_note.text.trim().isEmpty || _coverage.text.trim().isEmpty) {
      setState(() => _error = 'Enter the warranty note and coverage details.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.job.id}/warranties', idempotencyKey: _key, body: {
        'note': _note.text.trim(),
        'coverage': _coverage.text.trim(),
        'reference': _reference.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.code != 'NOT_IMPLEMENTED' && (e.statusCode < 400 || e.statusCode >= 500);
        _error = _uncertain ? 'Result unconfirmed. Retry the same record.' : e.message;
        if (!_uncertain) _key = newOperationKey();
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_saving && !_uncertain;
    return PopScope(canPop: enabled, child: AlertDialog(
      title: const Text('Add warranty record'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Original job #${widget.job.jobNumber} · ${widget.job.registrationDisplay}', style: const TextStyle(fontSize: 12)),
        TextField(controller: _note, enabled: enabled, maxLength: 500,
          decoration: const InputDecoration(labelText: 'Warranty note')),
        TextField(controller: _coverage, enabled: enabled, maxLength: 300, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Coverage details (manual entry)')),
        TextField(controller: _reference, enabled: enabled, maxLength: 120,
          decoration: const InputDecoration(labelText: 'Reference (optional)')),
        const Padding(padding: EdgeInsets.only(top: 8), child: Text(
          'Coverage is recorded as entered. This record does not approve coverage or link to an invoice.',
          style: TextStyle(fontSize: 12),
        )),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
      actions: [
        TextButton(onPressed: enabled ? () => Navigator.pop(context, false) : null, child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same record' : 'Save record')),
      ],
    ));
  }
}
