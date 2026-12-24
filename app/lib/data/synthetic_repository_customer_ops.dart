part of 'synthetic_repository.dart';

/// Local customer-care and appointment records. These live beside jobs so
/// branch changes, estimate history, and appointment links share one scenario.
final Expando<_CustomerOpsDemoState> _customerOpsStates =
    Expando<_CustomerOpsDemoState>();

class _CustomerOpsDemoState {
  int nextFollowup = 4;
  int nextReminder = 4;
  int nextAppointment = 3;
  int nextAppointmentLink = 2;
  int clockTick = 0;
  final Map<String, Map<String, Object?>> writes = {};
  final List<Map<String, dynamic>> followups = [];
  final List<Map<String, dynamic>> followupEvents = [];
  final List<Map<String, dynamic>> reminders = [];
  final List<Map<String, dynamic>> reminderEvents = [];
  final List<Map<String, dynamic>> appointments = [];
  final List<Map<String, dynamic>> appointmentLinks = [];
  final List<Map<String, dynamic>> deferredLinks = [];
}

extension _CustomerOpsDemoRepository on SyntheticWorkshopRepository {
  _CustomerOpsDemoState get _customerOpsState =>
      _customerOpsStates[this] ??= _seedCustomerOpsDemo();

  _CustomerOpsDemoState _seedCustomerOpsDemo() {
    final state = _CustomerOpsDemoState();

    // A recorded decision belongs to these actual synthetic estimate revisions
    // shown in job detail. Revision 2 later accepts the similar line; it does
    // not erase the revision 1 deferral.
    final sourceIndex = _jobs.indexWhere((job) => job.id == 'job_demo_185');
    if (sourceIndex >= 0 && _jobs[sourceIndex].estimates.isEmpty) {
      final lineV1 = <String, Object>{
        'type': 'LABOUR',
        'description': 'Replace front stabilizer link',
        'quantity': 1,
        'unitPaise': 320000,
        'discountPaise': 0,
      };
      final lineV2 = <String, Object>{
        ...lineV1,
        'unitPaise': 340000,
      };
      _jobs[sourceIndex] = _jobs[sourceIndex].copyWith(estimates: [
        {
          'id': 'demo-estimate-job_demo_185-2',
          'revision': 2,
          'lines': [lineV2],
          'totalPaise': 340000,
          'decisions': ['ACCEPTED'],
          'approvedTotalPaise': 340000,
          'customerName': _jobs[sourceIndex].customerName,
          'decisionRecordedAt': '2026-12-11T08:00:00.000Z',
        },
        {
          'id': 'demo-estimate-job_demo_185-1',
          'revision': 1,
          'lines': [lineV1],
          'totalPaise': 320000,
          'decisions': ['DEFERRED'],
          'approvedTotalPaise': 0,
          'customerName': _jobs[sourceIndex].customerName,
          'decisionRecordedAt': '2026-12-08T08:00:00.000Z',
        },
      ]);
    }

    // A later visit for the same registration gives both deferred-work and
    // appointment linking a real, branch-scoped candidate to inspect.
    if (!_jobs.any((job) => job.id == 'job_demo_194')) {
      _jobs.add(const JobItem(
        id: 'job_demo_194',
        jobNumber: 194,
        shopId: 'shop_1',
        stage: 'CHECKED_IN',
        complaintSummary: 'Follow-up visit: suspension noise',
        promisedAt: '4:00 PM',
        isOverdue: false,
        estimatedTotalPaise: 0,
        businessDate: '2026-12-12',
        registrationDisplay: 'MH02 EF 7124',
        makeModel: 'Hyundai Creta',
        customerName: 'Asha Patil (Demo)',
        segment: 'COMPACT_SUV',
        odometerKm: 31940,
        assignedStaffName: 'Imran Shaikh',
      ));
    }

    state.followups.addAll([
      {
        'id': 'followup_demo_1', 'shopId': 'shop_1', 'customerName': 'Ravi Mehta (Demo)',
        'customerId': _relationsCustomerId('Ravi Mehta (Demo)', 'shop_1'), 'vehicleId': 'demo-vehicle-job_demo_184',
        'phoneLast4': '4281', 'registration': 'MH02 DK 4281', 'dueDate': '2026-12-11',
        'note': 'Ask whether the brake vibration has settled after the disc work.',
        'status': 'OPEN', 'outcome': null, 'outcomeNote': null,
        'createdAt': '2026-12-08T07:20:00.000Z', 'completedAt': null,
      },
      {
        'id': 'followup_demo_2', 'shopId': 'shop_1', 'customerName': 'Asha Patil (Demo)',
        'customerId': _relationsCustomerId('Asha Patil (Demo)', 'shop_1'), 'vehicleId': 'demo-vehicle-job_demo_185',
        'phoneLast4': '7124', 'registration': 'MH02 EF 7124', 'dueDate': '2026-12-14',
        'note': 'Confirm the next periodic service window.',
        'status': 'OPEN', 'outcome': null, 'outcomeNote': null,
        'createdAt': '2026-12-10T05:30:00.000Z', 'completedAt': null,
      },
      {
        'id': 'followup_demo_3', 'shopId': 'shop_2', 'customerName': 'Kunal Das (Demo)',
        'phoneLast4': '1542', 'registration': 'MH04 JM 1542', 'dueDate': '2026-12-09',
        'note': 'Check in after the clutch inspection.',
        'status': 'DONE', 'outcome': 'CONTACTED', 'outcomeNote': 'Customer will call when ready.',
        'createdAt': '2026-12-05T05:30:00.000Z', 'completedAt': '2026-12-09T09:15:00.000Z',
      },
    ]);
    state.followupEvents.addAll([
      {'id': 'followup_event_demo_1', 'followupId': 'followup_demo_3', 'action': 'COMPLETE', 'at': '2026-12-09T09:15:00.000Z', 'outcome': 'CONTACTED'},
    ]);

    final vehicles = _directoryVehicles(_visibleDemoJobs(_jobs).toList());
    final previous = vehicles.where((v) => v['id'] == 'demo-vehicle-udhar_1').firstOrNull;
    if (previous != null) {
      state.reminders.add(_seedReminder('service_demo_previous', 'shop_1', previous,
          'SERVICE', '2026-12-12', 'Service follow-up', 'OPEN', 0, null, null));
    }
    final swift = vehicles.where((row) => row['registrationDisplay'] == 'MH02 DK 4281').firstOrNull;
    final creta = vehicles.where((row) => row['registrationDisplay'] == 'MH02 EF 7124').firstOrNull;
    if (swift != null) {
      state.reminders.addAll([
        _seedReminder('reminder_demo_1', 'shop_1', swift, 'SERVICE', '2026-12-10', 'Customer asked us to call before booking.', 'OPEN', 0, null, null),
        _seedReminder('reminder_demo_2', 'shop_1', swift, 'INSURANCE', '2027-01-15', 'Renewal date recorded from the customer.', 'OPEN', 0, null, null),
        _seedReminder('reminder_demo_3', 'shop_1', swift, 'PUC', '2026-11-30', 'PUC checked at last visit.', 'DONE', 1, 'Renewed on 2026-11-29.', '2026-11-29T07:15:00.000Z'),
      ]);
    }
    if (creta != null) {
      state.reminders.add(_seedReminder('reminder_demo_4', 'shop_1', creta, 'WARRANTY', '2027-03-01', 'Warranty end date supplied by customer.', 'OPEN', 0, null, null));
      state.nextReminder = 5;
    }

    state.appointments.addAll([
      {
        'id': 'appointment_demo_1', 'appointmentNumber': 1, 'shopId': 'shop_1',
        'customerName': 'Asha Patil (Demo)', 'phone': '9000007124', 'registration': 'MH02 EF 7124',
        'scheduledAt': '2026-12-13T04:30:00.000Z', 'concern': 'Check suspension noise after estimate visit.',
        'status': 'BOOKED', 'createdAt': '2026-12-11T05:10:00.000Z',
      },
      {
        'id': 'appointment_demo_2', 'appointmentNumber': 2, 'shopId': 'shop_1',
        'customerName': 'Asha Patil (Demo)', 'phone': '9000007124', 'registration': 'MH02 EF 7124',
        'scheduledAt': '2026-12-10T06:00:00.000Z', 'concern': 'Earlier intake record retained for link history.',
        'status': 'CANCELLED', 'createdAt': '2026-12-08T05:10:00.000Z',
      },
      {
        'id': 'appointment_demo_3', 'appointmentNumber': 1, 'shopId': 'shop_2',
        'customerName': 'Kunal Das (Demo)', 'phone': '90000001542', 'registration': 'MH04 JM 1542',
        'scheduledAt': '2026-12-14T05:00:00.000Z', 'concern': 'Clutch inspection and quote.',
        'status': 'BOOKED', 'createdAt': '2026-12-11T08:00:00.000Z',
      },
    ]);
    state.nextAppointment = 4;
    state.appointmentLinks.add({
      'id': 'appointment_link_demo_1', 'appointmentId': 'appointment_demo_2',
      'jobId': 'job_demo_185', 'shopId': 'shop_1', 'createdAt': '2026-12-08T05:20:00.000Z',
      'isActive': true, 'unlinkedAt': null,
    });

    return state;
  }

