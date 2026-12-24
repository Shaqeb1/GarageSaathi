part of 'synthetic_repository.dart';

/// Related local-preview records for fleet accounts, customer contact safety,
/// manual communication outcomes, and manually linked warranty visits.
/// These records are branch scoped and deliberately do not perform messaging,
/// warranty coverage decisions, accounting, or finance actions.
final Expando<_RelationsDemoState> _relationsDemoStates =
    Expando<_RelationsDemoState>();

class _RelationsDemoState {
  int nextFleet = 3;
  int nextLink = 4;
  int nextFleetContact = 5;
  int nextFleetNote = 3;
  int nextWarranty = 2;
  int nextWarrantyEvent = 4;
  int nextWarrantyCost = 3;
  int nextContactCheck = 4;
  int nextCommunication = 3;
  int tick = 0;
  final Map<String, Map<String, Object?>> writes = {};
  final List<Map<String, dynamic>> fleets = [];
  final List<Map<String, dynamic>> fleetLinks = [];
  final List<Map<String, dynamic>> fleetUnlinks = [];
  final List<Map<String, dynamic>> fleetContacts = [];
  final List<Map<String, dynamic>> fleetContactHistory = [];
  final List<Map<String, dynamic>> fleetProfileHistory = [];
  final List<Map<String, dynamic>> fleetNotes = [];
  final List<Map<String, dynamic>> warranties = [];
  final List<Map<String, dynamic>> warrantyLinks = [];
  final List<Map<String, dynamic>> warrantyOutcomes = [];
  final List<Map<String, dynamic>> warrantyCosts = [];
  final Map<String, Map<String, dynamic>> customerContacts = {};
  final Map<String, Map<String, dynamic>> preferences = {};
  final List<Map<String, dynamic>> contactChecks = [];
  final List<Map<String, dynamic>> communications = [];
  final List<Map<String, dynamic>> communicationVoids = [];
  final List<Map<String, dynamic>> warrantyOutcomeVoids = [];
  final List<Map<String, dynamic>> warrantyCostVoids = [];
}

extension _RelationsDemoRepository on SyntheticWorkshopRepository {
  _RelationsDemoState get _relationsDemoState =>
      _relationsDemoStates[this] ??= _seedRelationsDemo();

  /// Lets the owning repository reset this part's state when resetting all
  /// demo data. The parent repository can call this from resetDemoData().
  void _resetRelationsDemo() {
    _relationsDemoStates[this] = null;
  }

