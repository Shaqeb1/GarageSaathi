part of 'synthetic_repository.dart';

/// Local sample attendance history and owner-reviewed payroll snapshots.
/// Attendance and leave are recorded independently; no attendance or leave
/// value is used to calculate pay in this preview.
final Expando<_StaffRecordsDemoState> _staffRecordsDemoStates =
    Expando<_StaffRecordsDemoState>();

class _StaffRecordsDemoState {
  int nextAttendance = 8;
  int nextHistory = 9;
  int nextTerm = 6;
  int nextTermCorrection = 1;
  int nextEntry = 9;
  int nextCashMovement = 4;
  int nextPayslip = 4;
  int tick = 0;
  final Map<String, Map<String, Object?>> writes = {};
  final List<Map<String, dynamic>> attendance = [];
  final List<Map<String, dynamic>> attendanceHistory = [];
  final List<Map<String, dynamic>> payTerms = [];
  final List<Map<String, dynamic>> payTermCorrections = [];
  final List<Map<String, dynamic>> payrollEntries = [];
  final List<Map<String, dynamic>> cashMovements = [];
  final List<Map<String, dynamic>> payslips = [];
}

extension _StaffRecordsDemoRepository on SyntheticWorkshopRepository {
  _StaffRecordsDemoState get _staffRecordsDemoState =>
      _staffRecordsDemoStates[this] ??= _seedStaffRecordsDemo();

  /// The repository reset flow should invoke this alongside the other demo
  /// part reset helpers so attendance and issued snapshots return to baseline.
  void _resetStaffRecordsDemo() {
    _staffRecordsDemoStates[this] = null;
  }

