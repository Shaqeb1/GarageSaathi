part of 'synthetic_repository.dart';

final Expando<_WorkshopRecordsDemoState> _workshopRecordsDemoStates =
    Expando<_WorkshopRecordsDemoState>();

class _WorkshopRecordsDemoState {
  _WorkshopRecordsDemoState({required this.jobsIdentity, required this.partsIdentity});

  final List<JobItem> jobsIdentity;
  final List<PartStockItem> partsIdentity;
  int nextTask = 1;
  int nextMovement = 1;
  int nextReservation = 1;
  int nextConsumption = 1;
  int clockTick = 0;
  final Map<String, Map<String, dynamic>> writes = {};
  final List<Map<String, dynamic>> tasks = [];
  final Map<String, List<Map<String, dynamic>>> taskStatusHistory = {};
  final List<Map<String, dynamic>> movements = [];
  final List<Map<String, dynamic>> reservations = [];
  final List<Map<String, dynamic>> consumption = [];
}

extension _SyntheticWorkshopRecordsRepository on SyntheticWorkshopRepository {
  _WorkshopRecordsDemoState get _workshopRecordsState {
    final prior = _workshopRecordsDemoStates[this];
    if (prior != null && identical(prior.jobsIdentity, _jobs) && identical(prior.partsIdentity, _parts)) {
      return prior;
    }
    final state = _seedWorkshopRecordsDemo();
    _workshopRecordsDemoStates[this] = state;
    return state;
  }

