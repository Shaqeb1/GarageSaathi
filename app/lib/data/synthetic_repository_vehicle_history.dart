part of 'synthetic_repository.dart';

final Expando<_VehicleHistoryDemoState> _vehicleHistoryDemoStates =
    Expando<_VehicleHistoryDemoState>();

class _VehicleHistoryDemoState {
  int clockTick = 0;
  final Map<String, Map<String, Object?>> writes = {};
  final Map<String, Map<String, dynamic>> customers = {};
  final Map<String, Map<String, dynamic>> vehicles = {};
  final Map<String, String> originalCustomerByVehicle = {};
  final Map<String, String> currentCustomerByVehicle = {};
  final Map<String, int> ownershipRevisionByVehicle = {};
  final List<Map<String, dynamic>> odometerCorrections = [];
  final List<Map<String, dynamic>> ownershipEvents = [];
}

extension _VehicleHistoryDemoRepository on SyntheticWorkshopRepository {
  _VehicleHistoryDemoState get _vehicleHistoryDemoState =>
      _vehicleHistoryDemoStates[this] ??= _seedVehicleHistoryDemo();

  /// Erased by resetDemoData after the parent wires in this independent part.
  void _resetVehicleHistoryDemo() => _vehicleHistoryDemoStates[this] = null;

  _VehicleHistoryDemoState _seedVehicleHistoryDemo() {
    final state = _VehicleHistoryDemoState();
    _vehicleHistoryEnsureProfiles(state);

    // A reasoned correction demonstrates the difference between a visit
    // reading and an owner correction. The current profile value matches the
    // corrected value; the immutable job intake reading remains untouched.
    final swift = state.vehicles.values
        .where((row) => row['registrationDisplay'] == 'MH02 DK 4281')
        .firstOrNull;
    if (swift != null && swift['lastOdometerKm'] is int) {
      state.odometerCorrections.add({
        'id': 'odo_correction_demo_swift_1',
        'vehicleId': swift['id'],
        'shopId': swift['shopId'],
        'previousOdometerKm': 42000,
        'correctedOdometerKm': swift['lastOdometerKm'],
        'reason': 'Verified against the service receipt before correcting the profile.',
        'recordedAt': '2026-12-10T08:15:00.000Z',
        'recordedBy': 'Owner demo',
        'shopName': _vehicleHistoryShopName('${swift['shopId']}'),
      });
    }
    return state;
  }

  void _vehicleHistoryEnsureProfiles(_VehicleHistoryDemoState state) {
    final operationalJobs = _visibleDemoJobs(_jobs).toList();
    final customerRows = _directoryCustomers(operationalJobs);
    for (final row in customerRows) {
      final id = '${row['id']}';
      state.customers.putIfAbsent(id, () => <String, dynamic>{
        ...Map<String, dynamic>.from(row),
        'profileRevision': 0,
        'phoneLast4': null,
      });
    }
    for (final row in _directoryVehicles(operationalJobs)) {
      final id = '${row['id']}';
      final originalCustomerId = '${row['customerId']}';
      state.vehicles.putIfAbsent(id, () => <String, dynamic>{
        ...Map<String, dynamic>.from(row),
        'profileRevision': 0,
        'fuelType': 'PETROL',
        'transmission': 'MANUAL',
      });
      state.originalCustomerByVehicle.putIfAbsent(id, () => originalCustomerId);
      state.currentCustomerByVehicle.putIfAbsent(id, () => originalCustomerId);
      state.ownershipRevisionByVehicle.putIfAbsent(id, () => 0);
    }
  }