  _RelationsDemoState _seedRelationsDemo() {
    final state = _RelationsDemoState();

    state.fleets.addAll([
      {'id': 'fleet_demo_1', 'shopId': 'shop_1', 'name': 'Metro Business Fleet',
        'contactName': 'Leena Desai', 'phone': '+91 90000 11001', 'profileRevision': 1,
        'createdAt': '2026-11-02T05:30:00.000Z'},
      {'id': 'fleet_demo_2', 'shopId': 'shop_2', 'name': 'Harbour Service Group',
        'contactName': 'Kunal Das', 'phone': '+91 90000 22002', 'profileRevision': 0,
        'createdAt': '2026-11-12T05:30:00.000Z'},
    ]);
    state.fleetLinks.addAll([
      {'id': 'fleet_link_demo_1', 'linkId': 'fleet_link_demo_1', 'fleetId': 'fleet_demo_1',
        'shopId': 'shop_1', 'registration': 'MH02 EF 7124', 'linkedAt': '2026-11-03T06:00:00.000Z',
        'linkedByName': 'Owner demo'},
      {'id': 'fleet_link_demo_2', 'linkId': 'fleet_link_demo_2', 'fleetId': 'fleet_demo_2',
        'shopId': 'shop_2', 'registration': 'MH04 JM 1542', 'linkedAt': '2026-11-13T06:00:00.000Z',
        'linkedByName': 'Owner demo'},
    ]);
    state.fleetUnlinks.add({
      'id': 'fleet_unlink_demo_1', 'linkId': 'fleet_link_demo_3', 'fleetId': 'fleet_demo_1',
      'shopId': 'shop_1', 'registration': 'MH02 DK 4281', 'makeModel': 'Maruti Suzuki Swift',
      'linkedAt': '2026-10-20T06:00:00.000Z', 'linkedByName': 'Owner demo',
      'reason': 'Vehicle returned to individual ownership.', 'unlinkedAt': '2026-11-02T07:00:00.000Z',
      'unlinkedByName': 'Owner demo',
    });
    state.fleetProfileHistory.add({
      'id': 'fleet_profile_demo_1', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1', 'revision': 1,
      'previousJson': '{"name":"Metro Delivery Fleet","contactName":"Leena Desai","phone":""}',
      'updatedJson': '{"name":"Metro Business Fleet","contactName":"Leena Desai","phone":"+91 90000 11001"}',
      'reason': 'Added the branch contact phone and updated the account name.',
      'createdAt': '2026-11-18T05:00:00.000Z', 'actorName': 'Owner demo',
    });
    state.fleetContacts.addAll([
      {'id': 'fleet_contact_demo_1', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'contactName': 'Leena Desai', 'roleTitle': 'Fleet coordinator', 'phone': '+91 90000 11011',
        'canAuthorizeWork': 1, 'authorizationNote': 'Authorization confirmed with the fleet manager on 2026-11-05.',
        'active': 1, 'revision': 1, 'createdAt': '2026-11-05T05:00:00.000Z'},
      {'id': 'fleet_contact_demo_2', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'contactName': 'Rohan Kulkarni', 'roleTitle': 'Accounts desk', 'phone': '+91 90000 11012',
        'canAuthorizeWork': 0, 'authorizationNote': '', 'active': 1, 'revision': 2,
        'createdAt': '2026-11-06T05:00:00.000Z'},
      {'id': 'fleet_contact_demo_3', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'contactName': 'Mira Shah', 'roleTitle': 'Former dispatcher', 'phone': '',
        'canAuthorizeWork': 0, 'authorizationNote': '', 'active': 0, 'revision': 2,
        'createdAt': '2026-10-10T05:00:00.000Z'},
      {'id': 'fleet_contact_demo_4', 'fleetId': 'fleet_demo_2', 'shopId': 'shop_2',
        'contactName': 'Nikhil Das', 'roleTitle': 'Operations', 'phone': '+91 90000 22012',
        'canAuthorizeWork': 1, 'authorizationNote': 'Authority documented by the fleet owner.',
        'active': 1, 'revision': 1, 'createdAt': '2026-11-14T05:00:00.000Z'},
    ]);
    for (final contact in state.fleetContacts) {
      final snapshot = _relationsContactSnapshot(contact);
      state.fleetContactHistory.add({
        'id': 'fleet_contact_history_${contact['id']}', 'fleetId': contact['fleetId'],
        'contactId': contact['id'], 'shopId': contact['shopId'],
        'action': 'CREATE', 'revision': 1, 'snapshotJson': _relationsJson(snapshot),
        'createdAt': contact['createdAt'], 'actorName': 'Owner demo',
      });
      if (contact['id'] == 'fleet_contact_demo_2') {
        state.fleetContactHistory.add({
          'id': 'fleet_contact_history_revoke_2', 'fleetId': contact['fleetId'],
          'contactId': contact['id'], 'shopId': contact['shopId'],
          'action': 'REVOKE_AUTHORIZATION', 'revision': 2,
          'snapshotJson': _relationsJson({...snapshot, 'canAuthorizeWork': false, 'authorizationNote': ''}),
          'createdAt': '2026-11-21T05:00:00.000Z', 'actorName': 'Owner demo',
        });
      } else if (contact['id'] == 'fleet_contact_demo_3') {
        state.fleetContactHistory.add({
          'id': 'fleet_contact_history_deactivate_3', 'fleetId': contact['fleetId'],
          'contactId': contact['id'], 'shopId': contact['shopId'],
          'action': 'DEACTIVATE', 'revision': 2,
          'snapshotJson': _relationsJson({...snapshot, 'active': false}),
          'createdAt': '2026-11-22T05:00:00.000Z', 'actorName': 'Owner demo',
        });
      }
    }
    state.fleetNotes.addAll([
      {'id': 'fleet_note_demo_1', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'category': 'COMMERCIAL_TERMS', 'action': 'RECORD', 'reversesId': null,
        'note': 'Fictional note: confirm account terms with the fleet before each service.',
        'createdAt': '2026-11-10T05:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'fleet_note_demo_2', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'category': 'INVOICE_RESPONSIBILITY', 'action': 'RECORD', 'reversesId': null,
        'note': 'Draft routing note entered in error; the correction below supersedes it.',
        'createdAt': '2026-11-11T05:00:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'fleet_note_void_demo_1', 'fleetId': 'fleet_demo_1', 'shopId': 'shop_1',
        'category': 'INVOICE_RESPONSIBILITY', 'action': 'VOID', 'reversesId': 'fleet_note_demo_2',
        'note': 'Corrected after confirming the account routing details.',
        'createdAt': '2026-11-12T05:00:00.000Z', 'createdByName': 'Owner demo'},
    ]);

    final ashaId = _relationsCustomerId('Asha Patil (Demo)', 'shop_1');
    final raviId = _relationsCustomerId('Ravi Mehta (Demo)', 'shop_1');
    if (ashaId != null) {
      state.customerContacts['shop_1|$ashaId'] = {
        'customerId': ashaId, 'shopId': 'shop_1', 'phone': '+91 90000 07124',
        'phoneLast4': '7124', 'revision': 1, 'phoneRevision': 1,
      };
      state.preferences['shop_1|$ashaId'] = {
        'customerId': ashaId, 'shopId': 'shop_1', 'phone': 'PREFERRED', 'sms': 'OPTED_OUT',
        'whatsapp': 'UNKNOWN', 'revision': 1, 'updatedBy': 'Owner demo',
        'updatedAt': '2026-11-23T05:00:00.000Z',
      };
      state.contactChecks.addAll([
        {'id': 'contact_check_demo_1', 'customerId': ashaId, 'shopId': 'shop_1',
          'action': 'CONFIRM', 'phoneRevision': 1, 'note': 'Staff called the saved number and confirmed it is current.',
          'recordedAt': '2026-11-24T05:00:00.000Z', 'recordedByName': 'Service advisor'},
      ]);
    }
    if (raviId != null) {
      state.customerContacts['shop_1|$raviId'] = {
        'customerId': raviId, 'shopId': 'shop_1', 'phone': '+91 90000 04281',
        'phoneLast4': '4281', 'revision': 1, 'phoneRevision': 1,
      };
      state.preferences['shop_1|$raviId'] = {
        'customerId': raviId, 'shopId': 'shop_1', 'phone': 'UNKNOWN', 'sms': 'PREFERRED',
        'whatsapp': 'PREFERRED', 'revision': 1, 'updatedBy': 'Owner demo',
        'updatedAt': '2026-11-25T05:00:00.000Z',
      };
      state.contactChecks.addAll([
        {'id': 'contact_check_demo_2', 'customerId': raviId, 'shopId': 'shop_1',
          'action': 'CONFIRM', 'phoneRevision': 1, 'note': 'Number checked during vehicle drop-off.',
          'recordedAt': '2026-11-20T05:00:00.000Z', 'recordedByName': 'Service advisor'},
        {'id': 'contact_check_demo_3', 'customerId': raviId, 'shopId': 'shop_1',
          'action': 'REVOKE', 'phoneRevision': 1, 'note': 'Cleared during a callback after the customer reported a shared handset.',
          'recordedAt': '2026-11-27T05:00:00.000Z', 'recordedByName': 'Owner demo'},
      ]);
      state.communications.addAll([
        {'id': 'communication_demo_1', 'jobId': 'job_demo_184', 'shopId': 'shop_1',
          'channel': 'PHONE', 'outcome': 'REACHED', 'note': 'Customer asked for an estimate update.',
          'recordedBy': 'demo-staff', 'recordedByName': 'Service advisor',
          'recordedAt': '2026-12-07T08:00:00.000Z', 'estimateRevisionId': null,
          'estimateRevision': null},
        {'id': 'communication_demo_2', 'jobId': 'job_demo_184', 'shopId': 'shop_1',
          'channel': 'WHATSAPP', 'outcome': 'ATTEMPTED', 'note': 'Prepared an update; delivery not verified.',
          'recordedBy': 'demo-staff', 'recordedByName': 'Service advisor',
          'recordedAt': '2026-12-07T09:00:00.000Z', 'estimateRevisionId': null,
          'estimateRevision': null},
      ]);
      state.communicationVoids.add({
        'id': 'communication_void_demo_1', 'communicationId': 'communication_demo_2',
        'jobId': 'job_demo_184', 'shopId': 'shop_1', 'reason': 'Selected the wrong channel during entry.',
        'recordedBy': 'demo-owner', 'recordedByName': 'Owner demo', 'recordedAt': '2026-12-07T09:10:00.000Z',
      });
    }

    final warranty = {
      'id': 'warranty_demo_1', 'originalJobId': 'job_demo_185', 'shopId': 'shop_1',
      'note': 'Fictional service workmanship record for suspension work.',
      'coverage': 'Workshop workmanship note; manually recorded and subject to review.',
      'reference': 'WARRANTY-DEMO-185', 'createdAt': '2026-12-07T07:00:00.000Z',
      'createdByName': 'Owner demo',
    };
    state.warranties.add(warranty);
    state.warrantyLinks.addAll([
      {'id': 'warranty_link_demo_1', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
        'action': 'LINK', 'visitJobId': 'job_demo_194', 'note': 'Customer returned with a related concern for staff review.',
        'createdAt': '2026-12-12T05:00:00.000Z', 'createdByName': 'Owner demo'},
    ]);
    state.warrantyOutcomes.addAll([
      {'id': 'warranty_outcome_demo_1', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
        'visitJobId': 'job_demo_194', 'contextLinkEventId': 'warranty_link_demo_1',
        'outcome': 'IN_PROGRESS', 'note': 'Initial assessment recorded; technician inspection is pending.',
        'createdAt': '2026-12-12T05:15:00.000Z', 'createdByName': 'Service advisor'},
      {'id': 'warranty_outcome_demo_2', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
        'visitJobId': null, 'contextLinkEventId': null, 'outcome': 'REFERRED',
        'note': 'Earlier sample entry with a correction retained below.',
        'createdAt': '2026-12-08T07:15:00.000Z', 'createdByName': 'Owner demo'},
    ]);
    state.warrantyOutcomeVoids.add({
      'id': 'warranty_outcome_void_demo_1', 'outcomeId': 'warranty_outcome_demo_2',
      'reason': 'Demo correction: this referral was entered against the wrong visit.',
      'createdAt': '2026-12-08T07:30:00.000Z', 'createdByName': 'Owner demo',
    });
    state.warrantyCosts.addAll([
      {'id': 'warranty_cost_demo_1', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
        'action': 'RECORD', 'reversesId': null, 'category': 'PARTS', 'amountPaise': 85000,
        'note': 'Sample parts cost observation for demo review; not posted to stock or finance.',
        'visitJobId': 'job_demo_194', 'createdAt': '2026-12-12T05:20:00.000Z', 'createdByName': 'Owner demo'},
      {'id': 'warranty_cost_demo_2', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
        'action': 'RECORD', 'reversesId': null, 'category': 'LABOUR', 'amountPaise': 120000,
        'note': 'Earlier demo labour observation; corrected amount remains historical only.',
        'visitJobId': null, 'createdAt': '2026-12-08T07:20:00.000Z', 'createdByName': 'Owner demo'},
    ]);
    state.warrantyCostVoids.add({
      'id': 'warranty_cost_void_demo_1', 'costId': 'warranty_cost_demo_2', 'recordId': 'warranty_demo_1',
      'shopId': 'shop_1', 'reason': 'Demo correction: this observation was recorded in error.',
      'createdAt': '2026-12-08T07:35:00.000Z', 'createdByName': 'Owner demo',
    });
    state.warrantyCosts.add({
      'id': 'warranty_cost_void_demo_1', 'recordId': 'warranty_demo_1', 'shopId': 'shop_1',
      'action': 'VOID', 'reversesId': 'warranty_cost_demo_2', 'category': 'LABOUR',
      'amountPaise': 120000, 'note': 'Demo correction: this observation was recorded in error.',
      'visitJobId': null, 'createdAt': '2026-12-08T07:35:00.000Z', 'createdByName': 'Owner demo',
    });
    return state;
  }

  Future<Map<String, dynamic>?> _readRelationsDemo(
    String path, Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final state = _relationsDemoState;
    if (parts.first == 'fleets') return _readRelationsFleet(state, parts, query);
    if (parts.first == 'customers') return _readRelationsCustomer(state, parts, query);
    if (parts.first == 'jobs') return _readRelationsJob(state, parts);
    return null;
  }

