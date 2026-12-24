import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../data/api_client.dart';
import '../../core/theme/classic_theme.dart';
import '../../widgets/status_badge.dart';

/// Lets staff attach an existing job to an appointment. It never creates jobs.
class LinkAppointmentJobDialog extends StatefulWidget {
  const LinkAppointmentJobDialog({super.key, required this.client, required this.appointment});
  final ClassicApiClient client;
  final Map<String, dynamic> appointment;

  @override
  State<LinkAppointmentJobDialog> createState() => _LinkAppointmentJobDialogState();
}

class _LinkAppointmentJobDialogState extends State<LinkAppointmentJobDialog> {
  List<Map<String, dynamic>> _jobs = const [];
  Map<String, dynamic>? _linked;
  String? _selected, _error, _key;
  bool _unlinking = false;
  bool _loading = true, _saving = false, _uncertain = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data =
          await widget.client.readStaff('appointments/${widget.appointment['id']}/linkable-jobs');
      if (!mounted) return;
      setState(() {
        _jobs = (data['jobs'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
        _linked = data['linkedJob'] as Map<String, dynamic>?;
        _selected = _jobs.isEmpty ? null : _jobs.first['id'] as String?;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error =
            e.statusCode == 501 ? 'This workspace does not support appointment linking.' : e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load matching jobs. Retry to refresh.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _link() async {
    final jobId = _selected;
    // Keep the selected job and key fixed after an ambiguous result so retries
    // resolve the original request instead of risking a second link attempt.
    if (jobId == null || _saving) return;
    _key ??= newOperationKey();
    _unlinking = false;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('appointments/${widget.appointment['id']}/job-link',
          body: {'jobId': jobId}, idempotencyKey: _key!);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _uncertain = e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500;
          _error = _uncertain
              ? 'The save outcome is unclear. Retry this same link to confirm it.'
              : e.message;
          if (!_uncertain) _key = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'The save outcome is unclear. Retry this same link to confirm it.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeLink() async {
    final linkId = _linked?['id'] as String?;
    if (linkId == null || _saving) return;
    if (!_uncertain) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('Remove job link?'),
                content: Text(
                    'Remove the appointment link to job #${_linked?['jobNumber']}? The link history will be kept, and you can link another matching job afterward.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('Back')),
                  FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: const Text('Remove link')),
                ],
              ));
      if (confirmed != true || !mounted) return;
    }
    _key ??= newOperationKey();
    _unlinking = true;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.writeStaff('appointments/${widget.appointment['id']}/job-link/remove',
          body: {'expectedLinkId': linkId}, idempotencyKey: _key!);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _uncertain = e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500;
          _error = _uncertain
              ? 'The removal outcome is unclear. Retry this same removal to confirm it.'
              : e.message;
          if (!_uncertain) {
            _key = null;
            _unlinking = false;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _uncertain = true;
          _error = 'The removal outcome is unclear. Retry this same removal to confirm it.';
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
          scrollable: true,
          title: const Text('Link existing job'),
          content: SizedBox(
              width: 480,
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()))
                  : _linked != null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              Text(
                                  'Linked to job #${_linked!['jobNumber']} · ${stageDisplay(_linked!['stage'] as String? ?? '', AppLocalizations.of(context)).label}',
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              if (_linked!['linkedAt'] is String)
                                Text('Linked ${_linked!['linkedAt']}'),
                              const SizedBox(height: 8),
                              const Text(
                                  'Removing this association keeps its history. Afterward, you can link another matching job.'),
                              if (_error != null)
                                Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(_error!,
                                        style: const TextStyle(color: ClassicColors.muted))),
                            ])
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              Text(
                                  'Matching jobs for ${widget.appointment['registration']}. This action attaches an existing job; it does not create one.',
                                  style: const TextStyle(color: ClassicColors.muted)),
                              const SizedBox(height: 12),
                              if (_jobs.isEmpty)
                                const Text('No unlinked matching jobs are available.'),
                              RadioGroup<String>(
                                  groupValue: _selected,
                                  onChanged: (value) => setState(() {
                                        _selected = value;
                                        _key = null;
                                      }),
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    for (final job in _jobs)
                                      RadioListTile<String>(
                                        value: job['id'] as String,
                                        enabled: !_uncertain && !_saving,
                                        title: Text(
                                            'Job #${job['jobNumber']} · ${stageDisplay(job['stage'] as String? ?? '', AppLocalizations.of(context)).label}'),
                                        subtitle: Text(job['complaintSummary'] as String? ?? ''),
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                  ])),
                              if (_error != null)
                                Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(_error!,
                                        style: const TextStyle(color: ClassicColors.muted))),
                            ])),
          actions: [
            if (!_uncertain)
              TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                  child: const Text('Back')),
            if (_error != null && !_uncertain && !_loading)
              TextButton(onPressed: _load, child: const Text('Refresh')),
            if (_linked == null)
              FilledButton(
                  onPressed: _loading || _saving || _selected == null ? null : _link,
                  child: Text(_saving
                      ? 'Saving…'
                      : _uncertain
                          ? 'Retry same link'
                          : 'Link job')),
            if (_linked != null)
              FilledButton(
                  onPressed: _saving ? null : _removeLink,
                  child: Text(_saving
                      ? 'Saving…'
                      : _uncertain && _unlinking
                          ? 'Retry same removal'
                          : 'Remove link')),
          ],
        ),
      );
}