  _StaffRecordsDemoState _seedStaffRecordsDemo() {
    final state = _StaffRecordsDemoState();
    _seedStaffAttendance(state, 'employee_demo_1', 'shop_1', [
      ('2026-12-12', 'PRESENT', 'Workshop floor, regular shift.'),
      ('2026-12-11', 'PRESENT', 'Attended scheduled shift.'),
      ('2026-12-10', 'PRESENT', 'Corrected from absent after supervisor review.'),
      ('2026-12-09', 'HALF_DAY', 'Left early for a personal appointment.'),
      ('2026-12-08', 'WEEKLY_OFF', ''),
    ], correctedDay: '2026-12-10');
    _seedStaffAttendance(state, 'employee_demo_2', 'shop_1', [
      ('2026-12-12', 'HALF_DAY', 'Morning parts pickup completed.'),
      ('2026-12-11', 'PRESENT', ''),
      ('2026-12-10', 'ABSENT', 'Absence recorded by the manager.'),
    ]);
    _seedStaffAttendance(state, 'employee_demo_3', 'shop_1', [
      ('2026-12-12', 'PRESENT', 'Front desk shift.'),
      ('2026-12-11', 'WEEKLY_OFF', ''),
      ('2026-12-10', 'PRESENT', ''),
    ]);
    _seedStaffAttendance(state, 'employee_demo_4', 'shop_2', [
      ('2026-12-12', 'PRESENT', 'East Bay workshop shift.'),
      ('2026-12-11', 'LEAVE', 'Approved leave recorded as attendance status for this date.'),
    ]);

    state.payTerms.addAll([
      {'id': 'pay_term_demo_1', 'employeeId': 'employee_demo_1', 'effectiveMonth': '2026-10',
        'monthlyPaise': 3200000, 'createdAt': '2026-10-01T04:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_term_demo_2', 'employeeId': 'employee_demo_1', 'effectiveMonth': '2026-11',
        'monthlyPaise': 3400000, 'createdAt': '2026-11-01T04:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_term_demo_3', 'employeeId': 'employee_demo_2', 'effectiveMonth': '2026-10',
        'monthlyPaise': 3000000, 'createdAt': '2026-10-01T04:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_term_demo_4', 'employeeId': 'employee_demo_3', 'effectiveMonth': '2026-12',
        'monthlyPaise': 3600000, 'createdAt': '2026-12-01T04:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_term_demo_5', 'employeeId': 'employee_demo_4', 'effectiveMonth': '2026-11',
        'monthlyPaise': 3450000, 'createdAt': '2026-11-01T04:00:00.000Z', 'createdByName': 'Owner demo'},
    ]);
    state.payrollEntries.addAll([
      {'id': 'pay_entry_demo_1', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-05', 'kind': 'ADVANCE', 'amountPaise': 200000,
        'note': 'Fictional cash advance entry.', 'recordedAt': '2026-12-05T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'CASH', 'reversalOf': null},
      {'id': 'pay_entry_demo_2', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-08', 'kind': 'SALARY_PAYMENT', 'amountPaise': 1000000,
        'note': 'Part salary payment recorded manually.', 'recordedAt': '2026-12-08T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'BANK', 'reversalOf': null},
      {'id': 'pay_entry_demo_3', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-09', 'kind': 'ADJUSTMENT_ADD', 'amountPaise': 100000,
        'note': 'Owner-entered one-time addition; no automatic wage rule applied.', 'recordedAt': '2026-12-09T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': null, 'reversalOf': null},
      {'id': 'pay_entry_demo_4', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-10', 'kind': 'ADJUSTMENT_DEDUCT', 'amountPaise': 50000,
        'note': 'Owner-entered manual deduction; not connected to leave.', 'recordedAt': '2026-12-10T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': null, 'reversalOf': null},
      {'id': 'pay_entry_demo_5', 'employeeId': 'employee_demo_2', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-06', 'kind': 'ADVANCE', 'amountPaise': 150000,
        'note': 'Fictional advance example.', 'recordedAt': '2026-12-06T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'UPI', 'reversalOf': null},
      {'id': 'pay_entry_demo_6', 'employeeId': 'employee_demo_4', 'shopId': 'shop_2', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-07', 'kind': 'SALARY_PAYMENT', 'amountPaise': 900000,
        'note': 'Fictional branch payroll entry.', 'recordedAt': '2026-12-07T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'BANK', 'reversalOf': null},
      {'id': 'pay_entry_demo_7', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-11', 'kind': 'SALARY_PAYMENT', 'amountPaise': 50000,
        'note': 'Small cash payment reversed after a duplicate-entry review.', 'recordedAt': '2026-12-11T08:00:00.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'CASH', 'reversalOf': null},
      {'id': 'pay_entry_demo_8', 'employeeId': 'employee_demo_1', 'shopId': 'shop_1', 'salaryMonth': '2026-12',
        'businessDate': '2026-12-12', 'kind': 'SALARY_PAYMENT', 'amountPaise': 50000,
        'note': 'Duplicate entry reversed; cash was returned to the shop.', 'recordedAt': '2026-12-12T06:00:01.000Z',
        'recordedBy': 'Owner demo', 'paymentMode': 'CASH', 'reversalOf': 'pay_entry_demo_7'},
    ]);
    state.cashMovements.addAll([
      {'id': 'pay_cash_demo_1', 'payrollEntryId': 'pay_entry_demo_1', 'shopId': 'shop_1',
        'businessDate': '2026-12-05', 'amountPaise': -200000, 'createdAt': '2026-12-05T08:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_cash_demo_2', 'payrollEntryId': 'pay_entry_demo_7', 'shopId': 'shop_1',
        'businessDate': '2026-12-11', 'amountPaise': -50000, 'createdAt': '2026-12-11T08:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'pay_cash_demo_3', 'payrollEntryId': 'pay_entry_demo_8', 'shopId': 'shop_1',
        'businessDate': '2026-12-12', 'amountPaise': 50000, 'createdAt': '2026-12-12T06:00:01.000Z', 'createdByName': 'Owner demo'},
    ]);
    state.payslips.addAll([
      {'id': 'payslip_demo_1', 'employeeId': 'employee_demo_1', 'salaryMonth': '2026-11', 'revision': 1,
        'employeeName': 'Imran Shaikh', 'roleTitle': 'Technician', 'shopId': 'shop_1',
        'basePaise': 3400000, 'advancesPaise': 0, 'salaryPaymentsPaise': 0,
        'additionsPaise': 0, 'deductionsPaise': 0, 'remainingPaise': 3400000,
        'issuedAt': '2026-11-30T12:00:00.000Z'},
      {'id': 'payslip_demo_2', 'employeeId': 'employee_demo_1', 'salaryMonth': '2026-12', 'revision': 1,
        'employeeName': 'Imran Shaikh', 'roleTitle': 'Technician', 'shopId': 'shop_1',
        'basePaise': 3400000, 'advancesPaise': 200000, 'salaryPaymentsPaise': 1000000,
        'additionsPaise': 100000, 'deductionsPaise': 50000, 'remainingPaise': 2250000,
        'issuedAt': '2026-12-11T12:00:00.000Z'},
    ]);
    return state;
  }

  void _seedStaffAttendance(
    _StaffRecordsDemoState state,
    String employeeId,
    String shopId,
    List<(String, String, String)> rows, {
    String? correctedDay,
  }) {
    for (final (date, status, note) in rows) {
      if (date == correctedDay) {
        state.attendanceHistory.add({
          'id': 'attendance_history_demo_${state.nextHistory++}', 'employeeId': employeeId,
          'shopId': shopId, 'businessDate': date, 'status': 'ABSENT', 'note': 'Marked absent before shift review.',
          'recordedAt': '${date}T17:00:00.000Z', 'recordedBy': 'Service advisor',
        });
      }
      final recordedAt = '${date}T18:00:00.000Z';
      final entry = {'id': 'attendance_demo_${state.nextAttendance++}', 'employeeId': employeeId,
        'shopId': shopId, 'businessDate': date, 'status': status, 'note': note,
        'recordedAt': recordedAt, 'recordedBy': 'Owner demo'};
      state.attendance.add(entry);
      state.attendanceHistory.add(Map<String, dynamic>.from(entry));
    }
  }

  Future<Map<String, dynamic>?> _readStaffRecordsDemo(
    String path, Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length < 3 || parts.first != 'employees') return null;
    if (!const {'attendance', 'payroll', 'payslips'}.contains(parts[2])) return null;
    final employee = _staffRecordsFindEmployee(parts[1]);
    if (employee == null) _staffRecordsThrow(404, 'NOT_FOUND', 'Employee not found.');
    final state = _staffRecordsDemoState;
    final resource = parts[2];
    if (resource == 'attendance') {
      final scope = _operationalScope('${employee['shopId']}')!['shopId'] as String;
      if (!_inOperationalScope('${employee['shopId']}', scope)) _staffRecordsThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for this employee.');
      final month = _staffRecordsMonth(query?['month'] ?? '2026-12');
      if (parts.length == 3) {
        return {'month': month, 'attendance': state.attendance.where((row) => row['employeeId'] == parts[1] &&
          '${row['businessDate']}'.startsWith('$month-') && _inOperationalScope('${row['shopId']}', scope))
          .map((row) => {'businessDate': row['businessDate'], 'status': row['status'], 'note': row['note']}).toList()
          ..sort((a, b) => '${b['businessDate']}'.compareTo('${a['businessDate']}'))};
      }
      if (parts.length == 4 && parts[3] == 'history') {
        return {'month': month,
          'history': state.attendanceHistory.where((row) => row['employeeId'] == parts[1] &&
            '${row['businessDate']}'.startsWith('$month-') && _inOperationalScope('${row['shopId']}', scope))
            .map((row) => {'businessDate': row['businessDate'], 'status': row['status'], 'note': row['note'],
              'recordedAt': row['recordedAt'], 'recordedBy': row['recordedBy'], 'shopId': row['shopId']}).toList()
            ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}')),
          'limit': 500};
      }
      return null;
    }
    if (!_isOwner) _staffRecordsThrow(403, 'BRANCH_FORBIDDEN', 'Only the owner can review payroll records.');
    if (resource == 'payroll' && parts.length == 3) {
      final month = _staffRecordsMonth(query?['month'] ?? '2026-12');
      return _staffRecordsPayroll(state, employee, month);
    }
    if (resource == 'payslips' && parts.length == 3) {
      final month = _staffRecordsMonth(query?['month'] ?? '2026-12');
      return {'payslips': state.payslips.where((row) => row['employeeId'] == parts[1] && row['salaryMonth'] == month)
        .toList()..sort((a, b) => (b['revision'] as int).compareTo(a['revision'] as int))};
    }
    return null;
  }

  Future<Map<String, dynamic>?> _writeStaffRecordsDemo(
    String path, Map<String, Object?> body, String key,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.length < 3 || parts.first != 'employees') return null;
    final isAttendance = parts.length == 3 && parts[2] == 'attendance';
    final isPayslip = parts.length == 3 && parts[2] == 'payslips';
    final isTerms = parts.length == 3 && parts[2] == 'pay-terms';
    final isTermsCorrection = parts.length == 4 && parts[2] == 'pay-terms' && parts[3] == 'correct';
    final isPayment = parts.length == 3 && parts[2] == 'payments';
    final isPaymentReversal = parts.length == 5 && parts[2] == 'payments' && parts[4] == 'reverse';
    if (!isAttendance && !isPayslip && !isTerms && !isTermsCorrection && !isPayment && !isPaymentReversal) return null;
    if (key.trim().isEmpty || key.length > 128) _staffRecordsThrow(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    final employee = _staffRecordsFindEmployee(parts[1]);
    if (employee == null) _staffRecordsThrow(404, 'NOT_FOUND', 'Employee not found.');
    if (!isAttendance && !_isOwner) _staffRecordsThrow(403, 'BRANCH_FORBIDDEN', 'Only the owner can manage payroll records.');
    final shopId = '${employee['shopId']}';
    if (isAttendance) _staffRecordsWriteScope(shopId);
    final state = _staffRecordsDemoState;
    final cacheKey = '${_isOwner ? 'owner' : 'manager'}|$path|$key';
    final request = _canonicalDemoValue(body);
    final replay = state.writes[cacheKey];
    if (replay != null) {
      if (replay['request'] != request) _staffRecordsThrow(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
      return Map<String, dynamic>.from(replay['response'] as Map<String, dynamic>);
    }
    Map<String, dynamic> response;
    if (isAttendance) {
      final businessDate = '${body['businessDate'] ?? ''}'.trim();
      final status = '${body['status'] ?? ''}'.trim();
      final note = '${body['note'] ?? ''}'.trim();
      if (!_staffRecordsValidDate(businessDate) || !const {'PRESENT', 'ABSENT', 'HALF_DAY', 'LEAVE', 'WEEKLY_OFF'}.contains(status) || note.length > 200) {
        _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Check the attendance date, status and note.');
      }
      if (state.attendance.any((row) => row['employeeId'] == parts[1] && row['businessDate'] == businessDate && row['shopId'] != shopId)) {
        _staffRecordsThrow(409, 'CONFLICT', 'Attendance for this day is already recorded under a different branch.');
      }
      final hasEarlierRecord = state.attendanceHistory.any((row) => row['employeeId'] == parts[1] && row['businessDate'] == businessDate);
      if (hasEarlierRecord && note.isEmpty) _staffRecordsThrow(400, 'CORRECTION_REASON_REQUIRED', 'Add a note explaining why this attendance record is being corrected.');
      final recordedAt = _staffRecordsNow(state);
      final current = state.attendance.where((row) => row['employeeId'] == parts[1] && row['businessDate'] == businessDate).firstOrNull;
      final row = {'id': current?['id'] ?? 'attendance_demo_${state.nextAttendance++}',
        'employeeId': parts[1], 'shopId': shopId, 'businessDate': businessDate,
        'status': status, 'note': note, 'recordedAt': recordedAt,
        'recordedBy': _staffRecordsActorName};
      if (current == null) {
        state.attendance.add(row);
      } else {
        current.addAll(row);
      }
      state.attendanceHistory.add({'id': 'attendance_history_demo_${state.nextHistory++}', ...row});
      response = {'employeeId': parts[1], 'businessDate': businessDate};
    } else if (isPayslip) {
      final month = _staffRecordsMonth('${body['salaryMonth'] ?? ''}');
      if (!_staffRecordsHasPayTerms(state, parts[1], month)) _staffRecordsThrow(409, 'CONFLICT', 'Set monthly salary before issuing a payslip.');
      final snapshot = _staffRecordsPayroll(state, employee, month);
      final previous = state.payslips.where((row) => row['employeeId'] == parts[1] && row['salaryMonth'] == month)
        .fold<int>(0, (maximum, row) => (row['revision'] as int) > maximum ? row['revision'] as int : maximum);
      final slip = {
        'id': 'payslip_demo_${state.nextPayslip++}', 'employeeId': parts[1], 'salaryMonth': month,
        'revision': previous + 1, 'employeeName': employee['name'], 'roleTitle': employee['roleTitle'],
        'shopId': employee['shopId'], 'basePaise': snapshot['monthlyPaise'],
        'advancesPaise': snapshot['advances'], 'salaryPaymentsPaise': snapshot['salaryPayments'],
        'additionsPaise': snapshot['adjustmentsAdd'], 'deductionsPaise': snapshot['adjustmentsDeduct'],
        'remainingPaise': snapshot['remainingPaise'], 'issuedAt': _staffRecordsNow(state),
      };
      state.payslips.add(slip);
      response = {'id': slip['id']};
    } else if (isTerms) {
      final effectiveMonth = _staffRecordsMonth(_staffRecordsText(body['effectiveMonth'], field: 'effective month'));
      final monthlyPaise = _staffRecordsPaise(body['monthlyPaise'], allowZero: true);
      if (state.payTerms.any((row) => row['employeeId'] == parts[1] && row['effectiveMonth'] == effectiveMonth)) {
        _staffRecordsThrow(409, 'CONFLICT', 'Salary terms already exist for this month. Correct the existing terms instead.');
      }
      final createdAt = _staffRecordsNow(state);
      state.payTerms.add({
        'id': 'pay_term_demo_${state.nextTerm++}', 'employeeId': parts[1],
        'effectiveMonth': effectiveMonth, 'monthlyPaise': monthlyPaise,
        'createdAt': createdAt, 'createdByName': _staffRecordsActorName,
      });
      response = {'employeeId': parts[1]};
    } else if (isTermsCorrection) {
      final effectiveMonth = _staffRecordsMonth(_staffRecordsText(body['effectiveMonth'], field: 'effective month'));
      final previousPaise = _staffRecordsPaise(body['previousPaise'], allowZero: true);
      final correctedPaise = _staffRecordsPaise(body['correctedPaise'], allowZero: true);
      final reason = _staffRecordsText(body['reason'], field: 'correction reason');
      if (reason.isEmpty || reason.length > 200) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Enter a correction reason of 200 characters or fewer.');
      final term = state.payTerms.where((row) => row['employeeId'] == parts[1] && row['effectiveMonth'] == effectiveMonth).firstOrNull;
      if (term == null) _staffRecordsThrow(404, 'NOT_FOUND', 'Salary terms for that month were not found.');
      final corrections = state.payTermCorrections.where((row) => row['payTermId'] == term['id']).toList();
      final currentPaise = corrections.isEmpty
          ? _staffRecordsInt(term['monthlyPaise'])
          : _staffRecordsInt(corrections.last['correctedPaise']);
      if (previousPaise != currentPaise) _staffRecordsThrow(409, 'CONFLICT', 'Salary terms changed. Refresh before correcting them.');
      final createdAt = _staffRecordsNow(state);
      state.payTermCorrections.add({
        'id': 'pay_term_correction_demo_${state.nextTermCorrection++}', 'payTermId': term['id'],
        'previousPaise': previousPaise, 'correctedPaise': correctedPaise, 'reason': reason,
        'createdAt': createdAt, 'createdByName': _staffRecordsActorName,
      });
      response = {'employeeId': parts[1], 'effectiveMonth': effectiveMonth};
    } else if (isPayment) {
      final salaryMonth = _staffRecordsMonth(_staffRecordsText(body['salaryMonth'], field: 'salary month'));
      final kind = _staffRecordsText(body['kind'], field: 'payroll entry type');
      if (!const {'ADVANCE', 'SALARY_PAYMENT', 'ADJUSTMENT_ADD', 'ADJUSTMENT_DEDUCT'}.contains(kind)) {
        _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid payroll entry type.');
      }
      final amountPaise = _staffRecordsPaise(body['amountPaise']);
      final note = _staffRecordsText(body['note'], field: 'note', defaultValue: '');
      if (note.length > 200) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'The payroll note must be 200 characters or fewer.');
      final rawMode = body['paymentMode'];
      if (rawMode != null && rawMode is! String) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid payment method.');
      final paymentMode = rawMode == null ? null : (rawMode as String).trim();
      if (paymentMode != null && !const {'CASH', 'UPI', 'BANK'}.contains(paymentMode)) {
        _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid payment method.');
      }
      final isPayout = kind == 'ADVANCE' || kind == 'SALARY_PAYMENT';
      if (isPayout && paymentMode == null) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose the payment method.');
      final rawPayingShop = body['payingShopId'];
      if (rawPayingShop != null && rawPayingShop is! String) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid paying branch.');
      final payingShopId = rawPayingShop == null ? shopId : (rawPayingShop as String).trim();
      if (payingShopId.isEmpty) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a paying branch.');
      _staffRecordsRequireBranch(payingShopId);
      final recordedAt = _staffRecordsNow(state);
      final businessDate = recordedAt.substring(0, 10);
      if (isPayout && paymentMode == 'CASH') _staffRecordsEnsureCashDayOpen(payingShopId, businessDate);
      final id = 'pay_entry_demo_${state.nextEntry++}';
      state.payrollEntries.add({
        'id': id, 'employeeId': parts[1], 'shopId': payingShopId,
        'salaryMonth': salaryMonth, 'businessDate': businessDate, 'kind': kind,
        'amountPaise': amountPaise, 'note': note, 'recordedAt': recordedAt,
        'recordedBy': _staffRecordsActorName, 'paymentMode': isPayout ? paymentMode : null,
        'reversalOf': null,
      });
      if (isPayout && paymentMode == 'CASH') {
        _applyStaffCash(payingShopId, businessDate, -amountPaise);
        state.cashMovements.add({
          'id': 'pay_cash_demo_${state.nextCashMovement++}', 'payrollEntryId': id,
          'shopId': payingShopId, 'businessDate': businessDate, 'amountPaise': -amountPaise,
          'createdAt': recordedAt, 'createdByName': _staffRecordsActorName,
        });
      }
      response = {'id': id};
    } else {
      final entryId = parts[3];
      final original = state.payrollEntries.where((row) => row['id'] == entryId && row['employeeId'] == parts[1]).firstOrNull;
      if (original == null) _staffRecordsThrow(404, 'NOT_FOUND', 'Payroll entry not found.');
      if (original['reversalOf'] != null) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Select the original payroll entry.');
      if (state.payrollEntries.any((row) => row['reversalOf'] == entryId)) _staffRecordsThrow(409, 'CONFLICT', 'This payroll entry has already been corrected.');
      final reason = _staffRecordsText(body['reason'], field: 'correction reason');
      if (reason.isEmpty || reason.length > 200) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Enter a correction reason of 200 characters or fewer.');
      final rawCashReturned = body['cashReturned'];
      if ((body.containsKey('cashReturned') && rawCashReturned is! bool)) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose whether the cash was returned.');
      final cashReturned = rawCashReturned == true;
      final rawReturnShop = body['returnShopId'];
      if (rawReturnShop != null && rawReturnShop is! String) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid cash-return branch.');
      final returnShopId = rawReturnShop == null ? null : (rawReturnShop as String).trim();
      if (returnShopId != null && returnShopId.isEmpty) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid cash-return branch.');
      if (cashReturned && (original['paymentMode'] != 'CASH' || returnShopId == null || returnShopId.isEmpty)) {
        _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Select a cash payment and the branch where it was returned.');
      }
      if (cashReturned) _staffRecordsRequireBranch(returnShopId!);
      final recordedAt = _staffRecordsNow(state);
      final businessDate = recordedAt.substring(0, 10);
      if (cashReturned) _staffRecordsEnsureCashDayOpen(returnShopId!, businessDate);
      final reversalId = 'pay_entry_demo_${state.nextEntry++}';
      final reversalShopId = cashReturned ? returnShopId! : '${original['shopId']}';
      final amountPaise = _staffRecordsInt(original['amountPaise']) ?? 0;
      state.payrollEntries.add({
        'id': reversalId, 'employeeId': parts[1], 'shopId': reversalShopId,
        'salaryMonth': original['salaryMonth'], 'businessDate': businessDate,
        'kind': original['kind'], 'amountPaise': amountPaise, 'note': reason,
        'recordedAt': recordedAt, 'recordedBy': _staffRecordsActorName,
        'paymentMode': original['paymentMode'], 'reversalOf': entryId,
      });
      if (cashReturned) {
        _applyStaffCash(reversalShopId, businessDate, amountPaise);
        state.cashMovements.add({
          'id': 'pay_cash_demo_${state.nextCashMovement++}', 'payrollEntryId': reversalId,
          'shopId': returnShopId, 'businessDate': businessDate, 'amountPaise': amountPaise,
          'createdAt': recordedAt, 'createdByName': _staffRecordsActorName,
        });
      }
      response = {'id': reversalId, 'originalId': entryId};
    }
    state.writes[cacheKey] = {'request': request, 'response': Map<String, dynamic>.from(response)};
    return response;
  }

  Map<String, dynamic> _staffRecordsPayroll(
    _StaffRecordsDemoState state, Map<String, dynamic> employee, String month,
  ) {
    final terms = state.payTerms.where((row) => row['employeeId'] == employee['id'] &&
      '${row['effectiveMonth']}'.compareTo(month) <= 0).toList()
      ..sort((a, b) => '${b['effectiveMonth']}'.compareTo('${a['effectiveMonth']}'));
    final term = terms.firstOrNull;
    int? base = term == null ? null : _staffRecordsInt(term['monthlyPaise']);
    if (term != null) {
      final corrections = state.payTermCorrections.where((row) => row['payTermId'] == term['id']).toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
      if (corrections.isNotEmpty) base = _staffRecordsInt(corrections.first['correctedPaise']);
    }
    final rows = state.payrollEntries.where((row) => row['employeeId'] == employee['id'] && row['salaryMonth'] == month).toList()
      ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}'));
    var advances = 0, salaryPayments = 0, additions = 0, deductions = 0;
    final entries = rows.map((row) {
      final amount = (_staffRecordsInt(row['amountPaise']) ?? 0) * (row['reversalOf'] == null ? 1 : -1);
      final kind = '${row['kind']}';
      if (kind == 'ADVANCE') advances += amount;
      if (kind == 'SALARY_PAYMENT') salaryPayments += amount;
      if (kind == 'ADJUSTMENT_ADD') additions += amount;
      if (kind == 'ADJUSTMENT_DEDUCT') deductions += amount;
      return {...Map<String, dynamic>.from(row),
        'isReversed': state.payrollEntries.any((candidate) => candidate['reversalOf'] == row['id']) ? 1 : 0};
    }).toList();
    return {
      'month': month, 'monthlyPaise': base, 'effectiveMonth': term?['effectiveMonth'],
      'advances': advances, 'salaryPayments': salaryPayments,
      'adjustmentsAdd': additions, 'adjustmentsDeduct': deductions,
      'remainingPaise': base == null ? null : base + additions - deductions - advances - salaryPayments,
      'entries': entries,
    };
  }

  bool _staffRecordsHasPayTerms(_StaffRecordsDemoState state, String employeeId, String month) =>
      state.payTerms.any((row) => row['employeeId'] == employeeId && '${row['effectiveMonth']}'.compareTo(month) <= 0);

  String _staffRecordsText(Object? value, {required String field, String? defaultValue}) {
    if (value == null && defaultValue != null) return defaultValue;
    if (value is! String) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Enter a valid $field.');
    return value.trim();
  }

  int _staffRecordsPaise(Object? value, {bool allowZero = false}) {
    if (value is! num || !value.isFinite || value.toInt() != value ||
        value < (allowZero ? 0 : 1) || value > 100000000) {
      _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Enter a valid amount.');
    }
    return value.toInt();
  }

  void _staffRecordsRequireBranch(String shopId) {
    if (!_branches.any((branch) => branch.id == shopId)) _staffRecordsThrow(404, 'NOT_FOUND', 'Branch not found.');
    _operationalScope(shopId);
  }

  // Demo registers include the seeded transactions. Apply each new movement
  // once, after the request replay and closed-day checks, as in drawerProjection.
  void _applyStaffCash(String shopId, String businessDate, int movement) {
    final register = _registers[shopId];
    if (register == null || register.businessDate != businessDate) return;
    _registers[shopId] = register.copyWith(cashExpensesPaise: register.cashExpensesPaise - movement);
  }

  void _staffRecordsEnsureCashDayOpen(String shopId, String businessDate) {
    final register = _registers[shopId];
    if (register?.businessDate == businessDate && register?.closedAt != null) {
      _staffRecordsThrow(409, 'CONFLICT', 'The cash register is closed for this business date. Reopen it before recording cash.');
    }
  }

  Map<String, dynamic>? _staffRecordsFindEmployee(String employeeId) =>
      _operationalState.employees.where((row) => row['id'] == employeeId).firstOrNull;

  String _staffRecordsWriteScope(String shopId) {
    final scope = _operationalScope(shopId)!['shopId'] as String;
    if (scope == 'all' || scope != shopId) _staffRecordsThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for this branch.');
    return scope;
  }

  String get _staffRecordsActorName => _isOwner ? 'Owner demo' : 'Service advisor';

  String _staffRecordsMonth(String month) {
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) _staffRecordsThrow(400, 'VALIDATION_ERROR', 'Choose a valid month.');
    return month;
  }

  bool _staffRecordsValidDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse('${value}T00:00:00.000Z');
    return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
  }

  int? _staffRecordsInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value');

  String _staffRecordsNow(_StaffRecordsDemoState state) => DateTime.utc(2026, 12, 12, 6)
      .add(Duration(seconds: ++state.tick)).toIso8601String();

  Never _staffRecordsThrow(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);
}
