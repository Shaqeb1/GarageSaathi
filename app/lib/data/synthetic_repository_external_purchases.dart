part of 'synthetic_repository.dart';

final Expando<_ExternalPurchaseDemoState> _externalPurchaseDemoStates =
    Expando<_ExternalPurchaseDemoState>();

class _ExternalPurchaseDemoState {
  int nextPurchase = 1;
  int nextSettlement = 1;
  final Map<String, Map<String, Object?>> writes = {};
  final Map<String, List<Map<String, dynamic>>> settlementsByPurchase = {};
}

extension _ExternalPurchaseDemoRepository on SyntheticWorkshopRepository {
  _ExternalPurchaseDemoState get _externalPurchaseDemoState =>
      _externalPurchaseDemoStates[this] ??= _seedExternalPurchaseDemo();

  _ExternalPurchaseDemoState _seedExternalPurchaseDemo() {
    final state = _ExternalPurchaseDemoState();
    for (final purchase in _externalPurchases) {
      state.settlementsByPurchase[purchase.id] = <Map<String, dynamic>>[];
    }
    return state;
  }

  /// Erased alongside the other synthetic domain stores after demo reset.
  void _resetExternalPurchaseDemo() =>
      _externalPurchaseDemoStates[this] = null;

  Future<Map<String, dynamic>?> _readExternalPurchasesDemo(
    String path,
    Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || parts.first != 'external-purchases') return null;
    final state = _externalPurchaseDemoState;
    final requestedShop = query?['shop_id'] ?? query?['shopId'];
    final scope = _operationalScope(requestedShop)!['shopId'] as String;

    if (parts.length == 1) {
      return {
        'purchases': _externalPurchases
            .where((purchase) => _inOperationalScope(purchase.shopId, scope))
            .map((purchase) => _externalPurchaseJson(purchase))
            .toList(),
      };
    }

