part of 'synthetic_repository.dart';

final Expando<_OperationalDemoState> _operationalDemoStates = Expando<_OperationalDemoState>();

class _OperationalDemoState {
  int nextTool = 6;
  int nextEmployee = 5;
  int nextLeave = 3;
  int nextRoster = 4;
  int nextSupplier = 4;
  int nextOrder = 3;
  int nextReference = 2;
  int nextReceipt = 2;
  int nextOrderLine = 1;
  int clockTick = 0;
  final Map<String, Map<String, Object?>> writes = {};
  final List<Map<String, dynamic>> tools = [];
  final List<Map<String, dynamic>> toolEvents = [];
  final List<Map<String, dynamic>> conditionEvents = [];
  final List<Map<String, dynamic>> employees = [];
  final List<Map<String, dynamic>> leaveRequests = [];
  final List<Map<String, dynamic>> rosterEvents = [];
  final List<Map<String, dynamic>> suppliers = [];
  final List<Map<String, dynamic>> supplierProfileEvents = [];
  final List<Map<String, dynamic>> orders = [];
  final List<Map<String, dynamic>> cashExpenses = [];
  final List<Map<String, dynamic>> cashClosures = [];
}

extension _OperationalDemoRepository on SyntheticWorkshopRepository {
  _OperationalDemoState get _operationalState =>
      _operationalDemoStates[this] ??= _seedOperationalDemo();

  _OperationalDemoState _seedOperationalDemo() {
    final state = _OperationalDemoState();
    state.tools.addAll([
      {'id': 'tool_demo_1', 'shopId': 'shop_1', 'name': 'Digital torque wrench', 'category': 'Workshop equipment', 'serialNumber': 'TW-2048', 'note': 'Calibration due next month', 'status': 'AVAILABLE', 'availabilityHold': 0, 'revision': 1, 'custodianName': null},
      {'id': 'tool_demo_2', 'shopId': 'shop_1', 'name': 'OBD diagnostic scanner', 'category': 'Diagnostics', 'serialNumber': 'OBD-319', 'note': 'Returned after Swift diagnosis', 'status': 'ISSUED', 'availabilityHold': 0, 'revision': 2, 'custodianName': 'Imran Shaikh'},
      {'id': 'tool_demo_3', 'shopId': 'shop_1', 'name': 'Battery tester', 'category': 'Electrical', 'serialNumber': 'BT-041', 'note': 'Intermittent display; do not issue', 'status': 'AVAILABLE', 'availabilityHold': 1, 'revision': 2, 'custodianName': null},
      {'id': 'tool_demo_4', 'shopId': 'shop_2', 'name': 'Cordless impact wrench', 'category': 'Workshop equipment', 'serialNumber': 'IW-112', 'note': '', 'status': 'AVAILABLE', 'availabilityHold': 0, 'revision': 1, 'custodianName': null},
      {'id': 'tool_demo_5', 'shopId': 'shop_2', 'name': 'Portable jump starter', 'category': 'Electrical', 'serialNumber': 'JS-208', 'note': 'Hold for battery-health check before issue', 'status': 'AVAILABLE', 'availabilityHold': 1, 'revision': 1, 'custodianName': null},
    ]);
    state.toolEvents.addAll([
      {'id': 'tool_event_1', 'toolId': 'tool_demo_2', 'shopId': 'shop_1', 'eventType': 'CUSTODY', 'action': 'ISSUE', 'personName': 'Imran Shaikh', 'custodianName': 'Imran Shaikh', 'note': 'Diagnosis on job 184', 'revision': 1, 'createdAt': '2026-12-12T04:00:00.000Z'},
    ]);
    state.conditionEvents.addAll([
      {'id': 'condition_demo_1', 'toolId': 'tool_demo_1', 'shopId': 'shop_1', 'eventType': 'MAINTENANCE', 'eventDate': '2026-12-03', 'note': 'Calibration checked; reading within tolerance', 'createdAt': '2026-12-03T06:30:00.000Z'},
      {'id': 'condition_demo_2', 'toolId': 'tool_demo_3', 'shopId': 'shop_1', 'eventType': 'MAINTENANCE', 'eventDate': '2026-12-11', 'note': 'Display intermittently blanks; kept on hold pending inspection', 'createdAt': '2026-12-11T05:15:00.000Z'},
      {'id': 'condition_demo_3', 'toolId': 'tool_demo_5', 'shopId': 'shop_2', 'eventType': 'MAINTENANCE', 'eventDate': '2026-12-11', 'note': 'Battery-health check required before the jump starter can be issued', 'createdAt': '2026-12-11T05:30:00.000Z'},
    ]);
    state.employees.addAll([
      {'id': 'employee_demo_1', 'shopId': 'shop_1', 'name': 'Imran Shaikh', 'roleTitle': 'Technician', 'active': 1, 'version': 1, 'openTasks': 1, 'completedTasks': 3},
      {'id': 'employee_demo_2', 'shopId': 'shop_1', 'name': 'Raju Patil', 'roleTitle': 'Parts runner', 'active': 1, 'version': 1, 'openTasks': 0, 'completedTasks': 2},
      {'id': 'employee_demo_3', 'shopId': 'shop_1', 'name': 'Sara Khan', 'roleTitle': 'Service advisor', 'active': 1, 'version': 1, 'openTasks': 2, 'completedTasks': 4},
      {'id': 'employee_demo_4', 'shopId': 'shop_2', 'name': 'Vikas More', 'roleTitle': 'Technician', 'active': 1, 'version': 1, 'openTasks': 1, 'completedTasks': 2},
      {'id': 'employee_demo_5', 'shopId': 'shop_3', 'name': 'Suresh Pawar', 'roleTitle': 'Wash technician', 'active': 0, 'version': 2, 'openTasks': 0, 'completedTasks': 0},
    ]);
    state.leaveRequests.addAll([
      {'id': 'leave_demo_1', 'employeeId': 'employee_demo_1', 'employeeName': 'Imran Shaikh', 'roleTitle': 'Technician', 'shopId': 'shop_1', 'startDate': '2026-12-15', 'endDate': '2026-12-16', 'reason': 'Family appointment', 'status': 'REQUESTED', 'revision': 0, 'decisionNote': '', 'createdAt': '2026-12-11T08:30:00.000Z', 'createdByName': 'Imran Shaikh', 'decidedAt': null, 'decidedByName': null},
      {'id': 'leave_demo_2', 'employeeId': 'employee_demo_2', 'employeeName': 'Raju Patil', 'roleTitle': 'Parts runner', 'shopId': 'shop_1', 'startDate': '2026-12-05', 'endDate': '2026-12-05', 'reason': 'Personal leave', 'status': 'APPROVED', 'revision': 1, 'decisionNote': 'Approved for one day', 'createdAt': '2026-12-02T08:30:00.000Z', 'createdByName': 'Raju Patil', 'decidedAt': '2026-12-03T04:30:00.000Z', 'decidedByName': 'Owner demo'},
    ]);
    state.rosterEvents.addAll([
      {'id': 'roster_demo_1', 'assignmentId': 'roster_demo_1', 'revision': 1, 'shopId': 'shop_1', 'employeeId': 'employee_demo_1', 'employeeName': 'Imran Shaikh', 'shiftDate': '2026-12-12', 'startsAt': '09:00', 'endsAt': '18:00', 'endsNextDay': 0, 'status': 'PLANNED', 'note': 'Workshop floor', 'recordedAt': '2026-12-10T10:00:00.000Z', 'recordedBy': 'Owner demo'},
      {'id': 'roster_demo_2', 'assignmentId': 'roster_demo_2', 'revision': 1, 'shopId': 'shop_1', 'employeeId': 'employee_demo_2', 'employeeName': 'Raju Patil', 'shiftDate': '2026-12-11', 'startsAt': '20:00', 'endsAt': '04:00', 'endsNextDay': 1, 'status': 'PLANNED', 'note': 'Late parts pickup', 'recordedAt': '2026-12-10T10:15:00.000Z', 'recordedBy': 'Owner demo'},
      {'id': 'roster_demo_3', 'assignmentId': 'roster_demo_3', 'revision': 1, 'shopId': 'shop_2', 'employeeId': 'employee_demo_4', 'employeeName': 'Vikas More', 'shiftDate': '2026-12-11', 'startsAt': '20:00', 'endsAt': '04:00', 'endsNextDay': 1, 'status': 'PLANNED', 'note': 'Overnight handover coverage', 'recordedAt': '2026-12-10T10:30:00.000Z', 'recordedBy': 'Owner demo'},
    ]);
    state.suppliers.addAll([
      {'id': 'supplier_demo_1', 'shopId': 'shop_1', 'name': 'Sharma Auto Spares', 'contactName': 'Amit Sharma', 'phone': '9000000101', 'email': 'demo@sharma-parts.example', 'notes': 'Fictional supplier record for preview', 'isActive': 1, 'createdAt': '2026-11-20T05:00:00.000Z', 'updatedAt': '2026-12-01T05:00:00.000Z'},
      {'id': 'supplier_demo_2', 'shopId': 'shop_1', 'name': 'Kurla Auto Scrap', 'contactName': 'Nadeem', 'phone': '9000000102', 'email': '', 'notes': 'Used parts; inspect before fitment', 'isActive': 1, 'createdAt': '2026-11-21T05:00:00.000Z', 'updatedAt': '2026-11-21T05:00:00.000Z'},
      {'id': 'supplier_demo_3', 'shopId': 'shop_1', 'name': 'Old Road Components', 'contactName': 'Demo contact', 'phone': '9000000103', 'email': '', 'notes': 'Inactive sample for history review', 'isActive': 0, 'createdAt': '2026-11-22T05:00:00.000Z', 'updatedAt': '2026-12-02T05:00:00.000Z'},
      {'id': 'supplier_demo_4', 'shopId': 'shop_2', 'name': 'East Bay Parts Desk', 'contactName': 'Demo contact', 'phone': '9000000201', 'email': '', 'notes': '', 'isActive': 1, 'createdAt': '2026-11-23T05:00:00.000Z', 'updatedAt': '2026-11-23T05:00:00.000Z'},
    ]);
    state.supplierProfileEvents.add({
      'id': 'supplier_profile_demo_1', 'supplierId': 'supplier_demo_1',
      'previousProfile': {'name': 'Sharma Auto Parts', 'contactName': 'Amit Sharma', 'phone': '9000000101', 'email': '', 'notes': ''},
      'profile': {'name': 'Sharma Auto Spares', 'contactName': 'Amit Sharma', 'phone': '9000000101', 'email': 'demo@sharma-parts.example', 'notes': 'Fictional supplier record for preview'},
      'createdAt': '2026-12-01T05:00:00.000Z', 'recordedBy': 'Owner demo',
    });
    state.orders.addAll([
      {
        'id': 'purchase_demo_1', 'shopId': 'shop_1', 'orderNumber': 'PO-20261201-DEMO01', 'status': 'PARTIALLY_RECEIVED',
        'notes': 'Demo partial receipt; no payable or supplier payment is created.', 'createdAt': '2026-12-01T05:00:00.000Z', 'updatedAt': '2026-12-08T06:00:00.000Z',
        'supplierId': 'supplier_demo_1', 'supplierName': 'Sharma Auto Spares',
        'lines': [
          {'id': 'po_line_demo_1', 'lineNumber': 1, 'description': '0W-20 engine oil', 'sku': 'OIL-0W20', 'orderedQuantityMilli': 12000, 'receivedQuantityMilli': 4000, 'unit': 'L', 'unitCostPaise': 68000},
        ],
        'receipts': [
          {'id': 'po_receipt_demo_1', 'lineId': 'po_line_demo_1', 'quantityMilli': 4000, 'receivedAt': '2026-12-08T06:00:00.000Z', 'receivedBy': 'Raju Patil', 'stockPostId': null, 'stockPostedAt': null, 'matchingItemId': 'stk_2', 'matchingItemName': '0W-20 engine oil'},
        ],
        'invoiceReferences': [
          {'id': 'supplier_invoice_demo_1', 'reference': 'SH-DEMO-188', 'invoiceDate': '2026-12-08', 'recordedAt': '2026-12-08T06:05:00.000Z', 'recordedBy': 'Owner demo', 'voidedAt': null, 'voidReason': null, 'voidedBy': null},
        ],
        'supplierReturns': <Map<String, dynamic>>[], 'supplierCreditReferences': <Map<String, dynamic>>[],
      },
      {
        'id': 'purchase_demo_2', 'shopId': 'shop_1', 'orderNumber': 'PO-20261212-DEMO02', 'status': 'DRAFT',
        'notes': 'New filter stock for the next week.', 'createdAt': '2026-12-12T04:00:00.000Z', 'updatedAt': '2026-12-12T04:00:00.000Z',
        'supplierId': 'supplier_demo_1', 'supplierName': 'Sharma Auto Spares',
        'lines': [{'id': 'po_line_demo_2', 'lineNumber': 1, 'description': 'Oil filter', 'sku': 'OF-MGP', 'orderedQuantityMilli': 8000, 'receivedQuantityMilli': 0, 'unit': 'pcs', 'unitCostPaise': 21000}],
        'receipts': <Map<String, dynamic>>[], 'invoiceReferences': <Map<String, dynamic>>[], 'supplierReturns': <Map<String, dynamic>>[], 'supplierCreditReferences': <Map<String, dynamic>>[],
      },
    ]);
    state.cashExpenses.addAll([
      {'shopId': 'shop_1', 'businessDate': '2026-12-07', 'kind': 'EXPENSE', 'amountPaise': 50000, 'count': 1},
      {'shopId': 'shop_1', 'businessDate': '2026-12-07', 'kind': 'OWNER_PICKUP', 'amountPaise': 25000, 'count': 1},
    ]);
    state.cashClosures.add({
      'id': 'close_demo_1', 'shopId': 'shop_1', 'shopName': 'Shop 1 · Main Workshop', 'businessDate': '2026-12-07',
      'openingPaise': 500000, 'cashCollectedPaise': 1244000, 'expectedPaise': 1694000, 'countedPaise': 1690000,
      'variancePaise': -4000, 'note': 'Demo close count', 'closedAt': '2026-12-07T12:00:00.000Z', 'closedByName': 'Owner demo',
    });

    // A demo invoice is the same invoice record shown in job detail, payments,
    // and owner reports. Existing job payment rows stay attached to that job.
    for (final id in const ['job_demo_184', 'job_demo_181', 'job_demo_189']) {
      final index = _jobs.indexWhere((job) => job.id == id);
      if (index < 0 || _jobs[index].invoice != null) continue;
      final job = _jobs[index];
      final invoice = JobInvoice(
        invoiceNumber: 'INV-${job.jobNumber}', shopName: job.shopId,
        customerName: job.customerName, registration: job.registrationDisplay,
        vehicleName: job.makeModel, description: job.complaintSummary,
        totalPaise: job.estimatedTotalPaise, businessDate: job.businessDate,
      );
      var payments = job.payments;
      if (id == 'job_demo_181' && payments.isEmpty) {
        payments = [PaymentRecord(id: 'pay_demo_181', jobId: id, mode: 'UPI_SHOP_QR',
          amountPaise: job.estimatedTotalPaise, reference: 'Demo settled invoice', collectedAt: '${job.businessDate} 11:20 IST')];
      }
      _jobs[index] = job.copyWith(invoice: invoice, payments: payments);
    }

    // Keep the owner report's 50-row pages useful in the local preview. Each
    // record is a real linked job invoice/payment so opening a report row uses
    // the same job detail flow as the operational screens. The dates cover
    // the default report range shown in the app, from 2026-11-13 through 2026-12-12.
    const reportFixtureCount = 55;
    const paymentModes = ['CASH', 'UPI_SHOP_QR', 'BANK_TRANSFER', 'UPI_PERSONAL'];
    const vehicleModels = [
      'Maruti Suzuki Swift',
      'Hyundai i20',
      'Honda City',
      'Maruti Suzuki Baleno',
      'Tata Nexon',
    ];
    const customerNames = [
      'Aarav Mehta',
      'Diya Patil',
      'Kabir Shah',
      'Anaya Rao',
      'Vivaan Kulkarni',
      'Sara Khan',
      'Ishaan More',
      'Mira Joshi',
    ];
    final reportRangeStart = DateTime.utc(2026, 11, 13);
    for (var i = 0; i < reportFixtureCount; i++) {
      final serial = i + 1;
      final jobId = 'job_demo_report_${serial.toString().padLeft(3, '0')}';
      if (_jobs.any((job) => job.id == jobId)) continue;
      final businessDate = reportRangeStart
          .add(Duration(days: i % 30))
          .toIso8601String()
          .substring(0, 10);
      final totalPaise = 450000 + ((i * 17000) % 600000);
      final paidPaise = 120000 + ((i * 17000) % 220000);
      final paymentMode = paymentModes[i % paymentModes.length];
      final customerName = '${customerNames[i % customerNames.length]} (Demo ${serial.toString().padLeft(2, '0')})';
      final registration = 'MH02 RT ${4300 + serial}';
      final jobNumber = 300 + serial;
      final invoiceNumber = 'INV-DEMO-${serial.toString().padLeft(3, '0')}';
      final payment = PaymentRecord(
        id: 'pay_demo_report_${serial.toString().padLeft(3, '0')}',
        jobId: jobId,
        mode: paymentMode,
        amountPaise: paidPaise,
        reference: 'Demo ${paymentMode.replaceAll('_', ' ').toLowerCase()} collection',
        collectedAt: '$businessDate 12:00 IST',
      );
      _jobs.add(JobItem(
        id: jobId,
        jobNumber: jobNumber,
        shopId: 'shop_1',
        stage: 'DELIVERED_AND_CLOSED',
        complaintSummary: 'Periodic service and brake inspection',
        promisedAt: '5:00 PM',
        isOverdue: false,
        estimatedTotalPaise: totalPaise,
        paidPaise: paidPaise,
        businessDate: businessDate,
        registrationDisplay: registration,
        makeModel: vehicleModels[i % vehicleModels.length],
        customerName: customerName,
        segment: i % 3 == 0 ? 'SEDAN' : 'HATCHBACK',
        assignedStaffName: i % 2 == 0 ? 'Imran Shaikh' : 'Raju Patil',
        isGstInvoice: true,
        payments: [payment],
        invoice: JobInvoice(
          invoiceNumber: invoiceNumber,
          shopName: 'Shop 1 - Main Workshop',
          customerName: customerName,
          registration: registration,
          vehicleName: vehicleModels[i % vehicleModels.length],
          description: 'Periodic service and brake inspection',
          totalPaise: totalPaise,
          businessDate: businessDate,
        ),
      ));

      // Cash closures are independent drawer snapshots. Cash tender is shown
      // only for cash collections; UPI and bank payments never inflate cash.
      const openingPaise = 500000;
      final cashCollectedPaise = paymentMode == 'CASH' ? paidPaise : 0;
      final expectedPaise = openingPaise + cashCollectedPaise;
      final variancePaise = const [-1000, 0, 1000][i % 3];
      state.cashClosures.add({
        'id': 'close_demo_report_${serial.toString().padLeft(3, '0')}',
        'jobId': jobId,
        'invoiceNumber': invoiceNumber,
        'shopId': 'shop_1',
        'shopName': 'Shop 1 - Main Workshop',
        'businessDate': businessDate,
        'openingPaise': openingPaise,
        'cashCollectedPaise': cashCollectedPaise,
        'expectedPaise': expectedPaise,
        'countedPaise': expectedPaise + variancePaise,
        'variancePaise': variancePaise,
        'note': 'Demo shift close for $invoiceNumber',
        'closedAt': '${businessDate}T17:30:00.000Z',
        'closedByName': 'Owner demo',
      });
    }
    return state;
  }

