import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../core/l10n/app_localizations.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/job_draft_store.dart';
import '../../state/app_state.dart';
import '../../widgets/responsive_sheet.dart';
import '../../widgets/shop_staff_picker.dart';
import 'job_detail_sheet.dart';

Future<bool?> showNewJobSheet(
  BuildContext context,
  WidgetRef ref, {
  required String initialShopId,
  required List<BranchSummary> branches,
  String? prefillRegistration,
  String? prefillCustomerName,
  String? prefillComplaint,
  String? appointmentId,
}) async {
  final created = await showResponsiveSheet<JobItem>(
    context: context,
    dismissible: false,
    builder: (_) => _NewJobSheet(
      initialShopId:
          initialShopId == 'all' && branches.isNotEmpty ? branches.first.id : initialShopId,
      branches: branches,
      prefillRegistration: prefillRegistration,
      prefillCustomerName: prefillCustomerName,
      prefillComplaint: prefillComplaint,
      appointmentId: appointmentId,
    ),
  );
  if (created == null || !context.mounted) return false;
  ref.read(jobFilterProvider.notifier).setFilter('all');
  await showJobDetailSheet(context, ref, job: created, justCreated: true);
  return true;
}

class _NewJobSheet extends ConsumerStatefulWidget {
  const _NewJobSheet({
    required this.initialShopId,
    required this.branches,
    this.prefillRegistration,
    this.prefillCustomerName,
    this.prefillComplaint,
    this.appointmentId,
  });

  final String initialShopId;
  final List<BranchSummary> branches;
  final String? prefillRegistration, prefillCustomerName, prefillComplaint;
  final String? appointmentId;

  @override
  ConsumerState<_NewJobSheet> createState() => _NewJobSheetState();
}

class _NewJobSheetState extends ConsumerState<_NewJobSheet> {
  final _optional = ExpansibleController();
  final _formKey = GlobalKey<FormState>();
  final _estimateKey = GlobalKey<FormFieldState<String>>();
  final _meterKey = GlobalKey<FormFieldState<String>>();
  final _plateController = TextEditingController();
  final _modelController = TextEditingController();
  final _customerController = TextEditingController();
  final _complaintController = TextEditingController();
  final _odometerController = TextEditingController();
  final _promisedController = TextEditingController();
  final _estimateController = TextEditingController(text: '0');
  final _staffController = TextEditingController();

  late String _shopId;
  String? _appointmentId;
  String _segment = 'HATCHBACK';
  String? _fuelLevel;
  DateTime? _promisedDeadline;
  final Set<String> _belongings = {};
  String _idempotencyKey = newOperationKey();
  CreateJobInput? _pendingInput;
  bool _uncertain = false;
  bool _submitting = false;
  String? _errorMessage;
  String? _confirmedDifferentCustomerOwnerId;
  final _draftStore = JobDraftStore();
  String? _draftKey;
  bool _loadingDraft = true;
  bool _draftReadFailed = false;
  bool _savedDraftRestored = false;

  static const _allBelongings = [
    'Spare wheel',
    'Jack',
    'Toolkit',
    'Floor mats',
    'Fastag',
    'RC copy',
  ];