    final purchase = _externalPurchaseById(parts[1]);
    if (!_inOperationalScope(purchase.shopId, scope)) {
      _externalPurchaseError(
        403,
        'BRANCH_FORBIDDEN',
        'Access denied for this purchase.',
      );
    }
    if (parts.length == 2) {
      return {'purchase': _externalPurchaseJson(purchase)};
    }
    if (parts.length == 3 && parts[2] == 'settlements') {
      if (!_isOwner) {
        _externalPurchaseError(
          403,
          'BRANCH_FORBIDDEN',
          'Only the owner can review vendor settlement history.',
        );
      }
      final rows = state.settlementsByPurchase[purchase.id] ?? const [];
      return {'settlements': rows.map(_externalPurchaseCopy).toList()};
    }
    _externalPurchaseError(404, 'NOT_FOUND', 'Purchase route not found.');
  }

  Future<Map<String, dynamic>?> _writeExternalPurchasesDemo(
    String path,
    Map<String, Object?> body,
    String idempotencyKey,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || parts.first != 'external-purchases') return null;
    if (idempotencyKey.trim().isEmpty || idempotencyKey.length > 128) {
      _externalPurchaseError(
        400,
        'MISSING_IDEMPOTENCY_KEY',
        'A request key is required.',
      );
    }
    if (!_isOwner) {
      _externalPurchaseError(
        403,
        'BRANCH_FORBIDDEN',
        parts.length == 1
            ? 'Only the owner can record external purchases.'
            : 'Only the owner can settle vendor credit.',
      );
    }

    final state = _externalPurchaseDemoState;
    final request = '$path|${_canonicalDemoValue(body)}';
    final previous = state.writes[idempotencyKey];
    if (previous != null) {
      if (previous['request'] != request) {
        _externalPurchaseError(
          409,
          'IDEMPOTENCY_CONFLICT',
          'This request key was already used with different details.',
        );
      }
      return Map<String, dynamic>.from(previous['response'] as Map);
    }

    Map<String, dynamic> response;
    if (parts.length == 1) {
      response = _createExternalPurchaseDemo(state, body);
    } else if (parts.length == 3 && parts[2] == 'settlements') {
      response = _settleExternalPurchaseDemo(state, parts[1], body);
    } else {
      _externalPurchaseError(404, 'NOT_FOUND', 'Purchase action not found.');
    }
    state.writes[idempotencyKey] = {
      'request': request,
      'response': Map<String, dynamic>.from(response),
    };
    return response;
  }

  Map<String, dynamic> _createExternalPurchaseDemo(
    _ExternalPurchaseDemoState state,
    Map<String, Object?> body,
  ) {
    final shopId = _externalPurchaseText(body['shopId'], 'branch', max: 80);
    final scope = _operationalScope(shopId)!['shopId'] as String;
    if (scope == 'all') {
      _externalPurchaseError(
        400,
        'VALIDATION_ERROR',
        'Choose a branch for the external purchase.',
      );
    }
    final jobPlate = _externalPurchaseText(
      body['jobPlate'],
      'vehicle registration',
      max: 18,
    ).toUpperCase();
    final partName = _externalPurchaseText(body['partName'], 'part name', max: 120);
    final vendorName = _externalPurchaseText(body['vendorName'], 'vendor', max: 120);
    final buyerName = _externalPurchaseText(body['buyerName'], 'buyer', max: 80);
    final conditionTag = body['conditionTag'];
    if (conditionTag is! String ||
        !const {
          'GENUINE_OEM',
          'OES_AFTERMARKET',
          'USED_SECOND_HAND',
        }.contains(conditionTag)) {
      _externalPurchaseError(
        400,
        'VALIDATION_ERROR',
        'Choose a supported part condition.',
      );
    }
    final paymentStatus = body['paymentStatus'];
    if (paymentStatus is! String ||
        !const {'PAID_CASH', 'PAID_UPI', 'VENDOR_UDHAR'}
            .contains(paymentStatus)) {
      _externalPurchaseError(
        400,
        'VALIDATION_ERROR',
        'Choose a supported vendor payment status.',
      );
    }
    final costPaise = _externalPurchaseInt(
      body['costPaise'],
      'purchase cost',
      min: 1,
      max: 100000000,
    );
    final billPricePaise = _externalPurchaseInt(
      body['billPricePaise'],
      'customer price',
      min: 0,
      max: 100000000,
    );
    final warrantyNote = _externalPurchaseText(
      body['warrantyNote'] ?? '',
      'warranty note',
      max: 200,
      required: false,
    );

    final register = _registers[shopId];
    if (register == null) {
      _externalPurchaseError(404, 'NOT_FOUND', 'Cash register not found.');
    }
    if (paymentStatus == 'PAID_CASH' && register.closedAt != null) {
      _externalPurchaseError(
        409,
        'CONFLICT',
        'The cash register is closed. Reopen it before recording a cash purchase.',
      );
    }

    final id = 'external_purchase_demo_${state.nextPurchase++}';
    final createdAt = _demoNow();
    final purchase = ExternalPurchaseItem(
      id: id,
      shopId: shopId,
      jobPlate: jobPlate,
      partName: partName,
      vendorName: vendorName,
      conditionTag: conditionTag,
      buyerName: buyerName,
      billPricePaise: billPricePaise,
      paymentStatus: paymentStatus,
      costPaise: costPaise,
      warrantyNote: warrantyNote.isEmpty ? null : warrantyNote,
      vendorDuePaise: paymentStatus == 'VENDOR_UDHAR' ? costPaise : null,
    );
    _externalPurchases.insert(0, purchase);
    state.settlementsByPurchase[id] = <Map<String, dynamic>>[];
    if (paymentStatus == 'PAID_CASH') {
      _recordExternalPurchaseCashOutflow(
        purchase,
        costPaise,
        'External part: $partName',
        createdAt,
      );
    }
    return {'id': id};
  }

  Map<String, dynamic> _settleExternalPurchaseDemo(
    _ExternalPurchaseDemoState state,
    String purchaseId,
    Map<String, Object?> body,
  ) {
    final purchase = _externalPurchaseById(purchaseId);
    final duePaise = purchase.vendorDuePaise ?? 0;
    if (purchase.paymentStatus != 'VENDOR_UDHAR' || duePaise <= 0) {
      _externalPurchaseError(
        409,
        'CONFLICT',
        'This purchase has no outstanding vendor credit.',
      );
    }
    final amountPaise = _externalPurchaseInt(
      body['amountPaise'],
      'settlement amount',
      min: 1,
      max: 100000000,
    );
    if (amountPaise > duePaise) {
      _externalPurchaseError(
        409,
        'CONFLICT',
        'Settlement exceeds the outstanding vendor balance.',
      );
    }
    final mode = body['mode'];
    if (mode is! String || !const {'CASH', 'UPI'}.contains(mode)) {
      _externalPurchaseError(400, 'VALIDATION_ERROR', 'Choose cash or UPI.');
    }
    final reference = _externalPurchaseText(
      body['reference'] ?? '',
      'payment reference',
      max: 100,
      required: false,
    );

    final register = _registers[purchase.shopId];
    if (register == null) {
      _externalPurchaseError(404, 'NOT_FOUND', 'Cash register not found.');
    }
    if (mode == 'CASH' && register.closedAt != null) {
      _externalPurchaseError(
        409,
        'CONFLICT',
        'The cash register is closed. Reopen it before recording a cash settlement.',
      );
    }

    final now = _demoNow();
    final dueAfterPayment = duePaise - amountPaise;
    final updated = _copyExternalPurchase(
      purchase,
      paymentStatus: dueAfterPayment == 0
          ? (mode == 'CASH' ? 'PAID_CASH' : 'PAID_UPI')
          : 'VENDOR_UDHAR',
      vendorDuePaise: dueAfterPayment,
    );
    final index = _externalPurchases.indexWhere((row) => row.id == purchaseId);
    _externalPurchases[index] = updated;

    final settlement = <String, dynamic>{
      'id': 'vendor_settlement_demo_${state.nextSettlement++}',
      'purchaseId': purchaseId,
      'shopId': purchase.shopId,
      'amountPaise': amountPaise,
      'mode': mode,
      'reference': reference,
      'businessDate': register.businessDate,
      'createdAt': now,
      'createdByName': 'Owner demo',
    };
    state.settlementsByPurchase
        .putIfAbsent(purchaseId, () => <Map<String, dynamic>>[])
        .insert(0, settlement);
    if (mode == 'CASH') {
      _recordExternalPurchaseCashOutflow(
        purchase,
        amountPaise,
        'Vendor payment: ${purchase.partName}',
        now,
      );
    }
    return {'id': settlement['id']};
  }

  void _recordExternalPurchaseCashOutflow(
    ExternalPurchaseItem purchase,
    int amountPaise,
    String description,
    String recordedAt,
  ) {
    final register = _registers[purchase.shopId];
    if (register == null) {
      _externalPurchaseError(404, 'NOT_FOUND', 'Cash register not found.');
    }
    if (register.closedAt != null) {
      _externalPurchaseError(
        409,
        'CONFLICT',
        'The cash register is closed. Reopen it before recording a cash outflow.',
      );
    }
    _registers[purchase.shopId] = register.copyWith(
      cashExpensesPaise: register.cashExpensesPaise + amountPaise,
    );
    final cashExpenses = _operationalState.cashExpenses;
    cashExpenses.add({
      'id': 'external-cash-expense-${cashExpenses.length + 1}',
      'shopId': purchase.shopId,
      'businessDate': register.businessDate,
      'kind': 'EXPENSE',
      'amountPaise': amountPaise,
      'count': 1,
      'description': description,
      'recordedAt': recordedAt,
      'recordedBy': 'Owner demo',
    });
  }

  ExternalPurchaseItem _externalPurchaseById(String id) {
    final purchase = _externalPurchases.where((row) => row.id == id).firstOrNull;
    if (purchase == null) {
      _externalPurchaseError(404, 'NOT_FOUND', 'Purchase not found.');
    }
    return purchase;
  }

  ExternalPurchaseItem _copyExternalPurchase(
    ExternalPurchaseItem purchase, {
    String? paymentStatus,
    int? vendorDuePaise,
  }) =>
      ExternalPurchaseItem(
        id: purchase.id,
        shopId: purchase.shopId,
        jobPlate: purchase.jobPlate,
        partName: purchase.partName,
        vendorName: purchase.vendorName,
        conditionTag: purchase.conditionTag,
        buyerName: purchase.buyerName,
        billPricePaise: purchase.billPricePaise,
        paymentStatus: paymentStatus ?? purchase.paymentStatus,
        costPaise: purchase.costPaise,
        warrantyNote: purchase.warrantyNote,
        vendorDuePaise: vendorDuePaise ?? purchase.vendorDuePaise,
      );

  Map<String, dynamic> _externalPurchaseJson(ExternalPurchaseItem purchase) => {
        'id': purchase.id,
        'shopId': purchase.shopId,
        'jobPlate': purchase.jobPlate,
        'partName': purchase.partName,
        'vendorName': purchase.vendorName,
        'conditionTag': purchase.conditionTag,
        'buyerName': purchase.buyerName,
        'billPricePaise': purchase.billPricePaise,
        'paymentStatus': purchase.paymentStatus,
        'costPaise': _isOwner ? purchase.costPaise : null,
        'warrantyNote': purchase.warrantyNote,
        'vendorDuePaise': _isOwner ? purchase.vendorDuePaise : null,
      };

  Map<String, dynamic> _externalPurchaseCopy(Map<String, dynamic> row) =>
      Map<String, dynamic>.from(row);

  String _externalPurchaseText(
    Object? raw,
    String label, {
    int max = 200,
    bool required = true,
  }) {
    if (raw is! String) {
      _externalPurchaseError(400, 'VALIDATION_ERROR', 'Enter a valid $label.');
    }
    final value = raw.trim();
    if ((required && value.isEmpty) || value.length > max) {
      _externalPurchaseError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return value;
  }

  int _externalPurchaseInt(
    Object? raw,
    String label, {
    required int min,
    required int max,
  }) {
    if (raw is! int || raw < min || raw > max) {
      _externalPurchaseError(
        400,
        'VALIDATION_ERROR',
        'Enter a valid $label.',
      );
    }
    return raw;
  }

  Never _externalPurchaseError(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);
}