  Map<String, dynamic>? _operationalScope(String? raw) {
    final requested = raw?.trim();
    if (!_isOwner && requested != null && requested.isNotEmpty && requested != _managerShopId) {
      throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for the requested branch.');
    }
    final shopId = _isOwner ? (requested == null || requested.isEmpty ? 'all' : requested) : _managerShopId;
    if (shopId != 'all' && !_branches.any((branch) => branch.id == shopId)) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Branch not found.');
    }
    return {'shopId': shopId};
  }

  bool _inOperationalScope(String rowShop, String scope) => scope == 'all' || rowShop == scope;

  Future<Map<String, dynamic>?> _readOperationalDemo(String path, Map<String, String>? query) async {
    final customerOps = await _readCustomerOpsDemo(path, query);
    if (customerOps != null) return customerOps;
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    if (path == 'cash/activity') {
      final shop = query?['shop_id'] ?? 'all';
      final date = (await fetchCashSummary(shopId: shop)).businessDate;
      final page = int.tryParse(query?['page'] ?? '') ?? 1;
      final report = (await _readDemoReport(const ['reports', 'owner'], {
        'shop_id': shop, 'from': date, 'to': date,
        'page_size': '25', 'collection_page': '$page',
      }))!;
      if (query?['section'] == 'expenses') {
        final rows = (report['outflows']['entries'] as List).reversed.toList();
        return {'businessDate': date, 'entries': rows.skip((page - 1) * 25).take(25).toList(),
          'hasMore': rows.length > page * 25};
      }
      final collections = report['collections'];
      return {'businessDate': date, 'hasMore': collections['pagination']['hasMore'],
        'entries': [
          for (final row in collections['events'] as List)
            {...row as Map<String, dynamic>,
              'description': [row['documentNumber'], row['customerName'], row['registration']]
                  .whereType<String>().where((s) => s.isNotEmpty).join(' · '),
              'detail': row['reversed'] == 1 ? row['reversalReason'] : row['reference']}
        ]};
    }
    if (parts.first == 'reports') return _readDemoReport(parts, query);
    if (const {'tools', 'employees', 'leave-requests', 'staff', 'suppliers', 'purchase-orders'}.contains(parts.first)) {
      final scope = _operationalScope(query?['shop_id'] ?? query?['shopId'])!['shopId'] as String;
      return _readDemoOperations(parts, query, scope);
    }
    return null;
  }

  Map<String, dynamic>? _readDemoOperations(List<String> parts, Map<String, String>? query, String scope) {
    final state = _operationalState;
    final resource = parts.first;
    if (resource == 'tools') {
      if (parts.length == 1) return {'tools': state.tools.where((r) => _inOperationalScope('${r['shopId']}', scope)).map((r) => Map<String, dynamic>.from(r)).toList()};
      final tool = state.tools.where((r) => r['id'] == parts[1]).firstOrNull;
      if (tool == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Tool not found.');
      if (!_inOperationalScope('${tool['shopId']}', scope)) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this tool.');
      if (parts.length == 2 && parts[1] == 'search') return {'tools': <Map<String, dynamic>>[]};
      if (parts.length == 3 && parts[2] == 'history') {
        final events = <Map<String, dynamic>>[
          ...state.toolEvents.where((event) => event['toolId'] == tool['id']),
          ...state.conditionEvents.where((event) => event['toolId'] == tool['id']).map((event) => {...event, 'eventType': 'CONDITION', 'action': event['eventType'] == 'LOSS' ? 'LOSS' : 'MAINTENANCE'}),
        ]..sort((a, b) => '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}'));
        return {'timeline': events, 'timelineLimit': 300};
      }
      if (parts.length == 3 && parts[2] == 'condition-events') {
        return {
        'events': state.conditionEvents.where((event) => event['toolId'] == tool['id']).map((event) => Map<String, dynamic>.from(event)).toList(),
      };
      }
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Tool record not found.');
    }
    if (resource == 'employees') {
      if (parts.length == 1) {
        final date = query?['date'];
        if (date != null && !_validDemoDate(date)) {
          throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a valid date.');
        }
        final team = state.employees.where((r) => _inOperationalScope('${r['shopId']}', scope));
        return {if (date != null) 'date': date, 'employees': team.map((person) {
          if (date == null) return Map<String, dynamic>.from(person);
          bool matches(Map<String, dynamic> row) =>
              row['shopId'] == person['shopId'] && row['employeeId'] == person['id'];
          final entry = _staffRecordsDemoState.attendance
              .where((row) => matches(row) && row['businessDate'] == date).firstOrNull;
          final approved = state.leaveRequests.any((row) => matches(row) &&
              row['status'] == 'APPROVED' && date.compareTo(row['startDate'] as String) >= 0 &&
              date.compareTo(row['endDate'] as String) <= 0);
          return {...person, 'attendanceStatus': entry?['status'],
            'attendanceNote': entry?['note'], 'approvedLeave': approved ? 1 : 0};
        }).toList()};
      }
      final employee = state.employees.where((row) => row['id'] == parts[1]).firstOrNull;
      if (employee == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Employee not found.');
      if (!_inOperationalScope('${employee['shopId']}', scope)) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this employee.');
      if (parts.length == 3 && parts[2] == 'attendance') return {'month': query?['month'] ?? '2026-12', 'attendance': <Map<String, dynamic>>[]};
      if (parts.length == 4 && parts[2] == 'attendance' && parts[3] == 'history') return {'history': <Map<String, dynamic>>[]};
      if (parts.length == 3 && parts[2] == 'payroll') {
        if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can review payroll records.');
        return {'employee': Map<String, dynamic>.from(employee), 'month': query?['month'] ?? '2026-12', 'terms': null, 'entries': <Map<String, dynamic>>[], 'grossPaise': 0, 'netPaise': 0, 'paidPaise': 0, 'outstandingPaise': 0};
      }
      if (parts.length == 3 && parts[2] == 'payslips') {
        if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can review payroll records.');
        return {'payslips': <Map<String, dynamic>>[]};
      }
      if (parts.length == 3 && parts[2] == 'transfers') {
        if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can review staff transfers.');
        return {'transfers': <Map<String, dynamic>>[]};
      }
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Employee record not found.');
    }
    if (resource == 'staff') {
      if (parts.length == 2 && parts[1] == 'performance') {
        if (query?['month'] != null && !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(query!['month']!)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a valid month.');
        final month = query?['month'] ?? '2026-12';
        final jobs = {for (final job in _jobs) job.id: job};
        final tasks = <Map<String, dynamic>>[];
        for (final task in _workshopRecordsState.tasks) {
          final job = jobs[task['jobId']];
          if (job == null || job.shopId != task['shopId'] || !_inOperationalScope(job.shopId, scope)) continue;
          final date = (task['completedAt'] as String?)?.substring(0, 10);
          if (task['status'] != 'OPEN' && date?.startsWith(month) != true) continue;
          tasks.add({...task, 'registrationDisplay': job.registrationDisplay,
            'jobNumber': job.jobNumber, 'completedDate': date});
        }
        final team = <Map<String, dynamic>>[];
        for (final person in state.employees) {
          final assigned = tasks.where((task) => task['employeeId'] == person['id']);
          final previous = !_inOperationalScope(person['shopId'] as String, scope);
          if (previous && assigned.isEmpty) continue;
          team.add({...person, if (previous) ...{'shopId': scope, 'historicalOnly': 1},
            'openTasks': assigned.where((task) => task['status'] == 'OPEN').length,
            'completedTasks': assigned.where((task) => task['status'] == 'COMPLETED').length});
        }
        return {'month': month, 'employees': team, if (query?['include_tasks'] == '1') ...{
          'tasks': tasks,
          'openJobs': [for (final job in _jobs)
            if (_inOperationalScope(job.shopId, scope) && job.stage != 'DELIVERED_AND_CLOSED')
              {'id': job.id, 'shopId': job.shopId, 'jobNumber': job.jobNumber,
                'registrationDisplay': job.registrationDisplay, 'staffName': job.assignedStaffName,
                'description': job.complaintSummary}],
          'washes': [for (final wash in _washes)
            if (_inOperationalScope(wash.shopId, scope) && wash.stageIndex < 3)
              {'id': wash.id, 'shopId': wash.shopId, 'washNumber': wash.washNumber,
                'registrationDisplay': wash.registrationDisplay, 'staffName': wash.assignedWasher,
                'description': wash.packageName}],
        }};
      }
      if (parts.length == 2 && parts[1] == 'roster') {
        final date = query?['date'] ?? '';
        if (!_validDemoDate(date)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a real calendar date.');
        final active = _latestRosterRows(state.rosterEvents).where((row) => _inOperationalScope('${row['shopId']}', scope) &&
          (row['shiftDate'] == date || (row['endsNextDay'] == 1 && _nextDemoDate('${row['shiftDate']}') == date)) && row['status'] == 'PLANNED').toList();
        return {'assignments': active, 'limit': 200};
      }
      if ((parts.length == 3 || (parts.length == 4 && parts[3] == 'history')) && parts[1] == 'roster') {
        final history = state.rosterEvents.where((row) => row['assignmentId'] == parts[2]).toList()..sort((a, b) => (b['revision'] as int).compareTo(a['revision'] as int));
        if (history.isEmpty) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Shift assignment not found.');
        if (!_inOperationalScope('${history.first['shopId']}', scope)) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this shift.');
        return {'history': history.map((row) => Map<String, dynamic>.from(row)).toList()};
      }
    }
    if (resource == 'leave-requests') {
      final rows = state.leaveRequests.where((row) => _inOperationalScope('${row['shopId']}', scope)).toList()
        ..sort((a, b) {
          final requested = (a['status'] == 'REQUESTED' ? 0 : 1).compareTo(b['status'] == 'REQUESTED' ? 0 : 1);
          if (requested != 0) return requested;
          final date = '${b['startDate']}'.compareTo('${a['startDate']}');
          return date != 0 ? date : '${b['createdAt']}'.compareTo('${a['createdAt']}');
        });
      return {'leaveRequests': rows.map((row) => Map<String, dynamic>.from(row)).toList()};
    }
    if (resource == 'suppliers') {
      if (parts.length == 1) {
        final term = (query?['q'] ?? '').toLowerCase();
        final suppliers = state.suppliers.where((row) => _inOperationalScope('${row['shopId']}', scope) && (term.isEmpty || '${row['name']}'.toLowerCase().contains(term))).toList()
          ..sort((a, b) => (b['isActive'] as int).compareTo(a['isActive'] as int));
        return {'suppliers': suppliers.map((row) => Map<String, dynamic>.from(row)).toList()};
      }
      final supplier = state.suppliers.where((row) => row['id'] == parts[1]).firstOrNull;
      if (supplier == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Supplier not found.');
      if (!_inOperationalScope('${supplier['shopId']}', scope)) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Access denied for this supplier.');
      if (parts.length == 3 && parts[2] == 'profile-history') {
        return {
        'profileEvents': state.supplierProfileEvents.where((row) => row['supplierId'] == supplier['id']).map((row) => Map<String, dynamic>.from(row)).toList(),
      };
      }
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Supplier history not found.');
    }
    if (resource == 'purchase-orders') {
      final orders = state.orders.where((row) => _inOperationalScope('${row['shopId']}', scope)).toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
      if (parts.length == 1) {
        return {'purchaseOrders': orders.map((order) => {
        'id': order['id'], 'shopId': order['shopId'], 'orderNumber': order['orderNumber'], 'status': order['status'],
        'notes': order['notes'], 'createdAt': order['createdAt'], 'supplierId': order['supplierId'], 'supplierName': order['supplierName'],
        'lineCount': (order['lines'] as List).length,
        'partNames': (order['lines'] as List).map((line) => line['description']).join(', '),
        'partCodes': (order['lines'] as List).map((line) => line['sku']).join(', '),
        'pendingStockCount': (order['receipts'] as List).where((r) => r['stockPostedAt'] == null).length,
      }).toList()};
      }
      final order = orders.where((row) => row['id'] == parts[1]).firstOrNull;
      if (order == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Purchase order not found.');
      final detail = Map<String, dynamic>.from(order);
      for (final field in const ['lines', 'receipts', 'invoiceReferences', 'supplierReturns', 'supplierCreditReferences']) {
        detail[field] = (order[field] as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
      }
      if (!_isOwner) {
        for (final line in (detail['lines'] as List).cast<Map<String, dynamic>>()) {
          line.remove('unitCostPaise');
        }
      }
      return {'purchaseOrder': detail};
    }
    return null;
  }

  Future<Map<String, dynamic>?> _readDemoReport(List<String> parts, Map<String, String>? query) async {
    if (parts.length != 2 || parts[1] != 'owner') return null;
    if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Owner access is required for reporting.');
    final state = _operationalState;
    final salesState = _salesDemoState;
    final scope = _operationalScope(query?['shop_id'])!['shopId'] as String;
    final from = query?['from'] ?? '';
    final to = query?['to'] ?? '';
    if (!_validDemoDate(from) || !_validDemoDate(to) || from.compareTo(to) > 0) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a valid date range with the start on or before the end.');
    int page(String? raw) {
      final parsed = int.tryParse(raw ?? '') ?? 1;
      return parsed.clamp(1, 10000).toInt();
    }
    final size = (int.tryParse(query?['page_size'] ?? '') ?? 100).clamp(10, 100).toInt();
    final invoicePage = page(query?['invoice_page']);
    final collectionPage = page(query?['collection_page']);
    final duePage = page(query?['due_page']);
    final closurePage = page(query?['closure_page']);
    int openingDueBalanceAsOf(String dueId, String asOfDate) {
      final due = _openingDues[dueId];
      if (due == null) return 0;
      final collected = (_openingDuePayments[dueId] ?? const <Map<String, dynamic>>[])
          .where((payment) {
            final collectedDate = '${payment['businessDate'] ?? ''}';
            if (collectedDate.compareTo(asOfDate) > 0) return false;
            final reversedDate = '${payment['reversedBusinessDate'] ?? '2026-12-12'}';
            return payment['isReversed'] != true || reversedDate.compareTo(asOfDate) > 0;
          })
          .fold<int>(0, (sum, payment) => sum + (payment['amountPaise'] as int));
      return ((due['amountPaise'] as int) - collected).clamp(0, due['amountPaise'] as int).toInt();
    }
    final allJobs = _jobs.where((job) => job.invoice != null &&
        (_demoPresetName == 'report_pagination' || !job.id.startsWith('job_demo_report_'))).toList();
    final invoices = allJobs.map((job) => <String, dynamic>{
      'id': 'invoice-${job.id}', 'jobId': job.id, 'shopId': job.shopId, 'invoiceNumber': job.invoice!.invoiceNumber,
      'customerName': job.customerName, 'registration': job.registrationDisplay, 'description': job.invoice!.description,
      'totalPaise': job.invoice!.totalPaise, 'businessDate': job.invoice!.businessDate,
    }).where((row) => '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0 && _inOperationalScope('${row['shopId']}', scope)).toList()
      ..sort((a, b) {
        final date = '${b['businessDate']}'.compareTo('${a['businessDate']}');
        return date != 0 ? date : '${a['id']}'.compareTo('${b['id']}');
      });
    final allCollections = <Map<String, dynamic>>[];
    for (final job in allJobs) {
      for (final payment in job.payments) {
        final date = payment.collectedAt.length >= 10 ? payment.collectedAt.substring(0, 10) : job.businessDate;
        if (date.compareTo(from) >= 0 && date.compareTo(to) <= 0) {
          allCollections.add({'id': payment.id, 'jobId': job.id, 'shopId': job.shopId, 'businessDate': date,
          'documentNumber': job.invoice?.invoiceNumber ?? 'Job ${job.jobNumber}', 'customerName': job.customerName,
          'registration': job.registrationDisplay, 'kind': 'INVOICE', 'sourceKind': 'INVOICE', 'mode': payment.mode,
            'amountPaise': payment.amountPaise, 'reversed': 0, 'reference': payment.reference,
          'reversalReason': payment.reversalReason});
        }
        final reversedDate = payment.reversedBusinessDate ?? '2026-12-12';
        if (payment.isReversed && reversedDate.compareTo(from) >= 0 && reversedDate.compareTo(to) <= 0) {
          allCollections.add({'id': 'reversal-${payment.id}', 'jobId': job.id, 'shopId': job.shopId,
            'businessDate': reversedDate, 'documentNumber': job.invoice?.invoiceNumber ?? 'Job ${job.jobNumber}',
            'customerName': job.customerName, 'registration': job.registrationDisplay, 'kind': 'REVERSAL', 'sourceKind': 'INVOICE',
            'mode': payment.mode, 'amountPaise': -payment.amountPaise, 'reversed': 1,
            'reference': payment.reference, 'reversalReason': payment.reversalReason ?? 'Synthetic payment reversal'});
        }
      }
    }
    for (final wash in _washes) {
      for (final payment in _washPayments[wash.id] ?? const <Map<String, dynamic>>[]) {
        final paymentDate = '${payment['businessDate'] ?? ''}';
        if (paymentDate.compareTo(from) >= 0 && paymentDate.compareTo(to) <= 0) {
          allCollections.add({'id': payment['id'], 'jobId': null, 'shopId': wash.shopId, 'businessDate': paymentDate,
            'documentNumber': 'Wash ${wash.washNumber}', 'customerName': 'Walk-in customer', 'registration': wash.registrationDisplay,
            'kind': 'WASH', 'sourceKind': 'WASH', 'mode': payment['mode'], 'amountPaise': payment['amountPaise'],
            'reversed': 0, 'reference': payment['reference'],
            'reversalReason': payment['reversalReason']});
        }
        if (payment['isReversed'] == true) {
          final reversedDate = '${payment['reversedBusinessDate'] ?? '2026-12-12'}';
          if (reversedDate.compareTo(from) >= 0 && reversedDate.compareTo(to) <= 0) {
            allCollections.add({'id': 'reversal-${payment['id']}', 'jobId': null, 'shopId': wash.shopId,
              'businessDate': reversedDate, 'documentNumber': 'Wash ${wash.washNumber}', 'customerName': 'Walk-in customer',
              'registration': wash.registrationDisplay, 'kind': 'REVERSAL', 'sourceKind': 'WASH', 'mode': payment['mode'],
              'amountPaise': -((payment['amountPaise'] as num).toInt()), 'reversed': 1, 'reference': payment['reference'],
              'reversalReason': payment['reversalReason']});
          }
        }
      }
    }
    for (final sale in salesState.sales) {
      final saleId = '${sale['id']}';
      final payments = salesState.paymentsBySale[saleId] ?? const <Map<String, dynamic>>[];
      for (final payment in payments) {
        final collectedAt = '${payment['collectedAt'] ?? ''}';
        final date = collectedAt.length >= 10 ? collectedAt.substring(0, 10) : '${sale['businessDate']}';
        final customerName = '${sale['customerName'] ?? ''}'.trim();
        if (date.compareTo(from) >= 0 && date.compareTo(to) <= 0) {
          allCollections.add({'id': payment['id'], 'jobId': null, 'shopId': sale['shopId'], 'businessDate': date,
            'documentNumber': 'Counter sale #${sale['saleNumber']}',
            'customerName': customerName.isEmpty ? 'Walk-in customer' : customerName,
            'registration': null, 'kind': 'COUNTER_SALE', 'sourceKind': 'COUNTER_SALE', 'mode': payment['mode'],
            'amountPaise': payment['amountPaise'], 'reversed': 0, 'reference': payment['reference'],
            'reversalReason': payment['reversalReason']});
        }
        if (payment['isReversed'] == true || payment['isReversed'] == 1) {
          final reversedDate = '${payment['reversedBusinessDate'] ?? '2026-12-12'}';
          if (reversedDate.compareTo(from) >= 0 && reversedDate.compareTo(to) <= 0) {
            allCollections.add({'id': 'reversal-${payment['id']}', 'jobId': null, 'shopId': sale['shopId'],
              'businessDate': reversedDate, 'documentNumber': 'Counter sale #${sale['saleNumber']}',
              'customerName': customerName.isEmpty ? 'Walk-in customer' : customerName,
              'registration': null, 'kind': 'REVERSAL', 'sourceKind': 'COUNTER_SALE', 'mode': payment['mode'],
              'amountPaise': -((payment['amountPaise'] as num).toInt()), 'reversed': 1,
              'reference': payment['reference'], 'reversalReason': payment['reversalReason'] ?? 'Synthetic payment reversal'});
          }
        }
      }
    }
    for (final entry in _openingDuePayments.entries) {
      final due = _openingDues[entry.key];
      if (due == null) continue;
      for (final payment in entry.value) {
        final date = '${payment['businessDate'] ?? ''}';
        if (date.compareTo(from) >= 0 && date.compareTo(to) <= 0) {
          allCollections.add({'id': payment['id'], 'shopId': due['shopId'], 'businessDate': date,
            'documentNumber': 'Opening balance', 'customerName': due['customerName'], 'registration': due['registration'],
            'kind': 'OPENING', 'sourceKind': 'OPENING', 'mode': payment['mode'], 'amountPaise': payment['amountPaise'],
            'reversed': 0, 'reference': payment['reference'],
            'reversalReason': payment['reversalReason']});
        }
        if (payment['isReversed'] == true) {
          final reversedDate = '${payment['reversedBusinessDate'] ?? '2026-12-12'}';
          if (reversedDate.compareTo(from) >= 0 && reversedDate.compareTo(to) <= 0) {
            allCollections.add({'id': 'reversal-${payment['id']}', 'shopId': due['shopId'],
              'businessDate': reversedDate, 'documentNumber': 'Opening balance', 'customerName': due['customerName'],
              'registration': due['registration'], 'kind': 'REVERSAL', 'sourceKind': 'OPENING', 'mode': payment['mode'],
              'amountPaise': -(payment['amountPaise'] as int), 'reversed': 1,
              'reference': payment['reference'], 'reversalReason': payment['reversalReason']});
          }
        }
      }
    }
    final collections = allCollections.where((row) => '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0 && _inOperationalScope('${row['shopId']}', scope)).toList()
      ..sort((a, b) {
        final date = '${b['businessDate']}'.compareTo('${a['businessDate']}');
        return date != 0 ? date : '${b['id']}'.compareTo('${a['id']}');
      });
    final dueRows = <Map<String, dynamic>>[];
    for (final job in allJobs) {
      if (job.invoice!.businessDate.compareTo(to) > 0) continue;
      final paid = job.payments.where((payment) {
        final collectedDate = payment.collectedAt.length >= 10 ? payment.collectedAt.substring(0, 10) : job.businessDate;
        if (collectedDate.compareTo(to) > 0) return false;
        final reversedDate = payment.reversedBusinessDate ?? '2026-12-12';
        return !payment.isReversed || reversedDate.compareTo(to) > 0;
      }).fold<int>(0, (sum, payment) => sum + payment.amountPaise);
      final balance = job.invoice!.totalPaise - paid;
      if (balance > 0) {
        dueRows.add({'shopId': job.shopId, 'id': 'invoice-${job.id}', 'documentNumber': job.invoice!.invoiceNumber,
        'customerName': job.customerName, 'registration': job.registrationDisplay, 'jobId': job.id,
        'businessDate': job.invoice!.businessDate, 'balancePaise': balance, 'sourceType': 'INVOICE', 'sourceId': 'invoice-${job.id}'});
      }
    }
    for (final sale in salesState.sales) {
      final saleDate = '${sale['businessDate']}';
      if (saleDate.compareTo(to) > 0) continue;
      final saleId = '${sale['id']}';
      final paid = (salesState.paymentsBySale[saleId] ?? const <Map<String, dynamic>>[])
          .where((payment) {
            final collectedAt = '${payment['collectedAt'] ?? ''}';
            final collectedDate = collectedAt.length >= 10 ? collectedAt.substring(0, 10) : saleDate;
            if (collectedDate.compareTo(to) > 0) return false;
            final reversedDate = '${payment['reversedBusinessDate'] ?? '2026-12-12'}';
            return (payment['isReversed'] != true && payment['isReversed'] != 1) || reversedDate.compareTo(to) > 0;
          })
          .fold<int>(0, (sum, payment) => sum + (payment['amountPaise'] as int));
      final total = sale['totalPaise'] as int;
      final balance = (total - paid).clamp(0, total).toInt();
      if (balance <= 0) continue;
      final customerName = '${sale['customerName'] ?? ''}'.trim();
      dueRows.add({'shopId': sale['shopId'], 'id': 'counter-sale-$saleId',
        'documentNumber': 'Counter sale #${sale['saleNumber']}',
        'customerName': customerName.isEmpty ? 'Walk-in customer' : customerName,
        'registration': null, 'jobId': null, 'businessDate': saleDate, 'balancePaise': balance,
        'sourceType': 'COUNTER_SALE', 'sourceId': saleId});
    }
    for (final due in _openingDues.values) {
      if ('${due['businessDate']}'.compareTo(to) > 0) continue;
      final balance = openingDueBalanceAsOf('${due['id']}', to);
      if (balance > 0) {
        dueRows.add({'shopId': due['shopId'], 'id': due['id'], 'documentNumber': 'Opening balance',
        'customerName': due['customerName'], 'registration': due['registration'], 'jobId': null,
        'businessDate': due['businessDate'], 'balancePaise': balance, 'sourceType': 'OPENING', 'sourceId': due['id']});
      }
    }
    final selectedDueRows = dueRows.where((row) => _inOperationalScope('${row['shopId']}', scope)).toList()
      ..sort((a, b) {
        final date = '${b['businessDate']}'.compareTo('${a['businessDate']}');
        return date != 0 ? date : '${a['id']}'.compareTo('${b['id']}');
      });
    final scopedShops = _branches.where((branch) => scope == 'all' || branch.id == scope).toList();
    final delivered = _washes.where((wash) {
      final day = wash.businessDate;
      return wash.stageIndex == 3 && day != null &&
          day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
    }).toList();
    final scopedWashes = delivered.where((wash) => _inOperationalScope(wash.shopId, scope));
    final comparisons = _branches.map((branch) {
      final branchInvoices = allJobs.where((job) => job.shopId == branch.id && job.invoice != null && job.invoice!.businessDate.compareTo(from) >= 0 && job.invoice!.businessDate.compareTo(to) <= 0).toList();
      final branchCollections = allCollections.where((row) => row['shopId'] == branch.id).toList();
      final branchDues = dueRows.where((row) => row['shopId'] == branch.id).toList();
      final washRows = delivered.where((wash) => wash.shopId == branch.id);
      return {'shopId': branch.id, 'code': branch.code, 'name': branch.name,
        'invoiceCount': branchInvoices.length, 'invoicedPaise': branchInvoices.fold<int>(0, (sum, job) => sum + job.invoice!.totalPaise),
        'netCollectionsPaise': branchCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'outstandingPaise': branchDues.fold<int>(0, (sum, row) => sum + (row['balancePaise'] as int)), 'dueCount': branchDues.length,
        'expensesPaise': state.cashExpenses.where((row) => row['shopId'] == branch.id && row['kind'] == 'EXPENSE' && '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0).fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'ownerPickupPaise': state.cashExpenses.where((row) => row['shopId'] == branch.id && row['kind'] == 'OWNER_PICKUP' && '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0).fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'deliveredWashCount': washRows.length, 'deliveredWashPaise': washRows.fold<int>(0, (sum, wash) => sum + wash.amountPaise)};
    }).toList();
    List<Map<String, dynamic>> pageRows(List<Map<String, dynamic>> rows, int selectedPage) => rows.skip((selectedPage - 1) * size).take(size).toList();
    List<Map<String, dynamic>> methodsFor(List<Map<String, dynamic>> rows) {
      final totals = <String, int>{};
      for (final row in rows) {
        totals['${row['mode']}'] = (totals['${row['mode']}'] ?? 0) + (row['amountPaise'] as int);
      }
      return totals.entries.map((entry) => {'mode': entry.key, 'amountPaise': entry.value}).toList();
    }
    final invoiceCollections = collections.where((row) => row['sourceKind'] == 'INVOICE').toList();
    final washCollections = collections.where((row) => row['sourceKind'] == 'WASH').toList();
    final openingDueCollections = collections.where((row) => row['sourceKind'] == 'OPENING').toList();
    final counterSaleCollections = collections.where((row) => row['sourceKind'] == 'COUNTER_SALE').toList();
    final allClosures = state.cashClosures.where((row) =>
        (_demoPresetName == 'report_pagination' || !'${row['id']}'.startsWith('close_demo_report_')) &&
        _inOperationalScope('${row['shopId']}', scope) &&
        '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0).toList()
      ..sort((a, b) {
        final date = '${b['businessDate']}'.compareTo('${a['businessDate']}');
        return date != 0 ? date : '${a['id']}'.compareTo('${b['id']}');
      });
    final loadedClosures = pageRows(allClosures, closurePage);
    final expenseRows = state.cashExpenses.where((row) => _inOperationalScope('${row['shopId']}', scope) && '${row['businessDate']}'.compareTo(from) >= 0 && '${row['businessDate']}'.compareTo(to) <= 0).toList();
    final expenseTotal = expenseRows.where((row) => row['kind'] == 'EXPENSE').fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int));
    final pickupTotal = expenseRows.where((row) => row['kind'] == 'OWNER_PICKUP').fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int));
    final selectedInvoiceTotal = invoices.fold<int>(0, (sum, row) => sum + (row['totalPaise'] as int));
    final selectedCollections = collections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int));
    final ageing = <String, int>{
      'age0To30Paise': 0, 'age31To60Paise': 0, 'age61To90Paise': 0,
      'ageOver90Paise': 0, 'ageUnknownPaise': 0,
    };
    final asOf = DateTime.parse('${to}T00:00:00Z');
    for (final row in selectedDueRows) {
      final issued = DateTime.tryParse("${row['businessDate']}T00:00:00Z");
      final band = switch (issued == null ? null : asOf.difference(issued).inDays) {
        null => 'ageUnknownPaise',
        <= 30 => 'age0To30Paise',
        <= 60 => 'age31To60Paise',
        <= 90 => 'age61To90Paise',
        _ => 'ageOver90Paise',
      };
      ageing[band] = ageing[band]! + (row['balancePaise'] as int);
    }
    final dueTotal = selectedDueRows.fold<int>(0, (sum, row) => sum + (row['balancePaise'] as int));
    return {
      'scope': {'shopId': scope, 'branchNames': scopedShops.map((branch) => branch.name).toList(), 'from': from, 'to': to, 'asOf': to,
        'generatedAt': '2026-12-12T06:00:00.000Z', 'readConsistency': 'Synthetic preview records are generated locally and are not a live ledger snapshot.'},
      'branchComparisons': {'branches': comparisons, 'basis': 'Demo comparisons use seeded branch records for the selected business-date range.',
        'exclusions': 'Synthetic preview only. Tax treatment, payroll cash, profit, and margin are excluded.'},
      'invoicing': {'invoiceCount': invoices.length, 'issuedPaise': selectedInvoiceTotal, 'invoices': pageRows(invoices, invoicePage),
        'pagination': {'page': invoicePage, 'pageSize': size, 'hasMore': invoices.length > invoicePage * size}},
      'collections': {'basis': 'Synthetic payment events shown by recorded business date.',
        'invoiceNetPaise': invoiceCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'washNetPaise': washCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'openingDueNetPaise': openingDueCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'counterSaleNetPaise': counterSaleCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)),
        'overallNetPaise': selectedCollections,
        'invoiceByMode': methodsFor(invoiceCollections), 'counterSaleByMode': methodsFor(counterSaleCollections), 'overallByMode': methodsFor(collections),
        'events': pageRows(collections, collectionPage),
        'pagination': {'page': collectionPage, 'pageSize': size, 'hasMore': collections.length > collectionPage * size}},
      'customerDues': {'asOf': to, 'outstandingPaise': dueTotal, 'count': selectedDueRows.length,
        'items': pageRows(selectedDueRows, duePage), 'pagination': {'page': duePage, 'pageSize': size, 'hasMore': selectedDueRows.length > duePage * size},
        'ageing': {'basis': 'Calendar days since the source invoice date as of the selected end date.',
          ...ageing}},
      'outflows': {'basis': 'Synthetic recorded cash entries for preview only.', 'expensesPaise': expenseTotal,
        'ownerPickupPaise': pickupTotal, 'entries': expenseRows},
      'washOrders': {'basis': 'Delivered demo wash orders by order business date.', 'count': scopedWashes.length,
        'chargesPaise': scopedWashes.fold<int>(0, (sum, wash) => sum + wash.amountPaise)},
      'cashClosures': {'basis': 'Synthetic close snapshots; not current drawer cash.', 'rows': loadedClosures,
        'pagination': {'page': closurePage, 'pageSize': size, 'hasMore': allClosures.length > closurePage * size}},
      'reconciliation': {'status': 'SYNTHETIC_PREVIEW', 'asOf': to, 'checks': [
        {'key': 'invoice_period', 'label': 'Repair invoices issued in range', 'amountPaise': selectedInvoiceTotal, 'source': 'Synthetic job invoice records'},
        {'key': 'invoice_collections_period', 'label': 'Repair invoice payment events in range', 'amountPaise': invoiceCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)), 'source': 'Synthetic job payment records'},
        {'key': 'counter_sale_collections_period', 'label': 'Counter-sale payment events in range', 'amountPaise': counterSaleCollections.fold<int>(0, (sum, row) => sum + (row['amountPaise'] as int)), 'source': 'Synthetic counter-sale payment records'},
        {'key': 'cash_close_variance_loaded', 'label': 'Loaded cash-close variance', 'amountPaise': loadedClosures.fold<int>(0, (sum, row) => sum + (row['variancePaise'] as int)), 'source': 'Synthetic cash-close records'},
      ], 'exclusions': 'This preview is not an accountant reconciliation. Tax, payables, settlements, costing, margins, and payroll cash are excluded.'},
      'accountantExport': {'status': 'PREVIEW_ONLY_PENDING_APPROVAL', 'available': false,
        'reason': 'Accountant-approved columns, GST treatment, numbering, opening balances and costing rules have not been supplied.',
        'loadedPreviewCaps': {'invoices': size, 'collectionEvents': size, 'customerDues': size}, 'sources': ['syntheticInvoices', 'syntheticPayments', 'syntheticCashClosures']},
    };
  }

  Future<Map<String, dynamic>?> _writeOperationalDemo(String path, Map<String, Object?> body, String key) async {
    final customerOps = await _writeCustomerOpsDemo(path, body, key);
    if (customerOps != null) return customerOps;
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'tools', 'employees', 'leave-requests', 'staff', 'suppliers', 'purchase-orders'}.contains(parts.first)) return null;
    final state = _operationalState;
    final encoded = '$path|${_canonicalDemoValue(body)}';
    final prior = state.writes[key];
    if (prior != null) {
      if (prior['request'] != encoded) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      return Map<String, dynamic>.from(prior['response'] as Map);
    }
    final result = _applyOperationalDemoWrite(parts, body);
    state.writes[key] = {'request': encoded, 'response': result};
    return Map<String, dynamic>.from(result);
  }

  Map<String, dynamic> _applyOperationalDemoWrite(List<String> parts, Map<String, Object?> body) {
    final state = _operationalState;
    final resource = parts.first;
    if (resource == 'tools') return _writeDemoTool(state, parts, body);
    if (resource == 'leave-requests') return _writeDemoLeave(state, parts, body);
    if (resource == 'staff') return _writeDemoRoster(state, parts, body);
    if (resource == 'employees') return _writeDemoEmployee(state, parts, body);
    if (resource == 'suppliers') return _writeDemoSupplier(state, parts, body);
    if (resource == 'purchase-orders') return _writeDemoOrder(state, parts, body);
    throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'This local preview action is unavailable.');
  }

  Map<String, dynamic> _writeDemoTool(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}';
      _operationalScope(shop);
      if (shop == 'all') throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a branch for the new tool.');
      final name = '${body['name'] ?? ''}'.trim();
      if (name.isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a tool name.');
      final id = 'tool_demo_${state.nextTool++}';
      final tool = {'id': id, 'shopId': shop, 'name': name, 'category': '${body['category'] ?? ''}', 'serialNumber': '${body['serialNumber'] ?? ''}',
        'note': '${body['note'] ?? ''}', 'status': 'AVAILABLE', 'availabilityHold': 0, 'revision': 1, 'custodianName': null};
      state.tools.insert(0, tool);
      _addDemoToolEvent(state, id, shop, 'CREATE', note: '${body['note'] ?? ''}', revision: 1);
      return {'tool': Map<String, dynamic>.from(tool)};
    }
    final id = parts[1];
    final tool = state.tools.where((row) => row['id'] == id).firstOrNull;
    if (tool == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Tool not found.');
    final shop = '${tool['shopId']}';
    _operationalScope(shop);
    final action = parts.length >= 3 ? parts[2] : '';
    final expected = (body['expectedRevision'] as num?)?.toInt();
    if (action == 'condition-events') {
      final event = {'id': 'condition_demo_${state.conditionEvents.length + 1}', 'toolId': id, 'shopId': shop,
        'eventType': '${body['eventType'] ?? 'MAINTENANCE'}', 'eventDate': '${body['eventDate'] ?? '2026-12-12'}',
        'note': '${body['note'] ?? ''}', 'createdAt': '2026-12-12T06:00:00.000Z'};
      state.conditionEvents.insert(0, event);
      return {'event': Map<String, dynamic>.from(event)};
    }
    if (action == 'history' || action == 'condition-events') throw const ApiException(statusCode: 405, code: 'METHOD_NOT_ALLOWED', message: 'This tool action cannot be saved.');
    if (action == 'transfer') {
      if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can transfer tools between branches.');
      final target = '${body['toShopId'] ?? ''}';
      _operationalScope(target);
      if (tool['status'] != 'AVAILABLE' || tool['availabilityHold'] == 1 || target == shop) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Return the tool, release its hold, and select another branch before transferring.');
      _checkDemoRevision(tool, expected);
      final revision = (tool['revision'] as int) + 1;
      final event = {'id': 'tool_event_${state.toolEvents.length + 1}', 'toolId': id, 'eventType': 'TRANSFER', 'action': 'TRANSFER',
        'shopId': target, 'fromShopId': shop, 'toShopId': target, 'personName': '${body['personName'] ?? ''}',
        'custodianName': tool['custodianName'], 'note': '${body['note'] ?? ''}', 'revision': revision, 'createdAt': '2026-12-12T06:00:00.000Z'};
      tool['shopId'] = target; tool['revision'] = revision; state.toolEvents.insert(0, event);
      return {'tool': Map<String, dynamic>.from(tool), 'transfer': Map<String, dynamic>.from(event)};
    }
    if (action == 'hold' || action == 'release') {
      _checkDemoRevision(tool, expected);
      final hold = action == 'hold';
      if ((tool['availabilityHold'] == 1) == hold) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This tool availability changed. Refresh the record.');
      tool['availabilityHold'] = hold ? 1 : 0;
      tool['revision'] = (tool['revision'] as int) + 1;
      _addDemoToolEvent(state, id, shop, hold ? 'HOLD' : 'RELEASE', note: '${body['reason'] ?? ''}', revision: tool['revision'] as int, type: 'AVAILABILITY');
      return {'tool': Map<String, dynamic>.from(tool)};
    }
    if (action == 'issue' || action == 'return') {
      _checkDemoRevision(tool, expected);
      final issue = action == 'issue';
      if ((tool['status'] == 'ISSUED') != !issue || (issue && tool['availabilityHold'] == 1)) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This tool changed or is unavailable. Refresh and try again.');
      tool['status'] = issue ? 'ISSUED' : 'AVAILABLE';
      tool['custodianName'] = issue ? '${body['personName'] ?? ''}' : null;
      tool['note'] = '${body['note'] ?? ''}';
      tool['revision'] = (tool['revision'] as int) + 1;
      final event = _addDemoToolEvent(state, id, shop, issue ? 'ISSUE' : 'RETURN', person: '${body['personName'] ?? ''}', note: '${body['note'] ?? ''}', revision: tool['revision'] as int);
      event['custodianName'] = tool['custodianName'];
      return {'tool': Map<String, dynamic>.from(tool)};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Tool action not found.');
  }

  Map<String, dynamic> _writeDemoLeave(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}';
      _operationalScope(shop);
      final employee = state.employees.where((row) => row['id'] == body['employeeId'] && row['shopId'] == shop && row['active'] == 1).firstOrNull;
      final start = '${body['startDate'] ?? ''}', end = '${body['endDate'] ?? ''}';
      if (employee == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Active employee not found in this branch.');
      if (!_validDemoDate(start) || !_validDemoDate(end) || end.compareTo(start) < 0 || '${body['reason'] ?? ''}'.trim().isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose valid dates and add a leave reason.');
      final id = 'leave_demo_${state.nextLeave++}';
      final row = {'id': id, 'employeeId': employee['id'], 'employeeName': employee['name'], 'roleTitle': employee['roleTitle'], 'shopId': shop,
        'startDate': start, 'endDate': end, 'reason': '${body['reason']}'.trim(), 'status': 'REQUESTED', 'revision': 0, 'decisionNote': '',
        'createdAt': '2026-12-12T06:00:00.000Z', 'createdByName': employee['name'], 'decidedAt': null, 'decidedByName': null};
      state.leaveRequests.insert(0, row);
      return {'id': id, 'status': 'REQUESTED', 'revision': 0};
    }
    final row = state.leaveRequests.where((request) => request['id'] == parts[1]).firstOrNull;
    if (row == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Leave request not found.');
    if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can approve or reject leave requests.');
    final scopeShop = '${row['shopId']}';
    _operationalScope(scopeShop);
    final status = parts.length == 3 && parts[2] == 'approve' ? 'APPROVED' : parts.length == 3 && parts[2] == 'reject' ? 'REJECTED' : null;
    if (status == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Leave action not found.');
    _checkDemoRevision(row, (body['expectedRevision'] as num?)?.toInt());
    if (row['status'] != 'REQUESTED') throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This leave request has already been decided.');
    row['status'] = status; row['revision'] = (row['revision'] as int) + 1;
    row['decisionNote'] = '${body['note'] ?? ''}'; row['decidedAt'] = '2026-12-12T06:00:00.000Z'; row['decidedByName'] = 'Owner demo';
    return {'id': row['id'], 'status': status, 'revision': row['revision']};
  }

  Map<String, dynamic> _writeDemoRoster(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 2 && parts[1] == 'roster') {
      final shop = '${body['shopId'] ?? ''}'; _operationalScope(shop);
      final employee = state.employees.where((row) => row['id'] == body['employeeId'] && row['shopId'] == shop && row['active'] == 1).firstOrNull;
      if (employee == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Active employee not found at this branch.');
      final row = _newDemoRosterRow(state, body, employee, shop, 'roster_demo_${state.nextRoster++}', 1);
      _ensureRosterNoOverlap(state, row, null);
      state.rosterEvents.add(row);
      return {'id': row['assignmentId'], 'revision': 1, 'status': 'PLANNED'};
    }
    if ((parts.length == 3 || (parts.length == 4 && parts[3] == 'revise')) && parts[1] == 'roster') {
      final id = parts[2];
      final current = _latestRosterRows(state.rosterEvents).where((row) => row['assignmentId'] == id).firstOrNull;
      if (current == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Shift assignment not found.');
      _operationalScope('${current['shopId']}'); _checkDemoRevision(current, (body['expectedRevision'] as num?)?.toInt());
      final employee = state.employees.where((row) => row['id'] == current['employeeId']).firstOrNull;
      if (employee == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Employee not found.');
      final row = _newDemoRosterRow(state, body, employee, '${current['shopId']}', id, (current['revision'] as int) + 1);
      row['status'] = body['status'] == 'CANCELLED' ? 'CANCELLED' : 'PLANNED';
      if (row['status'] == 'PLANNED') _ensureRosterNoOverlap(state, row, id);
      state.rosterEvents.add(row);
      return {'id': id, 'revision': row['revision'], 'status': row['status']};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Roster action not found.');
  }

  Map<String, dynamic> _writeDemoEmployee(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}'; _operationalScope(shop);
      final name = '${body['name'] ?? ''}'.trim();
      if (name.isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter the employee name.');
      final employee = {'id': 'employee_demo_${state.nextEmployee++}', 'shopId': shop, 'name': name,
        'roleTitle': '${body['roleTitle'] ?? 'Staff'}', 'active': 1, 'version': 1, 'openTasks': 0, 'completedTasks': 0};
      state.employees.add(employee);
      return {'id': employee['id']};
    }
    final employee = state.employees.where((row) => row['id'] == parts[1]).firstOrNull;
    if (employee == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Employee not found.');
    if (parts.length == 3 && parts[2] == 'edit') {
      _operationalScope('${employee['shopId']}');
      final expected = (body['expectedVersion'] as num?)?.toInt();
      if (expected == null || expected != employee['version']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The employee record changed. Refresh before saving.');
      final name = '${body['name'] ?? ''}'.trim(), roleTitle = '${body['roleTitle'] ?? ''}'.trim();
      if (name.isEmpty || roleTitle.isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a name and role.');
      employee['name'] = name; employee['roleTitle'] = roleTitle; employee['active'] = body['active'] == true ? 1 : 0;
      employee['version'] = expected + 1;
      return {'id': employee['id'], 'version': employee['version']};
    }
    if (parts.length == 3 && parts[2] == 'transfer') {
      if (!_isOwner) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can transfer staff between branches.');
      final fromShop = '${body['fromShopId'] ?? ''}', toShop = '${body['toShopId'] ?? ''}';
      _operationalScope(fromShop); _operationalScope(toShop);
      if (employee['shopId'] != fromShop || fromShop == toShop) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The employee branch changed. Reload the record.');
      final expected = (body['expectedVersion'] as num?)?.toInt();
      if (expected == null || expected != employee['version']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The employee record changed. Refresh before saving.');
      employee['shopId'] = toShop; employee['version'] = expected + 1;
      return {'id': employee['id'], 'shopId': toShop, 'version': employee['version']};
    }
    if (parts.length == 3 && parts[2] == 'attendance') {
      _operationalScope('${employee['shopId']}');
      return {'id': 'attendance-demo-${parts[1]}-${body['businessDate']}'};
    }
    throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'This staff action is not included in the current preview slice.');
  }

  Map<String, dynamic> _writeDemoSupplier(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}'; _operationalScope(shop);
      final name = '${body['name'] ?? ''}'.trim();
      if (name.isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a supplier name.');
      if (state.suppliers.any((row) => row['shopId'] == shop && '${row['name']}'.toLowerCase() == name.toLowerCase())) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'A supplier with this name already exists at the branch.');
      final id = 'supplier_demo_${state.nextSupplier++}';
      final supplier = {'id': id, 'shopId': shop, 'name': name, 'contactName': '${body['contactName'] ?? ''}', 'phone': '${body['phone'] ?? ''}',
        'email': '${body['email'] ?? ''}', 'notes': '${body['notes'] ?? ''}', 'isActive': 1, 'createdAt': '2026-12-12T06:00:00.000Z', 'updatedAt': '2026-12-12T06:00:00.000Z'};
      state.suppliers.add(supplier);
      return {'supplierId': id};
    }
    final supplier = state.suppliers.where((row) => row['id'] == parts[1]).firstOrNull;
    if (supplier == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Supplier not found.');
    _operationalScope('${supplier['shopId']}');
    if (parts.length == 3 && parts[2] == 'status') {
      if (body['expectedUpdatedAt'] != supplier['updatedAt']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Supplier profile or status changed. Refresh before saving.');
      supplier['isActive'] = body['isActive'] == true ? 1 : 0;
      supplier['updatedAt'] = _operationalAt(state);
      return {'supplierId': supplier['id'], 'isActive': supplier['isActive']};
    }
    if (parts.length == 3 && parts[2] == 'profile') {
      if (body['expectedUpdatedAt'] != supplier['updatedAt']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Supplier profile or status changed. Refresh before saving.');
      final prior = {for (final key in const ['name', 'contactName', 'phone', 'email', 'notes']) key: supplier[key]};
      final profile = {for (final key in const ['name', 'contactName', 'phone', 'email', 'notes']) key: '${body[key] ?? ''}'};
      final at = _operationalAt(state);
      state.supplierProfileEvents.insert(0, {'id': 'supplier_profile_demo_${state.nextReference++}', 'supplierId': supplier['id'], 'previousProfile': prior, 'profile': profile, 'createdAt': at, 'recordedBy': 'Owner demo'});
      supplier.addAll(profile); supplier['updatedAt'] = at;
      return {'supplier': Map<String, dynamic>.from(supplier)};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Supplier action not found.');
  }

  Map<String, dynamic> _writeDemoOrder(_OperationalDemoState state, List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final rawShop = body['shopId'];
      if (rawShop is! String || rawShop.trim().isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a branch for the purchase order.');
      final shop = rawShop.trim(); _operationalScope(shop);
      final supplier = state.suppliers.where((row) => row['id'] == body['supplierId'] && row['shopId'] == shop && row['isActive'] == 1).firstOrNull;
      if (supplier == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Active supplier not found at the selected branch.');
      final rawLines = body['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add one to 100 purchase-order lines.');
      if (!_isOwner && rawLines.whereType<Map<Object?, Object?>>().any((line) => line['unitCostPaise'] != null)) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only an owner can record purchase costs.');
      final lines = <Map<String, dynamic>>[];
      for (final raw in rawLines) {
        if (raw is! Map) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the purchase-order lines.');
        final line = Map<String, Object?>.from(raw);
        final descriptionRaw = line['description'];
        final unitRaw = line['unit'];
        final skuRaw = line['sku'] ?? '';
        if (descriptionRaw is! String || unitRaw is! String || skuRaw is! String) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a description, SKU and unit for each order line.');
        final description = descriptionRaw.trim(), unit = unitRaw.trim(), sku = skuRaw.trim();
        if (description.isEmpty || description.length > 160 || unit.isEmpty || unit.length > 30 || sku.length > 80) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the purchase-order description, SKU and unit.');
        final quantity = _operationalQuantityMilli(line['quantityMilli'], 'order quantity');
        final rawCost = line['unitCostPaise'];
        if (rawCost != null && (rawCost is! num || rawCost.toInt() != rawCost || rawCost < 0 || rawCost > 100000000)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid purchase cost.');
        final costPaise = rawCost == null ? null : (rawCost as num).toInt();
        final ordinal = lines.length + 1;
        lines.add({'id': 'po_line_demo_${state.nextOrder}_$ordinal', 'lineNumber': ordinal,
          'description': description, 'sku': sku, 'orderedQuantityMilli': quantity,
          'receivedQuantityMilli': 0, 'unit': unit, 'unitCostPaise': _isOwner ? costPaise : null});
      }
      if (lines.isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Add at least one purchase-order line.');
      final id = 'purchase_demo_${state.nextOrder++}';
      final orderNumber = 'PO-20261212-${id.split('_').last.toUpperCase()}';
      state.orders.insert(0, {'id': id, 'shopId': shop, 'orderNumber': orderNumber, 'status': 'DRAFT', 'notes': '${body['notes'] ?? ''}',
        'createdAt': '2026-12-12T06:00:00.000Z', 'updatedAt': '2026-12-12T06:00:00.000Z', 'supplierId': supplier['id'], 'supplierName': supplier['name'],
        'lines': lines, 'receipts': <Map<String, dynamic>>[], 'invoiceReferences': <Map<String, dynamic>>[], 'supplierReturns': <Map<String, dynamic>>[], 'supplierCreditReferences': <Map<String, dynamic>>[]});
      return {'id': id, 'orderNumber': orderNumber, 'status': 'DRAFT'};
    }
    final order = state.orders.where((row) => row['id'] == parts[1]).firstOrNull;
    if (order == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Purchase order not found.');
    _operationalScope('${order['shopId']}');
    final action = parts.length > 2 ? parts[2] : '';
    if (action == 'order') { order['status'] = 'ORDERED'; order['updatedAt'] = '2026-12-12T06:00:00.000Z'; return {'id': order['id'], 'status': 'ORDERED'}; }
    if (action == 'receipts' && parts.length == 3) {
      if (!const {'ORDERED', 'PARTIALLY_RECEIVED'}.contains(order['status'])) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Only ordered, unfinished orders can receive quantities.');
      final lines = (order['lines'] as List).cast<Map<String, dynamic>>();
      final rawRequested = body['lines'];
      if (rawRequested is! List || rawRequested.isEmpty || rawRequested.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter one to 100 receipt quantities.');
      final requested = <({Map<String, dynamic> line, int quantity})>[];
      final seenLineIds = <String>{};
      for (final raw in rawRequested) {
        if (raw is! Map) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the receipt lines.');
        final lineIdRaw = raw['lineId'];
        if (lineIdRaw is! String || lineIdRaw.trim().isEmpty) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a purchase-order line.');
        final lineId = lineIdRaw.trim();
        if (!seenLineIds.add(lineId)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Each order line may appear only once per receipt.');
        final line = lines.where((row) => row['id'] == lineId).firstOrNull;
        final quantity = _operationalQuantityMilli(raw['quantityMilli'], 'receipt quantity');
        if (line == null || quantity > (line['orderedQuantityMilli'] as int) - (line['receivedQuantityMilli'] as int)) {
          throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Receipt exceeds an outstanding line quantity. Reload the order.');
        }
        requested.add((line: line, quantity: quantity));
      }
      final receipts = <Map<String, dynamic>>[];
      for (final entry in requested) {
        final line = entry.line;
        line['receivedQuantityMilli'] = (line['receivedQuantityMilli'] as int) + entry.quantity;
        final matching = _parts.where((item) => item.shopId == order['shopId'] && item.sku.toUpperCase() == '${line['sku']}'.trim().toUpperCase() && item.unit.toLowerCase() == '${line['unit']}'.trim().toLowerCase()).firstOrNull;
        receipts.add({'id': 'po_receipt_demo_${state.nextReceipt++}', 'lineId': line['id'], 'quantityMilli': entry.quantity,
          'receivedAt': '2026-12-12T06:00:00.000Z', 'receivedBy': 'Raju Patil', 'stockPostId': null, 'stockPostedAt': null,
          'matchingItemId': matching?.id, 'matchingItemName': matching?.name});
      }
      (order['receipts'] as List).addAll(receipts);
      order['status'] = lines.every((line) => (line['receivedQuantityMilli'] as int) >= (line['orderedQuantityMilli'] as int)) ? 'RECEIVED' : 'PARTIALLY_RECEIVED';
      order['updatedAt'] = '2026-12-12T06:00:00.000Z';
      return {'id': order['id'], 'receiptRecorded': true};
    }
    if (action == 'receipts' && parts.length == 5 && parts[4] == 'stock') {
      final receipt = (order['receipts'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == parts[3]).firstOrNull;
      if (receipt == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Purchase receipt not found.');
      if (receipt['stockPostId'] != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This receipt line has already been posted to stock.');
      final item = _parts.where((part) => part.id == body['itemId'] && part.shopId == order['shopId'] && part.id == receipt['matchingItemId']).firstOrNull;
      if (item == null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'A matching branch stock item is required.');
      final line = (order['lines'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == receipt['lineId']).first;
      final quantity = (receipt['quantityMilli'] as int) / 1000;
      final inventoryState = _inventoryDemoState;
      const postedAt = '2026-12-12T06:00:00.000Z';
      _parts[_parts.indexOf(item)] = item.copyWith(quantity: item.quantity + quantity);
      receipt['stockPostId'] = 'stock-post-${receipt['id']}'; receipt['stockPostedAt'] = postedAt;
      _inventoryRecordMovement(
        inventoryState,
        item,
        (receipt['quantityMilli'] as int),
        'Purchase receipt: ${order['orderNumber']}',
        postedAt,
        'PURCHASE_RECEIPT',
        '${order['orderNumber']}',
        receipt['stockPostId'] as String,
      );
      return {'id': receipt['stockPostId'], 'receiptId': receipt['id'], 'itemId': item.id, 'description': line['description']};
    }
    if (action == 'invoice-references' && parts.length == 3) {
      final reference = '${body['reference'] ?? ''}'.trim();
      if (reference.isEmpty || !_validDemoDate('${body['invoiceDate'] ?? ''}')) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter an invoice reference and valid date.');
      if ((order['invoiceReferences'] as List).any((row) => row['reference'] == reference && row['voidedAt'] == null)) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This invoice reference is already active on the order.');
      final id = 'supplier_invoice_demo_${state.nextReference++}';
      (order['invoiceReferences'] as List).add({'id': id, 'reference': reference, 'invoiceDate': body['invoiceDate'], 'recordedAt': '2026-12-12T06:00:00.000Z', 'recordedBy': 'Owner demo', 'voidedAt': null, 'voidReason': null, 'voidedBy': null});
      return {'id': id};
    }
    if (action == 'invoice-references' && parts.length == 5 && parts[4] == 'void') {
      final reference = (order['invoiceReferences'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == parts[3]).firstOrNull;
      if (reference == null || reference['voidedAt'] != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This invoice reference has already been voided. Refresh the order.');
      reference['voidedAt'] = '2026-12-12T06:00:00.000Z'; reference['voidReason'] = '${body['reason'] ?? ''}'; reference['voidedBy'] = 'Owner demo';
      return {'id': reference['id'], 'referenceId': reference['id']};
    }
    if (action == 'receipts' && parts.length == 5 && parts[4] == 'returns') {
      final receipt = (order['receipts'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == parts[3]).firstOrNull;
      if (receipt == null || receipt['stockPostId'] == null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Post this receipt to stock before returning physical stock.');
      final prior = (order['supplierReturns'] as List).cast<Map<String, dynamic>>().where((row) => row['receiptId'] == receipt['id']).fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as int));
      final quantity = _operationalQuantityMilli(body['quantityMilli'], 'return quantity');
      final reasonRaw = body['reason'];
      if (reasonRaw is! String || reasonRaw.trim().isEmpty || reasonRaw.trim().length > 300) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a return reason of 300 characters or fewer.');
      if (quantity > (receipt['quantityMilli'] as int) - prior) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The returned quantity exceeds the remaining posted receipt.');
      final line = (order['lines'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == receipt['lineId']).first;
      final item = _parts.where((part) => part.id == receipt['matchingItemId'] && part.shopId == order['shopId']).firstOrNull;
      if (item == null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The matching branch stock item is no longer available.');
      const returnedAt = '2026-12-12T06:00:00.000Z';
      final onHandMilli = _inventoryMilli(item.quantity);
      final reservedMilli = _inventoryMilli(item.reserved);
      if (quantity > onHandMilli - reservedMilli) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Returned quantity exceeds available unreserved stock.');
      final remainingMilli = onHandMilli - quantity;
      final inventoryState = _inventoryDemoState;
      _parts[_parts.indexOf(item)] = item.copyWith(quantity: remainingMilli / 1000);
      final id = 'supplier-return-demo-${state.nextReceipt++}';
      (order['supplierReturns'] as List).add({'id': id, 'receiptId': receipt['id'], 'quantityMilli': quantity, 'reason': reasonRaw.trim(), 'createdAt': returnedAt, 'createdBy': 'Raju Patil'});
      _inventoryRecordMovement(
        inventoryState,
        item,
        -quantity,
        'Supplier return: ${order['orderNumber']}',
        returnedAt,
        'SUPPLIER_RETURN',
        '${order['orderNumber']}',
        'prr_$id',
      );
      return {'id': id, 'quantityMilli': quantity, 'sku': line['sku']};
    }
    if (action == 'returns' && parts.length == 5 && parts[4] == 'credit-references') {
      final returnRow = (order['supplierReturns'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == parts[3]).firstOrNull;
      if (returnRow == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Purchase return not found.');
      if ('${body['reference'] ?? ''}'.trim().isEmpty || !_validDemoDate('${body['creditDate'] ?? ''}')) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a credit reference and valid date.');
      if ((order['supplierCreditReferences'] as List).any((row) => row['returnId'] == returnRow['id'] && row['reference'] == body['reference'] && row['voidedAt'] == null)) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This credit reference is already active on the return.');
      final id = 'supplier-credit-demo-${state.nextReference++}';
      (order['supplierCreditReferences'] as List).add({'id': id, 'returnId': returnRow['id'], 'reference': body['reference'], 'creditDate': body['creditDate'],
        'recordedAt': '2026-12-12T06:00:00.000Z', 'recordedBy': 'Owner demo', 'voidedAt': null, 'voidReason': null, 'voidedBy': null,
        'invoiceReferenceId': body['invoiceReferenceId'], 'invoiceReference': null, 'invoiceVoidedAt': null});
      return {'id': id};
    }
    if (action == 'returns' && parts.length == 7 && parts[4] == 'credit-references' && parts[6] == 'void') {
      final credit = (order['supplierCreditReferences'] as List).cast<Map<String, dynamic>>().where((row) => row['id'] == parts[5]).firstOrNull;
      if (credit == null || credit['voidedAt'] != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This credit reference has already been voided. Refresh the order.');
      credit['voidedAt'] = '2026-12-12T06:00:00.000Z'; credit['voidReason'] = '${body['reason'] ?? ''}'; credit['voidedBy'] = 'Owner demo';
      return {'id': credit['id']};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Purchase-order action not found.');
  }

  Map<String, dynamic> _newDemoRosterRow(_OperationalDemoState state, Map<String, Object?> body, Map<String, dynamic> employee, String shop, String assignmentId, int revision) {
    final date = '${body['shiftDate'] ?? ''}', start = '${body['startsAt'] ?? ''}', end = '${body['endsAt'] ?? ''}';
    if (!_validDemoDate(date) || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(start) || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(end) || start == end) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a real date and different HH:MM times.');
    return {'id': assignmentId, 'assignmentId': assignmentId, 'revision': revision, 'shopId': shop, 'employeeId': employee['id'], 'employeeName': employee['name'],
      'shiftDate': date, 'startsAt': start, 'endsAt': end, 'endsNextDay': end.compareTo(start) < 0 ? 1 : 0, 'status': 'PLANNED',
      'note': '${body['note'] ?? ''}', 'recordedAt': '2026-12-12T06:00:00.000Z', 'recordedBy': 'Owner demo'};
  }

  List<Map<String, dynamic>> _latestRosterRows(List<Map<String, dynamic>> rows) {
    final latest = <String, Map<String, dynamic>>{};
    for (final row in rows) {
      final id = '${row['assignmentId']}';
      if (latest[id] == null || (latest[id]!['revision'] as int) < (row['revision'] as int)) latest[id] = row;
    }
    return latest.values.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  void _ensureRosterNoOverlap(_OperationalDemoState state, Map<String, dynamic> candidate, String? exceptId) {
    int minute(String time) { final p = time.split(':'); return int.parse(p[0]) * 60 + int.parse(p[1]); }
    final candidateStart = minute(candidate['startsAt'] as String);
    final candidateEnd = minute(candidate['endsAt'] as String) + ((candidate['endsNextDay'] as int) == 1 ? 1440 : 0);
    final candidateDate = DateTime.parse(candidate['shiftDate'] as String);
    for (final row in _latestRosterRows(state.rosterEvents)) {
      if (row['assignmentId'] == exceptId || row['employeeId'] != candidate['employeeId'] || row['status'] != 'PLANNED') continue;
      final otherDate = DateTime.parse(row['shiftDate'] as String);
      final dayDiff = candidateDate.difference(otherDate).inDays;
      if (dayDiff.abs() > 1) continue;
      final otherStart = minute(row['startsAt'] as String) - dayDiff * 1440;
      final otherEnd = minute(row['endsAt'] as String) + ((row['endsNextDay'] as int) == 1 ? 1440 : 0) - dayDiff * 1440;
      if (candidateStart < otherEnd && otherStart < candidateEnd) throw const ApiException(statusCode: 409, code: 'SHIFT_OVERLAP', message: 'This employee already has a planned shift at an overlapping time.');
    }
  }

  Map<String, dynamic> _addDemoToolEvent(_OperationalDemoState state, String id, String shop, String action, {String? person, String? note, int? revision, String type = 'CUSTODY'}) {
    final event = {'id': 'tool_event_${state.toolEvents.length + 1}', 'toolId': id, 'shopId': shop, 'eventType': type, 'action': action,
      'personName': person, 'custodianName': person, 'note': note ?? '', 'revision': revision ?? 1, 'createdAt': '2026-12-12T06:00:00.000Z'};
    state.toolEvents.insert(0, event);
    return event;
  }

  void _checkDemoRevision(Map<String, dynamic> row, int? expected) {
    if (expected == null || expected != row['revision']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This record changed. Refresh before saving.');
  }
}

String _operationalAt(_OperationalDemoState state) {
  final tick = state.clockTick++;
  return '2026-12-12T06:${(tick ~/ 60).toString().padLeft(2, '0')}:${(tick % 60).toString().padLeft(2, '0')}.000Z';
}

bool _validDemoDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final date = DateTime.tryParse(value);
  return date != null && '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}' == value;
}

String _nextDemoDate(String value) {
  final date = DateTime.parse(value).add(const Duration(days: 1));
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

String _canonicalDemoValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => '$key').toList()..sort();
    return '{${keys.map((key) => '"$key":${_canonicalDemoValue(value[key])}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalDemoValue).join(',')}]';
  return value is String ? '"${value.replaceAll('"', '\\"')}"' : '$value';
}

int _operationalQuantityMilli(Object? value, String label) {
  if (value is! num || !value.isFinite || value.toInt() != value || value <= 0 || value > 1000000000) {
    throw ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Enter a valid $label.');
  }
  return value.toInt();
}