  _WorkshopRecordsDemoState _seedWorkshopRecordsDemo() {
    final state = _WorkshopRecordsDemoState(jobsIdentity: _jobs, partsIdentity: _parts);
    final operations = _operationalState;
    final inventory = _inventoryDemoState;
    final actor = isOwner ? 'Owner workspace' : managerActorName;

    void task(String id, String jobId, String employeeId, String description,
        String status, String createdAt, {String? completedAt}) {
      final employee = operations.employees.where((row) => row['id'] == employeeId).firstOrNull;
      if (employee == null) return;
      final row = <String, dynamic>{
        'id': id,
        'jobId': jobId,
        'shopId': '${employee['shopId']}',
        'employeeId': employeeId,
        'employeeName': '${employee['name']}',
        'description': description,
        'status': status,
        'createdAt': createdAt,
        'createdByName': actor,
        'completedAt': completedAt,
      };
      state.tasks.add(row);
      state.taskStatusHistory[id] = [
        {'action': 'ASSIGNED', 'status': 'OPEN', 'createdAt': createdAt, 'createdByName': actor},
        if (status == 'COMPLETED')
          {'action': 'COMPLETE', 'status': 'COMPLETED', 'createdAt': completedAt, 'createdByName': actor},
      ];
    }

    task('task_demo_184_1', 'job_demo_184', 'employee_demo_1',
        'Inspect front brake assembly', 'OPEN', '2026-12-11T08:10:00.000Z');
    task('task_demo_184_2', 'job_demo_184', 'employee_demo_2',
        'Confirm brake pad set is reserved', 'COMPLETED', '2026-12-10T06:20:00.000Z',
        completedAt: '2026-12-10T07:05:00.000Z');
    task('task_demo_185_1', 'job_demo_185', 'employee_demo_3',
        'Prepare periodic service bay', 'OPEN', '2026-12-11T07:25:00.000Z');
    task('task_demo_185_2', 'job_demo_185', 'employee_demo_1',
        'Check oil filter and drain plug', 'COMPLETED', '2026-12-10T09:20:00.000Z',
        completedAt: '2026-12-10T10:05:00.000Z');
    task('task_demo_186_1', 'job_demo_186', 'employee_demo_3',
        'Record compressor clutch inspection findings', 'OPEN', '2026-12-12T04:10:00.000Z');
    task('task_demo_187_1', 'job_demo_187', 'employee_demo_2',
        'Connect diagnostic scanner', 'COMPLETED', '2026-12-09T06:30:00.000Z',
        completedAt: '2026-12-09T07:00:00.000Z');
    task('task_demo_189_1', 'job_demo_189', 'employee_demo_4',
        'Check wheel balancing weights', 'OPEN', '2026-12-11T11:00:00.000Z');

    // Keep the employee summary in the operations screen in sync with the task
    // records this local workshop preview exposes.
    _refreshWorkshopTaskCounts(state, operations.employees);

    final brakePads = _parts.where((item) => item.id == 'stk_1').firstOrNull;
    final engineOil = _parts.where((item) => item.id == 'stk_2').firstOrNull;
    if (brakePads != null && engineOil != null) {
      state.reservations.add({
        'id': 'reservation_demo_184_1', 'jobId': 'job_demo_184', 'shopId': 'shop_1',
        'itemId': brakePads.id, 'action': 'RESERVE', 'quantityMilli': 1000,
        'createdAt': '2026-12-11T08:15:00.000Z', 'createdByName': actor,
      });
      _workshopReplacePart(brakePads, reserved: brakePads.reserved + 1);

      // The inventory ledger already carries this seeded issue, so expose the
      // same event in the job history without applying it a second time.
      state.movements.add({
        'id': 'job_part_demo_181_1', 'jobId': 'job_demo_181', 'shopId': 'shop_1',
        'itemId': brakePads.id, 'action': 'ISSUE', 'quantityMilli': 1000,
        'createdAt': '2026-12-10T08:45:00.000Z', 'createdByName': actor,
      });
      state.consumption.add({
        'id': 'consumption_demo_181_1', 'jobId': 'job_demo_181', 'shopId': 'shop_1',
        'itemId': brakePads.id, 'quantityMilli': 1000, 'note': 'Brake pads fitted',
        'createdAt': '2026-12-10T09:20:00.000Z', 'createdByName': 'Imran Shaikh', 'reversalOf': null,
      });

      // Demonstrate partial issue, technician-recorded consumption and return.
      // Only the issue/return affect physical stock; consumption is separate.
      final issueId = 'job_part_demo_${state.nextMovement++}';
      state.movements.add({
        'id': issueId, 'jobId': 'job_demo_185', 'shopId': 'shop_1',
        'itemId': engineOil.id, 'action': 'ISSUE', 'quantityMilli': 2000,
        'createdAt': '2026-12-12T05:00:00.000Z', 'createdByName': actor,
      });
      _workshopApplyInventoryMovement(inventory, engineOil, -2000,
          'Job part issue · J-185', '2026-12-12T05:00:00.000Z', 'J-185', 'jpm_$issueId', 'JOB_PART');
      state.consumption.add({
        'id': 'consumption_demo_185_1', 'jobId': 'job_demo_185', 'shopId': 'shop_1',
        'itemId': engineOil.id, 'quantityMilli': 1000, 'note': 'Used for service fill',
        'createdAt': '2026-12-12T06:00:00.000Z', 'createdByName': 'Imran Shaikh', 'reversalOf': null,
      });
      final returnId = 'job_part_demo_${state.nextMovement++}';
      state.movements.add({
        'id': returnId, 'jobId': 'job_demo_185', 'shopId': 'shop_1',
        'itemId': engineOil.id, 'action': 'RETURN', 'quantityMilli': 500,
        'createdAt': '2026-12-12T07:00:00.000Z', 'createdByName': actor,
      });
      _workshopApplyInventoryMovement(inventory, engineOil, 500,
          'Job part return · J-185', '2026-12-12T07:00:00.000Z', 'J-185', 'jpm_$returnId', 'JOB_PART_RETURN');
    }
    return state;
  }

  void _refreshWorkshopTaskCounts(
    _WorkshopRecordsDemoState state,
    List<Map<String, dynamic>> employees,
  ) {
    for (final employee in employees) {
      final assigned = state.tasks.where((task) => task['employeeId'] == employee['id']);
      employee['openTasks'] = assigned.where((task) => task['status'] == 'OPEN').length;
      employee['completedTasks'] = assigned.where((task) => task['status'] == 'COMPLETED').length;
    }
  }

