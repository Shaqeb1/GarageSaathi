import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/indian_format.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';

/// Prepares text for a person to review and send. No message is sent here.
class JobMessageDialog extends StatefulWidget {
  const JobMessageDialog({super.key, required this.job, required this.client});
  final JobItem job;
  final ClassicApiClient client;

  @override
  State<JobMessageDialog> createState() => _JobMessageDialogState();
}

class _JobMessageDialogState extends State<JobMessageDialog> {
  final _message = TextEditingController();
  String _template = 'update';
  final _note = TextEditingController();
  String _channel = 'WHATSAPP', _outcome = 'ATTEMPTED';
  String? _estimateRevisionId;
  String _historyChannel = 'ALL', _historyStatus = 'ALL';
  String? _error, _requestKey;
  Map<String, Object?>? _pending;
  bool _saving = false, _uncertain = false;
  late Future<Map<String, dynamic>> _history;
  late Future<Map<String, dynamic>> _preferences;
  late Future<Map<String, dynamic>> _contactStatus;

  @override
  void initState() {
    super.initState();
    _useTemplate('update');
    _history = _loadHistory();
    _preferences = widget.client.readStaff('jobs/${widget.job.id}/communication-preferences');
    _contactStatus = _loadContactStatus();
  }

  @override
  void dispose() {
    _message.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _loadHistory() =>
      widget.client.readStaff('jobs/${widget.job.id}/communications');
  Future<Map<String, dynamic>> _loadContactStatus() =>
      widget.client.readStaff('jobs/${widget.job.id}/communication-contact');

  Future<void> _voidOutcome(Map<String, dynamic> row) async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _CommunicationVoidDialog(client: widget.client, jobId: widget.job.id, row: row));
    if (changed == true && mounted) setState(() => _history = _loadHistory());
  }

  Future<void> _saveOutcome() async {
    _pending ??= {'channel': _channel, 'outcome': _outcome, 'note': _note.text.trim(),
      if (_estimateRevisionId != null) 'estimateRevisionId': _estimateRevisionId};
    _requestKey ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.job.id}/communications', body: _pending!, idempotencyKey: _requestKey!);
      if (!mounted) return;
      setState(() {
        _saving = false; _uncertain = false; _pending = null; _requestKey = null;
        _note.clear(); _estimateRevisionId = null; _history = _loadHistory();
      });
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 ||
          (error.statusCode >= 500 && !(error.statusCode == 501 && error.code == 'NOT_IMPLEMENTED'));
      setState(() {
        _saving = false; _uncertain = uncertain;
        _error = uncertain ? 'Result unknown. Retry the same record to confirm it.'
            : error.message;
        if (!uncertain) { _pending = null; _requestKey = null; }
      });
    }
  }

  void _useTemplate(String template) {
    final job = widget.job;
    final vehicle = job.registrationDisplay;
    final greeting = 'Hello ${job.customerName},';
    final details = switch (template) {
      'checkin' => 'Your vehicle $vehicle has been checked in at Classic Automotive. Your job number is ${job.jobNumber}.',
      'ready' => 'Your vehicle $vehicle is ready for collection. Please contact Classic Automotive to arrange pickup.',
      'due' => 'The outstanding balance for your vehicle $vehicle is ${formatPaiseInr(job.balanceDuePaise)}. Please contact Classic Automotive if you have any questions.',
      _ => 'For an update on your vehicle $vehicle (job ${job.jobNumber}), please contact Classic Automotive.',
    };
    _template = template;
    _message.text = '$greeting\n\n$details';
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final ready = job.stage == 'READY_FOR_DELIVERY';
    final locked = _saving || _uncertain;
    return PopScope(canPop: !locked, child: AlertDialog(
      title: const Text('Prepare customer message'),
      scrollable: true,
      content: SizedBox(width: 460, child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Review and edit the message before copying it. The app does not send it or verify delivery.'),
          const SizedBox(height: 8),
          FutureBuilder<Map<String, dynamic>>(
            future: _contactStatus,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) return const Text('Loading branch contact status…');
              if (snapshot.hasError) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Contact check status is unavailable. Check the saved branch contact before reaching out.'),
                TextButton(onPressed: locked ? null : () => setState(() => _contactStatus = _loadContactStatus()), child: const Text('Retry contact status')),
              ]);
              }
              if (!snapshot.hasData) return const Text('Contact check status is unavailable.');
              final status = snapshot.data!['contactStatus'] as Map<String, dynamic>;
              final hasPhone = status['hasPhone'] == true;
              final checked = status['checked'] == true;
              final suffix = status['phoneLast4'] as String?;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(!hasPhone ? 'No phone number is saved for this branch.' : checked
                  ? 'Saved branch number ending ${suffix ?? 'unknown'} has a staff-reported check (${status['lastCheckedBy']} · ${status['lastCheckedAt']}).'
                  : 'Saved branch number ending ${suffix ?? 'unknown'} has no current staff-reported check.'),
                const Text('Status is as of the last refresh. A staff check is not OTP/provider verification or proof of consent.', style: TextStyle(fontSize: 12)),
                TextButton(onPressed: locked ? null : () => setState(() => _contactStatus = _loadContactStatus()), child: const Text('Refresh contact status')),
              ]);
            },
          ),
          const SizedBox(height: 8),
          FutureBuilder<Map<String, dynamic>>(
            future: _preferences,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Text('Communication preferences unavailable. Check before contacting the customer.');
              if (!snapshot.hasData) return const Text('Loading communication preferences…');
              final preference = snapshot.data!['preference'] as Map<String, dynamic>;
              String label(Object? value) => switch (value) {
                'PREFERRED' => 'Preferred', 'OPTED_OUT' => 'Do not contact', _ => 'Unknown',
              };
              return Text('Branch preferences — Phone: ${label(preference['phone'])}; SMS: ${label(preference['sms'])}; WhatsApp: ${label(preference['whatsapp'])}. Respect any opt-out. Preferences are not proof of consent.');
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _template,
            decoration: const InputDecoration(labelText: 'Message type'),
            items: [
              const DropdownMenuItem(value: 'update', child: Text('Workshop update')),
              const DropdownMenuItem(value: 'checkin', child: Text('Check-in confirmation')),
              if (ready) const DropdownMenuItem(value: 'ready', child: Text('Ready for pickup')),
              if (job.invoice != null && job.balanceDuePaise > 0)
                const DropdownMenuItem(value: 'due', child: Text('Payment reminder')),
            ],
            onChanged: locked ? null : (value) {
              if (value != null) setState(() => _useTemplate(value));
            },
          ),
          const SizedBox(height: 12),
          TextField(controller: _message, enabled: !locked, minLines: 5, maxLines: 10,
            decoration: const InputDecoration(labelText: 'Message text')),
          const SizedBox(height: 18),
          const Align(alignment: Alignment.centerLeft, child: Text('Record a manual outcome', style: TextStyle(fontWeight: FontWeight.w700))),
          const Text('Record only what staff observed. Entries are visible to this branch; avoid phone numbers and private message text in notes.'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _channel,
            decoration: const InputDecoration(labelText: 'Channel'),
            items: const [
              DropdownMenuItem(value: 'WHATSAPP', child: Text('WhatsApp')),
              DropdownMenuItem(value: 'SMS', child: Text('SMS')),
              DropdownMenuItem(value: 'PHONE', child: Text('Phone')),
              DropdownMenuItem(value: 'OTHER', child: Text('Other')),
            ],
            onChanged: locked ? null : (value) { if (value != null) setState(() => _channel = value); },
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _outcome,
            decoration: const InputDecoration(labelText: 'Staff-reported outcome'),
            items: const [
              DropdownMenuItem(value: 'ATTEMPTED', child: Text('Attempted')),
              DropdownMenuItem(value: 'SENT', child: Text('Sent (reported by staff)')),
              DropdownMenuItem(value: 'REACHED', child: Text('Customer reached')),
              DropdownMenuItem(value: 'NO_ANSWER', child: Text('No answer')),
              DropdownMenuItem(value: 'DECLINED', child: Text('Customer declined')),
              DropdownMenuItem(value: 'OTHER', child: Text('Other')),
            ],
            onChanged: locked ? null : (value) { if (value != null) setState(() => _outcome = value); },
          ),
          if (job.estimates.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _estimateRevisionId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Related estimate revision (optional)'),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('No estimate selected')),
                ...job.estimates.map((estimate) => DropdownMenuItem<String>(
                  value: estimate['id'] as String,
                  child: Text('Revision ${estimate['revision']} · ${formatPaiseInr((estimate['totalPaise'] as num).toInt())}'),
                )),
              ],
              onChanged: locked ? null : (value) => setState(() => _estimateRevisionId = value),
            ),
            const Text('This links context only. Record an estimate decision separately; this entry does not approve work.', style: TextStyle(fontSize: 12)),
          ],
          TextField(controller: _note, enabled: !locked, maxLength: 300,
            decoration: const InputDecoration(labelText: 'Outcome note (optional)')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton(
            onPressed: _saving ? null : _saveOutcome,
            child: Text(_saving ? 'Recording…' : _uncertain ? 'Retry same record' : 'Record outcome'),
          )),
          const SizedBox(height: 12),
          const Align(alignment: Alignment.centerLeft, child: Text('Recorded outcomes', style: TextStyle(fontWeight: FontWeight.w700))),
          FutureBuilder<Map<String, dynamic>>(
            future: _history,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Text('Outcome history is unavailable.');
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final rows = (snapshot.data!['communications'] as List<dynamic>).cast<Map<String, dynamic>>();
              if (rows.isEmpty) return const Text('No outcomes recorded for this job.');
              final visible = rows.where((row) => (_historyChannel == 'ALL' || row['channel'] == _historyChannel)
                && (_historyStatus == 'ALL' || (_historyStatus == 'VOIDED') == (row['voidId'] != null))).toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Filter the latest 100 outcomes loaded for this job. Entries are staff-reported and do not verify delivery.', style: TextStyle(fontSize: 12)),
                Wrap(spacing: 10, runSpacing: 6, children: [
                  DropdownButton<String>(value: _historyChannel, hint: const Text('Channel'), items: const [
                    DropdownMenuItem(value:'ALL', child:Text('All channels')),
                    DropdownMenuItem(value:'PHONE', child:Text('Phone')),
                    DropdownMenuItem(value:'SMS', child:Text('SMS')),
                    DropdownMenuItem(value:'WHATSAPP', child:Text('WhatsApp')),
                    DropdownMenuItem(value:'OTHER', child:Text('Other')),
                  ], onChanged: locked ? null : (value) { if (value != null) setState(() => _historyChannel = value); }),
                  DropdownButton<String>(value: _historyStatus, hint: const Text('Status'), items: const [
                    DropdownMenuItem(value:'ALL', child:Text('All outcomes')),
                    DropdownMenuItem(value:'CURRENT', child:Text('Current')),
                    DropdownMenuItem(value:'VOIDED', child:Text('Voided')),
                  ], onChanged: locked ? null : (value) { if (value != null) setState(() => _historyStatus = value); }),
                ]),
                if (visible.isEmpty) const Text('No loaded outcomes match these filters.'),
                ...visible.map((row) => ListTile(
                dense: true,
                title: Text('${row['voidId'] == null ? '' : 'VOIDED · '}${row['channel']} · ${row['outcome']}'),
                subtitle: Text('${row['recordedAt']} · ${row['recordedByName'] ?? row['recordedBy']}${row['estimateRevision'] == null ? '' : '\nRelated estimate revision ${row['estimateRevision']} (context only)'}${(row['note'] as String).isEmpty ? '' : '\n${row['note']}'}${row['voidId'] == null ? '' : '\nCorrected ${row['voidAt']} by ${row['voidByName'] ?? row['voidBy']} · ${row['voidReason']}'}'),
                trailing: row['voidId'] != null ? null : TextButton(onPressed: locked ? null : () => _voidOutcome(row), child: const Text('Correct')),
              )),
              ]);
            },
          ),
        ],
      )),
      actions: [
        TextButton(onPressed: locked ? null : () => Navigator.pop(context), child: const Text('Close')),
        FilledButton.icon(
          onPressed: locked ? null : () async {
            await Clipboard.setData(ClipboardData(text: _message.text));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Message copied. Paste it into your chosen messaging app to send.'),
            ));
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy message'),
        ),
      ],
    ));
  }
}