  @override
  void initState() {
    super.initState();
    _shopId = widget.initialShopId;
    _appointmentId = widget.appointmentId;
    _plateController.text = widget.prefillRegistration ?? '';
    _customerController.text = widget.prefillCustomerName ?? '';
    _complaintController.text = widget.prefillComplaint ?? '';
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    final actor = ref.read(bootstrapProvider).value?.actor;
    final config = ref.read(appConfigProvider);
    final identity = config.useDevAuth
        ? config.devUserId
        : ref.read(firebaseUserProvider).value?.uid ?? actor?.id;
    if (identity != null && !config.useSyntheticData) {
      _draftKey = '${config.environment.name}-$identity';
      try {
        final saved = await _draftStore.read(_draftKey!);
        if (saved != null && mounted) {
          _savedDraftRestored = true;
          if (saved['fields'] is Map<String, dynamic>) {
            final fields = saved['fields'] as Map<String, dynamic>;
            _shopId = fields['shopId'] as String;
            // A saved draft's association belongs to that draft. Older drafts
            // without a saved appointment stay separate even when opened from
            // an appointment card.
            _appointmentId = fields['appointmentId'] as String?;
            _plateController.text = fields['registration'] as String;
            _modelController.text = fields['makeModel'] as String;
            _customerController.text = fields['customerName'] as String;
            _complaintController.text = fields['complaint'] as String;
            _estimateController.text = fields['estimate'] as String;
            _odometerController.text = fields['odometer'] as String;
            _fuelLevel = fields['fuelLevel'] as String?;
            _segment = fields['segment'] as String;
            _staffController.text = fields['staff'] as String;
            _belongings.addAll((fields['belongings'] as List<dynamic>).cast<String>());
            _promisedDeadline = DateTime.tryParse(fields['promisedAt'] as String? ?? '')?.toLocal();
            if (_promisedDeadline != null) {
              _promisedController.text =
                  DateFormat('d MMM yyyy, h:mm a').format(_promisedDeadline!);
            }
          } else {
            final input = CreateJobInput.fromJson((saved['input'] as Map<String, dynamic>));
            _shopId = input.shopId;
            _appointmentId = input.appointmentId;
            _plateController.text = input.registration;
            _modelController.text = input.makeModel;
            _customerController.text = input.customerName;
            _complaintController.text = input.complaintSummary;
            _estimateController.text = (input.estimatedTotalPaise / 100).toStringAsFixed(2);
            _odometerController.text = input.odometerKm?.toString() ?? '';
            _fuelLevel = input.fuelLevel;
            _segment = input.segment;
            _staffController.text = input.assignedStaffName ?? '';
            _belongings.addAll(input.belongings);
            _promisedDeadline = DateTime.tryParse(input.promisedAt)?.toLocal();
            if (_promisedDeadline != null) {
              _promisedController.text =
                  DateFormat('d MMM yyyy, h:mm a').format(_promisedDeadline!);
            }
            if (saved['pending'] == true) {
              _pendingInput = input;
              _idempotencyKey = saved['key'] as String;
              _uncertain = true;
              _errorMessage = 'A previous submission was not confirmed. Retry the same job.';
            }
          }
        }
      } catch (_) {
        if (mounted) {
          _draftReadFailed = true;
          _errorMessage =
              'Unable to restore the saved draft. Check device storage and open New job again.';
        }
      }
    }
    if (mounted) setState(() => _loadingDraft = false);
  }

