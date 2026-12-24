import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/classic_state_card.dart';
import '../../widgets/status_badge.dart';
import 'link_job_dialog.dart';
import '../jobs/new_job_sheet.dart';

class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});
  @override
  ConsumerState<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  bool _loading = false;
  bool _hasMore = false;
  bool _failedAppend = false;
  Object? _error;
  List<Map<String, dynamic>> _appointments = const [];
  String? _loadedShop;
  String? _loadingShop;
  ClassicApiClient? _loadedClient;
  ClassicApiClient? _loadingClient;
  int _loadGeneration = 0;

  Future<void> _load(String shopId, {bool append = false}) async {
    if (!mounted || ref.read(selectedShopProvider) != shopId) return;
    final client = ref.read(apiClientProvider);
    final generation = ++_loadGeneration;
    final keepPage = append && _loadedShop == shopId && _loadedClient == client;
    final offset = keepPage ? _appointments.length : 0;
    bool current() => mounted && generation == _loadGeneration &&
        ref.read(selectedShopProvider) == shopId &&
        ref.read(apiClientProvider) == client;
    _loadingShop = shopId;
    _loadingClient = client;
    setState(() {
      _loading = true;
      _error = null;
      if (!keepPage) {
        _appointments = const [];
        _hasMore = false;
        _failedAppend = false;
      }
    });
    try {
      final data = await client.readStaff('appointments', query: {'shop_id': shopId, 'limit': '100', 'offset': '$offset'});
      if (!current()) return;
      final pageRows = (data['appointments'] as List<dynamic>).cast<Map<String, dynamic>>();
      final page = data['page'];
      setState(() {
        _appointments = keepPage ? [..._appointments, ...pageRows] : pageRows;
        _hasMore = page is Map ? page['hasMore'] == true : pageRows.length == 100;
        _failedAppend = false;
        _loadedShop = shopId;
        _loadedClient = client;
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        _error = error;
        if (error is ApiException && (error.isPermissionError || error.isUnsupported)) {
          _appointments = const [];
          _hasMore = false;
        }
        _failedAppend = keepPage && _appointments.isNotEmpty;
        _loadedShop = shopId;
        _loadedClient = client;
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        _loadingShop = null;
        _loadingClient = null;
        if (ref.read(selectedShopProvider) == shopId && ref.read(apiClientProvider) == client) setState(() => _loading = false);
      }
    }
  }

  Future<void> _create(String shopId) async {
    final client = ref.read(apiClientProvider);
    final businessToday = _businessToday;
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _AppointmentDialog(
      initialDate: businessToday.add(const Duration(hours: 1)), businessToday: businessToday,
      onSave: (draft, key) async {
      await client.writeStaff('appointments', body: {
        'shopId': shopId, 'customerName': draft.name, 'phone': draft.phone,
        'registration': draft.registration, 'scheduledAt': draft.scheduledAt.toUtc().toIso8601String(), 'concern': draft.concern,
      }, idempotencyKey: key);
    }));
    if (saved == true && mounted) await _load(shopId);
  }

  Future<void> _setStatus(String shopId, Map<String, dynamic> item, String status) async {
    final client = ref.read(apiClientProvider);
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _AppointmentStatusDialog(
      item: item, status: status, onSave: (key) async {
        await client.writeStaff('appointments/${item['id']}/status', body: {
          'expectedStatus': item['status'], 'status': status,
        }, idempotencyKey: key);
      },
    ));
    if (saved == true && mounted) await _load(shopId);
  }

  Future<void> _reschedule(String shopId, Map<String, dynamic> item) async {
    final client = ref.read(apiClientProvider);
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _RescheduleDialog(item: item, businessToday: _businessToday, onSave: (scheduledAt, key) async {
      await client.writeStaff('appointments/${item['id']}/reschedule', body: {
        'expectedScheduledAt': item['scheduledAt'],
        'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      }, idempotencyKey: key);
    }));
    if (saved == true && mounted) await _load(shopId);
  }

  DateTime get _businessToday => ref.read(appConfigProvider).useSyntheticData
      ? DateTime(2026, 12, 12)
      : DateTime.now();

  Future<void> _startIntake(Map<String, dynamic> appointment) async {
    final bootstrap = ref.read(bootstrapProvider).value;
    if (bootstrap == null) return;
    final saved = await showNewJobSheet(context, ref,
      initialShopId: appointment['shopId'] as String? ?? ref.read(selectedShopProvider),
      branches: bootstrap.branches,
      prefillRegistration: appointment['registration'] as String?,
      prefillCustomerName: appointment['customerName'] as String?,
      prefillComplaint: appointment['concern'] as String?,
      appointmentId: appointment['id'] as String?,
    );
    if (saved == true && mounted) await _load(ref.read(selectedShopProvider));
  }

  Future<void> _linkExistingJob(String shopId, Map<String, dynamic> appointment) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LinkAppointmentJobDialog(
        client: ref.read(apiClientProvider), appointment: appointment,
      ),
    );
    if (saved == true && mounted) await _load(shopId);
  }

  @override
  Widget build(BuildContext context) {
    final shopId = ref.watch(selectedShopProvider);
    final client = ref.watch(apiClientProvider);
    if ((_loadedShop != shopId || _loadedClient != client) && (_loadingShop != shopId || _loadingClient != client)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(selectedShopProvider) == shopId && ref.read(apiClientProvider) == client &&
            (_loadedShop != shopId || _loadedClient != client) && (_loadingShop != shopId || _loadingClient != client)) {
          _load(shopId);
        }
      });
    }
    final canCreate = shopId != 'all';
    final hasCurrentResults = _loadedShop == shopId && _loadedClient == client;
    return RefreshIndicator(onRefresh: () => _load(shopId), child: ListView(
      padding: ClassicSpacing.page(context), children: [
        ClassicPageHeader(
          eyebrow: shopId == 'all' ? 'All shops' : shopId.replaceAll('_', ' ').toUpperCase(),
          title: 'Bookings',
          area: ClassicArea.customers,
          action: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ClassicColors.customerAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: canCreate ? () => _create(shopId) : null,
            icon: const Icon(Icons.add),
            label: const Text('New booking'),
          ),
        ),
        if (!canCreate) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Choose a shop to take a booking.', style: TextStyle(color: ClassicColors.muted))),
        const SizedBox(height: 16),
        if (_loading && _appointments.isEmpty) Semantics(liveRegion: true, label: 'Loading appointments', child: const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))),
        if (_error != null && hasCurrentResults) ClassicStateCard.loadFailure(
          error: _error!,
          title: _appointments.isNotEmpty ? 'Showing last-loaded appointments' : 'Could not load appointments',
          area: ClassicArea.customers,
          stale: _appointments.isNotEmpty,
          onRetry: _loading ? null : () => _load(shopId, append: _failedAppend),
        ),
        if (hasCurrentResults && _error == null && !_loading && _appointments.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No bookings yet.'))),
        for (final a in (hasCurrentResults ? _appointments : const <Map<String, dynamic>>[])) _AppointmentCard(
          item: a,
          onReschedule: !_loading && _error == null && a['status'] == 'BOOKED' ? () => _reschedule(shopId, a) : null,
          onArrive: !_loading && _error == null && a['status'] == 'BOOKED' ? () => _setStatus(shopId, a, 'ARRIVED') : null,
          onCancel: !_loading && _error == null && a['status'] == 'BOOKED' ? () => _setStatus(shopId, a, 'CANCELLED') : null,
          onIntake: !_loading && _error == null && (a['linkedJobId'] == null && (a['status'] == 'BOOKED' || a['status'] == 'ARRIVED')) ? () => _startIntake(a) : null,
          onLinkJob: !_loading && _error == null && (a['linkedJobId'] != null || a['status'] != 'CANCELLED') ? () => _linkExistingJob(shopId, a) : null,
        ),
        if (_hasMore || (_loading && _appointments.isNotEmpty))
          Center(child: TextButton.icon(
            onPressed: _loading || _error != null ? null : () => _load(shopId, append: true),
            icon: _loading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more),
            label: Text(_loading ? 'Loading…' : 'More bookings'),
          )),
      ],
    ));
  }
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({required this.item, this.onArrive, this.onCancel, this.onIntake, this.onLinkJob, this.onReschedule});
  final Map<String, dynamic> item;
  final VoidCallback? onArrive, onCancel, onIntake, onLinkJob, onReschedule;
  @override
  Widget build(BuildContext context) {
    final time = DateTime.tryParse(item['scheduledAt'] as String? ?? '')?.toLocal();
    final status = appointmentStatusDisplay(item['status'] as String? ?? '', AppLocalizations.of(context));
    return ClassicSectionCard(margin: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Expanded(child: Text('${item['customerName']} · ${item['registration']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))), StatusBadge(label: status.label, tone: status.tone)]),
      Text('${item['phone']}  ·  ${time == null ? item['scheduledAt'] : '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')}/${time.year} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}'}'),
      const SizedBox(height: 6), Text(item['concern'] as String? ?? ''),
      if (item['linkedJobId'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Linked to job #${item['linkedJobNumber'] ?? '—'} · ${stageDisplay(item['linkedJobStage'] as String? ?? '', AppLocalizations.of(context)).label}', style: const TextStyle(color: ClassicColors.muted, fontWeight: FontWeight.w600))),
      if (onArrive != null || onCancel != null || onIntake != null || onLinkJob != null || onReschedule != null) Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 4, children: [
        if (onIntake != null) OutlinedButton(onPressed: onIntake, child: const Text('Open job card')),
        if (onLinkJob != null) OutlinedButton.icon(onPressed: onLinkJob, icon: const Icon(Icons.link), label: Text(item['linkedJobId'] == null ? 'Link existing job' : 'Manage job link')),
        if (onReschedule != null) TextButton(onPressed: onReschedule, child: const Text('Reschedule')),
        if (onCancel != null) TextButton(onPressed: onCancel, child: const Text('Cancel')),
        if (onArrive != null) FilledButton(onPressed: onArrive, child: const Text('Mark arrived')),
      ]),
    ]));
  }
}

