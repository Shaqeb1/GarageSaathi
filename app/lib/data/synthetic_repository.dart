import 'dart:async';

import '../core/format/indian_format.dart';
import 'api_client.dart';
import 'demo_journal_store.dart';
import 'models.dart';

part 'synthetic_repository_domains.dart';
part 'synthetic_repository_customer_ops.dart';
part 'synthetic_repository_sales.dart';
part 'synthetic_repository_inventory.dart';
part 'synthetic_repository_relations.dart';
part 'synthetic_repository_staff_records.dart';
part 'synthetic_repository_workshop_records.dart';
part 'synthetic_repository_vehicle_history.dart';
part 'synthetic_repository_external_purchases.dart';

/// Local preview repository for safely exercising supported workflows without
/// contacting the connected branch API. Unsupported routes fail explicitly.
class SyntheticWorkshopRepository implements ClassicApiClient {
  SyntheticWorkshopRepository({
    bool startAsOwner = true,
    DemoJournalStore? persistenceStore,
    void Function(Object? error)? onPersistenceErrorChanged,
  })  : _isOwner = startAsOwner,
        _persistenceStore = persistenceStore,
        _onPersistenceErrorChanged = onPersistenceErrorChanged,
        _demoHydrated = persistenceStore == null {
    _seed();
    _initializeDemoStores();
  }

  final DemoJournalStore? _persistenceStore;
  final void Function(Object? error)? _onPersistenceErrorChanged;
  bool _isOwner;
  String _managerShopId = 'shop_1';
  String _demoSelectedShopId = 'shop_1';
  String _demoLocaleCode = 'en';
  String _demoPresetName = 'workshop_day';
  final List<Map<String, Object?>> _demoJournalEntries = [];
  bool _demoHydrated;
  bool _demoRehydrating = false;
  bool _demoJournalDirty = false;
  int _demoJournalRevision = 0;
  Future<void>? _demoHydration;
  Object? _demoPersistenceError;

  bool get isOwner => _isOwner;
  String get demoSelectedShopId => _demoSelectedShopId;
  String get demoLocaleCode => _demoLocaleCode;
  String get demoPresetName => _demoPresetName;
  Object? get demoPersistenceError => _demoPersistenceError;

  void _setDemoPersistenceError(Object? error) {
    _demoPersistenceError = error;
    _onPersistenceErrorChanged?.call(error);
  }

  String get managerShopId => _managerShopId;

  void setManagerShopId(String shopId) {
    if (!_branches.any((branch) => branch.id == shopId)) {
      throw ArgumentError.value(shopId, 'shopId', 'Choose an existing branch.');
    }
    final previous = _managerShopId;
    _managerShopId = shopId;
    if (!_isOwner && _demoSelectedShopId == previous) _demoSelectedShopId = shopId;
    _scheduleDemoScenarioSave();
  }

  void setDemoSelectedShopId(String shopId) {
    if (shopId != 'all' && !_branches.any((branch) => branch.id == shopId)) {
      throw ArgumentError.value(shopId, 'shopId', 'Choose an existing branch.');
    }
    if (!_isOwner && shopId != _managerShopId) {
      throw ArgumentError.value(shopId, 'shopId', 'Choose the assigned manager branch.');
    }
    _demoSelectedShopId = shopId;
    _scheduleDemoScenarioSave();
  }

  void setDemoLocaleCode(String localeCode) {
    if (!const {'en', 'hi'}.contains(localeCode)) {
      throw ArgumentError.value(localeCode, 'localeCode', 'Choose a supported demo language.');
    }
    _demoLocaleCode = localeCode;
    _scheduleDemoScenarioSave();
  }

  void setDemoPresetName(String presetName) {
    const presets = {
      'workshop_day',
      'branch_handover',
      'report_pagination',
      'lower_volume',
      'no_data',
      'branch_denied',
      'lost_save_ack',
    };
    if (!presets.contains(presetName)) {
      throw ArgumentError.value(presetName, 'presetName', 'Choose a supported demo preset.');
    }
    _demoPresetName = presetName;
    _scheduleDemoScenarioSave();
  }

  /// Loads and replays this device's local demo journal before the app opens
  /// synthetic routes. Production repository data is stored elsewhere.
  Future<void> restoreDemoState() => _ensureDemoHydrated();

  Future<void> retryDemoPersistence() async {
    if (!_demoHydrated) {
      await _ensureDemoHydrated();
    } else if (_demoJournalDirty) {
      await _flushDemoJournal();
    }
  }

  String get managerActorName =>
      "${_branches.firstWhere((branch) => branch.id == _managerShopId).name.split(' · ').first} Lead";

  Future<void> _ensureDemoHydrated() async {
    if (_demoRehydrating) return;
    if (_demoHydrated) {
      if (_demoJournalDirty) await _flushDemoJournal();
      return;
    }
    final pending = _demoHydration;
    if (pending != null) return pending;
    final hydration = _hydrateDemoJournal();
    _demoHydration = hydration;
    try {
      await hydration;
    } catch (_) {
      _demoHydration = null;
      rethrow;
    }
  }

  Future<void> _hydrateDemoJournal() async {
    final store = _persistenceStore;
    if (store == null) {
      _demoHydrated = true;
      return;
    }
    final snapshot = await store.load();
    _demoJournalEntries
      ..clear()
      ..addAll(snapshot.entries.map((entry) => Map<String, Object?>.from(entry)));
    final metadata = snapshot.metadata;
    final persistedOwner = metadata['isOwner'];
    final persistedManager = metadata['managerShopId'];
    final persistedSelected = metadata['selectedShopId'];
    final persistedLocale = metadata['localeCode'];
    final persistedPreset = metadata['presetName'];
    final persistedFailure = metadata['nextFailureMode'];
    if (persistedOwner != null && persistedOwner is! bool) {
      throw const FormatException('The local demo role setting is invalid.');
    }
    if (persistedManager != null && (persistedManager is! String || !_branches.any((branch) => branch.id == persistedManager))) {
      throw const FormatException('The local demo manager branch is invalid.');
    }
    if (persistedSelected != null &&
        (persistedSelected is! String || (persistedSelected != 'all' && !_branches.any((branch) => branch.id == persistedSelected)))) {
      throw const FormatException('The local demo selected branch is invalid.');
    }
    if (persistedLocale != null && (persistedLocale is! String || !const {'en', 'hi'}.contains(persistedLocale))) {
      throw const FormatException('The local demo language setting is invalid.');
    }
    if (persistedPreset != null &&
        (persistedPreset is! String || !const {'workshop_day', 'branch_handover', 'report_pagination', 'lower_volume', 'no_data', 'branch_denied', 'lost_save_ack'}.contains(persistedPreset))) {
      throw const FormatException('The local demo preset setting is invalid.');
    }
    if (persistedFailure != null &&
        (persistedFailure is! String || !const {'none', 'slow_next_read', 'lost_save_ack_after_commit', 'stale_next_write', 'deny_next_write'}.contains(persistedFailure))) {
      throw const FormatException('The local demo failure setting is invalid.');
    }
    _isOwner = persistedOwner as bool? ?? true;
    _managerShopId = persistedManager as String? ?? 'shop_1';
    _demoSelectedShopId = persistedSelected as String? ?? 'shop_1';
    if (!_isOwner) _demoSelectedShopId = _managerShopId;
    _demoLocaleCode = persistedLocale as String? ?? 'en';
    _demoPresetName = persistedPreset as String? ?? 'workshop_day';
    _nextDemoFailure = persistedFailure as String? ?? 'none';

    _demoRehydrating = true;
    final finalOwner = _isOwner;
    final finalManagerShop = _managerShopId;
    try {
      for (final entry in _demoJournalEntries) {
        final kind = entry['kind'];
        final wrapped = entry['payload'];
        if (kind is! String || wrapped is! Map) {
          throw const FormatException('A local demo journal entry is malformed.');
        }
        final actorOwner = wrapped['actorIsOwner'];
        final actorManager = wrapped['actorManagerShopId'];
        final data = wrapped['data'];
        if ((actorOwner != null && actorOwner is! bool) ||
            (actorManager != null && (actorManager is! String || !_branches.any((branch) => branch.id == actorManager))) ||
            data is! Map) {
          throw const FormatException('A local demo journal actor or payload is invalid.');
        }
        _isOwner = actorOwner as bool? ?? true;
        _managerShopId = actorManager as String? ?? 'shop_1';
        await _replayDemoJournalEntry(kind, Map<String, Object?>.from(data));
      }
    } finally {
      _isOwner = finalOwner;
      _managerShopId = finalManagerShop;
      _demoRehydrating = false;
    }
    _demoHydrated = true;
    _setDemoPersistenceError(null);
  }