  void _workshopReplacePart(PartStockItem item, {double? quantity, double? reserved}) {
    final index = _parts.indexWhere((row) => row.id == item.id);
    if (index < 0) return;
    _parts[index] = PartStockItem(
      id: item.id, shopId: item.shopId, name: item.name, sku: item.sku,
      barcode: item.barcode, fitment: item.fitment, brand: item.brand,
      category: item.category, rack: item.rack, quantity: quantity ?? item.quantity,
      reserved: reserved ?? item.reserved, minimum: item.minimum, unit: item.unit,
      sellingPricePaise: item.sellingPricePaise, purchasePricePaise: item.purchasePricePaise,
    );
  }

  void _workshopApplyInventoryMovement(
    _InventoryDemoState inventory,
    PartStockItem item,
    int deltaMilli,
    String reason,
    String createdAt,
    String sourceReference,
    String id,
    String sourceType,
  ) {
    if (deltaMilli == 0) return;
    final current = _parts.where((row) => row.id == item.id).firstOrNull;
    if (current == null) _workshopError(409, 'CONFLICT', 'Inventory changed. Refresh and try again.');
    _workshopReplacePart(current, quantity: current.quantity + deltaMilli / 1000);
    _inventoryRecordMovement(inventory, current, deltaMilli, reason, createdAt,
      sourceType, sourceReference, id);
  }