class _RescheduleDialog extends StatefulWidget {
  const _RescheduleDialog({required this.item, required this.businessToday, required this.onSave});
  final Map<String, dynamic> item;
  final DateTime businessToday;
  final Future<void> Function(DateTime scheduledAt, String key) onSave;
  @override
  State<_RescheduleDialog> createState() => _RescheduleDialogState();
}

class _RescheduleDialogState extends State<_RescheduleDialog> {
  late DateTime _date;
  bool _saving = false, _uncertain = false;
  String? _key, _message;
  @override
  void initState() { super.initState(); _date = DateTime.tryParse(widget.item['scheduledAt'] as String? ?? '')?.toLocal() ?? widget.businessToday.add(const Duration(hours: 1)); }
  Future<void> _choose() async {
    DateTime dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);
    final first = dateOnly(widget.businessToday.subtract(const Duration(days: 1)));
    final last = dateOnly(widget.businessToday.add(const Duration(days: 365)));
    final selected = dateOnly(_date);
    final initial = selected.isBefore(first) ? first : selected.isAfter(last) ? last : selected;
    final date = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_date));
    if (time != null && mounted) setState(() => _date = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }
  Future<void> _submit() async {
    _key ??= newOperationKey(); setState(() { _saving = true; _message = null; });
    try { await widget.onSave(_date, _key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500);
        _message = e.statusCode == 501 ? 'This workspace does not support appointments.' : (_uncertain ? 'The reschedule outcome is unclear. Retry this same change to confirm it.' : e.message);
        if (!_uncertain) _key = null;
      });
    } catch (_) { if (mounted) setState(() { _uncertain = true; _message = 'The reschedule outcome is unclear. Retry this same change to confirm it.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_saving && !_uncertain, child: AlertDialog(
    title: const Text('Change booking time'),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${widget.item['customerName']} · ${widget.item['registration']}'),
      ListTile(contentPadding: EdgeInsets.zero, title: Text('New time: ${_date.day}/${_date.month}/${_date.year} ${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}'), trailing: const Icon(Icons.calendar_month), onTap: _uncertain || _saving ? null : _choose),
      if (_message != null) Semantics(liveRegion: true, child: Text(_message!, style: const TextStyle(color: ClassicColors.muted))),
    ]),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')), FilledButton(onPressed: _saving ? null : _submit, child: Text(_uncertain ? 'Retry same change' : 'Save time'))],
  ));
}