class _CommunicationVoidDialog extends StatefulWidget {
  const _CommunicationVoidDialog({required this.client, required this.jobId, required this.row});
  final ClassicApiClient client;
  final String jobId;
  final Map<String, dynamic> row;
  @override State<_CommunicationVoidDialog> createState() => _CommunicationVoidDialogState();
}
class _CommunicationVoidDialogState extends State<_CommunicationVoidDialog> {
  final _reason = TextEditingController();
  String? _key, _error;
  Map<String, Object?>? _body;
  bool _saving = false, _uncertain = false, _stale = false;
  @override void dispose() { _reason.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_body == null && _reason.text.trim().isEmpty) { setState(() => _error = 'Enter a reason for the correction.'); return; }
    _body ??= {'reason': _reason.text.trim()}; _key ??= newOperationKey();
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.writeStaff('jobs/${widget.jobId}/communications/${widget.row['id']}/void', body: _body!, idempotencyKey: _key!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final uncertain = error is! ApiException || error.statusCode == 0 || (error.statusCode >= 500 && error.code != 'NOT_IMPLEMENTED');
      setState(() { _saving = false; _uncertain = uncertain; _stale = error is ApiException && error.statusCode == 409;
        _error = uncertain ? 'Result unknown. Retry the same correction.' : _stale ? 'This outcome changed. Reload the history.'
            : error.message;
        if (!uncertain) { _body = null; _key = null; }
      });
    }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: const Text('Correct recorded outcome'), scrollable: true,
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Mark ${widget.row['channel']} · ${widget.row['outcome']} as void? The original remains visible. This does not confirm whether a message was sent or delivered.'),
      TextField(controller: _reason, enabled: !_saving && !_uncertain && !_stale, maxLength: 300,
        decoration: const InputDecoration(labelText: 'Reason for correction')),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context, _stale), child: Text(_stale ? 'Reload history' : 'Cancel')),
      FilledButton(onPressed: _saving || _stale ? null : _save, child: Text(_saving ? 'Saving…' : _uncertain ? 'Retry same correction' : 'Void outcome'))],
  ));
}