  Future<void> _replayDemoJournalEntry(String kind, Map<String, Object?> data) async {
    switch (kind) {
      case 'writeStaff':
        await writeStaff(
          data['path'] as String,
          body: Map<String, Object?>.from(data['body'] as Map),
          idempotencyKey: data['idempotencyKey'] as String,
        );
        break;
      case 'createJob':
        await createJob(CreateJobInput.fromJson(Map<String, dynamic>.from(data['input'] as Map)),
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'updateJobStage':
        await updateJobStage(
          jobId: data['jobId'] as String,
          stage: data['stage'] as String,
          note: data['note'] as String?,
          expectedRevision: (data['expectedRevision'] as num?)?.toInt(),
          idempotencyKey: data['idempotencyKey'] as String,
        );
        break;
      case 'issueJobInvoice':
        await issueJobInvoice(jobId: data['jobId'] as String, description: data['description'] as String,
            totalPaise: (data['totalPaise'] as num).toInt(), idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'jobPayments':
        await _recordDemoJobPayments(data['jobId'] as String,
            _demoTendersFromJson(data['tenders'] as List),
            data['idempotencyKey'] as String);
        break;
      case 'createWash':
        final input = data['input'] as Map;
        await createWash(CreateWashInput(
          shopId: input['shopId'] as String, registration: input['registration'] as String,
          segment: input['segment'] as String, packageName: input['packageName'] as String,
          assignedWasher: input['assignedWasher'] as String, amountPaise: (input['amountPaise'] as num).toInt(),
          paymentMode: input['paymentMode'] as String,
          addOns: (input['addOns'] as List? ?? const []).map((row) => Map<String, Object?>.from(row as Map)).toList(),
          catalogPackage: input['catalogPackage'] == null ? null : Map<String, Object?>.from(input['catalogPackage'] as Map),
          repairJobId: input['repairJobId'] as String?, billingChoice: input['billingChoice'] as String? ?? 'SEPARATE',
          complimentaryReason: input['complimentaryReason'] as String? ?? '',
        ), idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'washPayment':
        await recordWashPayment(washId: data['washId'] as String,
            tenders: _demoTendersFromJson(data['tenders'] as List),
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'assignWasher':
        await assignWasher(washId: data['washId'] as String, assignedWasher: data['assignedWasher'] as String,
            expectedWasher: data['expectedWasher'] as String, idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'advanceWashStage':
        await advanceWashStage(data['washId'] as String, expectedStageIndex: (data['expectedStageIndex'] as num).toInt(),
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'adjustStock':
        await adjustStock(partId: data['partId'] as String, delta: (data['delta'] as num).toDouble(),
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'cashExpense':
        await logCashExpense(shopId: data['shopId'] as String, amountPaise: (data['amountPaise'] as num).toInt(),
            description: data['description'] as String, isOwnerPickup: data['isOwnerPickup'] as bool,
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'cashClosing':
        await saveCashClosing(shopId: data['shopId'] as String, businessDate: data['businessDate'] as String,
            countedPaise: (data['countedPaise'] as num).toInt(), note: data['note'] as String?,
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'dueCollection':
        await collectUdhar(dueId: data['dueId'] as String, mode: data['mode'] as String,
            amountPaise: (data['amountPaise'] as num).toInt(), idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'createPrice':
        await createPrice(body: Map<String, Object?>.from(data['body'] as Map), idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'changePrice':
        await changePrice(id: data['id'] as String, body: Map<String, Object?>.from(data['body'] as Map),
            idempotencyKey: data['idempotencyKey'] as String);
        break;
      case 'saveWorkshopRecord':
        await saveWorkshopRecord(
          jobId: data['jobId'] as String,
          path: data['path'] as String,
          body: Map<String, Object?>.from(data['body'] as Map),
          idempotencyKey: data['idempotencyKey'] as String,
        );
        break;
      default:
        throw FormatException('The local demo journal action "$kind" is not supported.');
    }
  }

  List<PaymentTender> _demoTendersFromJson(List<dynamic> rows) => rows.map((row) {
        final data = Map<String, dynamic>.from(row as Map);
        return PaymentTender(
          mode: data['mode'] as String,
          amountPaise: (data['amountPaise'] as num).toInt(),
          reference: data['reference'] as String? ?? '',
        );
      }).toList();

  Map<String, Object?> _demoScenarioSnapshot() => {
        'isOwner': _isOwner,
        'managerShopId': _managerShopId,
        'selectedShopId': _demoSelectedShopId,
        'localeCode': _demoLocaleCode,
        'presetName': _demoPresetName,
        'nextFailureMode': _nextDemoFailure,
      };

  Future<void> _flushDemoJournal() async {
    if (_demoRehydrating || _persistenceStore == null || !_demoJournalDirty) return;
    final revision = _demoJournalRevision;
    try {
      await _persistenceStore.save(_demoJournalEntries, metadata: _demoScenarioSnapshot());
      _demoJournalDirty = revision != _demoJournalRevision;
      _setDemoPersistenceError(null);
      if (_demoJournalDirty) await _flushDemoJournal();
    } catch (error) {
      _setDemoPersistenceError(error);
      rethrow;
    }
  }

  Future<void> _recordDemoMutation(String kind, Map<String, Object?> data) async {
    if (_demoRehydrating || _persistenceStore == null) return;
    final requestKey = data['idempotencyKey'];
    if (requestKey is String && requestKey.isNotEmpty) {
      final prior = _demoJournalEntries.where((entry) {
        if (entry['kind'] != kind) return false;
        final payload = entry['payload'];
        final priorData = payload is Map ? payload['data'] : null;
        if (priorData is! Map || priorData['idempotencyKey'] != requestKey) return false;
        if (kind == 'writeStaff') return priorData['path'] == data['path'];
        if (kind == 'saveWorkshopRecord') {
          return priorData['jobId'] == data['jobId'] && priorData['path'] == data['path'];
        }
        return true;
      }).firstOrNull;
      if (prior != null) {
        final wrapped = prior['payload'] as Map;
        final priorData = Map<String, Object?>.from(wrapped['data'] as Map);
        if (_canonicalDemoValue(priorData) != _canonicalDemoValue(data)) {
          throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
        }
        await _flushDemoJournal();
        return;
      }
    }
    _demoJournalEntries.add({
      'kind': kind,
      'payload': {
        'actorIsOwner': _isOwner,
        'actorManagerShopId': _managerShopId,
        'data': Map<String, Object?>.from(data),
      },
    });
    _demoJournalRevision++;
    _demoJournalDirty = true;
    await _flushDemoJournal();
  }

  void _scheduleDemoScenarioSave() {
    if (_persistenceStore == null || !_demoHydrated || _demoRehydrating) return;
    _demoJournalRevision++;
    _demoJournalDirty = true;
    unawaited(_flushDemoJournal().catchError((Object _) {}));
  }
  void _initializeDemoStores() {
    // Seed related records eagerly so opening a job, report, or linked workflow
    // first always starts from the same connected offline scenario.
    if (_customerOpsState.followups.isEmpty ||
        _operationalState.tools.isEmpty ||
        _salesDemoState.sales.isEmpty ||
        _inventoryDemoState.movementsByItem.isEmpty ||
        _relationsDemoState.fleets.isEmpty ||
        _staffRecordsDemoState.attendance.isEmpty ||
        _workshopRecordsState.tasks.isEmpty) {
      throw StateError('The local preview fixtures did not initialize.');
    }
  }

  /// Restores the bundled local preview to its deterministic starting data.
  /// Reset returns to the Shop 1 owner workspace, retaining the language.
  Future<void> resetDemoData() async {
    await _persistenceStore?.clear();
    _operationalDemoStates[this] = null;
    _customerOpsStates[this] = null;
    _salesDemoStates[this] = null;
    _inventoryDemoStates[this] = null;
    _resetRelationsDemo();
    _resetStaffRecordsDemo();
    _resetVehicleHistoryDemo();
    _resetExternalPurchaseDemo();
    _washPaymentSignatures.clear();
    _washPayments.clear();
    _washCreationKeys.clear();
    _washAssignmentWrites.clear();
    _washStageWrites.clear();
    _workshopRecordKeys.clear();
    _jobCreationKeys.clear();
    _jobStageWrites.clear();
    _jobPaymentWrites.clear();
    _jobInvoiceWrites.clear();
    _cashExpenseWrites.clear();
    _cashClosingWrites.clear();
    _dueCollectionWrites.clear();
    _openingDues.clear();
    _openingDuePayments.clear();
    _openingDueWrites.clear();
    _paymentReversalWrites.clear();
    _workshopRecordSignatures.clear();
    _pricing.clear();
    _nextPriceId = 0;
    _demoClockTick = 0;
    _nextDemoSequence = 0;
    _isOwner = true;
    _managerShopId = 'shop_1';
    _demoSelectedShopId = 'shop_1';
    _demoPresetName = 'workshop_day';
    _nextDemoFailure = 'none';
    _demoJournalEntries.clear();
    _demoJournalRevision++;
    _demoJournalDirty = false;
    _demoHydrated = true;
    _demoHydration = null;
    _setDemoPersistenceError(null);
    _seed();
    _initializeDemoStores();
    if (_persistenceStore != null) {
      _demoJournalDirty = true;
      await _flushDemoJournal();
    }
  }
  @override
  Future<Map<String, dynamic>> readStaff(String path, {Map<String, String>? query}) async {
    await _ensureDemoHydrated();
    if (!_demoRehydrating && _nextDemoFailure == 'slow_next_read') {
      _nextDemoFailure = 'none';
      _scheduleDemoScenarioSave();
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isNotEmpty && parts.first == 'opening-dues') {
      return _readOpeningDuesDemo(parts, query);
    }
    final workshopRecords = await _readWorkshopRecordsDemo(path, query);
    if (workshopRecords != null) return workshopRecords;
    final relations = await _readRelationsDemo(path, query);
    if (relations != null) return relations;
    final staffRecords = await _readStaffRecordsDemo(path, query);
    if (staffRecords != null) return staffRecords;
    final vehicleHistory = await _readVehicleHistoryDemo(path, query);
    if (vehicleHistory != null) return vehicleHistory;
    final externalPurchases = await _readExternalPurchasesDemo(path, query);
    if (externalPurchases != null) return externalPurchases;
    final operational = await _readOperationalDemo(path, query);
    if (operational != null) return operational;
    final sales = await _readSalesDemo(path, query);
    if (sales != null) return sales;
    final inventory = await _readInventoryDemo(path, query);
    if (inventory != null) return inventory;
    if (parts.isEmpty || !const {'customers', 'vehicles'}.contains(parts.first)) {
      throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'Staff management requires the connected backend.');
    }
    // The intake lookup is the same shared vehicle lookup used by the API,
    // rather than the branch-scoped directory below.
    if (parts.length == 2 && parts[0] == 'vehicles' && parts[1] == 'search') {
      final exact = normalizePlate(query?['registration_exact'] ?? '');
      if (exact.length < 4) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid registration.');
      }
      final sharedJobs = _visibleDemoJobs(_jobs.where((job) => _isOwner || job.shopId == _managerShopId)).toList()
        ..sort((a, b) => b.businessDate.compareTo(a.businessDate));
      final matches = _directoryVehicles(sharedJobs).where(
        (row) => normalizePlate(row['registrationDisplay'] as String) == exact,
      );
      return {'vehicles': matches.take(1).toList()};
    }
    final requestedShopValue = query?['shopId']?.trim();
    final requestedShop = requestedShopValue == null || requestedShopValue.isEmpty ? null : requestedShopValue;
    if (!_isOwner && requestedShop != null && requestedShop != _managerShopId) {
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the requested branch.');
    }
    final scope = _isOwner ? (requestedShop ?? 'all') : _managerShopId;
    final jobs = _visibleDemoJobs(_jobs.where((job) => _matchesShop(job.shopId, scope))).toList()
      ..sort((a, b) {
        final date = b.businessDate.compareTo(a.businessDate);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    final customers = _directoryCustomers(jobs);
    final vehicles = _directoryVehicles(jobs);
    final resource = parts.first;
    if (parts.length == 1) {
      final rawLimit = int.tryParse(query?['limit'] ?? '') ?? 50;
      final limit = rawLimit > 0 ? rawLimit.clamp(1, 100).toInt() : 50;
      final rawOffset = int.tryParse(query?['offset'] ?? '') ?? 0;
      final offset = rawOffset.clamp(0, 1000000).toInt();
      final term = (query?['q'] ?? '').trim().toUpperCase();
      final normalizedTerm = normalizePlate(query?['q'] ?? '');
      if (resource == 'customers') {
        final matched = customers.where((row) => term.isEmpty ||
            (row['name'] as String).toUpperCase().contains(term) ||
            vehicles.any((vehicle) => vehicle['customerId'] == row['id'] &&
                normalizedTerm.isNotEmpty && normalizePlate(vehicle['registrationDisplay'] as String).contains(normalizedTerm))).toList();
        final rows = matched.skip(offset).take(limit + 1).toList();
        return {'customers': rows.take(limit).map((row) => <String, dynamic>{
          'id': row['id'], 'name': row['name'], 'vehicleCount': row['vehicleCount'],
          'totalVisits': row['totalVisits'], 'lastVisitDate': row['lastVisitDate'],
        }).toList(), 'page': {'limit': limit, 'offset': offset, 'hasMore': rows.length > limit}};
      }
      final matched = vehicles.where((row) => term.isEmpty ||
          (normalizedTerm.isNotEmpty && normalizePlate(row['registrationDisplay'] as String).contains(normalizedTerm)) ||
          (row['makeModel'] as String).toUpperCase().contains(term) ||
          (row['customerName'] as String).toUpperCase().contains(term)).toList();
      final rows = matched.skip(offset).take(limit + 1).toList();
      return {'vehicles': rows.take(limit).map((row) => <String, dynamic>{
        'id': row['id'], 'registrationDisplay': row['registrationDisplay'], 'makeModel': row['makeModel'],
        'segment': row['segment'], 'fuelType': row['fuelType'], 'transmission': row['transmission'],
        'lastOdometerKm': row['lastOdometerKm'], 'customerId': row['customerId'],
        'customerName': row['customerName'], 'totalVisits': row['totalVisits'], 'lastVisitDate': row['lastVisitDate'],
      }).toList(), 'page': {'limit': limit, 'offset': offset, 'hasMore': rows.length > limit}};
    }
    if ((parts.length != 2 && parts.length != 3) || parts[1].isEmpty) {
      throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'Staff management requires the connected backend.');
    }
    final id = parts[1];
    if (parts.length == 3 && resource == 'vehicles') {
      final vehicle = vehicles.where((row) => row['id'] == id).firstOrNull;
      if (vehicle == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle not found.');
      if (parts[2] == 'odometer-history') {
        return {
        'history': const <Map<String, dynamic>>[], 'corrections': const <Map<String, dynamic>>[],
        'page': {'limit': 100, 'offset': 0, 'hasMore': false},
        'correctionsPage': {'limit': 50, 'offset': 0, 'hasMore': false},
      };
      }
      if (parts[2] == 'ownership-history') {
        return {
        'ownershipRevision': 0, 'history': const <Map<String, dynamic>>[],
        'page': {'limit': 50, 'offset': 0, 'hasMore': false},
      };
      }
      throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'This vehicle history is unavailable in demo data.');
    }
    if (resource == 'customers') {
      final customer = customers.where((row) => row['id'] == id).firstOrNull;
      if (customer == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Customer not found.');
      return {'customer': {
        'id': customer['id'], 'name': customer['name'],
        'vehicles': vehicles.where((row) => row['customerId'] == id).map((row) => {
          'id': row['id'], 'registrationDisplay': row['registrationDisplay'],
          'makeModel': row['makeModel'], 'segment': row['segment'], 'fuelType': row['fuelType'],
          'transmission': row['transmission'], 'lastOdometerKm': row['lastOdometerKm'],
          'totalVisits': row['totalVisits'], 'lastVisitDate': row['lastVisitDate'],
          'isCurrentOwner': true, 'currentOwnerName': customer['name'],
        }).toList(),
      }};
    }
    final vehicle = vehicles.where((row) => row['id'] == id).firstOrNull;
    if (vehicle == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle not found.');
    final allVisits = jobs.where((job) => job.id == vehicle['representativeJobId'] ||
        (job.shopId == vehicle['shopId'] && job.registrationDisplay == vehicle['registrationDisplay'])).toList()
      ..sort((a, b) {
        final date = b.businessDate.compareTo(a.businessDate);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    final visitOffset = (int.tryParse(query?['visitOffset'] ?? '') ?? 0).clamp(0, 1000000).toInt();
    final visitLimitRaw = int.tryParse(query?['visitLimit'] ?? '') ?? 50;
    final visitLimit = visitLimitRaw > 0 ? visitLimitRaw.clamp(1, 100).toInt() : 50;
    final visitRows = allVisits.skip(visitOffset).take(visitLimit + 1).toList();
    return {'vehicle': {
      for (final key in const ['id', 'registrationDisplay', 'makeModel', 'segment', 'fuelType', 'transmission', 'lastOdometerKm', 'customerId', 'customerName', 'totalVisits', 'lastVisitDate']) key: vehicle[key],
      'visits': visitRows.take(visitLimit).map((job) => {'jobId': job.id, 'jobNumber': job.jobNumber, 'shopId': job.shopId,
        'shopName': job.shopId, 'businessDate': job.businessDate, 'stage': job.stage}).toList(),
      'visitsPage': {'limit': visitLimit, 'offset': visitOffset, 'hasMore': visitRows.length > visitLimit},
    }};
  }

  Map<String, dynamic> _readOpeningDuesDemo(List<String> parts, Map<String, String>? query) {
    if (parts.length == 1) {
      final requested = query?['shop_id']?.trim();
      if (!_isOwner && requested != null && requested.isNotEmpty && requested != _managerShopId) {
        throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the requested branch.');
      }
      final scope = _isOwner ? (requested == null || requested.isEmpty ? 'all' : requested) : _managerShopId;
      if (scope != 'all' && !_branches.any((branch) => branch.id == scope)) {
        throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Choose an accessible branch.');
      }
      final dues = _openingDues.values
          .where((due) => _matchesShop(due['shopId'] as String, scope))
          .map((due) => {
                ...due,
                'balancePaise': _openingDueBalance(due['id'] as String),
              })
          .toList()
        ..sort((a, b) => (b['businessDate'] as String).compareTo(a['businessDate'] as String));
      return {'dues': dues};
    }
    if (parts.length == 3 && parts[2] == 'payments') {
      final due = _openingDues[parts[1]];
      if (due == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Opening balance not found.');
      if (!_isOwner && due['shopId'] != _managerShopId) {
        throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the requested branch.');
      }
      final payments = (_openingDuePayments[parts[1]] ?? const <Map<String, dynamic>>[])
          .map((payment) => {
                'id': payment['id'],
                'mode': payment['mode'],
                'amountPaise': payment['amountPaise'],
                'reference': payment['reference'],
                'collectedAt': payment['collectedAt'],
                'isReversed': payment['isReversed'] == true ? 1 : 0,
                'reversalReason': payment['reversalReason'],
                'reversedBusinessDate': payment['reversedBusinessDate'],
              })
          .toList();
      return {'payments': payments};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Opening balance history not found.');
  }

  Future<Map<String, dynamic>?> _writeOpeningDuesDemo(
    String path,
    Map<String, Object?> body,
    String idempotencyKey,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || (parts.first != 'opening-dues' && parts.first != 'payments')) return null;
    if (parts.first == 'payments' &&
        !(parts.length == 4 && parts[1] == 'opening' && parts[3] == 'reverse')) {
      return null;
    }
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A valid request key is required.');
    }
    if (parts.length == 1 && parts.first == 'opening-dues') {
      if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only an owner can enter opening balances.');
      final shopId = '${body['shopId'] ?? ''}'.trim();
      final customerName = '${body['customerName'] ?? ''}'.trim();
      final registration = '${body['registration'] ?? ''}'.trim().toUpperCase();
      final note = '${body['note'] ?? ''}'.trim();
      final amountPaise = body['amountPaise'];
      if (!_branches.any((branch) => branch.id == shopId) || customerName.isEmpty || customerName.length > 80 ||
          registration.length > 18 || note.length > 200 || amountPaise is! int || amountPaise < 1 || amountPaise > 100000000) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a branch, customer name and valid positive balance.');
      }
      final normalizedBody = <String, Object?>{
        'shopId': shopId,
        'customerName': customerName,
        'registration': registration,
        'amountPaise': amountPaise,
        'note': note,
      };
      final routeKey = 'POST:/opening-dues:$idempotencyKey';
      if (_openingDueReplay(routeKey, normalizedBody)) return {'replayed': true};
      final id = _nextDemoId('opening_due');
      const businessDate = '2026-12-12';
      _openingDues[id] = {
        'id': id,
        'shopId': shopId,
        'customerName': customerName,
        'registration': registration,
        'amountPaise': amountPaise,
        'businessDate': businessDate,
        'note': note,
      };
      _openingDuePayments[id] = [];
      _openingDueWrites[routeKey] = _canonicalDemoValue(normalizedBody);
      _syncOpeningDueItem(id);
      return {'id': id};
    }
    if (parts.length == 3 && parts.first == 'opening-dues' && parts[2] == 'payments') {
      final due = _openingDues[parts[1]];
      if (due == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Opening balance not found.');
      if (!_isOwner && due['shopId'] != _managerShopId) {
        throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the requested branch.');
      }
      final rawTenders = body['tenders'];
      if (rawTenders is! List || rawTenders.isEmpty || rawTenders.length > 4) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add one or more valid payment amounts.');
      }
      final tenders = <PaymentTender>[];
      for (final raw in rawTenders) {
        if (raw is! Map) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter valid payment details.');
        final mode = raw['mode'];
        final amount = raw['amountPaise'];
        final reference = '${raw['reference'] ?? ''}'.trim();
        if (mode is! String || !const {'CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER'}.contains(mode) ||
            amount is! int || amount <= 0 || amount > 100000000 || reference.length > 100) {
          throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter valid payment details.');
        }
        tenders.add(PaymentTender(mode: mode, amountPaise: amount, reference: reference));
      }
      final tenderJson = tenders.map((tender) => tender.toJson()).toList();
      final paymentBody = <String, Object?>{'tenders': tenderJson};
      final routeKey = 'POST:/opening-dues/${parts[1]}/payments:$idempotencyKey';
      if (_openingDueReplay(routeKey, paymentBody)) return {'replayed': true};
      final amountPaise = tenders.fold<int>(0, (sum, tender) => sum + tender.amountPaise);
      if (amountPaise > _openingDueBalance(parts[1])) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The payment exceeds the outstanding balance. Reload the opening balance.');
      }
      final shopId = due['shopId'] as String;
      final register = _registers[shopId];
      if (register?.closedAt != null) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before recording a collection.');
      }
      final receiptId = _nextDemoId('opening_receipt');
      final at = _demoNow();
      final payments = _openingDuePayments.putIfAbsent(parts[1], () => []);
      for (final tender in tenders) {
        final payment = <String, dynamic>{
          'id': _nextDemoId('opening_payment'),
          'receiptId': receiptId,
          'mode': tender.mode,
          'amountPaise': tender.amountPaise,
          'reference': tender.reference,
          'businessDate': '2026-12-12',
          'collectedAt': at,
          'isReversed': false,
          'reversalReason': null,
        };
        payments.insert(0, payment);
        _applyOpeningTenderToRegister(shopId, payment, reverse: false);
      }
      _openingDueWrites[routeKey] = _canonicalDemoValue(paymentBody);
      _syncOpeningDueItem(parts[1]);
      return {'receiptId': receiptId, 'amountPaise': amountPaise};
    }
    if (parts.length == 4 && parts.first == 'payments' && parts[1] == 'opening' && parts[3] == 'reverse') {
      if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can reverse a payment.');
      final paymentId = parts[2];
      final found = _findOpeningPayment(paymentId);
      if (found == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Payment not found.');
      final due = _openingDues[found.dueId]!;
      final reason = '${body['reason'] ?? ''}'.trim();
      final businessDate = '${body['businessDate'] ?? ''}';
      if (reason.isEmpty || reason.length > 200 || !_validDemoDate(businessDate)) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid reversal reason and business date.');
      }
      if (businessDate != '2026-12-12') {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The business date changed. Refresh before reversing this payment.');
      }
      final normalizedBody = <String, Object?>{'reason': reason, 'businessDate': businessDate};
      final routeKey = 'POST:/payments/opening/$paymentId/reverse:$idempotencyKey';
      if (_openingDueReplay(routeKey, normalizedBody)) return {'replayed': true};
      if (found.payment['isReversed'] == true) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Payment has already been reversed. Refresh the receipt history.');
      }
      if (_registers[due['shopId'] as String]?.closedAt != null) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before reversing a payment.');
      }
      found.payment
        ..['isReversed'] = true
        ..['reversalReason'] = reason
        ..['reversedBusinessDate'] = businessDate
        ..['reversedAt'] = _demoNow();
      _applyOpeningTenderToRegister(due['shopId'] as String, found.payment, reverse: true);
      _openingDueWrites[routeKey] = _canonicalDemoValue(normalizedBody);
      _syncOpeningDueItem(found.dueId);
      return {'id': 'demo-reversal-$paymentId', 'paymentId': paymentId};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Opening balance route not found.');
  }

  Future<Map<String, dynamic>?> _writePaymentReversalDemo(
    String path,
    Map<String, Object?> body,
    String idempotencyKey,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length != 4 || parts.first != 'payments' || parts.last != 'reverse' ||
        !const {'invoice', 'wash'}.contains(parts[1])) {
      return null;
    }
    if (!_isOwner) {
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can reverse a payment.');
    }
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A valid request key is required.');
    }
    final kind = parts[1];
    final paymentId = parts[2];
    final reason = '${body['reason'] ?? ''}'.trim();
    final businessDate = '${body['businessDate'] ?? ''}';
    if (reason.isEmpty || reason.length > 200 || !_validDemoDate(businessDate)) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid reversal reason and business date.');
    }
    if (businessDate != '2026-12-12') {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The business date changed. Refresh before reversing this payment.');
    }
    final normalizedBody = <String, Object?>{'reason': reason, 'businessDate': businessDate};
    final routeKey = '$kind:$paymentId:$idempotencyKey';
    final signature = _canonicalDemoValue(normalizedBody);
    final previous = _paymentReversalWrites[routeKey];
    if (previous != null) {
      if (previous != signature) {
        throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different reversal details.');
      }
      return {'replayed': true, 'paymentId': paymentId};
    }

    if (kind == 'invoice') {
      final jobIndex = _jobs.indexWhere((job) => job.payments.any((payment) => payment.id == paymentId));
      if (jobIndex < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Payment not found.');
      final job = _jobs[jobIndex];
      final paymentIndex = job.payments.indexWhere((payment) => payment.id == paymentId);
      final payment = job.payments[paymentIndex];
      if (_registers[job.shopId]?.closedAt != null) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before reversing a payment.');
      }
      if (payment.isReversed) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Payment has already been reversed. Refresh the receipt history.');
      }
      final payments = List<PaymentRecord>.from(job.payments);
      payments[paymentIndex] = payment.copyWith(
        isReversed: true,
        reversalReason: reason,
        reversedBusinessDate: businessDate,
      );
      _jobs[jobIndex] = job.copyWith(
        payments: payments,
        paidPaise: (job.paidPaise - payment.amountPaise).clamp(0, job.paidPaise).toInt(),
      );
      _applyPaymentReversalToRegister(job.shopId, payment.mode, payment.amountPaise);
    } else {
      String? washId;
      Map<String, dynamic>? payment;
      for (final entry in _washPayments.entries) {
        final match = entry.value.where((row) => row['id'] == paymentId).firstOrNull;
        if (match != null) {
          washId = entry.key;
          payment = match;
          break;
        }
      }
      if (washId == null || payment == null) {
        throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Payment not found.');
      }
      if (payment['isReversed'] == true) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Payment has already been reversed. Refresh the receipt history.');
      }
      final washIndex = _washes.indexWhere((wash) => wash.id == washId);
      if (washIndex < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
      final wash = _washes[washIndex];
      if (_registers[wash.shopId]?.closedAt != null) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before reversing a payment.');
      }
      payment
        ..['isReversed'] = true
        ..['reversalReason'] = reason
        ..['reversedBusinessDate'] = businessDate
        ..['reversedAt'] = _demoNow();
      final activePayments = (_washPayments[washId] ?? const <Map<String, dynamic>>[])
          .where((row) => row['isReversed'] != true)
          .toList();
      final paid = activePayments.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int));
      _washes[washIndex] = wash.copyWith(
        paidPaise: paid,
        isPaid: paid >= wash.amountPaise,
        paymentMode: activePayments.isEmpty ? 'PENDING' : '${activePayments.last['mode']}',
      );
      _applyPaymentReversalToRegister(
        wash.shopId,
        '${payment['mode'] ?? ''}',
        payment['amountPaise'] as int,
      );
    }
    _paymentReversalWrites[routeKey] = signature;
    return {'id': 'demo-reversal-$paymentId', 'paymentId': paymentId};
  }

  void _applyPaymentReversalToRegister(
    String shopId,
    String mode,
    int amountPaise,
  ) {
    final register = _registers[shopId];
    if (register == null) return;
    _registers[shopId] = register.copyWith(
      cashCollectedPaise: register.cashCollectedPaise - (mode == 'CASH' ? amountPaise : 0),
      upiCollectedPaise: register.upiCollectedPaise - (mode.startsWith('UPI') ? amountPaise : 0),
      bankCollectedPaise: register.bankCollectedPaise - (mode == 'BANK_TRANSFER' ? amountPaise : 0),
    );
  }

  bool _openingDueReplay(String routeKey, Map<String, Object?> body) {
    final signature = _canonicalDemoValue(body);
    final prior = _openingDueWrites[routeKey];
    if (prior == null) return false;
    if (prior != signature) {
      throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
    }
    return true;
  }

  int _openingDueBalance(String dueId) {
    final due = _openingDues[dueId];
    if (due == null) return 0;
    final paid = (_openingDuePayments[dueId] ?? const <Map<String, dynamic>>[])
        .where((payment) => payment['isReversed'] != true)
        .fold<int>(0, (sum, payment) => sum + (payment['amountPaise'] as int));
    return ((due['amountPaise'] as int) - paid).clamp(0, due['amountPaise'] as int).toInt();
  }

  void _syncOpeningDueItem(String dueId) {
    final due = _openingDues[dueId];
    if (due == null) return;
    final total = due['amountPaise'] as int;
    final paid = total - _openingDueBalance(dueId);
    final date = DateTime.tryParse(due['businessDate'] as String) ?? DateTime.utc(2026, 12, 12);
    final days = DateTime.utc(2026, 12, 12).difference(DateTime.utc(date.year, date.month, date.day)).inDays.clamp(0, 9999).toInt();
    final index = _openingItems.indexWhere((item) => item.id == dueId);
    final item = UdharDueItem(
      id: dueId,
      shopId: due['shopId'] as String,
      jobNumber: 0,
      plate: due['registration'] as String,
      customerName: due['customerName'] as String,
      totalPaise: total,
      paidPaise: paid,
      daysOverdue: days,
      isOpening: true,
    );
    if (index < 0) {
      _openingItems.add(item);
    } else {
      _openingItems[index] = item;
    }
  }

  ({String dueId, Map<String, dynamic> payment})? _findOpeningPayment(String paymentId) {
    for (final entry in _openingDuePayments.entries) {
      final payment = entry.value.where((item) => item['id'] == paymentId).firstOrNull;
      if (payment != null) return (dueId: entry.key, payment: payment);
    }
    return null;
  }

  void _applyOpeningTenderToRegister(String shopId, Map<String, dynamic> payment, {required bool reverse}) {
    final effectiveDate = reverse ? payment['reversedBusinessDate'] : payment['businessDate'];
    if (effectiveDate != '2026-12-12') return;
    final register = _registers[shopId];
    if (register == null) return;
    final amount = (payment['amountPaise'] as int) * (reverse ? -1 : 1);
    final mode = payment['mode'] as String;
    _registers[shopId] = register.copyWith(
      cashCollectedPaise: register.cashCollectedPaise + (mode == 'CASH' ? amount : 0),
      upiCollectedPaise: register.upiCollectedPaise + (mode.startsWith('UPI_') ? amount : 0),
      bankCollectedPaise: register.bankCollectedPaise + (mode == 'BANK_TRANSFER' ? amount : 0),
    );
  }

  List<Map<String, dynamic>> _directoryCustomers(Iterable<JobItem> jobs) {
    final groups = <String, List<JobItem>>{};
    for (final job in jobs) {
      groups.putIfAbsent('${job.shopId}\u0000${job.customerName}', () => []).add(job);
    }
    return groups.values.map((items) {
      final latest = items.first;
      final representative = items.reduce((a, b) => a.jobNumber <= b.jobNumber ? a : b);
      final customerId = 'demo-customer-${representative.id}';
      final plates = items.map((job) => job.registrationDisplay).toSet();
      return <String, dynamic>{'id': customerId, 'name': latest.customerName,
        'vehicleCount': plates.length, 'totalVisits': items.length,
        'lastVisitDate': latest.businessDate, 'shopId': latest.shopId};
    }).toList()..sort((a, b) {
      final date = (b['lastVisitDate'] as String).compareTo(a['lastVisitDate'] as String);
      return date != 0 ? date : (a['name'] as String).compareTo(b['name'] as String);
    });
  }

  List<Map<String, dynamic>> _directoryVehicles(Iterable<JobItem> jobs) {
    final groups = <String, List<JobItem>>{};
    for (final job in jobs) {
      groups.putIfAbsent('${job.shopId}\u0000${job.registrationDisplay}', () => []).add(job);
    }
    return groups.values.map((items) {
      final latest = items.first;
      final representative = items.reduce((a, b) => a.jobNumber <= b.jobNumber ? a : b);
      final customerJobs = jobs.where((job) => job.shopId == latest.shopId && job.customerName == latest.customerName);
      final customerRepresentative = customerJobs.reduce((a, b) => a.jobNumber <= b.jobNumber ? a : b);
      return <String, dynamic>{'id': 'demo-vehicle-${representative.id}',
        'representativeJobId': latest.id, 'shopId': latest.shopId,
        'registrationDisplay': latest.registrationDisplay, 'makeModel': latest.makeModel,
        'segment': latest.segment, 'lastOdometerKm': latest.odometerKm,
        'customerId': 'demo-customer-${customerRepresentative.id}', 'customerName': latest.customerName,
        'totalVisits': items.length, 'lastVisitDate': latest.businessDate};
    }).toList()..sort((a, b) {
      final date = (b['lastVisitDate'] as String).compareTo(a['lastVisitDate'] as String);
      return date != 0 ? date : (a['id'] as String).compareTo(b['id'] as String);
    });
  }
  @override
  Future<Map<String, dynamic>> writeStaff(String path, {required Map<String, Object?> body, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    final result = await _dispatchDemoStaffWrite(path, body, idempotencyKey);
    final lostAcknowledgement = !_demoRehydrating && _nextDemoFailure == 'lost_save_ack_after_commit';
    if (lostAcknowledgement) {
      // Persist the disarmed one-shot mode together with the committed write,
      // so restarting after the lost response does not arm it a second time.
      _nextDemoFailure = 'none';
    }
    await _recordDemoMutation('writeStaff', {
      'path': path,
      'body': Map<String, Object?>.from(body),
      'idempotencyKey': idempotencyKey,
    });
    if (lostAcknowledgement) {
      throw const ApiException(
        statusCode: 503,
        code: 'DEMO_RESPONSE_LOST',
        message: 'The demo saved this action but the acknowledgement was lost. Retry with the same request key.',
      );
    }
    return result;
  }

  Future<Map<String, dynamic>> _dispatchDemoStaffWrite(
    String path,
    Map<String, Object?> body,
    String idempotencyKey,
  ) async {
    if (!_demoRehydrating && _nextDemoFailure == 'stale_next_write') {
      _nextDemoFailure = 'none';
      _scheduleDemoScenarioSave();
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The record changed before this action was saved. Reload it and retry.');
    }
    if (!_demoRehydrating && _nextDemoFailure == 'deny_next_write') {
      _nextDemoFailure = 'none';
      _scheduleDemoScenarioSave();
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'This action is not permitted for the current demo role or branch.');
    }
    final openingDue = await _writeOpeningDuesDemo(path, body, idempotencyKey);
    if (openingDue != null) return openingDue;
    final paymentReversal = await _writePaymentReversalDemo(path, body, idempotencyKey);
    if (paymentReversal != null) return paymentReversal;
    final workshopRecords = await _writeWorkshopRecordsDemo(path, body, idempotencyKey);
    if (workshopRecords != null) return workshopRecords;
    final relations = await _writeRelationsDemo(path, body, idempotencyKey);
    if (relations != null) return relations;
    final staffRecords = await _writeStaffRecordsDemo(path, body, idempotencyKey);
    if (staffRecords != null) return staffRecords;
    final vehicleHistory = await _writeVehicleHistoryDemo(path, body, idempotencyKey);
    if (vehicleHistory != null) return vehicleHistory;
    final externalPurchases = await _writeExternalPurchasesDemo(path, body, idempotencyKey);
    if (externalPurchases != null) return externalPurchases;
    final operational = await _writeOperationalDemo(path, body, idempotencyKey);
    if (operational != null) return operational;
    final sales = await _writeSalesDemo(path, body, idempotencyKey);
    if (sales != null) return sales;
    final inventory = await _writeInventoryDemo(path, body, idempotencyKey);
    if (inventory != null) return inventory;
    throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'This workflow is unavailable in the local preview.');
  }
  final Set<String> _workshopRecordKeys = {};
  final Map<String, ({String signature, JobItem job})> _jobCreationKeys = {};
  final Map<String, String> _jobStageWrites = {};
  final Map<String, String> _jobPaymentWrites = {};
  final Map<String, ({String signature, JobInvoice invoice})> _jobInvoiceWrites = {};
  final Map<String, String> _cashExpenseWrites = {};
  final Map<String, String> _cashClosingWrites = {};
  final Map<String, String> _dueCollectionWrites = {};
  final Map<String, Map<String, dynamic>> _openingDues = {};
  final Map<String, List<Map<String, dynamic>>> _openingDuePayments = {};
  final Map<String, String> _openingDueWrites = {};
  final Map<String, String> _paymentReversalWrites = {};
  final Map<String, String> _workshopRecordSignatures = {};
  final Map<String, String> _washPaymentSignatures = {};
  final Map<String, String> _washAssignmentWrites = {};
  final Map<String, ({String signature, WashOrder order})> _washStageWrites = {};
  final List<Map<String, dynamic>> _pricing = [];
  int _nextPriceId = 0;
  int _demoClockTick = 0;
  int _nextDemoSequence = 0;
  String _nextDemoFailure = 'none';

  String get nextDemoFailure => _nextDemoFailure;

  void setNextDemoFailure(String mode) {
    if (!const {'none', 'slow_next_read', 'lost_save_ack_after_commit', 'stale_next_write', 'deny_next_write'}.contains(mode)) {
      throw ArgumentError.value(mode, 'mode', 'Unsupported demo failure scenario.');
    }
    _nextDemoFailure = mode;
    _scheduleDemoScenarioSave();
  }

  String _demoNow() => DateTime.utc(2026, 12, 12, 6)
      .add(Duration(seconds: _demoClockTick++))
      .toIso8601String();

  String _nextDemoId(String prefix) {
    final id = '${prefix}_${++_nextDemoSequence}';
    return id == 'pay_1' ? 'pay_new_1' : id;
  }
  @override
  Future<List<Map<String, dynamic>>> fetchPricing(String segment) async {
    await _ensureDemoHydrated();
    return _pricing.where((price) => price['segment'] == segment).toList();
  }
  @override
  Future<void> createPrice({required Map<String, Object?> body, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (!_isOwner) throw const ApiException(statusCode: 403, code: 'FORBIDDEN', message: 'Only an owner can configure prices.');
    if (_workshopRecordKeys.contains(idempotencyKey)) return;
    _pricing.add({'id': 'demo-price-${_nextPriceId++}', ...body, 'version': 0});
    _workshopRecordKeys.add(idempotencyKey);
    await _recordDemoMutation('createPrice', {'body': Map<String, Object?>.from(body), 'idempotencyKey': idempotencyKey});
  }
  @override
  Future<void> changePrice({required String id, required Map<String, Object?> body, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (!_isOwner) throw const ApiException(statusCode: 403, code: 'FORBIDDEN', message: 'Only an owner can configure prices.');
    if (_workshopRecordKeys.contains(idempotencyKey)) return;
    final index = _pricing.indexWhere((price) => price['id'] == id);
    if (index < 0 || _pricing[index]['version'] != body['expectedVersion']) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The price changed. Reload the catalog.');
    }
    if (body['action'] == 'retire') {
      _pricing.removeAt(index);
    } else {
      _pricing[index] = {..._pricing[index], 'name': body['name'], 'unitPaise': body['unitPaise'],
        'version': (_pricing[index]['version'] as int) + 1};
    }
    _workshopRecordKeys.add(idempotencyKey);
    await _recordDemoMutation('changePrice', {'id': id, 'body': Map<String, Object?>.from(body), 'idempotencyKey': idempotencyKey});
  }
  @override
  Future<void> saveWorkshopRecord({required String jobId, required String path, required Map<String, Object?> body, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A valid request key is required.');
    }
    final routeKey = '$jobId:$path:$idempotencyKey';
    final signature = _canonicalDemoValue(body);
    final previous = _workshopRecordSignatures[routeKey];
    if (previous != null) {
      if (previous != signature) {
        throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      }
      return;
    }
    final index = _jobs.indexWhere((job) => job.id == jobId);
    if (index < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    final job = _jobs[index];
    if (!_isOwner && job.shopId != _managerShopId) {
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this job.');
    }
    final estimates = job.estimates.map((item) => Map<String, dynamic>.from(item)).toList();
    if (path == 'estimates') {
      final revision = estimates.isEmpty ? 0 : estimates.first['revision'] as int;
      if (job.invoice != null || body['expectedRevision'] != revision) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The estimate changed. Reload the job.');
      }
      final rawLines = body['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > 50 || rawLines.any((line) => line is! Map)) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add valid estimate lines before saving.');
      }
      final lines = rawLines.map((line) => Map<String, Object>.from(line as Map)).toList();
      final total = lines.fold<int>(0, (sum, line) => sum + (line['quantity'] as int) * (line['unitPaise'] as int) - (line['discountPaise'] as int? ?? 0));
      estimates.insert(0, {'id': 'demo-estimate-$jobId-${revision + 1}', 'revision': revision + 1,
        'lines': lines, 'totalPaise': total, 'decisions': null});
      _jobs[index] = job.copyWith(estimates: estimates);
    } else if (path.startsWith('estimates/')) {
      if (estimates.isEmpty || estimates.first['decisions'] != null || path != 'estimates/${estimates.first['id']}/decision') {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The estimate changed. Reload the job.');
      }
      final rawDecisions = body['decisions'];
      final lines = (estimates.first['lines'] as List).cast<Map<String, Object>>();
      if (rawDecisions is! List || rawDecisions.length != lines.length ||
          rawDecisions.any((decision) => !const {'ACCEPTED', 'DECLINED', 'DEFERRED'}.contains(decision))) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a decision for each estimate line.');
      }
      final decisions = rawDecisions.cast<String>();
      var total = 0;
      for (var i = 0; i < lines.length; i++) {
        if (decisions[i] == 'ACCEPTED') total += (lines[i]['quantity'] as int) * (lines[i]['unitPaise'] as int) - (lines[i]['discountPaise'] as int? ?? 0);
      }
      estimates.first.addAll({'decisions': decisions, 'approvedTotalPaise': total, 'customerName': body['customerName']});
      _jobs[index] = job.copyWith(estimates: estimates);
    } else if (path == 'inspections') {
      if (body['items'] is! List || (body['items'] as List).isEmpty || (body['items'] as List).length > 60) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add at least one inspection item.');
      }
      _jobs[index] = job.copyWith(inspections: [
        {'items': body['items'], 'note': body['note'],
          'inspectedAt': _demoNow(), 'inspectedBy': 'Staff'},
        ...job.inspections,
      ]);
    } else if (path == 'quality') {
      if (body['checks'] is! List || (body['checks'] as List).isEmpty || (body['checks'] as List).length > 30) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add at least one quality check.');
      }
      _jobs[index] = job.copyWith(qualityChecks: [
        {'checks': body['checks'], 'note': body['note'], 'checkedAt': _demoNow()},
        ...job.qualityChecks,
      ]);
    } else if (path == 'handover') {
      if (job.handover != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Handover already recorded.');
      final recipient = '${body['recipient'] ?? ''}'.trim();
      final outcome = body['oldPartsOutcome'];
      if (recipient.isEmpty || recipient.length > 80 || !const {'RETURNED', 'DECLINED', 'NOT_APPLICABLE'}.contains(outcome)) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a handover recipient and old-parts outcome.');
      }
      _jobs[index] = job.copyWith(handover: {'recipient': recipient, 'oldPartsOutcome': outcome, 'note': body['note'] ?? ''});
    } else {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Workshop record route not found.');
    }
    _workshopRecordSignatures[routeKey] = signature;
    await _recordDemoMutation('saveWorkshopRecord', {
      'jobId': jobId,
      'path': path,
      'body': Map<String, Object?>.from(body),
      'idempotencyKey': idempotencyKey,
    });
  }
  void setOwnerRole(bool isOwner) {
    _isOwner = isOwner;
    _demoSelectedShopId = isOwner ? _demoSelectedShopId : _managerShopId;
    _scheduleDemoScenarioSave();
  }

  final List<BranchSummary> _branches = const [
    BranchSummary(
      id: 'shop_1',
      code: 'SHOP-1',
      name: 'Shop 1 · Main Workshop',
      city: 'Mumbai',
      timezone: 'Asia/Kolkata',
    ),
    BranchSummary(
      id: 'shop_2',
      code: 'SHOP-2',
      name: 'Shop 2 · East Bay',
      city: 'Mumbai',
      timezone: 'Asia/Kolkata',
    ),
    BranchSummary(
      id: 'shop_3',
      code: 'SHOP-3',
      name: 'Shop 3 · Express Wash & Service',
      city: 'Mumbai',
      timezone: 'Asia/Kolkata',
    ),
  ];

  late List<JobItem> _jobs;
  late Map<String, List<StageHistoryEntry>> _history;
  late List<WashOrder> _washes;
  final Map<String, List<Map<String, dynamic>>> _washPayments = {};
  late List<PartStockItem> _parts;
  late List<ExternalPurchaseItem> _externalPurchases;
  late Map<String, CashRegisterSummary> _registers;
  final List<UdharDueItem> _openingItems = [];
  Iterable<UdharDueItem> get _dues sync* {
    yield* _openingItems;
    for (final job in _visibleDemoJobs(_jobs)) {
      final invoice = job.invoice;
      if (invoice == null || job.balanceDuePaise == 0) continue;
      final day = DateTime.parse('${invoice.businessDate}T00:00:00Z');
      yield UdharDueItem(
        id: job.id, shopId: job.shopId, jobNumber: job.jobNumber,
        customerId: _vehicleHistoryCustomerIdForJob(job),
        vehicleId: _directoryVehicles(_visibleDemoJobs(_jobs).where((other) =>
            other.shopId == job.shopId && other.registrationDisplay == job.registrationDisplay)
            .toList()).first['id'] as String,
        plate: job.registrationDisplay, customerName: job.customerName,
        totalPaise: invoice.totalPaise, paidPaise: job.paidPaise,
        daysOverdue: DateTime.utc(2026, 12, 12).difference(day).inDays.clamp(0, 9999),
      );
    }
  }

  void _seed() {
    _jobs = [
      const JobItem(
        id: 'job_demo_184',
        jobNumber: 184,
        shopId: 'shop_1',
        stage: 'WAITING_FOR_PARTS',
        complaintSummary: 'Front brake noise and vibration',
        promisedAt: '11:30 AM',
        isOverdue: true,
        estimatedTotalPaise: 550000,
        paidPaise: 200000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH02 DK 4281',
        makeModel: 'Maruti Suzuki Swift',
        customerName: 'Ravi Mehta (Demo)',
        segment: 'HATCHBACK',
        odometerKm: 42180,
        fuelLevel: '1/2',
        assignedStaffName: 'Imran Shaikh',
        dviPhotoCount: 4,
        lineItems: [
          JobLineItem(
            id: 'li_1',
            type: 'IN_HOUSE_PART',
            title: 'Front brake pad set (Bosch)',
            quantityLabel: '1 set',
            unitPricePaise: 240000,
            totalPaise: 240000,
            costPaise: 175000,
          ),
          JobLineItem(
            id: 'li_2',
            type: 'SUBLET',
            title: 'Lathe disc skimming (outside)',
            quantityLabel: '1 job',
            unitPricePaise: 120000,
            totalPaise: 120000,
            costPaise: 80000,
            conditionTag: 'SUBLET',
          ),
          JobLineItem(
            id: 'li_3',
            type: 'LABOUR',
            title: 'Brake overhaul & bleeding',
            quantityLabel: '1 job',
            unitPricePaise: 190000,
            totalPaise: 190000,
          ),
        ],
        payments: [
          PaymentRecord(
            id: 'pay_1',
            jobId: 'job_demo_184',
            mode: 'CASH',
            amountPaise: 200000,
            reference: 'Drop-off advance',
            collectedAt: '2026-12-07 09:40 IST',
          ),
        ],
      ),
      const JobItem(
        id: 'job_demo_185',
        jobNumber: 185,
        shopId: 'shop_1',
        stage: 'WORK_IN_PROGRESS',
        complaintSummary: 'Periodic service and battery check',
        promisedAt: '2:00 PM',
        isOverdue: false,
        estimatedTotalPaise: 720000,
        paidPaise: 0,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH02 EF 7124',
        makeModel: 'Hyundai Creta',
        customerName: 'Asha Patil (Demo)',
        segment: 'COMPACT_SUV',
        odometerKm: 31400,
        fuelLevel: '3/4',
        assignedStaffName: 'Ramesh Yadav',
        dviPhotoCount: 5,
        lineItems: [
          JobLineItem(
            id: 'li_4',
            type: 'IN_HOUSE_PART',
            title: '0W-20 Synthetic Engine Oil',
            quantityLabel: '4.0 L',
            unitPricePaise: 95000,
            totalPaise: 380000,
            costPaise: 270000,
          ),
          JobLineItem(
            id: 'li_5',
            type: 'LABOUR',
            title: 'Periodic 10k Service (SUV)',
            quantityLabel: '1 job',
            unitPricePaise: 265000,
            totalPaise: 265000,
          ),
          JobLineItem(
            id: 'li_6',
            type: 'WASH',
            title: 'Linked Full Wash',
            quantityLabel: '1 wash',
            unitPricePaise: 75000,
            totalPaise: 75000,
          ),
        ],
      ),
      const JobItem(
        id: 'job_demo_186',
        jobNumber: 186,
        shopId: 'shop_1',
        stage: 'WAITING_APPROVAL',
        complaintSummary: 'Cooling and compressor inspection',
        promisedAt: '3:00 PM',
        isOverdue: false,
        estimatedTotalPaise: 940000,
        paidPaise: 0,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH03 CJ 9056',
        makeModel: 'Tata Nexon',
        customerName: 'Arjun Shah (Demo)',
        segment: 'COMPACT_SUV',
        odometerKm: 56200,
        assignedStaffName: 'Imran Shaikh',
        dviPhotoCount: 3,
      ),
      const JobItem(
        id: 'job_demo_181',
        jobNumber: 181,
        shopId: 'shop_1',
        stage: 'READY_FOR_DELIVERY',
        complaintSummary: 'Brake pad replacement',
        promisedAt: '1:30 PM',
        isOverdue: false,
        estimatedTotalPaise: 480000,
        paidPaise: 480000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH02 BP 1642',
        makeModel: 'Honda City',
        customerName: 'Neha Kulkarni (Demo)',
        segment: 'SEDAN',
        odometerKm: 64100,
        oldPartsReturned: true,
      ),
      const JobItem(
        id: 'job_demo_187',
        jobNumber: 187,
        shopId: 'shop_1',
        stage: 'INSPECTION_AND_ESTIMATE',
        complaintSummary: 'Check engine warning light',
        promisedAt: '4:00 PM',
        isOverdue: false,
        estimatedTotalPaise: 150000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH47 AJ 3068',
        makeModel: 'Maruti Suzuki Baleno',
        customerName: 'Sanjay More (Demo)',
      ),
      const JobItem(
        id: 'job_demo_188',
        jobNumber: 188,
        shopId: 'shop_1',
        stage: 'WORK_IN_PROGRESS',
        complaintSummary: 'Wheel balancing and rotation',
        promisedAt: '4:30 PM',
        isOverdue: false,
        estimatedTotalPaise: 180000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH02 FK 6839',
        makeModel: 'Toyota Glanza',
        customerName: 'Maya Rao (Demo)',
      ),
      const JobItem(
        id: 'job_demo_189',
        jobNumber: 189,
        shopId: 'shop_2',
        stage: 'QUALITY_CHECK_AND_WASH',
        complaintSummary: 'Front suspension inspection',
        promisedAt: '3:30 PM',
        isOverdue: false,
        estimatedTotalPaise: 610000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH04 JM 1542',
        makeModel: 'Mahindra XUV 3XO',
        customerName: 'Kunal Das (Demo)',
        segment: 'COMPACT_SUV',
      ),
      const JobItem(
        id: 'job_demo_190',
        jobNumber: 190,
        shopId: 'shop_2',
        stage: 'WORK_IN_PROGRESS',
        complaintSummary: 'Oil and air filter service',
        promisedAt: '5:00 PM',
        isOverdue: false,
        estimatedTotalPaise: 420000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH04 KG 5220',
        makeModel: 'Maruti Suzuki Ertiga',
        customerName: 'Pooja Sethi (Demo)',
        segment: 'SUV_7',
      ),
      const JobItem(
        id: 'job_demo_191',
        jobNumber: 191,
        shopId: 'shop_3',
        stage: 'READY_FOR_DELIVERY',
        complaintSummary: 'Rear wiper replacement',
        promisedAt: '2:30 PM',
        isOverdue: false,
        estimatedTotalPaise: 125000,
        businessDate: '2026-12-07',
        registrationDisplay: 'MH01 DB 6619',
        makeModel: 'Hyundai i20',
        customerName: 'Aman Joshi (Demo)',
      ),
    ];

    _history = {
      'job_demo_184': [
        const StageHistoryEntry(
          id: 'jsh_2',
          fromStage: 'INSPECTION_AND_ESTIMATE',
          toStage: 'WAITING_FOR_PARTS',
          note: 'Waiting for disc skimming from outside lathe shop',
          createdAt: '2026-12-07T05:15:00.000Z',
          changedByName: 'Shop 1 Lead Demo',
        ),
        const StageHistoryEntry(
          id: 'jsh_1',
          fromStage: null,
          toStage: 'CHECKED_IN',
          note: 'Checked in at reception',
          createdAt: '2026-12-07T04:30:00.000Z',
          changedByName: 'Shop 1 Lead Demo',
        ),
      ],
    };

    _washes = [
      const WashOrder(
        id: 'wash_demo_29',
        businessDate: '2026-12-12',
        washNumber: 29,
        shopId: 'shop_1',
        registrationDisplay: 'MH02 TT 2019',
        segment: 'HATCHBACK',
        packageName: 'Foam wash',
        assignedWasher: 'Suresh',
        amountPaise: 45000,
        stageIndex: 0,
        paymentMode: 'UPI_SHOP_QR',
        isPaid: true,
        paidPaise: 45000,
      ),
      const WashOrder(
        id: 'wash_demo_28',
        businessDate: '2026-12-12',
        washNumber: 28,
        shopId: 'shop_1',
        registrationDisplay: 'MH02 GK 3217',
        segment: 'SEDAN',
        packageName: 'Full wash',
        assignedWasher: 'Deepak',
        amountPaise: 75000,
        stageIndex: 1,
        paymentMode: 'PENDING',
        isPaid: false,
      ),
      const WashOrder(
        id: 'wash_demo_27',
        businessDate: '2026-12-12',
        washNumber: 27,
        shopId: 'shop_1',
        registrationDisplay: 'MH02 CC 5510',
        segment: 'HATCHBACK',
        packageName: 'Exterior wash',
        assignedWasher: 'Suresh',
        amountPaise: 35000,
        stageIndex: 2,
        paymentMode: 'CASH',
        isPaid: true,
        paidPaise: 35000,
      ),
      const WashOrder(
        id: 'wash_demo_30',
        businessDate: '2026-12-12',
        washNumber: 30,
        shopId: 'shop_2',
        registrationDisplay: 'MH04 DF 2091',
        segment: 'COMPACT_SUV',
        packageName: 'Exterior wash',
        assignedWasher: 'Vikas',
        amountPaise: 40000,
        stageIndex: 1,
        paymentMode: 'PENDING',
        isPaid: false,
      ),
      const WashOrder(
        id: 'wash_demo_26',
        businessDate: '2026-12-11',
        washNumber: 26,
        shopId: 'shop_1',
        registrationDisplay: 'MH02 VX 0842',
        segment: 'SEDAN',
        packageName: 'Full wash',
        assignedWasher: 'Deepak',
        amountPaise: 65000,
        stageIndex: 3,
        paymentMode: 'CASH',
        isPaid: true,
        paidPaise: 65000,
      ),
    ];
    _washPayments
      ..['wash_demo_29'] = [
        {
          'id': 'wash_payment_demo_29',
          'receiptId': 'wash_receipt_demo_29',
          'mode': 'UPI_SHOP_QR',
          'amountPaise': 45000,
          'reference': 'DEMO-WASH-0029',
          'businessDate': '2026-12-12',
          'collectedAt': '2026-12-12T05:30:00.000Z',
          'isReversed': false,
          'reversalReason': null,
        },
      ]
      ..['wash_demo_27'] = [
        {
          'id': 'wash_payment_demo_27',
          'receiptId': 'wash_receipt_demo_27',
          'mode': 'CASH',
          'amountPaise': 35000,
          'reference': 'DEMO-WASH-0027',
          'businessDate': '2026-12-12',
          'collectedAt': '2026-12-12T04:45:00.000Z',
          'isReversed': false,
          'reversalReason': null,
        },
      ]
      ..['wash_demo_26'] = [
        {
          'id': 'wash_payment_demo_26',
          'receiptId': 'wash_receipt_demo_26',
          'mode': 'CASH',
          'amountPaise': 65000,
          'reference': 'DEMO-WASH-0026',
          'businessDate': '2026-12-11',
          'collectedAt': '2026-12-11T10:15:00.000Z',
          'isReversed': false,
          'reversalReason': null,
        },
      ];

    _parts = [
      const PartStockItem(
        id: 'stk_1',
        shopId: 'shop_1',
        name: 'Front brake pad set',
        sku: 'BP-SWIFT-F',
        brand: 'Bosch',
        category: 'Brakes',
        rack: 'B-02',
        quantity: 1,
        minimum: 3,
        unit: 'set',
        sellingPricePaise: 240000,
        purchasePricePaise: 175000,
      ),
      const PartStockItem(
        id: 'stk_2',
        shopId: 'shop_1',
        name: '0W-20 engine oil',
        sku: 'OIL-0W20',
        brand: 'Castrol',
        category: 'Engine Oil',
        rack: 'A-01',
        quantity: 16.5,
        minimum: 8,
        unit: 'L',
        sellingPricePaise: 95000,
        purchasePricePaise: 68000,
      ),
      const PartStockItem(
        id: 'stk_3',
        shopId: 'shop_1',
        name: 'Oil filter',
        sku: 'OF-MGP',
        brand: 'MGP',
        category: 'Filters',
        rack: 'A-03',
        quantity: 6,
        minimum: 3,
        unit: 'pcs',
        sellingPricePaise: 32000,
        purchasePricePaise: 21000,
      ),
      const PartStockItem(
        id: 'stk_4',
        shopId: 'shop_1',
        name: 'Cabin air filter',
        sku: 'CAF-NEXON',
        brand: 'Purolator',
        category: 'Filters',
        rack: 'C-01',
        quantity: 0,
        minimum: 2,
        unit: 'pcs',
        sellingPricePaise: 48000,
        purchasePricePaise: 31000,
      ),
      const PartStockItem(
        id: 'stk_5',
        shopId: 'shop_2',
        name: 'Front brake pad set',
        sku: 'BP-SWIFT-F',
        brand: 'Bosch',
        category: 'Brakes',
        rack: 'B-01',
        quantity: 7,
        minimum: 3,
        unit: 'set',
        sellingPricePaise: 240000,
        purchasePricePaise: 175000,
      ),
      const PartStockItem(
        id: 'stk_6',
        shopId: 'shop_3',
        name: '0W-20 engine oil',
        sku: 'OIL-0W20',
        brand: 'Castrol',
        category: 'Engine Oil',
        rack: 'A-04',
        quantity: 12,
        minimum: 8,
        unit: 'L',
        sellingPricePaise: 95000,
        purchasePricePaise: 68000,
      ),
      const PartStockItem(
        id: 'stk_7',
        shopId: 'shop_2',
        name: '0W-20 engine oil',
        sku: 'OIL-0W20',
        brand: 'Castrol',
        category: 'Engine Oil',
        rack: 'RECV-01',
        quantity: 0,
        minimum: 8,
        unit: 'L',
        sellingPricePaise: 95000,
        purchasePricePaise: 68000,
      ),
    ];

    _externalPurchases = [
      const ExternalPurchaseItem(
        id: 'ext_1',
        shopId: 'shop_1',
        jobPlate: 'MH03 CJ 9056',
        partName: 'AC Compressor Clutch Coil',
        vendorName: 'Sharma Auto Spares',
        conditionTag: 'GENUINE_OEM',
        buyerName: 'Raju (Runner)',
        billPricePaise: 480000,
        vendorDuePaise: 365000,
        costPaise: 365000,
        paymentStatus: 'VENDOR_UDHAR',
        warrantyNote: '6-month OEM counter replacement',
      ),
      const ExternalPurchaseItem(
        id: 'ext_2',
        shopId: 'shop_1',
        jobPlate: 'MH02 DK 4281',
        partName: 'Used Alternator Assembly',
        vendorName: 'Kurla Auto Scrap',
        conditionTag: 'USED_SECOND_HAND',
        buyerName: 'Imran Shaikh',
        billPricePaise: 450000,
        costPaise: 310000,
        paymentStatus: 'PAID_CASH',
        warrantyNote: '7-day checking warranty',
      ),
    ];

    _registers = {
      'shop_1': const CashRegisterSummary(
        shopId: 'shop_1',
        businessDate: '2026-12-12',
        openingPaise: 500000,
        cashCollectedPaise: 1244000,
        upiCollectedPaise: 1241000,
        cashExpensesPaise: 50000,
        ownerPickupPaise: 0,
        pendingDuesPaise: 400000,
      ),
      'shop_2': const CashRegisterSummary(
        shopId: 'shop_2',
        businessDate: '2026-12-12',
        openingPaise: 300000,
        cashCollectedPaise: 680000,
        upiCollectedPaise: 840000,
        cashExpensesPaise: 25000,
        ownerPickupPaise: 0,
        pendingDuesPaise: 90000,
      ),
      'shop_3': const CashRegisterSummary(
        shopId: 'shop_3',
        businessDate: '2026-12-12',
        openingPaise: 200000,
        cashCollectedPaise: 270000,
        upiCollectedPaise: 410000,
        cashExpensesPaise: 20000,
        ownerPickupPaise: 0,
        pendingDuesPaise: 0,
      ),
    };

    final priorInvoices = [
      const UdharDueItem(
        id: 'udhar_1',
        shopId: 'shop_1',
        jobNumber: 174,
        plate: 'MH02 AN 8810',
        customerName: 'Apex Fleet Travels (Demo)',
        totalPaise: 820000,
        paidPaise: 500000,
        daysOverdue: 16,
      ),
      const UdharDueItem(
        id: 'udhar_2',
        shopId: 'shop_2',
        jobNumber: 169,
        plate: 'MH04 TR 3321',
        customerName: 'Suresh Nair (Demo)',
        totalPaise: 290000,
        paidPaise: 200000,
        daysOverdue: 4,
      ),
    ];
    for (final due in priorInvoices) {
      final date = DateTime.utc(2026, 12, 12).subtract(Duration(days: due.daysOverdue))
          .toIso8601String().substring(0, 10);
      const description = 'Completed workshop service';
      _jobs.add(JobItem(
        id: due.id, jobNumber: due.jobNumber, shopId: due.shopId,
        registrationDisplay: due.plate, customerName: due.customerName,
        stage: 'DELIVERED_AND_CLOSED', isOverdue: false, promisedAt: '',
        complaintSummary: description, makeModel: 'Service vehicle',
        estimatedTotalPaise: due.totalPaise, paidPaise: due.paidPaise, businessDate: date,
        invoice: JobInvoice(
          invoiceNumber: 'INV-${due.jobNumber}', shopName: due.shopId,
          customerName: due.customerName, registration: due.plate,
          vehicleName: 'Service vehicle', description: description,
          totalPaise: due.totalPaise, businessDate: date,
        ),
        payments: [PaymentRecord(
          id: 'advance-${due.id}', jobId: due.id, mode: 'CASH',
          amountPaise: due.paidPaise, reference: 'Service advance',
          collectedAt: '${date}T06:00:00.000Z',
        )],
      ));
    }
    _openingDues['opening_demo_1'] = {
      'id': 'opening_demo_1',
      'shopId': 'shop_1',
      'customerName': 'Meera Desai (Demo)',
      'registration': 'MH02 CX 7714',
      'amountPaise': 120000,
      'businessDate': '2026-12-05',
      'note': 'Balance carried forward for demo collection and reversal flows.',
    };
    _openingDuePayments['opening_demo_1'] = [
      {
        'id': 'opening_payment_demo_1',
        'receiptId': 'opening_receipt_demo_1',
        'mode': 'UPI_SHOP_QR',
        'amountPaise': 40000,
        'reference': 'DEMO-OPEN-0400',
        'businessDate': '2026-12-05',
        'collectedAt': '2026-12-05T08:30:00.000Z',
        'isReversed': false,
        'reversalReason': null,
      },
    ];
    _openingItems.clear();
    _syncOpeningDueItem('opening_demo_1');
  }

  String _effectiveShop(String requested) {
    if (!_isOwner) return _managerShopId;
    return requested;
  }

  bool _matchesShop(String itemShopId, String selectedShop) {
    final effective = _effectiveShop(selectedShop);
    return effective == 'all' || itemShopId == effective;
  }

  Iterable<JobItem> _visibleDemoJobs(Iterable<JobItem> jobs) =>
      jobs.where((job) => !job.id.startsWith('job_demo_report_'));

  @override
  Future<BootstrapPayload> fetchBootstrap() async {
    await _ensureDemoHydrated();
    final managerBranch = _branches.firstWhere((branch) => branch.id == _managerShopId);
    return BootstrapPayload(
      actor: ActorProfile(
        id: _isOwner ? 'usr_owner_demo' : 'usr_mgr_$_managerShopId',
        displayName: _isOwner ? 'Owner workspace' : managerActorName,
        role: _isOwner ? 'OWNER_ADMIN' : 'SHOP_MANAGER',
        assignedShopId: _isOwner ? null : _managerShopId,
      ),
      canSelectAllBranches: _isOwner,
      branches: _isOwner ? _branches : [managerBranch],
      businessDate: '2026-12-12',
    );
  }

  // This preset only hides the example job from Shop 3's queue and search.
  // New jobs, all-branch totals, financial history and numbering stay intact.
  Iterable<JobItem> _queueJobs(String shopId) => _visibleDemoJobs(_jobs)
      .where((job) => _matchesShop(job.shopId, shopId))
      .where((job) => _demoPresetName != 'no_data' ||
          shopId != 'shop_3' || job.id != 'job_demo_191');

  @override
  Future<OverviewPayload> fetchOverview({required String shopId}) async {
    await _ensureDemoHydrated();
    final openJobs = _queueJobs(shopId)
        .where((j) => j.stage != 'DELIVERED_AND_CLOSED')
        .toList();
    final cash = await fetchCashSummary(shopId: shopId);
    final openWashes = _washes
        .where((w) => (w.stageIndex < 3 || w.balanceDuePaise > 0) && _matchesShop(w.shopId, shopId))
        .length;

    return OverviewPayload(
      businessDate: '2026-12-12',
      kpis: OverviewKpis(
        openJobsCount: openJobs.length,
        readyForDeliveryCount:
            openJobs.where((j) => j.stage == 'READY_FOR_DELIVERY').length,
        overdueCount: openJobs.where((j) => j.isOverdue).length,
        washQueueCount: openWashes,
        openingPaise: cash.openingPaise,
        cashCollectedPaise: cash.cashCollectedPaise,
        upiCollectedPaise: cash.upiCollectedPaise,
        bankCollectedPaise: cash.bankCollectedPaise,
        cashExpensesPaise: cash.cashExpensesPaise + cash.ownerPickupPaise,
        pendingDuesPaise: cash.pendingDuesPaise,
        expectedDrawerPaise: cash.expectedDrawerPaise,
      ),
      jobs: openJobs,
    );
  }

  @override
  Future<List<JobItem>> searchJobs({
    required String shopId,
    String query = '',
  }) async {
    await _ensureDemoHydrated();
    final norm = normalizePlate(query);
    final upper = query.trim().toUpperCase();
    return _queueJobs(shopId).where((j) {
      if (query.trim().isEmpty) return true;
      return (norm.isNotEmpty && normalizePlate(j.registrationDisplay).contains(norm)) ||
          j.makeModel.toUpperCase().contains(upper) ||
          j.customerName.toUpperCase().contains(upper) ||
          j.jobNumber.toString() == query.trim();
    }).toList();
  }

  @override
  Future<JobItem> createJob(
    CreateJobInput input, {
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue(input.toJson());
    final previous = _jobCreationKeys[idempotencyKey];
    if (previous != null) {
      if (previous.signature != signature) {
        throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      }
      return previous.job;
    }
    final targetShop = _isOwner ? input.shopId : _managerShopId;
    if (!_branches.any((branch) => branch.id == targetShop) || (!_isOwner && input.shopId != targetShop)) {
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the selected branch.');
    }
    final maxNum = _visibleDemoJobs(_jobs).fold<int>(100, (m, j) => j.jobNumber > m ? j.jobNumber : m);
    final created = JobItem(
      id: 'job_syn_${maxNum + 1}',
      jobNumber: maxNum + 1,
      shopId: targetShop,
      stage: 'CHECKED_IN',
      complaintSummary: input.complaintSummary,
      promisedAt: displayPromise(input.promisedAt),
      isOverdue: false,
      estimatedTotalPaise: input.estimatedTotalPaise,
      businessDate: '2026-12-12',
      registrationDisplay: input.registration.trim().toUpperCase(),
      makeModel: input.makeModel.trim(),
      customerName: input.customerName.trim().isEmpty
          ? 'Walk-in customer'
          : input.customerName.trim(),
      segment: input.segment,
      odometerKm: input.odometerKm,
      fuelLevel: input.fuelLevel,
      assignedStaffName: input.assignedStaffName,
      belongings: input.belongings,
      intakeRecorded: true,
    );
    _jobs.insert(0, created);
    _history[created.id] = [
      StageHistoryEntry(
        id: 'jsh_new_${created.jobNumber}',
        fromStage: null,
        toStage: 'CHECKED_IN',
        note: 'Checked in at reception',
        createdAt: _demoNow(),
        changedByName: _isOwner ? 'Owner workspace' : managerActorName,
      ),
    ];
    _jobCreationKeys[idempotencyKey] = (signature: signature, job: created);
    await _recordDemoMutation('createJob', {
      'input': input.toJson(),
      'idempotencyKey': idempotencyKey,
    });
    return created;
  }

  @override
  Future<JobDetailPayload> fetchJobDetail(String jobId) async {
    await _ensureDemoHydrated();
    final job = _jobs.where((j) => j.id == jobId).firstOrNull;
    if (job == null) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    }
    if (!_isOwner && job.shopId != _managerShopId) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    }
    // Strip costPaise when previewing in Manager role!
    final sanitizedLines = _isOwner
        ? job.lineItems
        : job.lineItems
            .map(
              (li) => JobLineItem(
                id: li.id,
                type: li.type,
                title: li.title,
                quantityLabel: li.quantityLabel,
                unitPricePaise: li.unitPricePaise,
                totalPaise: li.totalPaise,
                costPaise: null,
                gstPercent: li.gstPercent,
                conditionTag: li.conditionTag,
                approved: li.approved,
              ),
            )
            .toList();
    return JobDetailPayload(
      job: job.copyWith(lineItems: sanitizedLines),
      stageHistory: _history[jobId] ?? const [],
    );
  }

  @override
  Future<void> updateJobStage({
    required String jobId,
    required String stage,
    String? note,
    int? expectedRevision,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({
      'jobId': jobId,
      'stage': stage,
      'note': note,
      'expectedRevision': expectedRevision,
    });
    final previous = _jobStageWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      return;
    }
    final idx = _jobs.indexWhere((j) => j.id == jobId);
    if (idx < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    final current = _jobs[idx];
    if (!_isOwner && current.shopId != _managerShopId) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this branch.');
    if (expectedRevision != null && current.stageRevision != expectedRevision) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The job stage changed. Reload the job.');
    }
    if (stage == 'DELIVERED_AND_CLOSED' && current.stage != 'DELIVERED_AND_CLOSED') {
      final checks = current.qualityChecks.firstOrNull?['checks'] as List<dynamic>?;
      if (checks == null || checks.isEmpty || checks.any((check) => (check as Map)['passed'] != true)) {
        throw const ApiException(statusCode: 409, code: 'QUALITY_REQUIRED', message: 'Record a passing quality check before delivery.');
      }
      if (current.handover == null) {
        throw const ApiException(statusCode: 409, code: 'HANDOVER_REQUIRED', message: 'Record the handover before delivery.');
      }
    }
    final clearOverdue =
        stage == 'READY_FOR_DELIVERY' || stage == 'DELIVERED_AND_CLOSED';
    _jobs[idx] = current.copyWith(
      stage: stage,
      stageRevision: current.stageRevision + 1,
      isOverdue: clearOverdue ? false : current.isOverdue,
    );
    final list = List<StageHistoryEntry>.from(_history[jobId] ?? const []);
    list.insert(
      0,
      StageHistoryEntry(
        id: _nextDemoId('stage_event'),
        fromStage: current.stage,
        toStage: stage,
        note: note?.trim().isEmpty == true ? null : note?.trim(),
        createdAt: _demoNow(),
        changedByName: _isOwner ? 'Owner workspace' : managerActorName,
      ),
    );
    _history[jobId] = list;
    _jobStageWrites[idempotencyKey] = signature;
    await _recordDemoMutation('updateJobStage', {
      'jobId': jobId,
      'stage': stage,
      'note': note,
      'expectedRevision': expectedRevision,
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<JobInvoice> issueJobInvoice({
    required String jobId, required String description, required int totalPaise,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    if (totalPaise <= 0 || description.trim().isEmpty || description.trim().length > 500) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid invoice description and amount.');
    }
    final signature = _canonicalDemoValue({'jobId': jobId, 'description': description.trim(), 'totalPaise': totalPaise});
    final previous = _jobInvoiceWrites[idempotencyKey];
    if (previous != null) {
      if (previous.signature != signature) {
        throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different invoice details.');
      }
      return previous.invoice;
    }
    final index = _jobs.indexWhere((job) => job.id == jobId);
    if (index < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    final job = _jobs[index];
    if (!_isOwner && job.shopId != _managerShopId) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    }
    if (job.invoice != null) {
      final invoice = job.invoice!;
      if (invoice.description != description.trim() || invoice.totalPaise != totalPaise) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'An invoice is already issued for this job.');
      }
      _jobInvoiceWrites[idempotencyKey] = (signature: signature, invoice: invoice);
      await _recordDemoMutation('issueJobInvoice', {
        'jobId': jobId,
        'description': description.trim(),
        'totalPaise': totalPaise,
        'idempotencyKey': idempotencyKey,
      });
      return invoice;
    }
    final latest = job.estimates.firstOrNull;
    if (!_demoRehydrating && latest != null && latest['approvedTotalPaise'] != totalPaise) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT',
          message: 'Use the approved amount from the latest estimate.');
    }
    if (totalPaise < job.paidPaise) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Invoice total cannot be less than payments already recorded.');
    }
    final invoice = JobInvoice(
      invoiceNumber: 'DEMO-${job.jobNumber}',
      shopName: _branches.firstWhere((branch) => branch.id == job.shopId).name,
      estimateRevisionId: latest != null && latest['approvedTotalPaise'] == totalPaise
          ? (latest['id'] as String?)
          : null,
      customerName: job.customerName, registration: job.registrationDisplay,
      vehicleName: job.makeModel, description: description.trim(),
      totalPaise: totalPaise, businessDate: '2026-12-12',
    );
    _jobs[index] = job.copyWith(invoice: invoice);
    _jobInvoiceWrites[idempotencyKey] = (signature: signature, invoice: invoice);
    await _recordDemoMutation('issueJobInvoice', {
      'jobId': jobId,
      'description': description.trim(),
      'totalPaise': totalPaise,
      'idempotencyKey': idempotencyKey,
    });
    return invoice;
  }

  @override
  Future<void> recordSplitPayment({
    required String jobId, required List<PaymentTender> tenders, required String idempotencyKey,
  }) async {
    await _recordDemoJobPayments(jobId, tenders, idempotencyKey);
  }

  @override
  Future<void> recordJobPayment({
    required String jobId,
    required String mode,
    required int amountPaise,
    required String reference,
    required String idempotencyKey,
  }) async {
    await _recordDemoJobPayments(jobId,
      [PaymentTender(mode: mode, amountPaise: amountPaise, reference: reference)], idempotencyKey);
  }

  Future<void> _recordDemoJobPayments(
    String jobId,
    List<PaymentTender> tenders,
    String idempotencyKey,
  ) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({
      'jobId': jobId,
      'tenders': tenders.map((tender) => tender.toJson()).toList(),
    });
    final previous = _jobPaymentWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      return;
    }
    final idx = _jobs.indexWhere((job) => job.id == jobId);
    if (idx < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    final job = _jobs[idx];
    if (!_isOwner && job.shopId != _managerShopId) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this branch.');
    if (tenders.any((tender) =>
        !const {'CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER'}.contains(tender.mode) ||
        tender.reference.trim().length > 100)) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter valid payment methods and references.');
    }
    final amount = tenders.fold<int>(0, (sum, tender) => sum + tender.amountPaise);
    if (tenders.isEmpty || tenders.any((tender) => tender.amountPaise <= 0) || amount > job.balanceDuePaise) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Check the remaining balance and enter valid payment amounts.');
    }
    final register = _registers[job.shopId];
    if (register?.closedAt != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before recording a payment.');
    final payments = tenders.map((tender) => PaymentRecord(
      id: _nextDemoId('pay'),
      jobId: jobId,
      mode: tender.mode,
      amountPaise: tender.amountPaise,
      reference: tender.reference.trim().isEmpty ? tender.mode : tender.reference.trim(),
      collectedAt: _demoNow(),
    )).toList();
    _jobs[idx] = job.copyWith(
      paidPaise: job.paidPaise + amount,
      payments: [...job.payments, ...payments],
    );
    if (register != null) {
      final cash = tenders.where((tender) => tender.mode == 'CASH').fold<int>(0, (sum, tender) => sum + tender.amountPaise);
      final upi = tenders.where((tender) => tender.mode.startsWith('UPI')).fold<int>(0, (sum, tender) => sum + tender.amountPaise);
      _registers[job.shopId] = register.copyWith(
        cashCollectedPaise: register.cashCollectedPaise + cash,
        upiCollectedPaise: register.upiCollectedPaise + upi,
        bankCollectedPaise: register.bankCollectedPaise + tenders
            .where((tender) => tender.mode == 'BANK_TRANSFER')
            .fold<int>(0, (sum, tender) => sum + tender.amountPaise),
      );
    }
    _jobPaymentWrites[idempotencyKey] = signature;
    await _recordDemoMutation('jobPayments', {
      'jobId': jobId,
      'tenders': tenders.map((tender) => tender.toJson()).toList(),
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<List<WashOrder>> fetchWashes({required String shopId}) async {
    await _ensureDemoHydrated();
    return _washes
        .where((w) => (w.stageIndex < 3 || w.balanceDuePaise > 0) && _matchesShop(w.shopId, shopId))
        .toList();
  }

  @override
  Future<List<WashOrder>> fetchWashHistory({required String shopId}) async {
    await _ensureDemoHydrated();
    return _washes.where((wash) => wash.stageIndex == 3 && _matchesShop(wash.shopId, shopId)).take(50).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchWashPayments(String washId) async {
    await _ensureDemoHydrated();
    return _readWashPayments(washId);
  }

  List<Map<String, dynamic>> _readWashPayments(String washId) {
    final wash = _washes.where((item) => item.id == washId).firstOrNull;
    if (wash == null || (!_isOwner && wash.shopId != _managerShopId)) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    }
    return List.of(_washPayments[washId] ?? const []);
  }

  final Map<String, ({String signature, WashOrder order})> _washCreationKeys = {};

  @override
  Future<WashOrder> createWash(CreateWashInput input, {required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = '${input.shopId}|${input.registration}|${input.segment}|${input.packageName}|${input.assignedWasher}|${input.amountPaise}|${input.paymentMode}|${input.repairJobId}|${input.catalogPackage}|${input.addOns}|${input.billingChoice}|${input.complimentaryReason}';
    final previous = _washCreationKeys[idempotencyKey];
    if (previous != null) {
      if (previous.signature != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      return previous.order;
    }
    final shop = _isOwner ? input.shopId : _managerShopId;
    if (!_isOwner && input.shopId != _managerShopId) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this branch.');
    if (!_branches.any((branch) => branch.id == shop)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose an active branch.');
    if (input.billingChoice != 'COMPLIMENTARY' && input.amountPaise <= 0) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a positive wash price.');
    final complimentary = input.billingChoice == 'COMPLIMENTARY';
    if (!_demoRehydrating && (normalizePlate(input.registration).length < 4 ||
        !const {'SEPARATE', 'COMPLIMENTARY'}.contains(input.billingChoice) ||
        complimentary != input.complimentaryReason.trim().isNotEmpty)) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR',
          message: 'Check the registration and give a reason only for complimentary washes.');
    }

    Map<String, dynamic> resolvePrice(Map<String, Object?> request, String type) {
      final item = _salesDemoState.washCatalog.where((row) =>
          row['id'] == request['id'] && row['shopId'] == shop &&
          row['segment'] == input.segment && row['itemType'] == type &&
          row['isActive'] == true && row['version'] == request['expectedVersion']).firstOrNull;
      if (item == null || (type == 'SERVICE'
          ? item['packageName'] != input.packageName || item['amountPaise'] != input.amountPaise
          : item['amountPaise'] != request['expectedAmountPaise'])) {
        throw const ApiException(statusCode: 409, code: 'CONFLICT',
            message: 'Wash prices changed. Refresh prices and confirm the new total.');
      }
      return item;
    }

    if (input.catalogPackage != null) resolvePrice(input.catalogPackage!, 'SERVICE');
    final addOns = <Map<String, dynamic>>[];
    final selectedIds = <String>{};
    var total = input.amountPaise;
    for (final request in input.addOns) {
      final item = resolvePrice(request, 'ADD_ON');
      if (!selectedIds.add(item['id'] as String)) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR',
            message: 'An add-on can only be selected once.');
      }
      total += item['amountPaise'] as int;
      addOns.add({'id': item['id'], 'name': item['packageName'], 'amountPaise': item['amountPaise']});
    }

    final repair = input.repairJobId == null ? null : _visibleDemoJobs(_jobs).where((job) => job.id == input.repairJobId).firstOrNull;
    if (input.repairJobId != null && (repair == null || repair.shopId != shop || normalizePlate(repair.registrationDisplay) != normalizePlate(input.registration))) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The job or vehicle does not match this wash.');
    }
    final nextNum = _washes.fold<int>(20, (m, w) => w.washNumber > m ? w.washNumber : m) + 1;
    final created = WashOrder(
      id: 'wash_syn_$nextNum',
      washNumber: nextNum,
      businessDate: '2026-12-12',
      shopId: shop,
      registrationDisplay: input.registration.trim().toUpperCase(),
      segment: input.segment,
      packageName: input.packageName,
      assignedWasher: input.assignedWasher,
      amountPaise: complimentary ? 0 : total,
      stageIndex: 0,
      paymentMode: input.paymentMode,
      isPaid: complimentary,
      addOns: addOns,
      repairJobId: repair?.id,
      repairJobNumber: repair?.jobNumber,
      billingChoice: input.billingChoice,
      complimentaryReason: complimentary ? input.complimentaryReason.trim() : null,
    );
    _washes = [created, ..._washes];
    _washCreationKeys[idempotencyKey] = (signature: signature, order: created);
    await _recordDemoMutation('createWash', {
      'input': {
        'shopId': input.shopId,
        'registration': input.registration,
        'segment': input.segment,
        'packageName': input.packageName,
        'assignedWasher': input.assignedWasher,
        'amountPaise': input.amountPaise,
        'paymentMode': input.paymentMode,
        'addOns': input.addOns,
        'catalogPackage': input.catalogPackage,
        'repairJobId': input.repairJobId,
        'billingChoice': input.billingChoice,
        'complimentaryReason': input.complimentaryReason,
      },
      'idempotencyKey': idempotencyKey,
    });
    return created;
  }

  @override
  Future<void> recordWashPayment({required String washId, required List<PaymentTender> tenders, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({'washId': washId, 'tenders': tenders.map((tender) => tender.toJson()).toList()});
    final priorSignature = _washPaymentSignatures[idempotencyKey];
    if (priorSignature != null) {
      if (priorSignature != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different payment details.');
      return;
    }
    final index = _washes.indexWhere((wash) => wash.id == washId);
    if (index < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    final wash = _washes[index];
    if (!_isOwner && wash.shopId != _managerShopId) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    final register = _registers[wash.shopId];
    final amount = tenders.fold<int>(0, (sum, tender) => sum + tender.amountPaise);
    if (tenders.any((tender) =>
        !const {'CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL'}.contains(tender.mode) ||
        tender.reference.trim().length > 100)) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Use cash or UPI and keep references within 100 characters.');
    }
    if (tenders.isEmpty || tenders.any((tender) => tender.amountPaise <= 0) || register?.closedAt != null || amount <= 0 || amount > wash.balanceDuePaise) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Check the balance and cash close before recording payment.');
    }
    final paid = wash.paidPaise + amount;
    _washes[index] = wash.copyWith(paidPaise: paid, isPaid: paid == wash.amountPaise, paymentMode: tenders.last.mode);
    if (register != null) {
      final cash = tenders.where((tender) => tender.mode == 'CASH').fold<int>(0, (sum, tender) => sum + tender.amountPaise);
      final upi = tenders.where((tender) => tender.mode.startsWith('UPI')).fold<int>(0, (sum, tender) => sum + tender.amountPaise);
      _registers[wash.shopId] = register.copyWith(
        cashCollectedPaise: register.cashCollectedPaise + cash,
        upiCollectedPaise: register.upiCollectedPaise + upi,
      );
    }
    _washPaymentSignatures[idempotencyKey] = signature;
    final receiptId = idempotencyKey;
    final collectedAt = _demoNow();
    _washPayments.putIfAbsent(washId, () => []).addAll(tenders.map((tender) => {
      'id': _nextDemoId('wash_payment'),
      'receiptId': receiptId,
      'mode': tender.mode,
      'amountPaise': tender.amountPaise,
      'reference': tender.reference.trim(),
      'businessDate': '2026-12-12',
      'collectedAt': collectedAt,
      'isReversed': false,
      'reversalReason': null,
    }));
    await _recordDemoMutation('washPayment', {
      'washId': washId,
      'tenders': tenders.map((tender) => tender.toJson()).toList(),
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<void> assignWasher({required String washId, required String assignedWasher, required String expectedWasher, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({'washId': washId, 'assignedWasher': assignedWasher.trim(), 'expectedWasher': expectedWasher});
    final previous = _washAssignmentWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different assignment details.');
      return;
    }
    final index = _washes.indexWhere((wash) => wash.id == washId);
    if (index < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    final wash = _washes[index];
    if (!_isOwner && wash.shopId != _managerShopId) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    if (assignedWasher.trim().isEmpty || wash.assignedWasher != expectedWasher || wash.stageIndex >= 3) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The wash assignment changed. Refresh the queue.');
    }
    _washes[index] = wash.copyWith(assignedWasher: assignedWasher.trim());
    _washAssignmentWrites[idempotencyKey] = signature;
    await _recordDemoMutation('assignWasher', {
      'washId': washId,
      'assignedWasher': assignedWasher.trim(),
      'expectedWasher': expectedWasher,
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<WashOrder> advanceWashStage(String washId, {required int expectedStageIndex, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({'washId': washId, 'expectedStageIndex': expectedStageIndex});
    final previous = _washStageWrites[idempotencyKey];
    if (previous != null) {
      if (previous.signature != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different stage details.');
      return previous.order;
    }
    final idx = _washes.indexWhere((w) => w.id == washId);
    if (idx < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    final current = _washes[idx];
    if (!_isOwner && current.shopId != _managerShopId) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Wash order not found.');
    if (current.stageIndex != expectedStageIndex || current.stageIndex >= 3) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The wash stage changed. Refresh the queue.');
    }
    final updated = current.copyWith(stageIndex: current.stageIndex + 1);
    _washes[idx] = updated;
    _washStageWrites[idempotencyKey] = (signature: signature, order: updated);
    await _recordDemoMutation('advanceWashStage', {
      'washId': washId,
      'expectedStageIndex': expectedStageIndex,
      'idempotencyKey': idempotencyKey,
    });
    return updated;
  }

  @override
  Future<List<PartStockItem>> fetchStock({required String shopId}) async {
    await _ensureDemoHydrated();
    return _parts
        .where((p) => _matchesShop(p.shopId, shopId))
        .map((p) => _isOwner
            ? p
            : PartStockItem(
                id: p.id,
                shopId: p.shopId,
                name: p.name,
                sku: p.sku,
                brand: p.brand,
                category: p.category,
                rack: p.rack,
                barcode: p.barcode,
                fitment: p.fitment,
                reserved: p.reserved,
                quantity: p.quantity,
                minimum: p.minimum,
                unit: p.unit,
                sellingPricePaise: p.sellingPricePaise,
                purchasePricePaise: null, // Redacted for non-owners
              ))
        .toList();
  }

  @override
  Future<List<ExternalPurchaseItem>> fetchExternalPurchases({
    required String shopId,
  }) async {
    await _ensureDemoHydrated();
    return _externalPurchases
        .where((e) => _matchesShop(e.shopId, shopId))
        .map((e) => _isOwner
            ? e
            : ExternalPurchaseItem(
                id: e.id,
                shopId: e.shopId,
                jobPlate: e.jobPlate,
                partName: e.partName,
                vendorName: e.vendorName,
                conditionTag: e.conditionTag,
                buyerName: e.buyerName,
                billPricePaise: e.billPricePaise,
                paymentStatus: e.paymentStatus,
                costPaise: null, // Redacted for non-owners
                warrantyNote: e.warrantyNote,
              ))
        .toList();
  }

  @override
  Future<void> adjustStock({required String partId, required double delta, required String idempotencyKey}) async {
    await _ensureDemoHydrated();
    final state = _inventoryDemoState;
    final route = 'ADJUST:/inventory/$partId';
    if (!delta.isFinite || delta <= 0 || delta > 100000) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a positive stock quantity.');
    }
    final deltaMilli = _inventoryMilli(delta);
    if (deltaMilli <= 0 || (deltaMilli / 1000 - delta).abs() > 0.0000001) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Stock quantity supports up to three decimal places.');
    }
    final body = <String, Object?>{'deltaMilli': deltaMilli};
    final replay = _inventoryReplay(state, route, body, idempotencyKey);
    if (replay != null) return;
    final idx = _parts.indexWhere((p) => p.id == partId);
    if (idx < 0) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Inventory item not found.');
    final item = _parts[idx];
    _operationalScope(item.shopId);
    final nextQty = item.quantity + deltaMilli / 1000;
    if (nextQty > 100000 || nextQty < item.reserved) {
      throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The stock quantity changed or exceeds the allowed balance. Refresh inventory.');
    }
    final at = _inventoryNow(state);
    _parts[idx] = item.copyWith(quantity: nextQty);
    _inventoryRecordMovement(state, item, deltaMilli, 'Manual stock receipt', at, 'OTHER', null, 'manual_stock_$idempotencyKey');
    _inventoryRemember(state, route, body, idempotencyKey, {'itemId': item.id, 'quantityMilli': _inventoryMilli(nextQty)});
    await _recordDemoMutation('adjustStock', {
      'partId': partId,
      'delta': delta,
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<void> transferStock({
    required String sku,
    required String fromShopId,
    required String toShopId,
    required double quantity,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    final source = _parts.where((part) => part.sku == sku && part.shopId == fromShopId).firstOrNull;
    if (source == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Source inventory item not found.');
    if (!quantity.isFinite || quantity <= 0 || quantity > 100000 ||
        ((_inventoryMilli(quantity) / 1000) - quantity).abs() > 0.0000001) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a positive transfer quantity with up to three decimal places.');
    }
    await writeStaff(
      'inventory/${source.id}/transfers',
      body: <String, Object?>{
        'destinationShopId': toShopId,
        'quantityMilli': _inventoryMilli(quantity),
        'note': '',
      },
      idempotencyKey: idempotencyKey,
    );
  }

  @override
  Future<CashRegisterSummary> fetchCashSummary({required String shopId}) async {
    await _ensureDemoHydrated();
    final effective = _effectiveShop(shopId);
    if (effective == 'all') {
      final all = _registers.values;
      return CashRegisterSummary(
        shopId: 'all',
        businessDate: '2026-12-12',
        openingPaise: all.fold(0, (s, r) => s + r.openingPaise),
        cashCollectedPaise: all.fold(0, (s, r) => s + r.cashCollectedPaise),
        upiCollectedPaise: all.fold(0, (s, r) => s + r.upiCollectedPaise),
        bankCollectedPaise: all.fold(0, (s, r) => s + r.bankCollectedPaise),
        cashExpensesPaise: all.fold(0, (s, r) => s + r.cashExpensesPaise),
        ownerPickupPaise: all.fold(0, (s, r) => s + r.ownerPickupPaise),
        pendingDuesPaise: _dues.fold<int>(0, (sum, due) => sum + due.duePaise),
      );
    }
    final register = _registers[effective];
    if (register == null) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Cash register not found for this shop.');
    }
    return register.copyWith(
      pendingDuesPaise: _dues.where((due) => due.shopId == register.shopId)
          .fold<int>(0, (sum, due) => sum + due.duePaise),
    );
  }

  @override
  Future<void> logCashExpense({
    required String shopId,
    required int amountPaise,
    required String description,
    required bool isOwnerPickup,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    if (!_isOwner && shopId != _managerShopId) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this branch.');
    if (!_branches.any((branch) => branch.id == shopId) || amountPaise <= 0 || description.trim().isEmpty || description.trim().length > 300) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid branch, positive amount and description.');
    }
    if (isOwnerPickup && !_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can record an owner pickup.');
    final signature = _canonicalDemoValue({'shopId': shopId, 'amountPaise': amountPaise, 'description': description.trim(), 'isOwnerPickup': isOwnerPickup});
    final previous = _cashExpenseWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different cash details.');
      return;
    }
    final target = shopId;
    final reg = _registers[target];
    if (reg == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Cash register not found.');
    if (reg.closedAt != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is closed. Reopen it before recording an outflow.');
    _registers[target] = reg.copyWith(
      cashExpensesPaise:
          isOwnerPickup ? null : reg.cashExpensesPaise + amountPaise,
      ownerPickupPaise:
          isOwnerPickup ? reg.ownerPickupPaise + amountPaise : null,
    );
    _operationalState.cashExpenses.add({
      'id': 'expense-$idempotencyKey', 'shopId': shopId, 'businessDate': reg.businessDate,
      'kind': isOwnerPickup ? 'OWNER_PICKUP' : 'EXPENSE', 'amountPaise': amountPaise,
      'count': 1, 'description': description.trim(), 'recordedAt': _demoNow(),
      'recordedBy': _isOwner ? 'Owner workspace' : managerActorName,
    });
    _cashExpenseWrites[idempotencyKey] = signature;
    await _recordDemoMutation('cashExpense', {
      'shopId': shopId,
      'amountPaise': amountPaise,
      'description': description.trim(),
      'isOwnerPickup': isOwnerPickup,
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<void> saveCashClosing({
    required String shopId,
    required String businessDate,
    required int countedPaise,
    String? note,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    if (!_isOwner && shopId != _managerShopId) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this branch.');
    if (!_branches.any((branch) => branch.id == shopId) || !_validDemoDate(businessDate) || countedPaise < 0 || (note?.length ?? 0) > 300) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid branch, business date, closing amount and note.');
    }
    final signature = _canonicalDemoValue({'shopId': shopId, 'businessDate': businessDate, 'countedPaise': countedPaise, 'note': note});
    final previous = _cashClosingWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different closing details.');
      return;
    }
    final target = shopId;
    final reg = _registers[target];
    if (reg == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Cash register not found.');
    if (reg.businessDate != businessDate) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The register business date changed. Refresh the cash screen.');
    if (reg.closedAt != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The cash register is already closed.');
    _registers[target] = reg.copyWith(
      countedClosingPaise: countedPaise,
      closingNote: note,
      closedAt: _demoNow(),
    );
    _operationalState.cashClosures.add({
      'id': 'close-$idempotencyKey', 'shopId': shopId,
      'shopName': _branches.firstWhere((branch) => branch.id == shopId).name,
      'businessDate': businessDate, 'openingPaise': reg.openingPaise,
      'cashCollectedPaise': reg.cashCollectedPaise, 'expectedPaise': reg.expectedDrawerPaise,
      'countedPaise': countedPaise, 'variancePaise': countedPaise - reg.expectedDrawerPaise,
      'note': note, 'closedAt': _registers[target]!.closedAt,
      'closedByName': _isOwner ? 'Owner workspace' : managerActorName,
    });
    _cashClosingWrites[idempotencyKey] = signature;
    await _recordDemoMutation('cashClosing', {
      'shopId': shopId,
      'businessDate': businessDate,
      'countedPaise': countedPaise,
      'note': note,
      'idempotencyKey': idempotencyKey,
    });
  }

  @override
  Future<List<UdharDueItem>> fetchUdharDues({required String shopId}) async {
    await _ensureDemoHydrated();
    return _dues
        .where((d) => d.duePaise > 0 && _matchesShop(d.shopId, shopId))
        .toList();
  }

  @override
  Future<void> collectUdhar({
    required String dueId,
    required String mode,
    required int amountPaise,
    required String idempotencyKey,
  }) async {
    await _ensureDemoHydrated();
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    }
    final signature = _canonicalDemoValue({'dueId': dueId, 'mode': mode, 'amountPaise': amountPaise});
    final previous = _dueCollectionWrites[idempotencyKey];
    if (previous != null) {
      if (previous != signature) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different collection details.');
      return;
    }
    final tender = PaymentTender(
      mode: mode == 'UPI' || mode == 'UPI_QR' ? 'UPI_SHOP_QR' : mode,
      amountPaise: amountPaise, reference: '',
    );
    if (_openingDues.containsKey(dueId)) {
      await _writeOpeningDuesDemo('opening-dues/$dueId/payments',
          {'tenders': [tender.toJson()]}, idempotencyKey);
    } else {
      await _recordDemoJobPayments(dueId, [tender], idempotencyKey);
      return;
    }
    _dueCollectionWrites[idempotencyKey] = signature;
    await _recordDemoMutation('dueCollection', {
      'dueId': dueId,
      'mode': mode,
      'amountPaise': amountPaise,
      'idempotencyKey': idempotencyKey,
    });
  }
}