  Map<String, dynamic> _seedReminder(String id, String shopId,
      Map<String, dynamic> vehicle, String kind, String dueDate, String note,
      String status, int revision, String? completionNote, String? completedAt) => {
    'id': id, 'shopId': shopId, 'vehicleId': vehicle['id'],
    'registration': vehicle['registrationDisplay'], 'makeModel': vehicle['makeModel'],
    'customerName': vehicle['customerName'], 'kind': kind, 'dueDate': dueDate,
    'note': note, 'status': status, 'completionNote': completionNote,
    'revision': revision, 'createdAt': '2026-12-09T06:00:00.000Z',
    'completedAt': completedAt,
  };

  String _customerOpsNow(_CustomerOpsDemoState state) {
    final at = DateTime.utc(2026, 12, 12, 8).add(Duration(seconds: state.clockTick++));
    return at.toIso8601String();
  }

  String _customerOpsRequestKey(String path, String key) =>
      '${_isOwner ? 'owner' : 'manager'}:$path:$key';

  Future<Map<String, dynamic>?> _readCustomerOpsDemo(
      String path, Map<String, String>? query) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {
      'followups', 'vehicle-reminders', 'deferred-work', 'service-followups',
      'customer-duplicates', 'appointments',
    }.contains(parts.first)) {
      return null;
    }
    final state = _customerOpsState;

    if (parts.first == 'customer-duplicates') {
      if (!_isOwner) {
        throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'Only the owner can review customer duplicate suggestions.');
      }
      final scope = _operationalScope(query?['shop_id'])!['shopId'] as String;
      final limit = int.tryParse(query?['limit'] ?? '50') ?? 50;
      final offset = int.tryParse(query?['offset'] ?? '0') ?? 0;
      if (limit < 1 || limit > 100 || offset < 0 || offset > 500) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Use a page size from 1 to 100 and an offset from 0 to 500.');
      }
      final suggestions = <Map<String, dynamic>>[];
      if (scope == 'all' || scope == 'shop_1') {
        suggestions.addAll([
          {
            'leftId': 'demo-customer-job_demo_185', 'leftName': 'Asha Patil (Demo)', 'leftPhoneLast4': '7124',
            'rightId': 'customer_demo_duplicate_1', 'rightName': 'Asha Patil (Demo)', 'rightPhoneLast4': '7124',
            'matchReason': 'EXACT_NAME_AND_LAST4',
          },
          {
            'leftId': 'demo-customer-job_demo_184', 'leftName': 'Ravi Mehta (Demo)', 'leftPhoneLast4': '4281',
            'rightId': 'customer_demo_duplicate_2', 'rightName': 'Ravi Mehta', 'rightPhoneLast4': '4281',
            'matchReason': 'SAME_LAST4',
          },
        ]);
      }
      final rows = suggestions.skip(offset).take(limit + 1).toList();
      return {
        'suggestions': rows.take(limit).toList(),
        'pagination': {'limit': limit, 'offset': offset, 'hasMore': rows.length > limit, 'maximumOffset': 500},
        'meta': {'reviewRequired': true, 'automaticMerge': false},
      };
    }

    final scope = _operationalScope(query?['shop_id'] ?? query?['shopId'])!['shopId'] as String;
    switch (parts.first) {
      case 'service-followups':
        final history = _vehicleHistoryDemoState;
        _vehicleHistoryEnsureProfiles(history);
        final offset = int.tryParse(query?['offset'] ?? '') ?? 0;
        final search = (query?['q'] ?? '').toLowerCase().replaceAll(' ', '');
        final visits = <Map<String, dynamic>>[];
        for (final row in _vehicleHistoryVehicleRows(history, scope)) {
          if (row['customerId'] != history.originalCustomerByVehicle[row['id']]) continue;
          if (![row['customerName'], row['registrationDisplay'], row['makeModel']]
              .any((field) => '$field'.toLowerCase().replaceAll(' ', '').contains(search))) {
            continue;
          }
          final dates = _visibleDemoJobs(_jobs).where((job) => job.shopId == row['shopId'] &&
              job.registrationDisplay == row['registrationDisplay'] && job.stage == 'DELIVERED_AND_CLOSED' &&
              job.customerName == history.vehicles[row['id']]?['customerName'])
              .map((job) => job.businessDate).toList()..sort();
          if (dates.isEmpty) continue;
          final reminders = state.reminders.where((r) => r['vehicleId'] == row['id'] &&
              r['shopId'] == row['shopId'] && r['kind'] == 'SERVICE' && r['status'] == 'OPEN' &&
              '${r['dueDate']}'.compareTo(dates.last) > 0).toList()
            ..sort((a,b) => '${a['dueDate']}'.compareTo('${b['dueDate']}'));
          final next = reminders.firstOrNull;
          visits.add({...row, 'vehicleId': row['id'], 'registration': row['registrationDisplay'],
            'lastServiceDate': dates.last, 'dueDate': next?['dueDate'],
            'reminderId': next?['id'], 'revision': next?['revision']});
        }
        visits.sort((a,b) => "${a['dueDate'] ?? '9999'}${a['lastServiceDate']}"
            .compareTo("${b['dueDate'] ?? '9999'}${b['lastServiceDate']}"));
        return {'visits': visits.skip(offset).take(50).toList(), 'hasMore': visits.length > offset+50};
      case 'followups':
        if (parts.length != 1) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Follow-up record not found.');
        final rows = state.followups.where((row) => _inOperationalScope('${row['shopId']}', scope)).toList()
          ..sort((a, b) {
            final open = (a['status'] == 'OPEN' ? 0 : 1).compareTo(b['status'] == 'OPEN' ? 0 : 1);
            if (open != 0) return open;
            final due = '${a['dueDate']}'.compareTo('${b['dueDate']}');
            return due != 0 ? due : '${b['createdAt']}'.compareTo('${a['createdAt']}');
          });
        final offset = _vehicleHistoryOffset(query?['offset']);
        return {'followups': rows.skip(offset).take(200).map((row) => Map<String, dynamic>.from(row)).toList(),
          'hasMore': rows.length > offset + 200};
      case 'vehicle-reminders':
        if (parts.length != 1) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle reminder not found.');
        final rows = state.reminders.where((row) => _inOperationalScope('${row['shopId']}', scope)).toList()
          ..sort((a, b) {
            final open = (a['status'] == 'OPEN' ? 0 : 1).compareTo(b['status'] == 'OPEN' ? 0 : 1);
            if (open != 0) return open;
            final due = '${a['dueDate']}'.compareTo('${b['dueDate']}');
            return due != 0 ? due : '${b['createdAt']}'.compareTo('${a['createdAt']}');
          });
        return {'reminders': rows.take(300).map((row) => Map<String, dynamic>.from(row)).toList()};
      case 'deferred-work':
        if (parts.length > 1) {
          if (parts.length != 4 || parts[3] != 'candidates') {
            throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Deferred work route not found.');
          }
          return _readDeferredCandidates(state, parts[1], int.tryParse(parts[2]) ?? -1);
        }
        if (parts.length != 1) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Deferred work route not found.');
        final limit = _safeDemoPageSize(query?['limit'], 100, 100);
        final offset = _safeDemoOffset(query?['offset'], 0, 1000000);
        final rows = _deferredRows(state, scope);
        final page = rows.skip(offset).take(limit + 1).toList();
        final selected = page.take(limit).toList();
        return {
          'scope': {'mode': scope == 'all' ? 'all' : 'branch', 'shopId': scope == 'all' ? null : scope},
          'items': selected,
          'page': {'limit': limit, 'offset': offset, 'nextOffset': offset + selected.length, 'hasMore': page.length > limit},
        };
      case 'appointments':
        if (parts.length == 1) {
          final limit = _safeDemoPageSize(query?['limit'], 100, 100);
          final offset = _safeDemoOffset(query?['offset'], 0, 1000000);
          final rows = state.appointments.where((row) => _inOperationalScope('${row['shopId']}', scope))
              .map((row) => _appointmentWithLink(state, row)).toList()
            ..sort((a, b) {
              final booked = (a['status'] == 'BOOKED' ? 0 : 1).compareTo(b['status'] == 'BOOKED' ? 0 : 1);
              if (booked != 0) return booked;
              final scheduled = '${a['scheduledAt']}'.compareTo('${b['scheduledAt']}');
              return scheduled != 0 ? scheduled : '${a['id']}'.compareTo('${b['id']}');
            });
          final page = rows.skip(offset).take(limit + 1).toList();
          return {'appointments': page.take(limit).toList(), 'page': {'limit': limit, 'offset': offset, 'hasMore': page.length > limit}};
        }
        if (parts.length == 3 && parts[2] == 'linkable-jobs') return _readAppointmentLinkableJobs(state, parts[1]);
        throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Appointment route not found.');
    }
    return null;
  }

  int _safeDemoPageSize(String? raw, int fallback, int maximum) {
    final value = int.tryParse(raw ?? '') ?? fallback;
    return value < 1 ? fallback : value.clamp(1, maximum).toInt();
  }

  int _safeDemoOffset(String? raw, int fallback, int maximum) {
    final value = int.tryParse(raw ?? '') ?? fallback;
    return value < 0 ? fallback : value.clamp(0, maximum).toInt();
  }

  List<Map<String, dynamic>> _deferredRows(_CustomerOpsDemoState state, String scope) {
    final rows = <Map<String, dynamic>>[];
    for (final job in _visibleDemoJobs(_jobs).where((item) => _inOperationalScope(item.shopId, scope))) {
      for (final estimate in job.estimates) {
        final decisions = estimate['decisions'];
        final lines = estimate['lines'];
        if (decisions is! List || lines is! List) continue;
        for (var index = 0; index < decisions.length && index < lines.length; index++) {
          if (decisions[index] != 'DEFERRED' || lines[index] is! Map) continue;
          final estimateId = '${estimate['id']}';
          final link = state.deferredLinks.where((item) => item['estimateId'] == estimateId && item['lineIndex'] == index && item['isActive'] == true).firstOrNull;
          rows.add({
            'jobId': job.id, 'jobNumber': job.jobNumber, 'shopId': job.shopId,
            'stage': job.stage, 'businessDate': job.businessDate,
            'complaintSummary': job.complaintSummary,
            'vehicleId': 'demo-vehicle-${job.id}', 'registrationDisplay': job.registrationDisplay,
            'makeModel': job.makeModel, 'customerName': job.customerName,
            'estimateId': estimateId, 'estimateRevision': estimate['revision'],
            'decisionCustomerName': estimate['customerName'] ?? job.customerName,
            'decisionRecordedAt': estimate['decisionRecordedAt'] ?? '${job.businessDate}T08:00:00.000Z',
            'lineIndex': index, 'line': Map<String, dynamic>.from(lines[index] as Map),
            'isLatestRevision': job.estimates.isNotEmpty && estimate['revision'] == job.estimates.first['revision'],
            'reconciliation': 'NOT_RECONCILED',
            'linkedJobLinkId': link?['id'], 'linkedJobId': link?['jobId'],
            'linkedJobNumber': link?['jobNumber'], 'linkedJobStage': link?['jobStage'],
          });
        }
      }
    }
    rows.sort((a, b) {
      final date = '${b['decisionRecordedAt']}'.compareTo('${a['decisionRecordedAt']}');
      if (date != 0) return date;
      final job = (b['jobNumber'] as int).compareTo(a['jobNumber'] as int);
      return job != 0 ? job : (a['lineIndex'] as int).compareTo(b['lineIndex'] as int);
    });
    return rows;
  }

  Map<String, dynamic> _readDeferredCandidates(_CustomerOpsDemoState state,
      String estimateId, int lineIndex) {
    if (lineIndex < 0 || lineIndex > 49) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Invalid estimate line.');
    final sourceRow = _deferredRows(state, 'all').where((row) => row['estimateId'] == estimateId && row['lineIndex'] == lineIndex).firstOrNull;
    if (sourceRow == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Recorded deferral not found.');
    _operationalScope('${sourceRow['shopId']}');
    final sourceJob = _jobs.where((job) => job.id == sourceRow['jobId']).first;
    final recordedAt = DateTime.tryParse('${sourceRow['decisionRecordedAt']}')?.toUtc();
    final candidates = _visibleDemoJobs(_jobs).where((job) => job.shopId == sourceJob.shopId &&
        normalizePlate(job.registrationDisplay) == normalizePlate(sourceJob.registrationDisplay) &&
        job.id != sourceJob.id && recordedAt != null && _demoJobCreatedAt(job).isAfter(recordedAt)).toList()
      ..sort((a, b) => _demoJobCreatedAt(b).compareTo(_demoJobCreatedAt(a)));
    final active = state.deferredLinks.where((link) => link['estimateId'] == estimateId && link['lineIndex'] == lineIndex && link['isActive'] == true).firstOrNull;
    return {
      'source': {'estimateId': estimateId, 'lineIndex': lineIndex, 'registration': sourceJob.registrationDisplay},
      'candidates': candidates.take(100).map((job) => {
        'id': job.id, 'jobNumber': job.jobNumber, 'stage': job.stage,
        'createdAt': _demoJobCreatedAt(job).toIso8601String(),
        'registrationDisplay': job.registrationDisplay, 'customerName': job.customerName,
      }).toList(),
      'linkedJob': active == null ? null : {'jobId': active['jobId'], 'jobNumber': active['jobNumber'], 'stage': active['jobStage']},
      'meta': {'selectionRequired': true, 'automaticMatching': false},
    };
  }

  DateTime _demoJobCreatedAt(JobItem job) => DateTime.tryParse('${job.businessDate}T05:00:00.000Z') ?? DateTime.utc(2026, 12, 7);

  Map<String, dynamic> _appointmentWithLink(_CustomerOpsDemoState state, Map<String, dynamic> appointment) {
    final active = state.appointmentLinks.where((link) => link['appointmentId'] == appointment['id'] && link['isActive'] == true).firstOrNull;
    final job = active == null ? null : _jobs.where((item) => item.id == active['jobId']).firstOrNull;
    return {
      ...Map<String, dynamic>.from(appointment),
      'linkedJobId': job?.id,
      'linkedJobNumber': job?.jobNumber,
      'linkedJobStage': job?.stage,
      'jobLink': active == null ? null : {
        'id': active['id'], 'jobId': job?.id, 'jobNumber': job?.jobNumber,
        'stage': job?.stage, 'linkedAt': active['createdAt'],
      },
    };
  }

  Map<String, dynamic> _readAppointmentLinkableJobs(_CustomerOpsDemoState state, String appointmentId) {
    final appointment = state.appointments.where((row) => row['id'] == appointmentId).firstOrNull;
    if (appointment == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Appointment not found.');
    final shopId = '${appointment['shopId']}';
    _operationalScope(shopId);
    final active = state.appointmentLinks.where((link) => link['appointmentId'] == appointmentId && link['isActive'] == true).firstOrNull;
    if (appointment['status'] == 'CANCELLED') {
      if (active == null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Cancelled appointments cannot be linked.');
      return {'jobs': <Map<String, dynamic>>[], 'linkedJob': _appointmentLinkDetails(active)};
    }
    final linkedJobIds = state.appointmentLinks.where((link) => link['isActive'] == true).map((link) => link['jobId']).toSet();
    final registration = normalizePlate('${appointment['registration']}');
    final jobs = _visibleDemoJobs(_jobs).where((job) => job.shopId == shopId && normalizePlate(job.registrationDisplay) == registration && !linkedJobIds.contains(job.id)).toList()
      ..sort((a, b) => _demoJobCreatedAt(b).compareTo(_demoJobCreatedAt(a)));
    return {
      'jobs': jobs.take(100).map((job) => {
        'id': job.id, 'jobNumber': job.jobNumber, 'stage': job.stage,
        'complaintSummary': job.complaintSummary, 'createdAt': _demoJobCreatedAt(job).toIso8601String(),
      }).toList(),
      'linkedJob': active == null ? null : _appointmentLinkDetails(active),
    };
  }

  Map<String, dynamic> _appointmentLinkDetails(Map<String, dynamic> link) {
    final job = _jobs.where((item) => item.id == link['jobId']).firstOrNull;
    return {'id': link['id'], 'jobId': link['jobId'], 'jobNumber': job?.jobNumber,
      'stage': job?.stage, 'linkedAt': link['createdAt']};
  }

  Future<Map<String, dynamic>?> _writeCustomerOpsDemo(
      String path, Map<String, Object?> body, String key) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'followups', 'vehicle-reminders', 'deferred-work', 'appointments'}.contains(parts.first)) return null;
    final state = _customerOpsState;
    if (key.trim().isEmpty || key.length > 128) throw const ApiException(statusCode: 400, code: 'MISSING_IDEMPOTENCY_KEY', message: 'A request key is required.');
    final storageKey = _customerOpsRequestKey(path, key);
    final request = '$path|${_canonicalDemoValue(body)}';
    final prior = state.writes[storageKey];
    if (prior != null) {
      if (prior['request'] != request) throw const ApiException(statusCode: 409, code: 'IDEMPOTENCY_CONFLICT', message: 'This request key was already used with different details.');
      return Map<String, dynamic>.from(prior['response'] as Map);
    }
    final result = _applyCustomerOpsWrite(state, parts, body);
    state.writes[storageKey] = {'request': request, 'response': result};
    return Map<String, dynamic>.from(result);
  }

  Map<String, dynamic> _applyCustomerOpsWrite(_CustomerOpsDemoState state,
      List<String> parts, Map<String, Object?> body) {
    switch (parts.first) {
      case 'followups': return _writeDemoFollowup(state, parts, body);
      case 'vehicle-reminders': return _writeDemoVehicleReminder(state, parts, body);
      case 'deferred-work': return _writeDemoDeferredLink(state, parts, body);
      case 'appointments': return _writeDemoAppointment(state, parts, body);
    }
    throw const ApiException(statusCode: 501, code: 'NOT_IMPLEMENTED', message: 'This local customer-care action is unavailable.');
  }

  Map<String, dynamic> _writeDemoFollowup(_CustomerOpsDemoState state,
      List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}'.trim();
      _operationalScope(shop);
      final name = '${body['customerName'] ?? ''}'.trim();
      final dueDate = _validCustomerOpsDate(body['dueDate']);
      final note = '${body['note'] ?? ''}'.trim();
      final phone = '${body['phoneLast4'] ?? ''}'.trim();
      final registration = '${body['registration'] ?? ''}'.trim();
      if (shop.isEmpty || shop == 'all' || name.isEmpty || name.length > 80 || dueDate == null || note.isEmpty || note.length > 300 || (phone.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(phone)) || registration.length > 18) {
        throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the follow-up details.');
      }
      final customerId = body['customerId'] as String?;
      final vehicleId = body['vehicleId'] as String?;
      if (customerId != null || vehicleId != null) {
        final history = _vehicleHistoryDemoState;
        _vehicleHistoryEnsureProfiles(history);
        if (customerId == null || _vehicleHistoryCustomer(history, customerId, shop) == null ||
            (vehicleId != null && _vehicleHistoryVehicle(history, vehicleId, shop)?['customerId'] != customerId)) {
          throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Refresh this shop and check the customer and vehicle.');
        }
      }
      final id = 'followup_demo_${state.nextFollowup++}';
      final Map<String, dynamic> row = {'id': id, 'shopId': shop, 'customerName': name,
        'customerId': customerId, 'vehicleId': vehicleId,
        'phoneLast4': phone.isEmpty ? null : phone, 'registration': registration.isEmpty ? null : registration,
        'dueDate': dueDate, 'note': note, 'status': 'OPEN', 'outcome': null,
        'outcomeNote': null, 'createdAt': _customerOpsNow(state), 'completedAt': null};
      state.followups.insert(0, row);
      state.followupEvents.insert(0, {'id': 'followup_event_${id}_create', 'followupId': id, 'action': 'CREATE', 'at': row['createdAt']});
      return {'followup': Map<String, dynamic>.from(row)};
    }
    if (parts.length != 3 || !const {'complete', 'reschedule'}.contains(parts[2])) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Follow-up route not found.');
    final row = state.followups.where((item) => item['id'] == parts[1]).firstOrNull;
    if (row == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Follow-up not found.');
    _operationalScope('${row['shopId']}');
    if (row['status'] != 'OPEN') throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This follow-up was already completed. Refresh the list.');
    if (parts[2] == 'complete') {
      final outcome = '${body['outcome'] ?? ''}';
      if (!const {'CONTACTED', 'NO_ANSWER', 'RESCHEDULED', 'DECLINED', 'OTHER'}.contains(outcome)) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a valid follow-up outcome.');
      final outcomeNote = '${body['outcomeNote'] ?? ''}'.trim();
      if (outcomeNote.length > 300) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Keep the outcome note under 300 characters.');
      final at = _customerOpsNow(state);
      row.addAll({'status': 'DONE', 'outcome': outcome, 'outcomeNote': outcomeNote.isEmpty ? null : outcomeNote, 'completedAt': at});
      state.followupEvents.insert(0, {'id': 'followup_event_${state.followupEvents.length + 1}', 'followupId': row['id'], 'action': 'COMPLETE', 'at': at, 'outcome': outcome, 'outcomeNote': outcomeNote});
      return {'followup': Map<String, dynamic>.from(row)};
    }
    final oldDate = '${row['dueDate']}';
    final expected = _validCustomerOpsDate(body['expectedDueDate']);
    final newDate = _validCustomerOpsDate(body['dueDate']);
    if (expected == null || newDate == null) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose valid follow-up dates.');
    if (expected == newDate) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a different follow-up date.');
    if (oldDate != expected) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This follow-up date changed. Refresh the list and try again.');
    final reason = '${body['reason'] ?? ''}'.trim();
    if (reason.length > 300) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Keep the reason under 300 characters.');
    final at = _customerOpsNow(state);
    row['dueDate'] = newDate;
    state.followupEvents.insert(0, {'id': 'followup_event_${state.followupEvents.length + 1}', 'followupId': row['id'], 'action': 'RESCHEDULE', 'at': at, 'previousDueDate': oldDate, 'dueDate': newDate, 'reason': reason});
    return {'followup': Map<String, dynamic>.from(row)};
  }

  Map<String, dynamic> _writeDemoVehicleReminder(_CustomerOpsDemoState state,
      List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}'.trim();
      _operationalScope(shop);
      if (shop.isEmpty || shop == 'all') throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a branch for the reminder.');
      final vehicleId = '${body['vehicleId'] ?? ''}'.trim();
      final vehicle = _directoryVehicles(_visibleDemoJobs(_jobs).toList()).where((item) => item['id'] == vehicleId && item['shopId'] == shop).firstOrNull;
      if (vehicle == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle is not available in this branch directory.');
      final kind = '${body['kind'] ?? ''}';
      final dueDate = _validCustomerOpsDate(body['dueDate']);
      final note = '${body['note'] ?? ''}'.trim();
      if (!const {'SERVICE', 'INSURANCE', 'PUC', 'WARRANTY'}.contains(kind) || dueDate == null || note.length > 300) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the vehicle reminder details.');
      final id = 'reminder_demo_${state.nextReminder++}';
      final row = _seedReminder(id, shop, vehicle, kind, dueDate, note, 'OPEN', 0, null, null);
      row['createdAt'] = _customerOpsNow(state);
      state.reminders.insert(0, row);
      state.reminderEvents.insert(0, {'id': 'reminder_event_$id', 'reminderId': id, 'action': 'CREATE', 'at': row['createdAt']});
      return {'reminder': Map<String, dynamic>.from(row)};
    }
    if (parts.length != 3 || parts[2] != 'complete') throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle reminder route not found.');
    final row = state.reminders.where((item) => item['id'] == parts[1]).firstOrNull;
    if (row == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Vehicle reminder not found.');
    _operationalScope('${row['shopId']}');
    final expectedRevision = (body['expectedRevision'] as num?)?.toInt();
    if (expectedRevision == null || expectedRevision < 0) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Refresh the reminder and try again.');
    if (row['status'] != 'OPEN' || expectedRevision != row['revision']) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This reminder changed. Refresh the list and try again.');
    final note = '${body['completionNote'] ?? ''}'.trim();
    if (note.length > 300) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Keep the completion note under 300 characters.');
    final at = _customerOpsNow(state);
    row.addAll({'status': 'DONE', 'completionNote': note.isEmpty ? null : note, 'completedAt': at, 'revision': expectedRevision + 1});
    state.reminderEvents.insert(0, {'id': 'reminder_event_${state.reminderEvents.length + 1}', 'reminderId': row['id'], 'action': 'COMPLETE', 'at': at, 'revision': row['revision'], 'completionNote': row['completionNote']});
    return {'reminder': Map<String, dynamic>.from(row)};
  }

  Map<String, dynamic> _writeDemoDeferredLink(_CustomerOpsDemoState state,
      List<String> parts, Map<String, Object?> body) {
    // The route is estimateId/lineIndex/link or estimateId/lineIndex/link/remove.
    if ((parts.length != 4 || parts[3] != 'link') &&
        (parts.length != 5 || parts[3] != 'link' || parts[4] != 'remove')) {
      throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Deferred work route not found.');
    }
    final estimateId = parts[1];
    final lineIndex = int.tryParse(parts[2]) ?? -1;
    if (lineIndex < 0 || lineIndex > 49) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Invalid estimate line.');
    final sourceRow = _deferredRows(state, 'all').where((row) => row['estimateId'] == estimateId && row['lineIndex'] == lineIndex).firstOrNull;
    if (sourceRow == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Recorded deferral not found.');
    final shop = '${sourceRow['shopId']}';
    _operationalScope(shop);
    final remove = parts.length == 5;
    final active = state.deferredLinks.where((link) => link['estimateId'] == estimateId && link['lineIndex'] == lineIndex && link['isActive'] == true).firstOrNull;
    if (remove) {
      final expected = '${body['expectedLinkId'] ?? ''}';
      if (expected.isEmpty || expected.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Refresh and select the current link.');
      if (active == null || active['id'] != expected) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The active link changed. Refresh before removing it.');
      final at = _customerOpsNow(state);
      active.addAll({'isActive': false, 'unlinkedAt': at});
      return {'removed': true, 'linkId': expected};
    }
    if (parts.length != 4 || parts[3] != 'link') throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Deferred work route not found.');
    if (active != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This deferral already has an active link. Refresh and choose another action.');
    final jobId = '${body['jobId'] ?? ''}';
    if (jobId.isEmpty || jobId.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Select a valid job.');
    final candidate = _visibleDemoJobs(_jobs).where((job) => job.id == jobId).firstOrNull;
    final sourceJob = _jobs.where((job) => job.id == sourceRow['jobId']).first;
    final recordedAt = DateTime.tryParse('${sourceRow['decisionRecordedAt']}')?.toUtc();
    if (candidate == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
    if (candidate.shopId != shop) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'The job belongs to a different branch.');
    if (candidate.id == sourceJob.id || normalizePlate(candidate.registrationDisplay) != normalizePlate(sourceJob.registrationDisplay) || recordedAt == null || !_demoJobCreatedAt(candidate).isAfter(recordedAt)) {
      throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a later visit for the same vehicle in this branch.');
    }
    final at = _customerOpsNow(state);
    final link = {'id': 'deferred_link_demo_${state.deferredLinks.length + 1}', 'estimateId': estimateId,
      'lineIndex': lineIndex, 'jobId': candidate.id, 'jobNumber': candidate.jobNumber,
      'jobStage': candidate.stage, 'shopId': shop, 'createdAt': at, 'isActive': true, 'unlinkedAt': null};
    state.deferredLinks.insert(0, link);
    return {'link': {'id': link['id'], 'estimateId': estimateId, 'lineIndex': lineIndex,
      'jobId': candidate.id, 'shopId': shop, 'createdAt': at}};
  }

  Map<String, dynamic> _writeDemoAppointment(_CustomerOpsDemoState state,
      List<String> parts, Map<String, Object?> body) {
    if (parts.length == 1) {
      final shop = '${body['shopId'] ?? ''}'.trim();
      _operationalScope(shop);
      final name = '${body['customerName'] ?? ''}'.trim();
      final phone = '${body['phone'] ?? ''}'.trim();
      final registration = '${body['registration'] ?? ''}'.trim().toUpperCase();
      final scheduled = _validCustomerOpsInstant(body['scheduledAt']);
      final concern = '${body['concern'] ?? ''}'.trim();
      if (shop.isEmpty || shop == 'all' || name.isEmpty || name.length > 100 || phone.length < 7 || phone.length > 20 || registration.length < 4 || registration.length > 18 || !RegExp(r'^[A-Z0-9 ]+$').hasMatch(registration) || scheduled == null || concern.isEmpty || concern.length > 500) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the appointment details.');
      final number = state.appointments.where((row) => row['shopId'] == shop).fold<int>(0, (maximum, row) => (row['appointmentNumber'] as int) > maximum ? row['appointmentNumber'] as int : maximum) + 1;
      final Map<String, dynamic> row = {'id': 'appointment_demo_${state.nextAppointment++}', 'appointmentNumber': number, 'shopId': shop,
        'customerName': name, 'phone': phone, 'registration': registration, 'scheduledAt': scheduled,
        'concern': concern, 'status': 'BOOKED', 'createdAt': _customerOpsNow(state)};
      state.appointments.insert(0, row);
      return {'appointment': _appointmentWithLink(state, row)};
    }
    if (parts.length != 3 || !const {'status', 'reschedule', 'job-link'}.contains(parts[2])) {
      if (parts.length != 4 || parts[2] != 'job-link' || parts[3] != 'remove') throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Appointment route not found.');
    }
    final appointment = state.appointments.where((row) => row['id'] == parts[1]).firstOrNull;
    if (appointment == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Appointment not found.');
    final shop = '${appointment['shopId']}';
    _operationalScope(shop);
    final action = parts[2];
    if (action == 'status') {
      if (body['expectedStatus'] != 'BOOKED' || !const {'ARRIVED', 'CANCELLED'}.contains(body['status'])) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the appointment status.');
      if (appointment['status'] != body['expectedStatus'] || body['expectedStatus'] != 'BOOKED' || !const {'ARRIVED', 'CANCELLED'}.contains(body['status'])) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The appointment changed. Refresh and try again.');
      appointment['status'] = body['status'];
      appointment['statusChangedAt'] = _customerOpsNow(state);
      return {'appointment': _appointmentWithLink(state, appointment)};
    }
    if (action == 'reschedule') {
      final current = _validCustomerOpsInstant(appointment['scheduledAt']);
      final expected = _validCustomerOpsInstant(body['expectedScheduledAt']);
      final next = _validCustomerOpsInstant(body['scheduledAt']);
      if (expected == null || next == null) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the appointment time.');
      if (next == current) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Choose a different appointment time.');
      if (appointment['status'] != 'BOOKED' || expected != current) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The appointment changed or is no longer booked. Refresh and try again.');
      appointment['scheduledAt'] = next;
      appointment['updatedAt'] = _customerOpsNow(state);
      return {'appointment': _appointmentWithLink(state, appointment)};
    }
    if (action == 'job-link') {
      final remove = parts.length == 4 && parts[3] == 'remove';
      final active = state.appointmentLinks.where((link) => link['appointmentId'] == appointment['id'] && link['isActive'] == true).firstOrNull;
      if (remove) {
        final expectedLinkId = '${body['expectedLinkId'] ?? ''}';
        if (expectedLinkId.isEmpty || expectedLinkId.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the link details.');
        if (active == null || active['id'] != expectedLinkId) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The active appointment link changed. Refresh before removing it.');
        final at = _customerOpsNow(state);
        active.addAll({'isActive': false, 'unlinkedAt': at});
        return {'link': {'id': active['id'], 'appointmentId': appointment['id'], 'jobId': active['jobId'], 'shopId': shop, 'createdAt': active['createdAt'], 'isActive': false, 'unlinkedAt': at}};
      }
      if (appointment['status'] == 'CANCELLED') throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'Cancelled appointments cannot be linked.');
      if (active != null) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This appointment already has an active job link. Remove it before linking another job.');
      final jobId = '${body['jobId'] ?? ''}';
      if (jobId.isEmpty || jobId.length > 100) throw const ApiException(statusCode: 400, code: 'VALIDATION_ERROR', message: 'Check the link details.');
      final job = _visibleDemoJobs(_jobs).where((item) => item.id == jobId).firstOrNull;
      if (job == null) throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Job not found.');
      if (job.shopId != shop) throw const ApiException(statusCode: 403, code: 'BRANCH_FORBIDDEN', message: 'The job belongs to a different branch.');
      if (normalizePlate(job.registrationDisplay) != normalizePlate('${appointment['registration']}')) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'The appointment and job registrations no longer match. Refresh and try again.');
      if (state.appointmentLinks.any((link) => link['jobId'] == jobId && link['isActive'] == true)) throw const ApiException(statusCode: 409, code: 'CONFLICT', message: 'This job is already linked to another appointment. Refresh and try again.');
      final at = _customerOpsNow(state);
      final link = {'id': 'appointment_link_demo_${state.nextAppointmentLink++}', 'appointmentId': appointment['id'], 'jobId': jobId,
        'shopId': shop, 'createdAt': at, 'isActive': true, 'unlinkedAt': null};
      state.appointmentLinks.insert(0, link);
      return {'link': {'id': link['id'], 'appointmentId': appointment['id'], 'jobId': jobId, 'shopId': shop, 'createdAt': at, 'isActive': true}};
    }
    throw const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'Appointment route not found.');
  }

  String? _validCustomerOpsDate(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
    final parsed = DateTime.tryParse('${value}T00:00:00.000Z');
    return parsed != null && parsed.toIso8601String().startsWith(value) ? value : null;
  }

  String? _validCustomerOpsInstant(Object? value) {
    if (value is! String || !RegExp(r'(?:Z|[+-]\d{2}:\d{2})$').hasMatch(value)) return null;
    final parsed = DateTime.tryParse(value);
    return parsed?.toUtc().toIso8601String();
  }
}