  Map<String, dynamic>? _readRelationsFleet(
    _RelationsDemoState state, List<String> parts, Map<String, String>? query,
  ) {
    if (parts.length == 1) {
      final scope = _operationalScope(query?['shop_id'] ?? query?['shopId'])!['shopId'] as String;
      return {'fleets': state.fleets.where((row) => _inOperationalScope('${row['shopId']}', scope))
        .map((fleet) => _relationsFleetWithVehicles(state, fleet)).toList()};
    }
    final fleet = state.fleets.where((row) => row['id'] == parts[1]).firstOrNull;
    if (fleet == null) _relationsThrow(404, 'NOT_FOUND', 'Fleet account not found.');
    final scope = _operationalScope('${fleet['shopId']}')!['shopId'] as String;
    if (!_inOperationalScope('${fleet['shopId']}', scope)) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for this branch.');
    if (parts.length == 3 && parts[2] == 'vehicle-history') {
      return {
      'history': state.fleetUnlinks.where((event) => event['fleetId'] == fleet['id'])
        .map((event) => Map<String, dynamic>.from(event)).toList()
        ..sort((a, b) => '${b['unlinkedAt']}'.compareTo('${a['unlinkedAt']}')),
    };
    }
    if (parts.length == 3 && parts[2] == 'profile-history') {
      return {
      'history': state.fleetProfileHistory.where((event) => event['fleetId'] == fleet['id'])
        .map((event) => Map<String, dynamic>.from(event)).toList()
        ..sort((a, b) => (b['revision'] as int).compareTo(a['revision'] as int)),
    };
    }
    if (parts.length == 3 && parts[2] == 'profile') {
      return {
      'fleet': Map<String, dynamic>.from(fleet),
    };
    }
    if (parts.length == 3 && parts[2] == 'manual-notes') {
      final notes = state.fleetNotes.where((row) => row['fleetId'] == fleet['id'] && row['action'] == 'RECORD').toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
      return {'notes': notes.map((row) {
        final voidEvent = state.fleetNotes.where((event) => event['action'] == 'VOID' && event['reversesId'] == row['id']).firstOrNull;
        return {...Map<String, dynamic>.from(row), 'voidId': voidEvent?['id'],
          'voidReason': voidEvent?['note'], 'voidAt': voidEvent?['createdAt'], 'voidByName': voidEvent?['createdByName']};
      }).take(200).toList()};
    }
    if (parts.length == 3 && parts[2] == 'contacts') {
      return {
      'contacts': state.fleetContacts.where((row) => row['fleetId'] == fleet['id'])
        .map((row) => Map<String, dynamic>.from(row)).toList()
        ..sort((a, b) => '${a['contactName']}'.compareTo('${b['contactName']}')),
    };
    }
    if (parts.length == 5 && parts[2] == 'contacts' && parts[4] == 'history') {
      final contact = state.fleetContacts.where((row) => row['fleetId'] == fleet['id'] && row['id'] == parts[3]).firstOrNull;
      if (contact == null) _relationsThrow(404, 'NOT_FOUND', 'Fleet contact not found.');
      return {'history': state.fleetContactHistory.where((row) => row['contactId'] == parts[3])
        .map((row) => Map<String, dynamic>.from(row)).toList()
        ..sort((a, b) => (b['revision'] as int).compareTo(a['revision'] as int))};
    }
    return null;
  }

  Map<String, dynamic> _relationsFleetWithVehicles(
    _RelationsDemoState state, Map<String, dynamic> fleet,
  ) {
    final links = state.fleetLinks.where((row) => row['fleetId'] == fleet['id']).toList();
    final vehicles = <Map<String, dynamic>>[];
    for (final link in links) {
      final jobs = _visibleDemoJobs(_jobs).where((job) => job.shopId == fleet['shopId'] &&
        _relationsPlate(job.registrationDisplay) == _relationsPlate('${link['registration']}')).toList();
      if (jobs.isEmpty) continue;
      jobs.sort((a, b) => b.businessDate.compareTo(a.businessDate));
      final latest = jobs.first;
      vehicles.add({'id': _relationsVehicleId('${fleet['shopId']}', '${link['registration']}'),
        'linkId': link['linkId'], 'registration': latest.registrationDisplay,
        'makeModel': latest.makeModel, 'segment': latest.segment, 'linkedAt': link['linkedAt'],
        'linkedByName': link['linkedByName'], 'serviceVisits': jobs.length,
        'lastServiceDate': latest.businessDate});
    }
    return {...Map<String, dynamic>.from(fleet), 'vehicles': vehicles};
  }

  Map<String, dynamic>? _readRelationsCustomer(
    _RelationsDemoState state, List<String> parts, Map<String, String>? query,
  ) {
    if (parts.length != 3 || !const {'contact', 'contact-check-history', 'communication-preferences'}.contains(parts[2])) return null;
    final scope = _relationsSelectedShop(query?['shop_id']);
    final customer = _relationsFindCustomer(parts[1], scope);
    if (customer == null) _relationsThrow(404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    final key = '$scope|${parts[1]}';
    if (parts[2] == 'communication-preferences') {
      return {
      'preference': Map<String, dynamic>.from(state.preferences[key] ?? _relationsDefaultPreference()),
    };
    }
    final contact = state.customerContacts[key];
    if (contact == null && _relationsCustomerJobs(parts[1], scope).isEmpty) {
      _relationsThrow(404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
    }
    if (parts[2] == 'contact-check-history') {
      return {
      'history': state.contactChecks.where((row) => row['customerId'] == parts[1] && row['shopId'] == scope)
        .map((row) => Map<String, dynamic>.from(row)).toList()
        ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}')),
    };
    }
    final checks = state.contactChecks.where((row) => row['customerId'] == parts[1] && row['shopId'] == scope).toList()
      ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}'));
    final latest = checks.firstOrNull;
    final number = contact?['phone'] as String? ?? '';
    final phoneRevision = contact?['phoneRevision'] as int?;
    final checked = number.isNotEmpty && latest?['action'] == 'CONFIRM' && latest?['phoneRevision'] == phoneRevision;
    final directoryPhone = contact?['phoneLast4'];
    return {'contact': {
      'customerId': parts[1], 'customerName': customer['name'] ?? '', 'shopId': scope,
      'phone': number.isEmpty ? null : number, 'phoneLast4': contact?['phoneLast4'],
      'directoryPhoneLast4': directoryPhone, 'revision': contact?['revision'] ?? 0,
      'phoneRevision': phoneRevision,
      'latestCheck': latest == null ? null : Map<String, dynamic>.from(latest), 'checked': checked,
    }};
  }