class _AppointmentDraft {
  const _AppointmentDraft(this.name, this.phone, this.registration, this.scheduledAt, this.concern);
  final String name, phone, registration, concern;
  final DateTime scheduledAt;
}

class _AppointmentDialog extends StatefulWidget {
  const _AppointmentDialog({required this.initialDate, required this.businessToday, required this.onSave});
  final DateTime initialDate;
  final DateTime businessToday;
  final Future<void> Function(_AppointmentDraft draft, String key) onSave;
  @override
  State<_AppointmentDialog> createState() => _AppointmentDialogState();
}

class _AppointmentDialogState extends State<_AppointmentDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _phone = TextEditingController(), _plate = TextEditingController(), _concern = TextEditingController();
  late DateTime _date;
  bool _saving = false, _uncertain = false;
  String? _key, _message;
  _AppointmentDraft? _draft;
  @override
  void initState() { super.initState(); _date = widget.initialDate; }
  @override
  void dispose() { _name.dispose(); _phone.dispose(); _plate.dispose(); _concern.dispose(); super.dispose(); }
  Future<void> _submit() async {
    if (!_uncertain && !_form.currentState!.validate()) return;
    _draft ??= _AppointmentDraft(_name.text.trim(), _phone.text.trim(), _plate.text.trim().toUpperCase(), _date, _concern.text.trim());
    _key ??= newOperationKey();
    setState(() { _saving = true; _message = null; });
    try { await widget.onSave(_draft!, _key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) {
      if (mounted) setState(() { _uncertain = e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500); _message = e.statusCode == 501 ? 'This workspace does not support appointments.' : (_uncertain ? 'The save outcome is unclear. Retry this same appointment to confirm it.' : e.message); if (!_uncertain) { _draft = null; _key = null; } });
    } catch (_) { if (mounted) setState(() { _uncertain = true; _message = 'The save outcome is unclear. Retry this same appointment to confirm it.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_uncertain && !_saving, child: AlertDialog(title: const Text('New booking'), content: SizedBox(width: 460, child: Form(key: _form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
    _field(_name, 'Customer name'), _field(_phone, 'Phone number', keyboard: TextInputType.phone), _field(_plate, 'Vehicle registration'), _field(_concern, 'Visit reason'),
    ListTile(contentPadding: EdgeInsets.zero, title: Text('Scheduled: ${_date.day}/${_date.month}/${_date.year} ${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}'), trailing: const Icon(Icons.calendar_month), onTap: _uncertain || _saving ? null : () async {
      final date = await showDatePicker(context: context, initialDate: _date, firstDate: widget.businessToday.subtract(const Duration(days: 1)), lastDate: widget.businessToday.add(const Duration(days: 365)));
      if (date == null || !context.mounted) return;
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_date));
      if (time != null) setState(() => _date = DateTime(date.year, date.month, date.day, time.hour, time.minute));
    }),
  if (_message != null) Semantics(liveRegion: true, child: Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!, style: const TextStyle(color: ClassicColors.muted)))),
  ])))), actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')), FilledButton(onPressed: _saving ? null : _submit, child: Text(_uncertain ? 'Retry same save' : 'Save booking'))]));
  Widget _field(TextEditingController controller, String label, {TextInputType keyboard = TextInputType.text}) => Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(controller: controller, enabled: !_uncertain && !_saving, keyboardType: keyboard, decoration: InputDecoration(labelText: label), validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null));
}