  Future<Map<String, dynamic>?> _readWorkshopRecordsDemo(
    String path,
    Map<String, String>? query,
  ) async {
    if (path == 'inventory/repair-parts') {
      final shop = _operationalScope(query?['shop_id'])!['shopId'] as String;
      final state = _workshopRecordsState;
      final rows = <Map<String, dynamic>>[];
      for (final job in _queueJobs(shop).where((j) => j.stage != 'DELIVERED_AND_CLOSED')) {
        final parts = <String, Map<String, dynamic>>{};
        for (final item in [..._workshopReservations(state, job), ..._workshopPartSummary(state, job)]) {
          parts.putIfAbsent(item['itemId'] as String, () => {
            'jobId': job.id, 'reservedMilli': 0, 'unconsumedMilli': 0, 'consumedMilli': 0,
          }).addAll(item);
        }
        rows.addAll(parts.values.where((r) =>
            (r['reservedMilli'] as int) > 0 || (r['netIssuedMilli'] as int? ?? 0) > 0));
      }
      return {'parts': rows};
    }
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length != 3 || parts[0] != 'jobs' ||
        !const {'tasks', 'parts'}.contains(parts[2])) {
      return null;
    }
    final job = _workshopJob(parts[1]);
    _operationalScope(job.shopId);
    final state = _workshopRecordsState;
    if (parts[2] == 'tasks') {
      final rows = state.tasks.where((row) => row['jobId'] == job.id).toList()
        ..sort((a, b) {
          final date = (a['createdAt'] as String).compareTo(b['createdAt'] as String);
          return date != 0 ? date : (a['id'] as String).compareTo(b['id'] as String);
        });
      return {'tasks': rows.map((row) => {
        'id': row['id'], 'employeeId': row['employeeId'],
        'employeeName': _operationalState.employees.where((employee) => employee['id'] == row['employeeId']).firstOrNull?['name'] ?? row['employeeName'],
        'description': row['description'], 'status': row['status'], 'completedAt': row['completedAt'],
      }).toList()};
    }
    return {'movements': _workshopMovementRows(state, job),
      'summary': _workshopPartSummary(state, job),
      'consumptionHistory': _workshopConsumptionRows(state, job),
      'reservations': _workshopReservations(state, job),
      'reservationHistory': _workshopReservationRows(state, job)};
  }

  Future<Map<String, dynamic>?> _writeWorkshopRecordsDemo(
    String path,
    Map<String, Object?> body,
    String key,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    final isTaskAssign = parts.length == 3 && parts[0] == 'jobs' && parts[2] == 'tasks';
    final isTaskComplete = parts.length == 3 && parts[0] == 'tasks' && parts[2] == 'complete';
    final isJobParts = parts.length == 3 && parts[0] == 'jobs' && parts[2] == 'parts';
    final isReservation = parts.length == 4 && parts[0] == 'jobs' && parts[2] == 'parts' && parts[3] == 'reservations';
    final isConsumption = parts.length == 4 && parts[0] == 'jobs' && parts[2] == 'parts' && parts[3] == 'consumption';
    final isConsumptionCorrection = parts.length == 6 && parts[0] == 'jobs' && parts[2] == 'parts' &&
        parts[3] == 'consumption' && parts[5] == 'reverse';
    if (!(isTaskAssign || isTaskComplete || isJobParts || isReservation || isConsumption || isConsumptionCorrection)) return null;

    final route = 'POST:/$path';
    final normalizedBody = <String, Object?>{...body};
    JobItem? scopedJob;
    Map<String, dynamic>? scopedTask;
    if (isTaskAssign || isJobParts || isReservation || isConsumption || isConsumptionCorrection) {
      scopedJob = _workshopJob(parts[1]);
      _operationalScope(scopedJob.shopId);
    }
    final state = _workshopRecordsState;
    if (isTaskComplete) {
      scopedTask = state.tasks.where((row) => row['id'] == parts[1]).firstOrNull;
      if (scopedTask == null) _workshopError(404, 'NOT_FOUND', 'Task not found.');
      _operationalScope('${scopedTask['shopId']}');
    }
    final prior = _workshopReplay(state, route, normalizedBody, key);
    if (prior != null) return prior;

    if (isTaskAssign) {
      final job = scopedJob!;
      if (job.stage == 'DELIVERED_AND_CLOSED') _workshopError(409, 'CONFLICT', 'Tasks cannot be assigned after this job is closed.');
      final employeeId = _workshopText(body['employeeId'], 'employee', max: 120);
      final description = _workshopText(body['description'], 'task', max: 200);
      final employee = _operationalState.employees.where((row) => row['id'] == employeeId).firstOrNull;
      if (employee == null || (employee['active'] as num).toInt() != 1) {
        _workshopError(404, 'NOT_FOUND', 'An active employee was not found in this branch.');
      }
      if (employee['shopId'] != job.shopId) _workshopError(409, 'CONFLICT', 'The job and employee must belong to the same branch.');
      final id = 'task_demo_${state.nextTask++}';
      final at = _workshopNow(state);
      final row = <String, dynamic>{
        'id': id, 'jobId': job.id, 'shopId': job.shopId,
        'employeeId': employeeId, 'employeeName': employee['name'],
        'description': description, 'status': 'OPEN', 'completedAt': null,
        'createdAt': at, 'createdByName': isOwner ? 'Owner workspace' : managerActorName,
      };
      state.tasks.add(row);
      state.taskStatusHistory[id] = [{'action': 'ASSIGNED', 'status': 'OPEN', 'createdAt': at,
        'createdByName': isOwner ? 'Owner workspace' : managerActorName}];
      _refreshWorkshopTaskCounts(state, _operationalState.employees);
      final response = {'id': id};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }

    if (isTaskComplete) {
      final task = scopedTask!;
      if (task['status'] != 'OPEN') _workshopError(409, 'CONFLICT', 'This task is already complete. Refresh the job tasks.');
      final at = _workshopNow(state);
      task['status'] = 'COMPLETED';
      task['completedAt'] = at;
      state.taskStatusHistory.putIfAbsent(task['id'] as String, () => []).add({
        'action': 'COMPLETE', 'status': 'COMPLETED', 'createdAt': at,
        'createdByName': isOwner ? 'Owner workspace' : managerActorName,
      });
      _refreshWorkshopTaskCounts(state, _operationalState.employees);
      final response = {'id': task['id']};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }

    final job = scopedJob!;
    final now = _workshopNow(state);
    if (isConsumptionCorrection) {
      final entry = state.consumption.where((row) => row['id'] == parts[4] &&
        row['jobId'] == job.id && row['reversalOf'] == null).firstOrNull;
      if (entry == null) _workshopError(404, 'NOT_FOUND', 'Consumption entry not found.');
      if (state.consumption.any((row) => row['reversalOf'] == entry['id'])) {
        _workshopError(409, 'CONFLICT', 'This consumption entry was already corrected. Refresh the job parts history.');
      }
      final item = _parts.where((row) => row.id == entry['itemId']).firstOrNull;
      if (item == null || item.shopId != job.shopId) _workshopError(404, 'NOT_FOUND', 'Consumption entry not found.');
      final reason = _workshopText(body['reason'], 'correction reason', max: 300);
      final reversalId = 'job_consumption_demo_${state.nextConsumption++}';
      state.consumption.add({'id': reversalId, 'jobId': job.id, 'shopId': job.shopId,
        'itemId': item.id, 'quantityMilli': entry['quantityMilli'], 'note': reason,
        'createdAt': now, 'createdByName': isOwner ? 'Owner workspace' : managerActorName, 'reversalOf': entry['id']});
      final response = {'id': reversalId, 'originalId': entry['id']};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }
    final itemId = _workshopText(body['itemId'], 'part', max: 120);
    final item = _parts.where((row) => row.id == itemId).firstOrNull;
    if (item == null) _workshopError(404, 'NOT_FOUND', 'Inventory item not found.');
    if (item.shopId != job.shopId) {
      if (isJobParts) _workshopError(404, 'NOT_FOUND', 'Inventory item not found in this branch.');
      _workshopError(409, 'CONFLICT', 'The job and part must belong to the same branch.');
    }
    final inventory = _inventoryDemoState;

    if (isJobParts) {
      final action = _workshopText(body['action'], 'movement action', max: 20);
      if (!const {'ISSUE', 'RETURN'}.contains(action)) _workshopError(400, 'VALIDATION_ERROR', 'Choose issue or return.');
      final quantityMilli = _workshopInt(body['quantityMilli'], 'quantity', min: 1, max: 1000000000);
      if (job.stage == 'DELIVERED_AND_CLOSED') _workshopError(409, 'CONFLICT', 'Parts cannot be issued or returned after this job is closed.');
      final issued = _workshopIssuedMilli(state, job.id, item.id);
      final returned = _workshopReturnedMilli(state, job.id, item.id);
      final consumed = _workshopNetConsumedMilli(state, job.id, item.id);
      if (action == 'ISSUE' && quantityMilli > _workshopMilli(item.available)) {
        _workshopError(409, 'CONFLICT', 'There is not enough unreserved stock. Refresh inventory and try again.');
      }
      if (action == 'RETURN' && quantityMilli > issued - returned - consumed) {
        _workshopError(409, 'CONFLICT', 'Returned quantity exceeds issued stock that has not been consumed or returned. Refresh the job parts history.');
      }
      final id = 'job_part_demo_${state.nextMovement++}';
      final row = {'id': id, 'jobId': job.id, 'shopId': job.shopId, 'itemId': item.id,
        'action': action, 'quantityMilli': quantityMilli, 'createdAt': now,
        'createdByName': isOwner ? 'Owner workspace' : managerActorName};
      state.movements.add(row);
      _workshopApplyInventoryMovement(inventory, item, action == 'ISSUE' ? -quantityMilli : quantityMilli,
        'Job part ${action == 'ISSUE' ? 'issue' : 'return'} · J-${job.jobNumber}', now,
        'J-${job.jobNumber}', 'jpm_$id', action == 'ISSUE' ? 'JOB_PART' : 'JOB_PART_RETURN');
      final response = {'id': id};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }

    if (isReservation) {
      final action = _workshopText(body['action'], 'reservation action', max: 20);
      if (!const {'RESERVE', 'RELEASE', 'ISSUE'}.contains(action)) _workshopError(400, 'VALIDATION_ERROR', 'Choose reserve, release or issue reserved stock.');
      final quantityMilli = _workshopInt(body['quantityMilli'], 'quantity', min: 1, max: 1000000000);
      if (job.stage == 'DELIVERED_AND_CLOSED' && action != 'RELEASE') _workshopError(409, 'CONFLICT', 'A closed job can only release an existing reservation.');
      final reserved = _workshopReservedMilli(state, job.id, item.id);
      if (action == 'RESERVE' && quantityMilli > _workshopMilli(item.available)) {
        _workshopError(409, 'CONFLICT', 'There is not enough unreserved stock. Refresh inventory and try again.');
      }
      if ((action == 'RELEASE' || action == 'ISSUE') && quantityMilli > reserved) {
        _workshopError(409, 'CONFLICT', 'Reserved quantity changed. Refresh the job parts and try again.');
      }
      if (action == 'ISSUE' && quantityMilli > _workshopMilli(item.quantity)) {
        _workshopError(409, 'CONFLICT', 'There is not enough on-hand stock. Refresh inventory and try again.');
      }
      final id = 'job_reservation_demo_${state.nextReservation++}';
      state.reservations.add({'id': id, 'jobId': job.id, 'shopId': job.shopId,
        'itemId': item.id, 'action': action, 'quantityMilli': quantityMilli,
        'createdAt': now, 'createdByName': isOwner ? 'Owner workspace' : managerActorName});
      final reservationDelta = action == 'RESERVE' ? quantityMilli : -quantityMilli;
      _workshopReplacePart(item, reserved: item.reserved + reservationDelta / 1000);
      if (action == 'ISSUE') {
        final movementId = id;
        state.movements.add({'id': movementId, 'jobId': job.id, 'shopId': job.shopId,
          'itemId': item.id, 'action': 'ISSUE', 'quantityMilli': quantityMilli,
          'createdAt': now, 'createdByName': isOwner ? 'Owner workspace' : managerActorName});
        _workshopApplyInventoryMovement(inventory, item, -quantityMilli,
          'Job part issue · J-${job.jobNumber}', now, 'J-${job.jobNumber}', 'jpm_$movementId', 'JOB_PART');
      }
      final response = {'id': id};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }

    if (isConsumption) {
      final quantityMilli = _workshopInt(body['quantityMilli'], 'quantity', min: 1, max: 1000000000);
      final note = _workshopText(body['note'] ?? '', 'consumption note', max: 300, required: false);
      if (job.stage == 'DELIVERED_AND_CLOSED') _workshopError(409, 'CONFLICT', 'Parts cannot be consumed after this job is closed.');
      final unconsumed = _workshopIssuedMilli(state, job.id, item.id) -
          _workshopReturnedMilli(state, job.id, item.id) - _workshopNetConsumedMilli(state, job.id, item.id);
      if (quantityMilli > unconsumed) _workshopError(409, 'CONFLICT', 'Consumed quantity exceeds issued quantity that has not been returned. Refresh job parts and try again.');
      final id = 'job_consumption_demo_${state.nextConsumption++}';
      state.consumption.add({'id': id, 'jobId': job.id, 'shopId': job.shopId,
        'itemId': item.id, 'quantityMilli': quantityMilli, 'note': note,
        'createdAt': now, 'createdByName': isOwner ? 'Owner workspace' : managerActorName, 'reversalOf': null});
      final response = {'id': id};
      _workshopRemember(state, route, normalizedBody, key, response);
      return response;
    }

    _workshopError(404, 'NOT_FOUND', 'Job part route not found.');
  }

  JobItem _workshopJob(String id) {
    final job = _jobs.where((row) => row.id == id).firstOrNull;
    if (job == null) _workshopError(404, 'NOT_FOUND', 'Job not found.');
    return job;
  }

  List<Map<String, dynamic>> _workshopMovementRows(_WorkshopRecordsDemoState state, JobItem job) {
    final rows = state.movements.where((row) => row['jobId'] == job.id).toList()
      ..sort((a, b) {
        final date = (a['createdAt'] as String).compareTo(b['createdAt'] as String);
        return date != 0 ? date : (a['id'] as String).compareTo(b['id'] as String);
      });
    return rows.map((row) {
      final item = _parts.where((part) => part.id == row['itemId']).firstOrNull;
      if (item == null) return <String, dynamic>{};
      final quantityMilli = row['quantityMilli'] as int;
      return <String, dynamic>{
        'id': row['id'], 'itemId': item.id, 'sku': item.sku, 'name': item.name,
        'unit': item.unit, 'action': row['action'], 'quantityMilli': quantityMilli,
        'quantity': quantityMilli / 1000, 'createdAt': row['createdAt'],
        'createdByName': row['createdByName'],
      };
    }).where((row) => row.isNotEmpty).toList();
  }

  List<Map<String, dynamic>> _workshopConsumptionRows(_WorkshopRecordsDemoState state, JobItem job) {
    final rows = state.consumption.where((row) => row['jobId'] == job.id).toList()
      ..sort((a, b) {
        final date = (a['createdAt'] as String).compareTo(b['createdAt'] as String);
        return date != 0 ? date : (a['id'] as String).compareTo(b['id'] as String);
      });
    return rows.map((row) {
      final item = _parts.where((part) => part.id == row['itemId']).firstOrNull;
      if (item == null) return <String, dynamic>{};
      return <String, dynamic>{
        'id': row['id'], 'itemId': item.id, 'sku': item.sku, 'name': item.name,
        'unit': item.unit, 'quantityMilli': row['quantityMilli'], 'note': row['note'],
        'createdAt': row['createdAt'], 'reversalOf': row['reversalOf'],
        'isReversed': state.consumption.any((candidate) => candidate['reversalOf'] == row['id']) ? 1 : 0,
        'createdByName': row['createdByName'],
      };
    }).where((row) => row.isNotEmpty).toList();
  }

  List<Map<String, dynamic>> _workshopReservationRows(_WorkshopRecordsDemoState state, JobItem job) {
    final rows = state.reservations.where((row) => row['jobId'] == job.id).toList()
      ..sort((a, b) {
        final date = (a['createdAt'] as String).compareTo(b['createdAt'] as String);
        return date != 0 ? date : (a['id'] as String).compareTo(b['id'] as String);
      });
    return rows.map((row) {
      final item = _parts.where((part) => part.id == row['itemId']).firstOrNull;
      if (item == null) return <String, dynamic>{};
      return <String, dynamic>{
        'id': row['id'], 'itemId': item.id, 'sku': item.sku, 'name': item.name,
        'unit': item.unit, 'action': row['action'], 'quantityMilli': row['quantityMilli'],
        'createdAt': row['createdAt'], 'createdByName': row['createdByName'],
      };
    }).where((row) => row.isNotEmpty).toList();
  }

  List<Map<String, dynamic>> _workshopReservations(_WorkshopRecordsDemoState state, JobItem job) {
    final totals = <String, int>{};
    for (final row in state.reservations.where((event) => event['jobId'] == job.id)) {
      final itemId = row['itemId'] as String;
      final delta = (row['quantityMilli'] as int) * (row['action'] == 'RESERVE' ? 1 : -1);
      totals[itemId] = (totals[itemId] ?? 0) + delta;
    }
    return totals.entries.map((entry) {
      final item = _parts.where((part) => part.id == entry.key).firstOrNull;
      if (item == null) return <String, dynamic>{};
      return <String, dynamic>{'itemId': item.id, 'sku': item.sku, 'name': item.name,
        'unit': item.unit, 'reservedMilli': entry.value};
    }).where((row) => row.isNotEmpty).toList();
  }

  List<Map<String, dynamic>> _workshopPartSummary(_WorkshopRecordsDemoState state, JobItem job) {
    final itemIds = <String>{
      ...state.movements.where((row) => row['jobId'] == job.id).map((row) => row['itemId'] as String),
      ...state.consumption.where((row) => row['jobId'] == job.id).map((row) => row['itemId'] as String),
    };
    return itemIds.map((itemId) {
      final item = _parts.where((part) => part.id == itemId).firstOrNull;
      if (item == null) return <String, dynamic>{};
      final issued = _workshopIssuedMilli(state, job.id, itemId);
      final returned = _workshopReturnedMilli(state, job.id, itemId);
      final consumed = _workshopNetConsumedMilli(state, job.id, itemId);
      return <String, dynamic>{'itemId': item.id, 'sku': item.sku, 'name': item.name,
        'unit': item.unit, 'issuedMilli': issued, 'returnedMilli': returned,
        'netIssuedMilli': issued - returned, 'consumedMilli': consumed,
        'unconsumedMilli': issued - returned - consumed};
    }).where((row) => row.isNotEmpty).toList();
  }

  int _workshopIssuedMilli(_WorkshopRecordsDemoState state, String jobId, String itemId) =>
      state.movements.where((row) => row['jobId'] == jobId && row['itemId'] == itemId && row['action'] == 'ISSUE')
        .fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as int));

  int _workshopReturnedMilli(_WorkshopRecordsDemoState state, String jobId, String itemId) =>
      state.movements.where((row) => row['jobId'] == jobId && row['itemId'] == itemId && row['action'] == 'RETURN')
        .fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as int));

  int _workshopNetConsumedMilli(_WorkshopRecordsDemoState state, String jobId, String itemId) =>
      state.consumption.where((row) => row['jobId'] == jobId && row['itemId'] == itemId)
        .fold<int>(0, (sum, row) => sum + (row['reversalOf'] == null ? 1 : -1) * (row['quantityMilli'] as int));

  int _workshopReservedMilli(_WorkshopRecordsDemoState state, String jobId, String itemId) =>
      state.reservations.where((row) => row['jobId'] == jobId && row['itemId'] == itemId)
        .fold<int>(0, (sum, row) => sum + (row['action'] == 'RESERVE' ? 1 : -1) * (row['quantityMilli'] as int));

  int _workshopMilli(double quantity) => (quantity * 1000).round();

  String _workshopNow(_WorkshopRecordsDemoState state) =>
      DateTime.utc(2026, 12, 12, 9).add(Duration(seconds: state.clockTick++)).toIso8601String();

  String _workshopText(Object? raw, String label, {required int max, bool required = true}) {
    if (raw is! String) {
      if (!required && (raw == null || raw == '')) return '';
      _workshopError(400, 'VALIDATION_ERROR', 'Enter a valid $label.');
    }
    final value = raw.trim();
    if ((required && value.isEmpty) || value.length > max) _workshopError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    return value;
  }

  int _workshopInt(Object? raw, String label, {required int min, required int max}) {
    if (raw is! num || raw != raw.toInt() || raw < min || raw > max) {
      _workshopError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return raw.toInt();
  }

  Never _workshopError(int statusCode, String code, String message) =>
      throw ApiException(statusCode: statusCode, code: code, message: message);

  String _workshopCanonical(Object? value) {
    if (value is Map) {
      final entries = value.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}'));
      return 'm${entries.length}{${entries.map((entry) => '${_workshopCanonical('${entry.key}')}=${_workshopCanonical(entry.value)}').join(';')}}';
    }
    if (value is List) return 'l${value.length}[${value.map(_workshopCanonical).join(';')}]';
    if (value is String) return 's${value.length}:$value';
    return 'v${value.runtimeType}:$value';
  }

  Map<String, dynamic> _workshopClone(Map<String, dynamic> value) => {
    for (final entry in value.entries) entry.key: _workshopCloneValue(entry.value),
  };

  Object? _workshopCloneValue(Object? value) {
    if (value is Map) return {for (final entry in value.entries) '${entry.key}': _workshopCloneValue(entry.value)};
    if (value is List) return value.map(_workshopCloneValue).toList();
    return value;
  }

  Map<String, dynamic>? _workshopReplay(
    _WorkshopRecordsDemoState state, String route, Map<String, Object?> body, String key,
  ) {
    if (key.trim().isEmpty || key.length > 128) _workshopError(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    final identity = '${isOwner ? 'owner' : 'manager'}:$route:$key';
    final prior = state.writes[identity];
    if (prior == null) return null;
    if (prior['signature'] != _workshopCanonical(body)) _workshopError(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    return _workshopClone(prior['response'] as Map<String, dynamic>);
  }

  void _workshopRemember(
    _WorkshopRecordsDemoState state, String route, Map<String, Object?> body, String key,
    Map<String, dynamic> response,
  ) {
    final identity = '${isOwner ? 'owner' : 'manager'}:$route:$key';
    state.writes[identity] = {'signature': _workshopCanonical(body), 'response': _workshopClone(response)};
  }
}