  Future<Map<String, dynamic>?> _readVehicleHistoryDemo(
    String path,
    Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'customers', 'vehicles'}.contains(parts.first)) {
      return null;
    }
    final resource = parts.first;
    if (resource == 'vehicles' && parts.length == 2 && parts[1] == 'search') {
      return null;
    }
    if (parts.length > 3 || (parts.length == 3 && resource != 'vehicles')) {
      return null;
    }

    final state = _vehicleHistoryDemoState;
    _vehicleHistoryEnsureProfiles(state);
    final rawScope = query?['shopId'] ?? query?['shop_id'];
    final scope = _vehicleHistoryReadScope(rawScope);

    if (parts.length == 1) {
      final limit = _vehicleHistoryPageLimit(query?['limit'], 50, 100);
      final offset = _vehicleHistoryOffset(query?['offset']);
      final term = (query?['q'] ?? '').trim().toUpperCase();
      if (resource == 'customers') {
        final rows = _vehicleHistoryCustomerRows(state, scope).where((row) {
          if (term.isEmpty) return true;
          if ('${row['name']}'.toUpperCase().contains(term)) return true;
          if (row['phoneLast4'] == term) return true;
          final plateTerm = normalizePlate(query?['q'] ?? '');
          return plateTerm.isNotEmpty && _vehicleHistoryVehiclesForCustomer(state, '${row['id']}', scope)
              .any((vehicle) => normalizePlate('${vehicle['registrationDisplay']}').contains(plateTerm));
        }).toList();
        final pageRows = rows.skip(offset).take(limit + 1).toList();
        return {
          'customers': pageRows.take(limit).map((row) => {
            'id': row['id'],
            'name': row['name'],
            'phoneLast4': row['phoneLast4'],
            'profileRevision': row['profileRevision'],
            'vehicleCount': row['vehicleCount'],
            'totalVisits': row['totalVisits'],
            'lastVisitDate': row['lastVisitDate'],
          }).toList(),
          'page': {'limit': limit, 'offset': offset, 'hasMore': pageRows.length > limit},
        };
      }
      final rows = _vehicleHistoryVehicleRows(state, scope).where((row) {
        if (term.isEmpty) return true;
        final plateTerm = normalizePlate(query?['q'] ?? '');
        return row['phoneLast4'] == term ||
            (plateTerm.isNotEmpty && normalizePlate('${row['registrationDisplay']}').contains(plateTerm)) ||
            '${row['makeModel']}'.toUpperCase().contains(term) ||
            '${row['customerName']}'.toUpperCase().contains(term);
      }).toList();
      final pageRows = rows.skip(offset).take(limit + 1).toList();
      return {
        'vehicles': pageRows.take(limit).map((row) => {
          for (final key in const [
            'id', 'registrationDisplay', 'makeModel', 'profileRevision', 'segment',
            'fuelType', 'transmission', 'lastOdometerKm', 'customerId', 'customerName',
            'totalVisits', 'lastVisitDate', 'phoneLast4',
          ]) key: row[key],
        }).toList(),
        'page': {'limit': limit, 'offset': offset, 'hasMore': pageRows.length > limit},
      };
    }

    if (parts.length == 2 && resource == 'customers') {
      final customer = _vehicleHistoryCustomer(state, parts[1], scope);
      if (customer == null) _vehicleHistoryThrow(404, 'NOT_FOUND', 'Customer not found.');
      final vehicles = _vehicleHistoryVehiclesForCustomer(state, parts[1], scope).map((vehicle) {
        final currentOwnerId = state.currentCustomerByVehicle['${vehicle['id']}'] ?? '${vehicle['customerId']}';
        final currentOwner = state.customers[currentOwnerId];
        return {
          'id': vehicle['id'],
          'registrationDisplay': vehicle['registrationDisplay'],
          'makeModel': vehicle['makeModel'],
          'profileRevision': vehicle['profileRevision'],
          'segment': vehicle['segment'],
          'fuelType': vehicle['fuelType'],
          'transmission': vehicle['transmission'],
          'lastOdometerKm': vehicle['lastOdometerKm'],
          'totalVisits': vehicle['totalVisits'],
          'lastVisitDate': vehicle['lastVisitDate'],
          'isCurrentOwner': currentOwnerId == parts[1],
          'currentOwnerName': currentOwner?['name'] ?? vehicle['customerName'],
        };
      }).toList();
      return {'customer': {
        'id': customer['id'],
        'name': customer['name'],
        'phoneLast4': _relationsDemoState.customerContacts["$scope|${parts[1]}"]?['phoneLast4'] ?? customer['phoneLast4'],
        'profileRevision': customer['profileRevision'],
        'vehicles': vehicles,
      }};
    }

    if (parts.length == 2 && resource == 'vehicles') {
      final vehicle = _vehicleHistoryVehicle(state, parts[1], scope);
      if (vehicle == null) _vehicleHistoryThrow(404, 'NOT_FOUND', 'Vehicle not found.');
      final visitLimit = _vehicleHistoryPageLimit(query?['visitLimit'], 50, 100);
      final visitOffset = _vehicleHistoryOffset(query?['visitOffset']);
      final visits = _vehicleHistoryVisits('${vehicle['id']}', scope, includeUnmetered: true);
      final pageRows = visits.skip(visitOffset).take(visitLimit + 1).toList();
      final currentOwnerId = state.currentCustomerByVehicle['${vehicle['id']}'] ?? '${vehicle['customerId']}';
      final owner = state.customers[currentOwnerId];
      final lastVisitDate = visits.isEmpty
          ? null
          : visits.map((row) => '${row['businessDate']}').reduce(
              (a, b) => a.compareTo(b) >= 0 ? a : b,
            );
      return {'vehicle': {
        'id': vehicle['id'],
        'shopId': vehicle['shopId'],
        'registrationDisplay': vehicle['registrationDisplay'],
        'makeModel': vehicle['makeModel'],
        'profileRevision': vehicle['profileRevision'],
        'segment': vehicle['segment'],
        'fuelType': vehicle['fuelType'],
        'transmission': vehicle['transmission'],
        'lastOdometerKm': vehicle['lastOdometerKm'],
        'customerId': currentOwnerId,
        'customerName': owner?['name'] ?? vehicle['customerName'],
        'phoneLast4': vehicle['phoneLast4'],
        'totalVisits': visits.length,
        'lastVisitDate': lastVisitDate,
        'visits': pageRows.take(visitLimit).map((row) => {
          'jobId': row['jobId'], 'jobNumber': row['jobNumber'], 'shopId': row['shopId'],
          'shopName': row['shopName'], 'businessDate': row['businessDate'], 'stage': row['stage'],
          'odometerKm': row['odometerKm'], 'complaintSummary': row['complaintSummary'],
          'invoiceDescription': row['invoiceDescription'],
          'customerName': row['customerName'], 'customerId': row['customerId'], 'invoicePaise': row['invoicePaise'],
        }).toList(),
        'visitsPage': {'limit': visitLimit, 'offset': visitOffset, 'hasMore': pageRows.length > visitLimit},
      }};
    }

    if (parts.length == 3 && parts[2] == 'odometer-history') {
      final vehicle = _vehicleHistoryVehicle(state, parts[1], scope);
      if (vehicle == null) _vehicleHistoryThrow(404, 'NOT_FOUND', 'Vehicle is not available in this branch directory.');
      final visitLimit = _vehicleHistoryPageLimit(query?['limit'] ?? query?['visitLimit'], 100, 200);
      final visitOffset = _vehicleHistoryOffset(query?['offset'] ?? query?['visitOffset']);
      final correctionLimit = _vehicleHistoryPageLimit(query?['correctionLimit'], 100, 200);
      final correctionOffset = _vehicleHistoryOffset(query?['correctionOffset']);
      final visits = _vehicleHistoryVisits('${vehicle['id']}', scope);
      final corrections = state.odometerCorrections.where((row) => row['vehicleId'] == vehicle['id'] &&
          _vehicleHistoryInScope('${row['shopId']}', scope)).toList()
        ..sort(_vehicleHistoryNewestFirst);
      final visitPage = visits.skip(visitOffset).take(visitLimit + 1).toList();
      final correctionPage = corrections.skip(correctionOffset).take(correctionLimit + 1).toList();
      return {
        'history': visitPage.take(visitLimit).map((row) => Map<String, dynamic>.from(row)).toList(),
        'corrections': correctionPage.take(correctionLimit).map((row) => Map<String, dynamic>.from(row)).toList(),
        'page': {'limit': visitLimit, 'offset': visitOffset, 'hasMore': visitPage.length > visitLimit},
        'correctionsPage': {
          'limit': correctionLimit, 'offset': correctionOffset,
          'hasMore': correctionPage.length > correctionLimit,
        },
      };
    }

    if (parts.length == 3 && parts[2] == 'ownership-history') {
      final vehicle = _vehicleHistoryVehicle(state, parts[1], scope);
      if (vehicle == null) _vehicleHistoryThrow(404, 'NOT_FOUND', 'Vehicle is not available in this branch.');
      final limit = _vehicleHistoryPageLimit(query?['limit'], 50, 100);
      final offset = _vehicleHistoryOffset(query?['offset']);
      final history = state.ownershipEvents.where((row) => row['vehicleId'] == vehicle['id'] &&
          _vehicleHistoryInScope('${row['shopId']}', scope)).toList()
        ..sort((a, b) => (b['revision'] as int).compareTo(a['revision'] as int));
      final pageRows = history.skip(offset).take(limit + 1).toList();
      return {
        'ownershipRevision': state.ownershipRevisionByVehicle['${vehicle['id']}'] ?? 0,
        'history': pageRows.take(limit).map((row) => Map<String, dynamic>.from(row)).toList(),
        'page': {'limit': limit, 'offset': offset, 'hasMore': pageRows.length > limit},
      };
    }
    return null;
  }

  Future<Map<String, dynamic>?> _writeVehicleHistoryDemo(
    String path,
    Map<String, Object?> body,
    String idempotencyKey,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length != 3 || !const {'customers', 'vehicles'}.contains(parts.first) ||
        !const {'profile', 'ownership'}.contains(parts[2])) {
      return null;
    }
    final isOwnership = parts.first == 'vehicles' && parts[2] == 'ownership';
    if (parts[2] == 'ownership' && !isOwnership) return null;
    if (!_isOwner) _vehicleHistoryThrow(403, 'BRANCH_FORBIDDEN', 'Only an owner admin can edit shared customer or vehicle identity details.');
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      _vehicleHistoryThrow(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    }
    final shopId = _vehicleHistoryWriteShop(body['shopId']);
    final state = _vehicleHistoryDemoState;
    _vehicleHistoryEnsureProfiles(state);
    final id = parts[1];
    final entity = isOwnership
        ? _vehicleHistoryVehicle(state, id, shopId)
        : parts.first == 'vehicles'
            ? _vehicleHistoryVehicle(state, id, shopId)
            : _vehicleHistoryCustomer(state, id, shopId);
    if (entity == null) {
      _vehicleHistoryThrow(404, 'NOT_FOUND', isOwnership
        ? 'Vehicle is not available in this branch.'
        : 'Profile is not available in this branch.');
    }
    if (parts.first == 'customers' && !isOwnership &&
        !_visibleDemoJobs(_jobs).any((job) => job.shopId == shopId &&
            _vehicleHistoryCustomerIdForJob(job) == id)) {
      _vehicleHistoryThrow(404, 'NOT_FOUND', 'Profile is not available in this branch.');
    }
    final writableEntity = parts.first == 'vehicles' ? state.vehicles[id]! : entity;

    final writeKey = '$path|$idempotencyKey';
    final requestSignature = _canonicalDemoValue(body);
    final prior = state.writes[writeKey];
    if (prior != null) {
      if (prior['request'] != requestSignature) {
        _vehicleHistoryThrow(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
      }
      return Map<String, dynamic>.from(prior['response'] as Map);
    }

    final response = isOwnership
        ? _vehicleHistoryChangeOwner(state, writableEntity, shopId, body)
        : _vehicleHistoryEditProfile(state, parts.first, writableEntity, shopId, body);
    state.writes[writeKey] = {
      'request': requestSignature,
      'response': Map<String, dynamic>.from(response),
    };
    return response;
  }

  Map<String, dynamic> _vehicleHistoryEditProfile(
    _VehicleHistoryDemoState state,
    String resource,
    Map<String, dynamic> profile,
    String shopId,
    Map<String, Object?> body,
  ) {
    final expectedRevision = _vehicleHistoryInt(body['expectedRevision']);
    if (expectedRevision == null || expectedRevision < 0) {
      _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'Profile details are invalid.');
    }
    if (expectedRevision != profile['profileRevision']) {
      _vehicleHistoryThrow(409, 'CONFLICT', 'The profile changed in another update. Reload before saving.');
    }
    if (resource == 'customers') {
      final name = body['name']?.toString().trim() ?? '';
      if (name.isEmpty || name.length > 100) _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'Profile details are invalid.');
      profile['name'] = name;
      profile['profileRevision'] = expectedRevision + 1;
      return {'data': {'id': profile['id'], 'kind': 'customer', 'revision': expectedRevision + 1}, 'meta': {'requestId': 'demo-profile-edit'}};
    }

    final model = body['makeModel']?.toString().trim() ?? '';
    final segment = body['segment']?.toString() ?? '';
    final fuel = body['fuelType']?.toString() ?? '';
    final transmission = body['transmission']?.toString() ?? '';
    final odometer = body['lastOdometerKm'];
    const validSegments = {'TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY'};
    const validFuel = {'PETROL', 'DIESEL', 'CNG', 'HYBRID', 'EV'};
    const validTransmission = {'MANUAL', 'AUTOMATIC'};
    final odoInt = odometer == null ? null : _vehicleHistoryInt(odometer);
    if (model.length < 2 || model.length > 100 || !validSegments.contains(segment) ||
        !validFuel.contains(fuel) || !validTransmission.contains(transmission) ||
        (odometer != null && (odoInt == null || odoInt < 0 || odoInt > 2000000))) {
      _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'Profile details are invalid.');
    }
    final previousOdometer = profile['lastOdometerKm'] as int?;
    final odometerChanged = odoInt != previousOdometer;
    final reason = body['odometerCorrectionReason']?.toString().trim() ?? '';
    if (odometerChanged && (reason.length < 5 || reason.length > 500)) {
      _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'A reason of at least 5 characters is required to correct the profile odometer.');
    }
    profile
      ..['makeModel'] = model
      ..['segment'] = segment
      ..['fuelType'] = fuel
      ..['transmission'] = transmission
      ..['lastOdometerKm'] = odoInt
      ..['profileRevision'] = expectedRevision + 1;
    if (odometerChanged) {
      final correctionId = 'odo_correction_demo_${state.odometerCorrections.length + 1}';
      state.odometerCorrections.add({
        'id': correctionId,
        'vehicleId': profile['id'],
        'shopId': shopId,
        'previousOdometerKm': previousOdometer,
        'correctedOdometerKm': odoInt,
        'reason': reason,
        'recordedAt': _vehicleHistoryNow(state),
        'recordedBy': 'Owner demo',
        'shopName': _vehicleHistoryShopName(shopId),
      });
    }
    return {'data': {'id': profile['id'], 'kind': 'vehicle', 'revision': expectedRevision + 1}, 'meta': {'requestId': 'demo-profile-edit'}};
  }

  Map<String, dynamic> _vehicleHistoryChangeOwner(
    _VehicleHistoryDemoState state,
    Map<String, dynamic> vehicle,
    String shopId,
    Map<String, Object?> body,
  ) {
    final expectedRevision = _vehicleHistoryInt(body['expectedRevision']);
    final newOwnerName = body['newOwnerName']?.toString().trim() ?? '';
    final effectiveDate = body['effectiveDate']?.toString().trim() ?? '';
    final reason = body['reason']?.toString().trim() ?? '';
    final parsedDate = DateTime.tryParse('${effectiveDate}T00:00:00.000Z');
    if (expectedRevision == null || expectedRevision < 0 || newOwnerName.isEmpty ||
        newOwnerName.length > 100 || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(effectiveDate) ||
        parsedDate == null || parsedDate.toIso8601String().substring(0, 10) != effectiveDate ||
        reason.isEmpty || reason.length > 300) {
      _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'Enter an owner name, effective date and reason.');
    }
    final vehicleId = '${vehicle['id']}';
    final currentRevision = state.ownershipRevisionByVehicle[vehicleId] ?? 0;
    if (expectedRevision != currentRevision) {
      _vehicleHistoryThrow(409, 'CONFLICT', 'Ownership changed in another update. Reload the vehicle.');
    }
    final previousCustomerId = state.currentCustomerByVehicle[vehicleId] ?? '${vehicle['customerId']}';
    final previousOwner = state.customers[previousCustomerId];
    final previousOwnerName = '${previousOwner?['name'] ?? vehicle['customerName']}';
    if (previousOwnerName.trim().toLowerCase() == newOwnerName.toLowerCase()) {
      _vehicleHistoryThrow(400, 'VALIDATION_ERROR', 'The new owner name matches the current owner.');
    }
    final revision = currentRevision + 1;
    final nextCustomerId = 'demo-owner-${vehicleId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}-$revision';
    state.customers[nextCustomerId] = {
      'id': nextCustomerId,
      'shopId': shopId,
      'name': newOwnerName,
      'phoneLast4': null,
      'profileRevision': 0,
      'vehicleCount': 1,
      'totalVisits': 0,
      'lastVisitDate': null,
      'createdAt': _vehicleHistoryNow(state),
    };
    state.currentCustomerByVehicle[vehicleId] = nextCustomerId;
    state.ownershipRevisionByVehicle[vehicleId] = revision;
    state.ownershipEvents.add({
      'id': 'ownership_demo_${vehicleId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}_$revision',
      'vehicleId': vehicleId,
      'shopId': shopId,
      'revision': revision,
      'effectiveDate': effectiveDate,
      'reason': reason,
      'recordedAt': _vehicleHistoryNow(state),
      'recordedBy': 'Owner demo',
      'previousOwnerName': previousOwnerName,
      'nextOwnerName': newOwnerName,
    });
    return {'data': {
      'vehicleId': vehicleId,
      'revision': revision,
      'previousOwnerName': previousOwnerName,
      'nextOwnerName': newOwnerName,
      'effectiveDate': effectiveDate,
      'newCustomerId': nextCustomerId,
    }, 'meta': {'requestId': 'demo-ownership-change'}};
  }

  List<Map<String, dynamic>> _vehicleHistoryCustomerRows(
    _VehicleHistoryDemoState state,
    String scope,
  ) {
    final rows = _directoryCustomers(_visibleDemoJobs(_jobs)
        .where((job) => _vehicleHistoryInScope(job.shopId, scope)).toList())
        .map((row) => Map<String, dynamic>.from(row)).toList();
    final byId = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final profile = state.customers['${row['id']}'];
      row['name'] = profile?['name'] ?? row['name'];
      row['phoneLast4'] = _relationsDemoState.customerContacts["$scope|${row['id']}"]?['phoneLast4'] ?? profile?['phoneLast4'];
      row['profileRevision'] = profile?['profileRevision'] ?? 0;
      byId['${row['id']}'] = row;
    }
    for (final entry in state.customers.entries) {
      final customer = entry.value;
      if (!_vehicleHistoryInScope('${customer['shopId'] ?? _managerShopId}', scope)) continue;
      final ownedVehicles = _vehicleHistoryVehiclesForCustomer(state, entry.key, scope);
      if (byId.containsKey(entry.key) || ownedVehicles.isEmpty) continue;
      byId[entry.key] = {
        'id': entry.key,
        'name': customer['name'],
        'phoneLast4': customer['phoneLast4'],
        'profileRevision': customer['profileRevision'] ?? 0,
        'vehicleCount': ownedVehicles.length,
        'totalVisits': 0,
        'lastVisitDate': null,
        'shopId': customer['shopId'] ?? ownedVehicles.first['shopId'],
      };
    }
    return byId.values.toList()..sort((a, b) {
      final date = '${b['lastVisitDate'] ?? ''}'.compareTo('${a['lastVisitDate'] ?? ''}');
      return date != 0 ? date : '${a['name']}'.compareTo('${b['name']}');
    });
  }

  List<Map<String, dynamic>> _vehicleHistoryVehicleRows(
    _VehicleHistoryDemoState state,
    String scope,
  ) => _directoryVehicles(_visibleDemoJobs(_jobs)
      .where((job) => _vehicleHistoryInScope(job.shopId, scope)).toList())
      .map((row) {
        final profile = state.vehicles['${row['id']}'] ?? row;
        final currentOwnerId = state.currentCustomerByVehicle['${row['id']}'] ?? '${row['customerId']}';
        final owner = state.customers[currentOwnerId];
        return <String, dynamic>{
          ...Map<String, dynamic>.from(row),
          'makeModel': profile['makeModel'] ?? row['makeModel'],
          'profileRevision': profile['profileRevision'] ?? 0,
          'segment': profile['segment'] ?? row['segment'],
          'fuelType': profile['fuelType'] ?? 'PETROL',
          'transmission': profile['transmission'] ?? 'MANUAL',
          'lastOdometerKm': profile.containsKey('lastOdometerKm')
              ? profile['lastOdometerKm']
              : row['lastOdometerKm'],
          'customerId': currentOwnerId,
          'customerName': owner?['name'] ?? row['customerName'],
          'phoneLast4': _relationsDemoState.customerContacts['$scope|$currentOwnerId']?['phoneLast4'] ?? owner?['phoneLast4'],
        };
      }).toList();

  List<Map<String, dynamic>> _vehicleHistoryVehiclesForCustomer(
    _VehicleHistoryDemoState state,
    String customerId,
    String scope,
  ) {
    final rows = _vehicleHistoryVehicleRows(state, scope);
    return rows.where((vehicle) {
      final vehicleId = '${vehicle['id']}';
      return state.currentCustomerByVehicle[vehicleId] == customerId ||
          state.originalCustomerByVehicle[vehicleId] == customerId;
    }).toList();
  }

  Map<String, dynamic>? _vehicleHistoryCustomer(
    _VehicleHistoryDemoState state,
    String customerId,
    String scope,
  ) {
    final profile = state.customers[customerId];
    if (profile == null || !_vehicleHistoryInScope('${profile['shopId'] ?? _managerShopId}', scope)) return null;
    final hasVisit = _visibleDemoJobs(_jobs).any((job) => _vehicleHistoryInScope(job.shopId, scope) &&
        _vehicleHistoryCustomerIdForJob(job) == customerId);
    final hasOwnedVehicle = _vehicleHistoryVehiclesForCustomer(state, customerId, scope).isNotEmpty;
    return hasVisit || hasOwnedVehicle ? profile : null;
  }

  String _vehicleHistoryCustomerIdForJob(JobItem job) {
    final row = _directoryCustomers(_visibleDemoJobs(_jobs)
        .where((item) => item.shopId == job.shopId && item.customerName == job.customerName).toList()).firstOrNull;
    return '${row?['id'] ?? ''}';
  }

  Map<String, dynamic>? _vehicleHistoryVehicle(
    _VehicleHistoryDemoState state,
    String vehicleId,
    String scope,
  ) {
    final row = _vehicleHistoryVehicleRows(state, scope).where((item) => item['id'] == vehicleId).firstOrNull;
    return row;
  }

  List<Map<String, dynamic>> _vehicleHistoryVisits(String vehicleId, String scope, {bool includeUnmetered = false}) {
    final vehicle = _vehicleHistoryDemoState.vehicles[vehicleId];
    if (vehicle == null) return [];
    final rows = _visibleDemoJobs(_jobs).where((job) => job.shopId == vehicle['shopId'] &&
        job.registrationDisplay == vehicle['registrationDisplay'] && _vehicleHistoryInScope(job.shopId, scope))
      .where((job) => includeUnmetered || job.odometerKm != null)
      .map((job) => <String, dynamic>{
        'id': 'odo_job_${job.id}',
        'vehicleId': vehicleId,
        'shopId': job.shopId,
        'shopName': _vehicleHistoryShopName(job.shopId),
        'jobId': job.id,
        'jobNumber': job.jobNumber,
        if (includeUnmetered) ...{
          'complaintSummary': job.complaintSummary, 'customerName': job.customerName,
          'invoiceDescription': job.invoice?.description,
          'customerId': _vehicleHistoryCustomerIdForJob(job), 'invoicePaise': job.invoice?.totalPaise,
        },
        'odometerKm': job.odometerKm,
        'source': 'JOB_VISIT',
        'note': null,
        'recordedAt': '${job.businessDate}T10:00:00.000Z',
        'recordedBy': job.assignedStaffName ?? (_isOwner ? 'Owner demo' : managerActorName),
        'businessDate': job.businessDate,
        'stage': job.stage,
      }).toList()..sort(_vehicleHistoryNewestFirst);
    return rows;
  }

  int _vehicleHistoryNewestFirst(Map<String, dynamic> a, Map<String, dynamic> b) {
    final date = '${b['recordedAt'] ?? ''}'.compareTo('${a['recordedAt'] ?? ''}');
    return date != 0 ? date : '${b['id']}'.compareTo('${a['id']}');
  }

  String _vehicleHistoryReadScope(String? raw) {
    final requested = raw?.trim();
    if (!_isOwner && requested != null && requested.isNotEmpty && requested != _managerShopId) {
      _vehicleHistoryThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for the requested branch.');
    }
    final scope = _isOwner ? (requested == null || requested.isEmpty ? 'all' : requested) : _managerShopId;
    if (scope != 'all' && !_branches.any((branch) => branch.id == scope)) {
      _vehicleHistoryThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for the requested branch.');
    }
    return scope;
  }

  String _vehicleHistoryWriteShop(Object? raw) {
    final requested = raw?.toString().trim() ?? '';
    if (requested.isEmpty || requested == 'all' || !_branches.any((branch) => branch.id == requested)) {
      _vehicleHistoryThrow(403, 'BRANCH_FORBIDDEN', 'A specific accessible branch is required for profile changes.');
    }
    return requested;
  }

  bool _vehicleHistoryInScope(String shopId, String scope) => scope == 'all' || shopId == scope;

  String _vehicleHistoryShopName(String shopId) =>
      _branches.where((branch) => branch.id == shopId).map((branch) => branch.name).firstOrNull ?? shopId;

  int _vehicleHistoryPageLimit(String? raw, int fallback, int max) {
    final value = int.tryParse(raw ?? '') ?? fallback;
    return value < 1 ? fallback : value.clamp(1, max).toInt();
  }

  int _vehicleHistoryOffset(String? raw) =>
      (int.tryParse(raw ?? '') ?? 0).clamp(0, 1000000).toInt();

  int? _vehicleHistoryInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num && raw == raw.toInt()) return raw.toInt();
    return null;
  }

  String _vehicleHistoryNow(_VehicleHistoryDemoState state) =>
      DateTime.utc(2026, 12, 12, 6).add(Duration(seconds: ++state.clockTick)).toIso8601String();

  Never _vehicleHistoryThrow(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);
}