class _AppointmentStatusDialog extends StatefulWidget {
  const _AppointmentStatusDialog({required this.item, required this.status, required this.onSave});
  final Map<String, dynamic> item;
  final String status;
  final Future<void> Function(String key) onSave;
  @override State<_AppointmentStatusDialog> createState() => _AppointmentStatusDialogState();
}
class _AppointmentStatusDialogState extends State<_AppointmentStatusDialog> {
  String? _key, _message; bool _saving = false, _uncertain = false;
  Future<void> _submit() async {
    _key ??= newOperationKey(); setState(() { _saving = true; _message = null; });
    try { await widget.onSave(_key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) { if (mounted) setState(() { _uncertain = e.statusCode != 501 && (e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500); _message = e.statusCode == 501 ? 'This workspace does not support appointments.' : (_uncertain ? 'The update outcome is unclear. Retry the same update.' : e.message); if (!_uncertain) _key = null; }); }
    catch (_) { if (mounted) setState(() { _uncertain = true; _message = 'The update outcome is unclear. Retry the same update.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_uncertain && !_saving, child: AlertDialog(
    title: Text(widget.status == 'ARRIVED' ? 'Mark arrived?' : 'Cancel booking?'),
    content: Semantics(liveRegion: _message != null, child: Text(_message ?? '${widget.item['customerName']} · ${widget.item['registration']}')),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')), FilledButton(onPressed: _saving ? null : _submit, child: Text(_uncertain ? 'Retry same update' : 'Confirm'))],
  ));
}