  @override
  void dispose() {
    _optional.dispose();
    _plateController.dispose();
    _modelController.dispose();
    _customerController.dispose();
    _complaintController.dispose();
    _odometerController.dispose();
    _promisedController.dispose();
    _estimateController.dispose();
    _staffController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_uncertain) {
      final errors = _formKey.currentState!.validateGranularly();
      if (errors.isNotEmpty) {
        if (_estimateKey.currentState?.hasError == true ||
            _meterKey.currentState?.hasError == true) {
          _optional.expand();
          await Future<void>.delayed(ClassicMotion.effective(context, ClassicMotion.feedback));
        }
        final first = errors.first;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !first.mounted || !first.hasError) return;
          Scrollable.ensureVisible(first.context,
              alignment: .25,
              duration: ClassicMotion.effective(context, ClassicMotion.page),
              curve: ClassicMotion.easeOut);
        });
        return;
      }
    }
    if (!_uncertain && _fuelLevel == null) {
      setState(() => _errorMessage = AppLocalizations.of(context).text('needFuel'));
      return;
    }
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    if (!_uncertain && !await _reviewKnownVehicleOwner()) {
      if (mounted) setState(() => _submitting = false);
      return;
    }

    try {
      final input = _pendingInput ??= _formInput();
      if (_draftKey != null) {
        try {
          await _draftStore.write(
              _draftKey!, {'input': input.toJson(), 'pending': true, 'key': _idempotencyKey});
        } catch (_) {
          if (mounted) {
            setState(() {
              if (!_uncertain) _pendingInput = null;
              _errorMessage =
                  'Unable to save the submission on this device. Check storage and retry.';
            });
          }
          return;
        }
      }
      final created =
          await ref.read(apiClientProvider).createJob(input, idempotencyKey: _idempotencyKey);
      if (_draftKey != null) {
        try {
          await _draftStore.delete(_draftKey!);
        } catch (_) {/* A saved request can be safely replayed. */}
      }
      ref.invalidate(overviewProvider);
      ref.invalidate(openJobsProvider);
      if (mounted) Navigator.of(context).pop(created);
    } on ApiException catch (e) {
      if (e.statusCode >= 400 && e.statusCode < 500 && _draftKey != null && _pendingInput != null) {
        try {
          await _draftStore.write(_draftKey!,
              {'input': _pendingInput!.toJson(), 'pending': false, 'key': _idempotencyKey});
        } catch (_) {/* The stored request can be replayed and reviewed after restart. */}
      }
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode < 400 || e.statusCode >= 500;
        _errorMessage =
            _uncertain ? 'Could not confirm the check-in. Retry the same job.' : e.message;
        if (!_uncertain) {
          _pendingInput = null;
          _idempotencyKey = newOperationKey();
        }
      });
    } catch (_) {
      // An unexpected transport or decoding failure can occur after the
      // server accepted the request. Keep the original input and key locked
      // for an exact retry rather than allowing a second, different check-in.
      if (mounted) {
        setState(() {
          _uncertain = true;
          _errorMessage = 'Could not confirm the check-in. Retry the same job.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });
      }
    }
  }

  Future<bool> _reviewKnownVehicleOwner() async {
    final enteredName = _customerController.text.trim();
    if (enteredName.isEmpty || _sameCustomerName(enteredName, 'Walk-in customer')) {
      _confirmedDifferentCustomerOwnerId = null;
      return true;
    }
    final plate = normalizePlate(_plateController.text);
    try {
      final data = await ref.read(apiClientProvider).readStaff('vehicles/search', query: {
        'registration_exact': _plateController.text.trim(),
      });
      final rows = (data['vehicles'] as List? ?? const []).whereType<Map<dynamic, dynamic>>();
      Map<String, dynamic>? match;
      for (final row in rows) {
        final normalized = row['registrationNormalized']?.toString() ??
            normalizePlate(row['registrationDisplay']?.toString() ?? '');
        if (normalized == plate) {
          match = Map<String, dynamic>.from(row);
          break;
        }
      }
      if (match == null ||
          _sameCustomerName(enteredName, match['customerName']?.toString() ?? '')) {
        _confirmedDifferentCustomerOwnerId = null;
        return true;
      }
      final ownerId = match['customerId']?.toString();
      final ownerName = match['customerName']?.toString().trim();
      if (ownerId == null || ownerId.isEmpty || ownerName == null || ownerName.isEmpty) {
        setState(() => _errorMessage =
            'This registration already has a service record, but its owner could not be verified. Refresh the directory or ask an owner to review it.');
        return false;
      }
      if (!mounted) return false;
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Review vehicle owner'),
          content: Text(
              'This vehicle belongs to $ownerName. You entered $enteredName. Choose who to bill for this visit. Adding a customer here keeps the current owner on record.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, 'cancel'),
                child: const Text('Review details')),
            OutlinedButton(
                onPressed: () => Navigator.pop(context, 'owner'), child: Text('Use $ownerName')),
            FilledButton(
                onPressed: () => Navigator.pop(context, 'different'),
                child: const Text('Record different customer')),
          ],
        ),
      );
      if (!mounted || choice == null || choice == 'cancel') return false;
      if (choice == 'owner') {
        _customerController.text = ownerName;
        _confirmedDifferentCustomerOwnerId = null;
        return true;
      }
      _confirmedDifferentCustomerOwnerId = ownerId;
      return true;
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _errorMessage =
            'Could not verify the vehicle owner (${error.message}). Retry after checking branch access and connection.');
      }
      return false;
    } catch (_) {
      if (mounted) {
        setState(() =>
            _errorMessage = 'Could not verify the vehicle owner. Check the connection and retry.');
      }
      return false;
    }
  }

  bool _sameCustomerName(String first, String second) =>
      first.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase() ==
      second.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  CreateJobInput _formInput() => CreateJobInput(
        shopId: _shopId,
        registration: _plateController.text.trim().toUpperCase(),
        makeModel: _modelController.text.trim(),
        segment: _segment,
        customerName: _customerController.text.trim().isEmpty
            ? 'Walk-in customer'
            : _customerController.text.trim(),
        complaintSummary: _complaintController.text.trim(),
        estimatedTotalPaise: parseRupees(_estimateController.text)!,
        odometerKm: int.tryParse(_odometerController.text.trim()),
        fuelLevel: _fuelLevel!,
        promisedAt: _promisedDeadline?.toUtc().toIso8601String() ?? 'To be confirmed',
        belongings: _belongings.toList(),
        assignedStaffName: _staffController.text.trim(),
        appointmentId: _appointmentId,
        confirmedDifferentCustomerOwnerId: _confirmedDifferentCustomerOwnerId,
      );

  Future<void> _saveDraft() async {
    if (_draftKey == null) {
      setState(
          () => _errorMessage = 'Draft storage is unavailable. Load your account and try again.');
      return;
    }
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      await _draftStore.write(_draftKey!, {
        'fields': {
          'shopId': _shopId,
          'registration': _plateController.text,
          'makeModel': _modelController.text,
          'customerName': _customerController.text,
          'complaint': _complaintController.text,
          'estimate': _estimateController.text,
          'odometer': _odometerController.text,
          'fuelLevel': _fuelLevel,
          'segment': _segment,
          'staff': _staffController.text,
          'belongings': _belongings.toList(),
          'promisedAt': _promisedDeadline?.toUtc().toIso8601String(),
          if (_appointmentId != null) 'appointmentId': _appointmentId,
        }
      });
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(
            () => _errorMessage = 'Unable to save the draft. Check device storage and try again.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _selectPromise() async {
    final now =
        ref.read(appConfigProvider).useSyntheticData ? DateTime(2026, 12, 12) : DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _promisedDeadline ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_promisedDeadline ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      _promisedDeadline = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      _promisedController.text = DateFormat('d MMM yyyy, h:mm a').format(_promisedDeadline!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context).text;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.jobs);
    if (_loadingDraft) return const Center(child: CircularProgressIndicator());
    if (_uncertain) {
      return PopScope(
        canPop: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_errorMessage ?? 'Could not confirm the check-in.'),
            const SizedBox(height: 16),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? 'Retrying…' : 'Retry check-in')),
          ]),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('intakeTitle'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: ClassicColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: _submitting ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (widget.prefillRegistration != null ||
                  widget.prefillCustomerName != null ||
                  widget.prefillComplaint != null ||
                  _appointmentId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _savedDraftRestored
                        ? (_appointmentId == null
                            ? 'This saved job will be separate from the booking.'
                            : 'Check the saved details before linking this job to its booking.')
                        : 'Check the booking details before creating the job card.',
                    style: const TextStyle(color: ClassicColors.muted),
                  ),
                ),
              const SizedBox(height: 12),
              if (widget.branches.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: _shopId,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: InputDecoration(labelText: t('chooseShop')),
                  items: widget.branches
                      .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
                      .toList(),
                  onChanged: _submitting || _appointmentId != null
                      ? null
                      : (v) {
                          if (v != null && v != _shopId) {
                            setState(() {
                              _shopId = v;
                              _staffController.clear();
                            });
                          }
                        },
                ),
                if (_appointmentId != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Use the shop where the booking was made.',
                        style: TextStyle(color: ClassicColors.muted)),
                  ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _plateController,
                enabled: !_submitting,
                onChanged: (_) => _confirmedDifferentCustomerOwnerId = null,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: t('registrationField'),
                  hintText: 'MH02 DK 4281',
                ),
                validator: (val) {
                  final norm = normalizePlate(val ?? '');
                  if (norm.length < 4) {
                    return t('needPlate');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                enabled: !_submitting,
                controller: _modelController,
                decoration: InputDecoration(
                  labelText: t('modelField'),
                  hintText: 'Maruti Suzuki Swift',
                ),
                validator: (val) => (val == null || val.trim().length < 2) ? t('needModel') : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                itemHeight: null,
                initialValue: _segment,
                decoration: InputDecoration(labelText: t('typeField')),
                items: [
                  for (final type in vehicleTypes.entries)
                    DropdownMenuItem(value: type.key, child: Text(type.value))
                ],
                onChanged: _submitting
                    ? null
                    : (v) {
                        if (v != null) setState(() => _segment = v);
                      },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _customerController,
                enabled: !_submitting,
                onChanged: (_) => _confirmedDifferentCustomerOwnerId = null,
                decoration: InputDecoration(
                  labelText: t('nameField'),
                  hintText: t('walkIn'),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _complaintController,
                enabled: !_submitting,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: t('workField'),
                  hintText: t('exampleWork'),
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? t('needWork') : null,
              ),
              const SizedBox(height: 12),
              Text(
                t('fuelField'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: ['Empty', '1/4', '1/2', '3/4', 'Full']
                    .map(
                      (level) => ChoiceChip(
                        label: Text(switch (level) {
                          'Full' => t('fuelFull'),
                          'Empty' => t('fuelEmpty'),
                          _ => level
                        }),
                        showCheckmark: false,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                        chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                        selected: _fuelLevel == level,
                        selectedColor: areaStyle.accent,
                        labelStyle: TextStyle(
                            color: _fuelLevel == level ? Colors.white : ClassicColors.muted),
                        onSelected: _submitting ? null : (_) => setState(() => _fuelLevel = level),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              ExpansionTile(
                  controller: _optional,
                  initiallyExpanded: _savedDraftRestored,
                  maintainState: true,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 12, bottom: 10),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  title:
                      Text(t('optionalJob'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(t('optionalHint'),
                      style: const TextStyle(fontSize: 13, color: ClassicColors.muted)),
                  children: [
                    ShopStaffPicker(
                        key: ValueKey(_shopId),
                        shopId: _shopId,
                        controller: _staffController,
                        enabled: !_submitting),
                    const SizedBox(height: 16),
                    TextFormField(
                      enabled: !_submitting,
                      controller: _promisedController,
                      readOnly: true,
                      onTap: _submitting ? null : _selectPromise,
                      decoration: InputDecoration(
                        labelText: 'Delivery date & time',
                        hintText: 'Select date and time',
                        suffixIcon: _promisedDeadline == null
                            ? const Icon(Icons.event)
                            : IconButton(
                                tooltip: 'Clear promised delivery',
                                onPressed: _submitting
                                    ? null
                                    : () => setState(() {
                                          _promisedDeadline = null;
                                          _promisedController.clear();
                                        }),
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      enabled: !_submitting,
                      key: _estimateKey,
                      controller: _estimateController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Estimate (₹)',
                      ),
                      validator: (val) {
                        final parsed = parseRupees(val ?? '');
                        if (parsed == null || parsed > 100000000) {
                          return 'Enter up to ₹10,00,000.';
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      enabled: !_submitting,
                      key: _meterKey,
                      controller: _odometerController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Meter reading (km)',
                        hintText: '42180',
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) return null;
                        final number = int.tryParse(value.trim());
                        if (number == null || number < 0 || number > 2000000) {
                          return 'Enter a valid meter reading.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Items left in the vehicle',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: _allBelongings
                          .map(
                            (item) => FilterChip(
                              label: Text(item),
                              chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                              selected: _belongings.contains(item),
                              selectedColor: areaStyle.tint,
                              labelStyle: TextStyle(
                                  color: _belongings.contains(item)
                                      ? areaStyle.accent
                                      : ClassicColors.muted),
                              onSelected: _submitting
                                  ? null
                                  : (checked) => setState(() {
                                        if (checked) {
                                          _belongings.add(item);
                                        } else {
                                          _belongings.remove(item);
                                        }
                                      }),
                            ),
                          )
                          .toList(),
                    ),
                  ]),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ClassicColors.dangerPale,
                    borderRadius: BorderRadius.circular(ClassicRadii.control),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      color: ClassicColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (_draftKey != null)
                OutlinedButton(
                    onPressed: _submitting || _draftReadFailed ? null : _saveDraft,
                    child: Text(t('saveDraft'))),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
                onPressed: _submitting || _draftReadFailed ? null : _submit,
                child: Text(_submitting ? t('savingCard') : t('saveCard')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