  Map<String, dynamic>? _readRelationsJob(_RelationsDemoState state, List<String> parts) {
    if (parts.length < 3 || parts[1].isEmpty) return null;
    final job = _jobs.where((row) => row.id == parts[1]).firstOrNull;
    if (job == null) _relationsThrow(404, 'NOT_FOUND', 'Job not found.');
    final scope = _operationalScope(job.shopId)!['shopId'] as String;
    if (!_inOperationalScope(job.shopId, scope)) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for this branch.');
    if (parts[2] == 'communication-contact' && parts.length == 3) {
      final customerId = _relationsCustomerId(job.customerName, job.shopId);
      final contact = customerId == null ? null : state.customerContacts['${job.shopId}|$customerId'];
      final checks = state.contactChecks.where((row) => row['customerId'] == customerId && row['shopId'] == job.shopId).toList()
        ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}'));
      final latest = checks.firstOrNull;
      final phoneRevision = contact?['phoneRevision'];
      return {'contactStatus': {
        'phoneLast4': contact?['phoneLast4'], 'hasPhone': (contact?['phone'] as String? ?? '').isNotEmpty,
        'checked': (contact?['phone'] as String? ?? '').isNotEmpty && latest?['action'] == 'CONFIRM' && latest?['phoneRevision'] == phoneRevision,
        'lastAction': latest?['action'], 'lastCheckedAt': latest?['recordedAt'], 'lastCheckedBy': latest?['recordedByName'],
      }};
    }
    if (parts[2] == 'communication-preferences' && parts.length == 3) {
      final customerId = _relationsCustomerId(job.customerName, job.shopId);
      final key = '${job.shopId}|$customerId';
      return {'preference': Map<String, dynamic>.from(state.preferences[key] ?? _relationsDefaultPreference())};
    }
    if (parts[2] == 'communications' && parts.length == 3) {
      final rows = state.communications.where((row) => row['jobId'] == job.id && row['shopId'] == job.shopId).toList()
        ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}'));
      return {'communications': rows.map((row) {
        final voidEvent = state.communicationVoids.where((event) => event['communicationId'] == row['id']).firstOrNull;
        final estimate = job.estimates.where((item) => item['id'] == row['estimateRevisionId']).firstOrNull;
        return {...Map<String, dynamic>.from(row), 'estimateRevision': estimate?['revision'],
          'voidId': voidEvent?['id'], 'voidReason': voidEvent?['reason'],
          'voidBy': voidEvent?['recordedBy'], 'voidByName': voidEvent?['recordedByName'], 'voidAt': voidEvent?['recordedAt']};
      }).take(100).toList()};
    }
    if (parts[2] == 'warranties' && parts.length == 3) {
      return {'warranties': _relationsWarrantyRows(state, job)};
    }
    if (parts[2] == 'warranty-origins' && parts.length == 3) {
      final rows = <Map<String, dynamic>>[];
      for (final warranty in state.warranties.where((row) => row['shopId'] == job.shopId)) {
        final latest = state.warrantyLinks.where((row) => row['recordId'] == warranty['id']).lastOrNull;
        if (latest == null || latest['action'] != 'LINK' || latest['visitJobId'] != job.id) continue;
        final original = _jobs.where((row) => row.id == warranty['originalJobId']).firstOrNull;
        final outcome = state.warrantyOutcomes.where((row) => row['recordId'] == warranty['id'] && row['visitJobId'] == job.id &&
          state.warrantyOutcomeVoids.every((voidEvent) => voidEvent['outcomeId'] != row['id'])).lastOrNull;
        rows.add({'warrantyRecordId': warranty['id'], 'originalJobId': warranty['originalJobId'],
          'originalJobNumber': original?.jobNumber, 'originalBusinessDate': original?.businessDate,
          'note': warranty['note'], 'coverage': warranty['coverage'], 'reference': warranty['reference'],
          'linkEventId': latest['id'], 'linkNote': latest['note'], 'linkedAt': latest['createdAt'],
          'linkedByName': latest['createdByName'], 'visitOutcome': outcome?['outcome'],
          'visitOutcomeNote': outcome?['note'], 'visitOutcomeAt': outcome?['createdAt'],
          'visitOutcomeBy': outcome?['createdByName']});
      }
      return {'origins': rows};
    }
    if (parts[2] == 'warranties' && parts.length == 4 && parts[3] == 'visits') {
      final visits = _relationsLaterVisits(job);
      return {'visits': visits.map((visit) => {'id': visit.id, 'jobNumber': visit.jobNumber,
        'businessDate': visit.businessDate, 'stage': visit.stage, 'summary': visit.complaintSummary}).toList()};
    }
    if (parts[2] == 'warranties' && parts.length == 5 && parts[4] == 'cost-notes') {
      if (!_isOwner) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
      final record = state.warranties.where((row) => row['id'] == parts[3] && row['originalJobId'] == job.id && row['shopId'] == job.shopId).firstOrNull;
      if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found.');
      return {'costNotes': _relationsCostNotes(state, record)};
    }
    return null;
  }

  List<Map<String, dynamic>> _relationsWarrantyRows(_RelationsDemoState state, JobItem original) {
    final records = state.warranties.where((row) => row['originalJobId'] == original.id && row['shopId'] == original.shopId).toList()
      ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
    return records.map((record) {
      final links = state.warrantyLinks.where((row) => row['recordId'] == record['id']).toList();
      final latest = links.lastOrNull;
      final visit = latest?['visitJobId'] == null ? null : _jobs.where((row) => row.id == latest!['visitJobId']).firstOrNull;
      final history = links.reversed.map((event) {
        final linkedJob = event['visitJobId'] == null ? null : _jobs.where((row) => row.id == event['visitJobId']).firstOrNull;
        return {'warrantyRecordId': record['id'], 'id': event['id'], 'action': event['action'],
          'note': event['note'], 'createdAt': event['createdAt'], 'createdByName': event['createdByName'],
          'visitJobNumber': linkedJob?.jobNumber, 'visitDate': linkedJob?.businessDate};
      }).toList();
      final outcomes = state.warrantyOutcomes.where((row) => row['recordId'] == record['id']).toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
      final outcomeRows = outcomes.map((event) {
        final linkedJob = event['visitJobId'] == null ? null : _jobs.where((row) => row.id == event['visitJobId']).firstOrNull;
        final voidEvent = state.warrantyOutcomeVoids.where((row) => row['outcomeId'] == event['id']).firstOrNull;
        return {'warrantyRecordId': record['id'], 'id': event['id'], 'outcome': event['outcome'],
          'note': event['note'], 'createdAt': event['createdAt'], 'createdByName': event['createdByName'],
          'visitJobNumber': linkedJob?.jobNumber, 'visitDate': linkedJob?.businessDate,
          'voidId': voidEvent?['id'], 'voidReason': voidEvent?['reason'],
          'voidAt': voidEvent?['createdAt'], 'voidByName': voidEvent?['createdByName']};
      }).toList();
      return {...Map<String, dynamic>.from(record), 'originalJobNumber': original.jobNumber,
        'latestLinkEventId': latest?['id'], 'latestLinkAction': latest?['action'],
        'linkedVisitJobId': latest?['action'] == 'LINK' ? visit?.id : null,
        'linkedVisitJobNumber': latest?['action'] == 'LINK' ? visit?.jobNumber : null,
        'linkedVisitDate': latest?['action'] == 'LINK' ? visit?.businessDate : null,
        'linkHistory': history, 'outcomeHistory': outcomeRows};
    }).toList();
  }

  List<Map<String, dynamic>> _relationsCostNotes(_RelationsDemoState state, Map<String, dynamic> record) {
    final rows = state.warrantyCosts.where((row) => row['recordId'] == record['id']).toList()
      ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
    return rows.map((row) {
      final voidEvent = row['action'] == 'RECORD'
          ? state.warrantyCostVoids.where((event) => event['costId'] == row['id']).firstOrNull
          : null;
      final source = row['action'] == 'VOID'
          ? state.warrantyCosts.where((event) => event['id'] == row['reversesId']).firstOrNull : row;
      final visit = row['visitJobId'] == null ? null : _jobs.where((job) => job.id == row['visitJobId']).firstOrNull;
      return {'id': row['id'], 'action': row['action'], 'reversesId': row['reversesId'],
        'category': source?['category'] ?? row['category'], 'amountPaise': source?['amountPaise'] ?? row['amountPaise'],
        'note': row['note'], 'createdAt': row['createdAt'], 'createdByName': row['createdByName'],
        'visitJobNumber': visit?.jobNumber, 'isVoided': voidEvent == null ? 0 : 1};
    }).toList();
  }

  List<JobItem> _relationsLaterVisits(JobItem original) => _visibleDemoJobs(_jobs).where((job) =>
    job.shopId == original.shopId && _relationsPlate(job.registrationDisplay) == _relationsPlate(original.registrationDisplay) &&
    (job.businessDate.compareTo(original.businessDate) > 0 ||
      (job.businessDate == original.businessDate && job.jobNumber > original.jobNumber))).toList()
      ..sort((a, b) => b.businessDate.compareTo(a.businessDate));

  Future<Map<String, dynamic>?> _writeRelationsDemo(
    String path, Map<String, Object?> body, String key,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'fleets', 'customers', 'jobs'}.contains(parts.first)) return null;
    if (key.trim().isEmpty || key.length > 128) _relationsThrow(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    final state = _relationsDemoState;
    _relationsPreflightWrite(state, parts, body);
    final prior = _relationsReplay(state, path, body, key);
    if (prior != null) return prior;
    Map<String, dynamic>? response;
    if (parts.first == 'fleets') response = _writeRelationsFleet(state, parts, body);
    if (parts.first == 'customers') response = _writeRelationsCustomer(state, parts, body);
    if (parts.first == 'jobs') response = _writeRelationsJob(state, parts, body);
    if (response == null) return null;
    _relationsStoreWrite(state, path, body, key, response);
    return response;
  }

  Map<String, dynamic>? _writeRelationsFleet(
    _RelationsDemoState state, List<String> parts, Map<String, Object?> body,
  ) {
    if (parts.length == 1) {
      final shopId = _relationsText(body['shopId']);
      _relationsSelectedShop(shopId);
      final name = _relationsRequiredText(body['name'], 'Enter a fleet name.');
      final contact = _relationsRequiredText(body['contactName'], 'Enter a primary contact.');
      final phone = _relationsPhone(body['phone']?.toString() ?? '', optional: true);
      if (name.length < 2 || name.length > 100 || contact.length < 2 || contact.length > 100) _relationsThrow(400, 'VALIDATION_ERROR', 'Check the fleet contact and vehicle details.');
      if (state.fleets.any((row) => row['shopId'] == shopId && '${row['name']}'.toLowerCase() == name.toLowerCase())) _relationsThrow(409, 'CONFLICT', 'A fleet with this name already exists at the branch.');
      final registrations = (body['vehicleRegistrations'] as List<dynamic>? ?? const []).map((row) => '$row').toList();
      final normalized = registrations.map(_relationsPlate).toList();
      if (normalized.toSet().length != normalized.length) _relationsThrow(400, 'VALIDATION_ERROR', 'Vehicle registrations must be valid and unique.');
      final initialLinks = <Map<String, dynamic>>[];
      for (final registration in registrations) {
        final candidate = _relationsFindVehicle(registration, shopId);
        if (candidate == null) _relationsThrow(400, 'VALIDATION_ERROR', 'Every linked vehicle must already have a service record in this branch.');
        if (state.fleetLinks.any((row) => row['shopId'] == shopId && _relationsPlate('${row['registration']}') == normalized[registrations.indexOf(registration)])) {
          _relationsThrow(409, 'CONFLICT', '${candidate.registrationDisplay} is already linked to a fleet at this branch.');
        }
        initialLinks.add({'id': 'fleet_link_demo_${state.nextLink++}', 'linkId': 'fleet_link_demo_${state.nextLink - 1}',
          'fleetId': 'fleet_demo_${state.nextFleet}', 'shopId': shopId,
          'registration': candidate.registrationDisplay, 'linkedAt': _relationsNow(state), 'linkedByName': _relationsActorName});
      }
      final fleet = {'id': 'fleet_demo_${state.nextFleet++}', 'shopId': shopId, 'name': name,
        'contactName': contact, 'phone': phone, 'profileRevision': 0, 'createdAt': _relationsNow(state)};
      state.fleets.add(fleet);
      state.fleetLinks.addAll(initialLinks);
      return {'fleet': {...fleet, 'vehicles': initialLinks.map((row) => {
        'id': _relationsVehicleId(shopId, '${row['registration']}'), 'registration': row['registration']}).toList()}};
    }
    final fleet = state.fleets.where((row) => row['id'] == parts[1]).firstOrNull;
    if (fleet == null) _relationsThrow(404, 'NOT_FOUND', 'Fleet account not found.');
    _relationsWriteScope('${fleet['shopId']}');
    if (parts.length == 3 && parts[2] == 'profile') return _writeRelationsFleetProfile(state, fleet, body);
    if (parts.length == 3 && parts[2] == 'vehicles') {
      final candidate = _relationsFindVehicle('${body['registration'] ?? ''}', '${fleet['shopId']}');
      if (candidate == null) _relationsThrow(404, 'NOT_FOUND', 'Vehicle not found in this branch service history.');
      if (state.fleetLinks.any((row) => row['shopId'] == fleet['shopId'] && _relationsPlate('${row['registration']}') == _relationsPlate(candidate.registrationDisplay))) {
        _relationsThrow(409, 'CONFLICT', 'This vehicle is already linked to a fleet at this branch.');
      }
      final id = 'fleet_link_demo_${state.nextLink++}';
      final link = {'id': id, 'linkId': id, 'fleetId': fleet['id'], 'shopId': fleet['shopId'],
        'registration': candidate.registrationDisplay, 'linkedAt': _relationsNow(state), 'linkedByName': _relationsActorName};
      state.fleetLinks.add(link);
      return {'vehicle': {'id': _relationsVehicleId('${fleet['shopId']}', candidate.registrationDisplay),
        'registration': candidate.registrationDisplay, 'makeModel': candidate.makeModel,
        'fleetId': fleet['id'], 'shopId': fleet['shopId'], 'linkedAt': link['linkedAt']}};
    }
    if (parts.length == 5 && parts[2] == 'vehicles' && parts[4] == 'unlink') {
      final link = state.fleetLinks.where((row) => row['fleetId'] == fleet['id'] && row['linkId'] == parts[3]).firstOrNull;
      if (link == null) _relationsThrow(409, 'CONFLICT', 'This vehicle link has changed. Refresh the fleet.');
      final reason = _relationsRequiredText(body['reason'], 'Enter a reason for removing the link.');
      if (reason.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter reason for removing the link.');
      final vehicle = _relationsFindVehicle('${link['registration']}', '${fleet['shopId']}');
      final event = {'id': 'fleet_unlink_demo_${state.fleetUnlinks.length + 1}', 'linkId': link['linkId'],
        'fleetId': fleet['id'], 'shopId': fleet['shopId'], 'registration': link['registration'],
        'makeModel': vehicle?.makeModel ?? '', 'linkedAt': link['linkedAt'], 'linkedByName': link['linkedByName'],
        'reason': reason, 'unlinkedAt': _relationsNow(state), 'unlinkedByName': _relationsActorName};
      state.fleetLinks.remove(link);
      state.fleetUnlinks.add(event);
      return {'eventId': event['id'], 'linkId': link['linkId'], 'fleetId': fleet['id']};
    }
    if (parts.length == 3 && parts[2] == 'manual-notes') {
      final category = _relationsText(body['category']);
      final note = _relationsRequiredText(body['note'], 'Enter a manual fleet note.');
      if (!const {'COMMERCIAL_TERMS', 'INVOICE_RESPONSIBILITY'}.contains(category) || note.length > 1000) _relationsThrow(400, 'VALIDATION_ERROR', 'Choose a note category and enter the manual note.');
      final event = {'id': 'fleet_note_demo_${state.nextFleetNote++}', 'fleetId': fleet['id'],
        'shopId': fleet['shopId'], 'category': category, 'action': 'RECORD', 'reversesId': null,
        'note': note, 'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
      state.fleetNotes.add(event);
      return {'note': Map<String, dynamic>.from(event)};
    }
    if (parts.length == 5 && parts[2] == 'manual-notes' && parts[4] == 'void') {
      final record = state.fleetNotes.where((row) => row['id'] == parts[3] && row['fleetId'] == fleet['id'] && row['action'] == 'RECORD').firstOrNull;
      if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Manual fleet note not found.');
      if (state.fleetNotes.any((row) => row['action'] == 'VOID' && row['reversesId'] == record['id'])) _relationsThrow(409, 'CONFLICT', 'This manual note has already been corrected. Refresh the history.');
      final reason = _relationsRequiredText(body['reason'], 'Enter a reason for the correction.');
      if (reason.length > 500) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter correction reason.');
      final event = {'id': 'fleet_note_void_demo_${state.fleetNotes.length}', 'fleetId': fleet['id'],
        'shopId': fleet['shopId'], 'category': record['category'], 'action': 'VOID', 'reversesId': record['id'],
        'note': reason, 'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
      state.fleetNotes.add(event);
      return {'void': {'id': event['id'], 'noteId': record['id'], 'reason': reason,
        'createdAt': event['createdAt'], 'createdBy': _relationsActorName}};
    }
    if (parts.length == 3 && parts[2] == 'contacts') return _writeRelationsFleetContact(state, fleet, parts, body);
    if (parts.length == 5 && parts[2] == 'contacts' && parts[4] == 'update') return _writeRelationsFleetContact(state, fleet, parts, body);
    return null;
  }

  Map<String, dynamic> _writeRelationsFleetProfile(
    _RelationsDemoState state, Map<String, dynamic> fleet, Map<String, Object?> body,
  ) {
    final expected = _relationsInt(body['expectedRevision']);
    if (expected == null || expected != fleet['profileRevision']) _relationsThrow(409, 'CONFLICT', 'Fleet profile changed. Refresh before saving.');
    final name = _relationsRequiredText(body['name'], 'Enter a fleet name.');
    final contactName = _relationsRequiredText(body['contactName'], 'Enter a primary contact.');
    final phone = _relationsPhone(body['phone']?.toString() ?? '', optional: true);
    final reason = _relationsRequiredText(body['reason'], 'Enter a reason for the change.');
    if (name.length < 2 || name.length > 100 || contactName.length < 2 || contactName.length > 100 || reason.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Check the fleet name, contact, phone and reason.');
    if (state.fleets.any((row) => row['id'] != fleet['id'] && row['shopId'] == fleet['shopId'] && '${row['name']}'.toLowerCase() == name.toLowerCase())) _relationsThrow(409, 'CONFLICT', 'A fleet with this name already exists at the branch.');
    final before = {'name': fleet['name'], 'contactName': fleet['contactName'], 'phone': fleet['phone'] ?? ''};
    final after = {'name': name, 'contactName': contactName, 'phone': phone};
    final revision = expected + 1;
    fleet.addAll(after);
    fleet['profileRevision'] = revision;
    state.fleetProfileHistory.add({'id': 'fleet_profile_demo_${state.fleetProfileHistory.length + 1}',
      'fleetId': fleet['id'], 'shopId': fleet['shopId'], 'revision': revision,
      'previousJson': _relationsJson(before), 'updatedJson': _relationsJson(after), 'reason': reason,
      'createdAt': _relationsNow(state), 'actorName': _relationsActorName});
    return {'fleet': Map<String, dynamic>.from(fleet)};
  }

  Map<String, dynamic> _writeRelationsFleetContact(
    _RelationsDemoState state, Map<String, dynamic> fleet, List<String> parts, Map<String, Object?> body,
  ) {
    final editing = parts.length == 5;
    final current = editing ? state.fleetContacts.where((row) => row['id'] == parts[3] && row['fleetId'] == fleet['id']).firstOrNull : null;
    if (editing && current == null) _relationsThrow(404, 'NOT_FOUND', 'Fleet contact not found.');
    final name = _relationsRequiredText(body['contactName'], 'Enter a contact name.');
    final title = _relationsText(body['roleTitle']);
    final phone = _relationsPhone(body['phone']?.toString() ?? '', optional: true);
    final authorized = body['canAuthorizeWork'] == true;
    final authorizationNote = _relationsText(body['authorizationNote']);
    final active = editing ? body['active'] == true : true;
    if (name.length < 2 || name.length > 100 || title.length > 80 || authorizationNote.length > 300 ||
      (authorized && authorizationNote.trim().isEmpty) || (!active && authorized)) {
      _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a contact name and record authorization evidence when work authorization is active.');
    }
    if (editing) {
      final expected = _relationsInt(body['expectedRevision']);
      if (expected == null || expected != current!['revision']) _relationsThrow(409, 'CONFLICT', 'This contact changed. Reload the contact list.');
      if (current['active'] != 1) _relationsThrow(409, 'CONFLICT', 'Inactive contacts cannot be updated.');
    }
    final contact = editing ? current! : <String, dynamic>{
      'id': 'fleet_contact_demo_${state.nextFleetContact++}', 'fleetId': fleet['id'],
      'shopId': fleet['shopId'], 'revision': 0, 'createdAt': _relationsNow(state),
    };
    final beforeAuthorized = contact['canAuthorizeWork'] == 1;
    final oldRevision = _relationsInt(contact['revision']) ?? 0;
    contact.addAll({'contactName': name, 'roleTitle': title, 'phone': phone,
      'canAuthorizeWork': authorized ? 1 : 0, 'authorizationNote': authorized ? authorizationNote : '',
      'active': active ? 1 : 0, 'revision': oldRevision + 1});
    if (!editing) state.fleetContacts.add(contact);
    final action = !editing ? 'CREATE' : !active ? 'DEACTIVATE' : (beforeAuthorized && !authorized) ? 'REVOKE_AUTHORIZATION' : 'UPDATE';
    state.fleetContactHistory.add({'id': 'fleet_contact_event_demo_${state.fleetContactHistory.length + 1}',
      'fleetId': fleet['id'], 'contactId': contact['id'], 'shopId': fleet['shopId'],
      'action': action, 'revision': contact['revision'], 'snapshotJson': _relationsJson(_relationsContactSnapshot(contact)),
      'createdAt': _relationsNow(state), 'actorName': _relationsActorName});
    return {'contact': Map<String, dynamic>.from(contact)};
  }

  Map<String, dynamic>? _writeRelationsCustomer(
    _RelationsDemoState state, List<String> parts, Map<String, Object?> body,
  ) {
    if (parts.length != 3) return null;
    if (parts[2] == 'communication-preferences') {
      final shopId = _relationsWriteShop(body['shopId']);
      if (_relationsCustomerJobs(parts[1], shopId).isEmpty) _relationsThrow(404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
      final key = '$shopId|${parts[1]}';
      final current = state.preferences[key] ?? {
        ..._relationsDefaultPreference(), 'customerId': parts[1], 'shopId': shopId,
      };
      final expected = _relationsInt(body['expectedRevision']);
      if (expected == null || expected != current['revision']) _relationsThrow(409, 'CONFLICT', 'Preferences changed. Reload before saving.');
      final phone = _relationsEnum(body['phone'], const {'UNKNOWN', 'PREFERRED', 'OPTED_OUT'});
      final sms = _relationsEnum(body['sms'], const {'UNKNOWN', 'PREFERRED', 'OPTED_OUT'});
      final whatsapp = _relationsEnum(body['whatsapp'], const {'UNKNOWN', 'PREFERRED', 'OPTED_OUT'});
      final preference = {'customerId': parts[1], 'shopId': shopId, 'phone': phone, 'sms': sms,
        'whatsapp': whatsapp, 'revision': expected + 1, 'updatedBy': _relationsActorName, 'updatedAt': _relationsNow(state)};
      state.preferences[key] = preference;
      return {'preference': Map<String, dynamic>.from(preference)};
    }
    if (parts[2] == 'contact') {
      final shopId = _relationsWriteShop(body['shopId']);
      if (_relationsCustomerJobs(parts[1], shopId).isEmpty) _relationsThrow(404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
      final key = '$shopId|${parts[1]}';
      final current = state.customerContacts[key] ?? {'customerId': parts[1], 'shopId': shopId,
        'phone': '', 'phoneLast4': null, 'revision': 0, 'phoneRevision': null};
      final expected = _relationsInt(body['expectedRevision']);
      if (expected == null || expected != current['revision']) _relationsThrow(409, 'CONFLICT', 'The contact changed in another update. Reload it before saving again.');
      final phone = _relationsPhone(body['phone']?.toString() ?? '', optional: true, maxLength: 30);
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      final revision = expected + 1;
      final contact = {'customerId': parts[1], 'shopId': shopId, 'phone': phone,
        'phoneLast4': digits.isEmpty ? null : digits.substring(digits.length - 4),
        'revision': revision, 'phoneRevision': digits.isEmpty ? null : revision};
      state.customerContacts[key] = contact;
      return {'contact': {'customerId': parts[1], 'shopId': shopId, 'hasPhone': digits.isNotEmpty, 'revision': revision}};
    }
    if (parts[2] == 'contact-check') {
      final shopId = _relationsWriteShop(body['shopId']);
      if (_relationsCustomerJobs(parts[1], shopId).isEmpty) _relationsThrow(404, 'NOT_FOUND', 'Customer is not available in this branch directory.');
      final key = '$shopId|${parts[1]}';
      final contact = state.customerContacts[key];
      if (contact == null || '${contact['phone'] ?? ''}'.isEmpty) _relationsThrow(409, 'CONFLICT', 'Save a contact number before recording its check.');
      final expectedRevision = _relationsInt(body['expectedRevision']);
      final phoneRevision = _relationsInt(body['phoneRevision']);
      final latest = state.contactChecks.where((row) => row['customerId'] == parts[1] && row['shopId'] == shopId).toList()
        ..sort((a, b) => '${b['recordedAt']}'.compareTo('${a['recordedAt']}'));
      final latestId = latest.firstOrNull?['id'] ?? '';
      if (expectedRevision != contact['revision'] || phoneRevision != contact['phoneRevision'] ||
        '${body['expectedEventId'] ?? ''}' != latestId) {
        _relationsThrow(409, 'CONFLICT', 'The saved number or its check changed. Reload the contact.');
      }
      final action = _relationsEnum(body['action'], const {'CONFIRM', 'REVOKE'});
      final latestCheck = latest.firstOrNull;
      if (action == 'REVOKE' && (latestCheck?['action'] != 'CONFIRM' || latestCheck?['phoneRevision'] != phoneRevision)) {
        _relationsThrow(409, 'CONFLICT', 'There is no current staff check to clear. Reload the contact.');
      }
      if (action == 'CONFIRM' && latestCheck?['action'] == 'CONFIRM' && latestCheck?['phoneRevision'] == phoneRevision) {
        _relationsThrow(409, 'CONFLICT', 'This number already has a current staff check. Reload the contact.');
      }
      final note = _relationsRequiredText(body['note'], 'Enter how the contact was checked or why the check is cleared.');
      if (note.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter contact check note.');
      final check = {'id': 'contact_check_demo_${state.nextContactCheck++}', 'customerId': parts[1],
        'shopId': shopId, 'action': action, 'phoneRevision': phoneRevision, 'note': note,
        'recordedAt': _relationsNow(state), 'recordedByName': _relationsActorName};
      state.contactChecks.add(check);
      return {'check': {'id': check['id'], 'action': action, 'phoneRevision': phoneRevision, 'recordedAt': check['recordedAt']}};
    }
    return null;
  }

  Map<String, dynamic>? _writeRelationsJob(
    _RelationsDemoState state, List<String> parts, Map<String, Object?> body,
  ) {
    if (parts.length < 3) return null;
    final original = _jobs.where((row) => row.id == parts[1]).firstOrNull;
    if (original == null) _relationsThrow(404, 'NOT_FOUND', 'Job not found.');
    _relationsWriteScope(original.shopId);
    if (parts[2] == 'communications' && parts.length == 3) {
      final channel = _relationsEnum(body['channel'], const {'PHONE', 'SMS', 'WHATSAPP', 'OTHER'});
      final outcome = _relationsEnum(body['outcome'], const {'ATTEMPTED', 'SENT', 'REACHED', 'NO_ANSWER', 'DECLINED', 'OTHER'});
      final note = _relationsText(body['note']);
      if (note.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter communication outcome note.');
      final estimateId = body['estimateRevisionId']?.toString();
      final estimate = estimateId == null ? null : original.estimates.where((row) => row['id'] == estimateId).firstOrNull;
      if (estimateId != null && estimate == null) _relationsThrow(409, 'CONFLICT', 'That estimate does not belong to this job and branch. Reload the job.');
      final communication = {'id': 'communication_demo_${state.nextCommunication++}', 'jobId': original.id,
        'shopId': original.shopId, 'channel': channel, 'outcome': outcome, 'note': note,
        'recordedBy': _relationsActorName, 'recordedByName': _relationsActorName,
        'recordedAt': _relationsNow(state), 'estimateRevisionId': estimateId,
        'estimateRevision': estimate?['revision']};
      state.communications.add(communication);
      return {'communication': Map<String, dynamic>.from(communication)};
    }
    if (parts[2] == 'communications' && parts.length == 5 && parts[4] == 'void') {
      final existing = state.communications.where((row) => row['id'] == parts[3] && row['jobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
      if (existing == null) _relationsThrow(404, 'NOT_FOUND', 'Communication outcome not found.');
      if (state.communicationVoids.any((row) => row['communicationId'] == parts[3])) _relationsThrow(409, 'CONFLICT', 'This outcome has already been corrected. Refresh the history.');
      final reason = _relationsRequiredText(body['reason'], 'Enter a reason for the correction.');
      if (reason.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter correction reason.');
      final event = {'id': 'communication_void_demo_${state.communicationVoids.length + 1}',
        'communicationId': parts[3], 'jobId': original.id, 'shopId': original.shopId,
        'reason': reason, 'recordedBy': _relationsActorName, 'recordedByName': _relationsActorName,
        'recordedAt': _relationsNow(state)};
      state.communicationVoids.add(event);
      return {'void': Map<String, dynamic>.from(event)};
    }
    if (parts[2] == 'warranties' && parts.length == 3) {
      final note = _relationsRequiredText(body['note'], 'Enter the warranty note.');
      final coverage = _relationsRequiredText(body['coverage'], 'Enter coverage details.');
      final reference = _relationsText(body['reference']);
      if (note.length > 500 || coverage.length > 300 || reference.length > 120) _relationsThrow(400, 'VALIDATION_ERROR', 'Check the warranty note and coverage text length.');
      final record = {'id': 'warranty_demo_${state.nextWarranty++}', 'originalJobId': original.id,
        'shopId': original.shopId, 'note': note, 'coverage': coverage, 'reference': reference,
        'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
      state.warranties.add(record);
      return {'id': record['id'], 'originalJobId': original.id, 'originalJobNumber': original.jobNumber};
    }
    if (parts[2] == 'warranties' && parts.length == 4 && parts[3] == 'visits') return null;
    if (parts[2] == 'warranties' && parts.length == 5 && parts[4] == 'link') return _writeRelationsWarrantyLink(state, original, parts[3], body);
    if (parts[2] == 'warranties' && parts.length == 5 && parts[4] == 'outcomes') return _writeRelationsWarrantyOutcome(state, original, parts[3], body);
    if (parts[2] == 'warranties' && parts.length == 7 && parts[4] == 'outcomes' && parts[6] == 'void') return _writeRelationsWarrantyOutcomeVoid(state, original, parts[3], parts[5], body);
    if (parts[2] == 'warranties' && parts.length == 5 && parts[4] == 'cost-notes') return _writeRelationsWarrantyCost(state, original, parts[3], body);
    if (parts[2] == 'warranties' && parts.length == 7 && parts[4] == 'cost-notes' && parts[6] == 'void') return _writeRelationsWarrantyCostVoid(state, original, parts[3], parts[5], body);
    return null;
  }

  Map<String, dynamic> _writeRelationsWarrantyLink(
    _RelationsDemoState state, JobItem original, String recordId, Map<String, Object?> body,
  ) {
    final record = state.warranties.where((row) => row['id'] == recordId && row['originalJobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
    if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found for this job.');
    final events = state.warrantyLinks.where((row) => row['recordId'] == recordId).toList();
    final latest = events.lastOrNull;
    final expected = '${body['expectedEventId'] ?? ''}';
    if (expected != (latest?['id'] ?? '')) _relationsThrow(409, 'CONFLICT', 'The warranty link changed. Refresh the record before correcting it.');
    final action = _relationsEnum(body['action'], const {'LINK', 'UNLINK'});
    final note = _relationsText(body['note']);
    if (note.length > 300) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter link note.');
    JobItem? visit;
    if (action == 'LINK') {
      visit = _jobs.where((row) => row.id == body['visitJobId']).firstOrNull;
      if (visit == null || !_relationsIsLaterVisit(original, visit)) _relationsThrow(409, 'CONFLICT', 'That visit cannot be linked. Choose a later visit for the same vehicle at this branch.');
    } else if (latest == null || latest['action'] != 'LINK') {
      _relationsThrow(409, 'CONFLICT', 'There is no active visit link to remove.');
    }
    final event = {'id': 'warranty_link_demo_${state.nextWarrantyEvent++}', 'recordId': recordId,
      'shopId': original.shopId, 'action': action, 'visitJobId': action == 'LINK' ? visit!.id : null,
      'note': note, 'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
    state.warrantyLinks.add(event);
    return {'id': event['id'], 'warrantyRecordId': recordId, 'action': action};
  }

  Map<String, dynamic> _writeRelationsWarrantyOutcome(
    _RelationsDemoState state, JobItem original, String recordId, Map<String, Object?> body,
  ) {
    final record = state.warranties.where((row) => row['id'] == recordId && row['originalJobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
    if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found for this job.');
    final outcome = _relationsEnum(body['outcome'], const {'IN_PROGRESS', 'RESOLVED', 'REFERRED', 'UNRESOLVED'});
    final note = _relationsRequiredText(body['note'], 'Enter an outcome note.');
    if (note.length > 1000) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter outcome note.');
    final visitId = body['visitJobId']?.toString();
    final contextLinkId = body['contextLinkEventId']?.toString();
    if (contextLinkId != null && visitId == null) _relationsThrow(400, 'VALIDATION_ERROR', 'A linked visit is required for this outcome.');
    JobItem? visit;
    if (visitId != null) {
      visit = _jobs.where((row) => row.id == visitId).firstOrNull;
      if (visit == null || !_relationsIsLaterVisit(original, visit)) _relationsThrow(409, 'CONFLICT', 'Choose a later visit for the same vehicle at this branch.');
    }
    if (contextLinkId != null) {
      final latest = state.warrantyLinks.where((row) => row['recordId'] == recordId).lastOrNull;
      if (latest == null || latest['id'] != contextLinkId || latest['action'] != 'LINK' || latest['visitJobId'] != visitId) {
        _relationsThrow(409, 'CONFLICT', 'The warranty link changed. Refresh this visit before recording its outcome.');
      }
    }
    final entry = {'id': 'warranty_outcome_demo_${state.warrantyOutcomes.length + 1}', 'recordId': recordId,
      'shopId': original.shopId, 'visitJobId': visitId, 'contextLinkEventId': contextLinkId,
      'outcome': outcome, 'note': note, 'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
    state.warrantyOutcomes.add(entry);
    return {'id': entry['id'], 'warrantyRecordId': recordId, 'outcome': outcome, 'visitJobId': visitId};
  }

  Map<String, dynamic> _writeRelationsWarrantyOutcomeVoid(
    _RelationsDemoState state, JobItem original, String recordId, String outcomeId, Map<String, Object?> body,
  ) {
    final record = state.warranties.where((row) => row['id'] == recordId && row['originalJobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
    if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found.');
    final event = state.warrantyOutcomes.where((row) => row['id'] == outcomeId && row['recordId'] == recordId).firstOrNull;
    if (event == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty outcome not found.');
    if (state.warrantyOutcomeVoids.any((row) => row['outcomeId'] == outcomeId)) _relationsThrow(409, 'CONFLICT', 'This outcome has already been corrected. Refresh the history.');
    final reason = _relationsRequiredText(body['reason'], 'Enter a reason for the correction.');
    if (reason.length > 500) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter correction reason.');
    final correction = {'id': 'warranty_outcome_void_demo_${state.warrantyOutcomeVoids.length + 1}',
      'outcomeId': outcomeId, 'reason': reason, 'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
    state.warrantyOutcomeVoids.add(correction);
    return {'void': {'id': correction['id'], 'outcomeId': outcomeId, 'reason': reason,
      'recordedBy': _relationsActorName, 'recordedAt': correction['createdAt']}};
  }

  Map<String, dynamic> _writeRelationsWarrantyCost(
    _RelationsDemoState state, JobItem original, String recordId, Map<String, Object?> body,
  ) {
    if (!_isOwner) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
    final record = state.warranties.where((row) => row['id'] == recordId && row['originalJobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
    if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found.');
    final category = _relationsEnum(body['category'], const {'PARTS', 'LABOUR', 'OUTSIDE', 'OTHER'});
    final amount = _relationsInt(body['amountPaise']);
    final note = _relationsRequiredText(body['note'], 'Enter a cost observation note.');
    if (amount == null || amount < 1 || amount > 100000000 || note.length > 500) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a positive amount and a shorter note.');
    final visitId = body['visitJobId']?.toString();
    if (visitId != null) {
      final visit = _jobs.where((row) => row.id == visitId).firstOrNull;
      if (visit == null || !_relationsIsLaterVisit(original, visit)) _relationsThrow(409, 'CONFLICT', 'Choose a later visit for the same vehicle at this branch.');
    }
    final entry = {'id': 'warranty_cost_demo_${state.nextWarrantyCost++}', 'recordId': recordId,
      'shopId': original.shopId, 'action': 'RECORD', 'reversesId': null, 'category': category,
      'amountPaise': amount, 'note': note, 'visitJobId': visitId,
      'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
    state.warrantyCosts.add(entry);
    return {'id': entry['id']};
  }

  Map<String, dynamic> _writeRelationsWarrantyCostVoid(
    _RelationsDemoState state, JobItem original, String recordId, String costId, Map<String, Object?> body,
  ) {
    if (!_isOwner) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
    final record = state.warranties.where((row) => row['id'] == recordId && row['originalJobId'] == original.id && row['shopId'] == original.shopId).firstOrNull;
    if (record == null) _relationsThrow(404, 'NOT_FOUND', 'Warranty record not found.');
    final originalCost = state.warrantyCosts.where((row) => row['id'] == costId && row['recordId'] == recordId && row['action'] == 'RECORD').firstOrNull;
    if (originalCost == null) _relationsThrow(404, 'NOT_FOUND', 'Cost note not found.');
    if (state.warrantyCostVoids.any((row) => row['costId'] == costId)) _relationsThrow(409, 'CONFLICT', 'This note has already been voided. Refresh the history.');
    final reason = _relationsRequiredText(body['reason'], 'Enter a reason for the void.');
    if (reason.length > 500) _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a shorter correction reason.');
    final event = {'id': 'warranty_cost_void_demo_${state.warrantyCostVoids.length + 1}',
      'costId': costId, 'recordId': recordId, 'shopId': original.shopId, 'reason': reason,
      'createdAt': _relationsNow(state), 'createdByName': _relationsActorName};
    state.warrantyCostVoids.add(event);
    state.warrantyCosts.add({'id': event['id'], 'recordId': recordId, 'shopId': original.shopId,
      'action': 'VOID', 'reversesId': costId, 'category': originalCost['category'],
      'amountPaise': originalCost['amountPaise'], 'note': reason, 'visitJobId': originalCost['visitJobId'],
      'createdAt': event['createdAt'], 'createdByName': _relationsActorName});
    return {'id': event['id']};
  }

  // Permission helpers distinguish owner-wide reads from writes: writes must
  // always resolve to one branch, matching the connected API's shop scope.
  String _relationsSelectedShop(String? raw) {
    final shop = _operationalScope(raw)!['shopId'] as String;
    if (shop == 'all') _relationsThrow(400, 'VALIDATION_ERROR', 'Select one branch for this customer record.');
    return shop;
  }

  String _relationsWriteShop(Object? raw) {
    final value = _relationsText(raw);
    if (value.isEmpty) _relationsThrow(400, 'VALIDATION_ERROR', 'Select a branch.');
    final scope = _operationalScope(value)!['shopId'] as String;
    if (scope == 'all') _relationsThrow(400, 'VALIDATION_ERROR', 'Select one branch for this write.');
    return scope;
  }

  String _relationsWriteScope(String raw) {
    final scope = _operationalScope(raw)!['shopId'] as String;
    if (scope == 'all' || scope != raw) _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Access denied for this branch.');
    return scope;
  }

  void _relationsPreflightWrite(
    _RelationsDemoState state, List<String> parts, Map<String, Object?> body,
  ) {
    if (parts.first == 'fleets') {
      if (parts.length == 1) {
        _relationsWriteShop(body['shopId']);
      } else {
        final fleet = state.fleets.where((row) => row['id'] == parts[1]).firstOrNull;
        if (fleet != null) _relationsWriteScope('${fleet['shopId']}');
      }
    } else if (parts.first == 'customers') {
      if (parts.length >= 3) _relationsWriteShop(body['shopId']);
    } else if (parts.first == 'jobs') {
      final job = _jobs.where((row) => row.id == (parts.length > 1 ? parts[1] : '')).firstOrNull;
      if (job != null) _relationsWriteScope(job.shopId);
      if (parts.length >= 5 && parts[2] == 'warranties' && parts[4] == 'cost-notes' && !_isOwner) {
        _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
      }
      if (parts.length >= 7 && parts[2] == 'warranties' && parts[4] == 'cost-notes' && !_isOwner) {
        _relationsThrow(403, 'BRANCH_FORBIDDEN', 'Owner access is required.');
      }
    }
  }

  Map<String, dynamic>? _relationsFindCustomer(String customerId, String shopId) =>
      _directoryCustomers(_visibleDemoJobs(_jobs)).where((row) => row['id'] == customerId && row['shopId'] == shopId).firstOrNull;

  List<JobItem> _relationsCustomerJobs(String customerId, String shopId) {
    final customer = _relationsFindCustomer(customerId, shopId);
    if (customer == null) return const [];
    return _visibleDemoJobs(_jobs).where((job) => job.shopId == shopId && job.customerName == customer['name']).toList();
  }

  String? _relationsCustomerId(String customerName, String shopId) => _directoryCustomers(_visibleDemoJobs(_jobs))
      .where((row) => row['shopId'] == shopId && row['name'] == customerName).firstOrNull?['id'] as String?;

  String _relationsVehicleId(String shopId, String registration) => _directoryVehicles(_visibleDemoJobs(_jobs))
      .where((row) => row['shopId'] == shopId && _relationsPlate('${row['registrationDisplay']}') == _relationsPlate(registration))
      .firstOrNull?['id'] as String? ?? 'demo-vehicle-$shopId-${_relationsPlate(registration)}';

  JobItem? _relationsFindVehicle(String registration, String shopId) {
    final normalized = _relationsPlate(registration);
    return _visibleDemoJobs(_jobs).where((job) => job.shopId == shopId && _relationsPlate(job.registrationDisplay) == normalized).firstOrNull;
  }

  bool _relationsIsLaterVisit(JobItem original, JobItem visit) =>
      _visibleDemoJobs(_jobs).any((job) => job.id == visit.id) &&
      visit.shopId == original.shopId && _relationsPlate(visit.registrationDisplay) == _relationsPlate(original.registrationDisplay) &&
      (visit.businessDate.compareTo(original.businessDate) > 0 ||
        (visit.businessDate == original.businessDate && visit.jobNumber > original.jobNumber));

  String get _relationsActorName => _isOwner ? 'Owner demo' : 'Service advisor';
  String get _relationsActorKey => _isOwner ? 'owner' : 'manager';

  Map<String, dynamic> _relationsDefaultPreference() => {
    'phone': 'UNKNOWN', 'sms': 'UNKNOWN', 'whatsapp': 'UNKNOWN', 'revision': 0,
    'updatedBy': null, 'updatedAt': null,
  };

  String _relationsNow(_RelationsDemoState state) => DateTime.utc(2026, 12, 12, 6)
      .add(Duration(seconds: ++state.tick)).toIso8601String();

  Map<String, dynamic>? _relationsReplay(
    _RelationsDemoState state, String path, Map<String, Object?> body, String key,
  ) {
    final prior = state.writes['$_relationsActorKey|$path|$key'];
    if (prior == null) return null;
    if (prior['request'] != _canonicalDemoValue(body)) _relationsThrow(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    return Map<String, dynamic>.from(prior['response'] as Map<String, dynamic>);
  }

  void _relationsStoreWrite(
    _RelationsDemoState state, String path, Map<String, Object?> body, String key, Map<String, dynamic> response,
  ) {
    state.writes['$_relationsActorKey|$path|$key'] = {'request': _canonicalDemoValue(body), 'response': Map<String, dynamic>.from(response)};
  }

  String _relationsText(Object? value) => value?.toString().trim() ?? '';

  String _relationsRequiredText(Object? value, String message) {
    final result = _relationsText(value);
    if (result.isEmpty) _relationsThrow(400, 'VALIDATION_ERROR', message);
    return result;
  }

  int? _relationsInt(Object? value) => value is num ? value.toInt() : int.tryParse('$value');

  String _relationsEnum(Object? value, Set<String> allowed) {
    final text = _relationsText(value);
    if (!allowed.contains(text)) _relationsThrow(400, 'VALIDATION_ERROR', 'Choose a valid option.');
    return text;
  }

  String _relationsPhone(String value, {required bool optional, int maxLength = 20}) {
    final phone = value.trim();
    if (phone.isEmpty && optional) return '';
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final pattern = maxLength == 30 ? RegExp(r'^[+0-9().\-\s]+$') : RegExp(r'^\+?[0-9 ()-]+$');
    final plusCount = RegExp(r'\+').allMatches(phone).length;
    if (phone.length > maxLength || !pattern.hasMatch(phone) || digits.length < 7 || digits.length > 15 ||
      plusCount > 1 || (plusCount == 1 && !phone.startsWith('+'))) {
      _relationsThrow(400, 'VALIDATION_ERROR', 'Enter a valid phone number or leave the contact blank.');
    }
    return phone;
  }

  String _relationsPlate(String value) => value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

  Never _relationsThrow(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);
}

Map<String, Object?> _relationsContactSnapshot(Map<String, dynamic> contact) => {
  'contactName': contact['contactName'], 'roleTitle': contact['roleTitle'], 'phone': contact['phone'],
  'canAuthorizeWork': contact['canAuthorizeWork'] == 1, 'authorizationNote': contact['authorizationNote'],
  'active': contact['active'] == 1,
};

String _relationsJson(Object? value) {
  if (value == null) return 'null';
  if (value is String) {
    final escaped = value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')
      .replaceAll('\n', '\\n').replaceAll('\r', '\\r').replaceAll('\t', '\\t');
    return '"$escaped"';
  }
  if (value is bool || value is num) return '$value';
  if (value is Map) {
    final entries = value.entries.map((entry) => '${_relationsJson('${entry.key}')}:${_relationsJson(entry.value)}').join(',');
    return '{$entries}';
  }
  if (value is Iterable) return '[${value.map(_relationsJson).join(',')}]';
  return _relationsJson('$value');
}
