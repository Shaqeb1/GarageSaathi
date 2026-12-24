part of 'synthetic_repository.dart';

final Expando<_SalesDemoState> _salesDemoStates = Expando<_SalesDemoState>();

const _salesDemoSegments = {
  'TWO_WHEELER',
  'HATCHBACK',
  'SEDAN',
  'COMPACT_SUV',
  'SUV_7',
  'LUXURY',
};

class _SalesDemoState {
  final List<Map<String, dynamic>> sales = [];
  final Map<String, List<Map<String, dynamic>>> paymentsBySale = {};
  final Map<String, List<Map<String, dynamic>>> returnsBySale = {};
  final List<Map<String, dynamic>> washCatalog = [];
  final Map<String, Map<String, dynamic>> completedWrites = {};
  final Map<String, int> nextSaleNumberByShop = {};
  int nextLine = 0;
  int nextReceipt = 0;
  int nextReturn = 0;
  int nextCatalogItem = 0;
  int clockTick = 0;
}

extension _SyntheticSalesRepository on SyntheticWorkshopRepository {
  _SalesDemoState get _salesDemoState =>
      _salesDemoStates[this] ??= _seedSalesDemo();

  _SalesDemoState _seedSalesDemo() {
    final state = _SalesDemoState();

    Map<String, dynamic> line({
      required String id,
      required String itemId,
      required String sku,
      required String name,
      required String unit,
      required int quantityMilli,
      required int returnedMilli,
      required int unitPricePaise,
    }) => {
      'id': id,
      'itemId': itemId,
      'sku': sku,
      'name': name,
      'unit': unit,
      'quantityMilli': quantityMilli,
      'returnedMilli': returnedMilli,
      'unitPricePaise': unitPricePaise,
      'lineTotalPaise': _roundSalesLine(quantityMilli, unitPricePaise),
    };

    final firstLines = [
      line(
        id: 'demo-sale-line-48-filter',
        itemId: 'stk_3',
        sku: 'OF-MGP',
        name: 'Oil filter',
        unit: 'pcs',
        quantityMilli: 2000,
        returnedMilli: 1000,
        unitPricePaise: 32000,
      ),
      line(
        id: 'demo-sale-line-48-oil',
        itemId: 'stk_2',
        sku: 'OIL-0W20',
        name: '0W-20 engine oil',
        unit: 'L',
        quantityMilli: 1000,
        returnedMilli: 0,
        unitPricePaise: 95000,
      ),
    ];
    final secondLines = [
      line(
        id: 'demo-sale-line-47-filter',
        itemId: 'stk_3',
        sku: 'OF-MGP',
        name: 'Oil filter',
        unit: 'pcs',
        quantityMilli: 1000,
        returnedMilli: 0,
        unitPricePaise: 32000,
      ),
    ];
    final eastLines = [
      line(
        id: 'demo-sale-line-12-brake',
        itemId: 'stk_5',
        sku: 'BP-SWIFT-F',
        name: 'Front brake pad set',
        unit: 'set',
        quantityMilli: 1000,
        returnedMilli: 0,
        unitPricePaise: 240000,
      ),
    ];

    state.sales.addAll([
      {
        'id': 'demo-counter-sale-48',
        'saleNumber': 48,
        'shopId': 'shop_1',
        'customerName': 'Maya Rao (Demo)',
        'totalPaise': 159000,
        'businessDate': '2026-12-12',
        'createdAt': '2026-12-12T05:10:00.000Z',
        'voidedAt': null,
        'voidReason': null,
        'paidPaise': 100000,
        'lines': firstLines,
      },
      {
        'id': 'demo-counter-sale-47',
        'saleNumber': 47,
        'shopId': 'shop_1',
        'customerName': '',
        'totalPaise': 32000,
        'businessDate': '2026-12-11',
        'createdAt': '2026-12-11T08:25:00.000Z',
        'voidedAt': null,
        'voidReason': null,
        'paidPaise': 32000,
        'lines': secondLines,
      },
      {
        'id': 'demo-counter-sale-12',
        'saleNumber': 12,
        'shopId': 'shop_2',
        'customerName': 'Kunal Das (Demo)',
        'totalPaise': 240000,
        'businessDate': '2026-12-12',
        'createdAt': '2026-12-12T06:15:00.000Z',
        'voidedAt': null,
        'voidReason': null,
        'paidPaise': 240000,
        'lines': eastLines,
      },
    ]);
    state.paymentsBySale.addAll({
      'demo-counter-sale-48': [
        {
          'id': 'demo-counter-payment-48',
          'receiptId': 'demo-counter-receipt-48',
          'mode': 'CASH',
          'amountPaise': 100000,
          'reference': 'Demo counter sale advance',
          'collectedAt': '2026-12-12T05:10:00.000Z',
          'reversedBusinessDate': null,
          'reversedAt': null,
          'reversalReason': null,
          'isReversed': false,
        },
      ],
      'demo-counter-sale-47': [
        {
          'id': 'demo-counter-payment-47',
          'receiptId': 'demo-counter-receipt-47',
          'mode': 'UPI_SHOP_QR',
          'amountPaise': 32000,
          'reference': 'DEMO-UPI-47',
          'collectedAt': '2026-12-11T08:25:00.000Z',
          'reversedBusinessDate': null,
          'reversedAt': null,
          'reversalReason': null,
          'isReversed': false,
        },
      ],
      'demo-counter-sale-12': [
        {
          'id': 'demo-counter-payment-12',
          'receiptId': 'demo-counter-receipt-12',
          'mode': 'BANK_TRANSFER',
          'amountPaise': 240000,
          'reference': 'DEMO-BANK-12',
          'collectedAt': '2026-12-12T06:15:00.000Z',
          'reversedBusinessDate': null,
          'reversedAt': null,
          'reversalReason': null,
          'isReversed': false,
        },
      ],
    });
    state.returnsBySale['demo-counter-sale-48'] = [
      {
        'id': 'demo-counter-return-1',
        'reason': 'One filter returned unused',
        'businessDate': '2026-12-12',
        'createdAt': '2026-12-12T07:00:00.000Z',
        'refundPaise': 32000,
        'lines': [
          {
            'sku': 'OF-MGP',
            'name': 'Oil filter',
            'quantityMilli': 1000,
            'refundPaise': 32000,
          },
        ],
      },
    ];

    state.nextSaleNumberByShop.addAll({'shop_1': 49, 'shop_2': 13, 'shop_3': 1});
    state.nextLine = 1;
    state.nextReceipt = 1;
    state.nextReturn = 2;
    state.nextCatalogItem = 7;

    state.washCatalog.addAll([
      _catalogSeed('demo-wash-price-1', 'shop_1', 'Exterior wash', 'HATCHBACK', 35000),
      _catalogSeed('demo-wash-price-2', 'shop_1', 'Full wash', 'SEDAN', 75000),
      _catalogSeed('demo-wash-price-3', 'shop_1', 'Interior vacuum', 'HATCHBACK', 25000, itemType: 'ADD_ON'),
      _catalogSeed('demo-wash-price-4', 'shop_1', 'Premium wash', 'COMPACT_SUV', 110000, isActive: false),
      _catalogSeed('demo-wash-price-5', 'shop_2', 'Exterior wash', 'COMPACT_SUV', 40000),
      _catalogSeed('demo-wash-price-6', 'shop_3', 'Express exterior wash', 'HATCHBACK', 30000),
    ]);
    return state;
  }

  Map<String, dynamic> _catalogSeed(
    String id,
    String shopId,
    String name,
    String segment,
    int amountPaise, {
    String itemType = 'SERVICE',
    bool isActive = true,
  }) => {
        'id': id,
        'shopId': shopId,
        'packageName': name,
        'segment': segment,
        'amountPaise': amountPaise,
        'itemType': itemType,
        'isActive': isActive,
        'version': 0,
        'createdAt': '2026-12-01T05:00:00.000Z',
        'updatedAt': '2026-12-01T05:00:00.000Z',
      };

  String _salesNow(_SalesDemoState state) {
    final at = DateTime.utc(2026, 12, 12, 4, state.clockTick++);
    return at.toIso8601String();
  }

  int _roundSalesLine(int quantityMilli, int unitPricePaise) =>
      ((BigInt.from(quantityMilli) * BigInt.from(unitPricePaise) + BigInt.from(500)) ~/
              BigInt.from(1000))
          .toInt();

  Never _salesError(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);

  String _salesScope(String? requestedShopId) {
    final scope = _operationalScope(requestedShopId)!['shopId'] as String;
    final requested = requestedShopId?.trim();
    if (scope != 'all' && requested != null && requested.isNotEmpty && scope != requested) {
      _salesError(403, 'BRANCH_FORBIDDEN', 'Access denied for this branch.');
    }
    return scope;
  }

  void _validateSalesWriteKey(String key) {
    if (key.trim().isEmpty || key.length > 128) {
      _salesError(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    }
  }

  String _salesWriteKey(String route, String key) =>
      '${_isOwner ? 'owner' : 'manager'}:$route:$key';

  Map<String, dynamic>? _salesReplay(
    _SalesDemoState state,
    String route,
    Map<String, Object?> body,
    String key,
  ) {
    _validateSalesWriteKey(key);
    final identity = _salesWriteKey(route, key);
    final signature = _salesCanonical(body);
    final previous = state.completedWrites[identity];
    if (previous == null) return null;
    if (previous['signature'] != signature) {
      _salesError(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    }
    return _salesCopy(previous['response'] as Map<String, dynamic>);
  }

  void _salesRemember(
    _SalesDemoState state,
    String route,
    Map<String, Object?> body,
    String key,
    Map<String, dynamic> response,
  ) {
    state.completedWrites[_salesWriteKey(route, key)] = {
      'signature': _salesCanonical(body),
      'response': _salesCopy(response),
    };
  }

  String _salesCanonical(Object? value) {
    if (value is Map) {
      final entries = value.entries.toList()
        ..sort((a, b) => '${a.key}'.compareTo('${b.key}'));
      return 'm${entries.length}{${entries.map((entry) =>
        '${_salesCanonical('${entry.key}')}=${_salesCanonical(entry.value)}').join(';')}}';
    }
    if (value is List) {
      return 'l${value.length}[${value.map(_salesCanonical).join(';')}]';
    }
    if (value is String) return 's${value.length}:$value';
    return 'v${value.runtimeType}:$value';
  }

  Map<String, dynamic> _salesCopy(Map<String, dynamic> value) =>
      _salesClone(value) as Map<String, dynamic>;

  Object? _salesClone(Object? value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries) '${entry.key}': _salesClone(entry.value),
      };
    }
    if (value is List) return value.map(_salesClone).toList();
    return value;
  }

  int _salesInt(Object? raw, String label, {int min = 0, int max = 100000000}) {
    if (raw is! num || raw != raw.toInt() || raw < min || raw > max) {
      _salesError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return raw.toInt();
  }

  String _salesText(Object? raw, String label, {int max = 200, bool required = true}) {
    if (raw is! String) {
      if (!required && (raw == null || raw == '')) return '';
      _salesError(400, 'VALIDATION_ERROR', 'Enter a valid $label.');
    }
    final value = raw.trim();
    if ((required && value.isEmpty) || value.length > max) {
      _salesError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return value;
  }

  Map<String, dynamic> _salesFind(
    _SalesDemoState state,
    String saleId,
  ) {
    final sale = state.sales.where((row) => row['id'] == saleId).firstOrNull;
    if (sale == null) _salesError(404, 'NOT_FOUND', 'Counter sale not found.');
    _salesScope(sale['shopId'] as String);
    return sale;
  }

  List<Map<String, dynamic>> _salesLines(Map<String, dynamic> sale) =>
      (sale['lines'] as List<dynamic>).cast<Map<String, dynamic>>();

  int _salesPaid(_SalesDemoState state, String saleId) =>
      (state.paymentsBySale[saleId] ?? const <Map<String, dynamic>>[])
          .where((payment) => payment['isReversed'] != true && payment['isReversed'] != 1)
          .fold<int>(0, (sum, payment) => sum + (payment['amountPaise'] as int));

  Future<Map<String, dynamic>?> _readSalesDemo(
    String path,
    Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'counter-sales', 'wash-catalog'}.contains(parts.first)) {
      return null;
    }
    final state = _salesDemoState;

    if (parts.first == 'wash-catalog') {
      if (parts.length != 1) return null;
      final scope = _salesScope(query?['shop_id']);
      final segment = query?['segment'];
      if (segment != null && !_salesDemoSegments.contains(segment)) {
        _salesError(400, 'VALIDATION_ERROR', 'Choose a valid vehicle segment.');
      }
      final active = query?['active'];
      final items = state.washCatalog.where((item) {
        if (scope != 'all' && item['shopId'] != scope) return false;
        if (segment != null && item['segment'] != segment) return false;
        if (active == 'true' && item['isActive'] != true) return false;
        if (active == 'false' && item['isActive'] != false) return false;
        return true;
      }).toList()
        ..sort((a, b) {
          final shopOrder = (a['shopId'] as String).compareTo(b['shopId'] as String);
          if (shopOrder != 0) return shopOrder;
          final segmentOrder = (a['segment'] as String).compareTo(b['segment'] as String);
          if (segmentOrder != 0) return segmentOrder;
          return (a['packageName'] as String).toLowerCase().compareTo(
                (b['packageName'] as String).toLowerCase(),
              );
        });
      return {'items': items.map(_salesCopy).toList()};
    }

    if (parts.length == 1) {
      final scope = _salesScope(query?['shop_id']);
      final sales = state.sales.where((sale) =>
          scope == 'all' || sale['shopId'] == scope).toList()
        ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
      return {
        'sales': sales.map((sale) {
          final row = _salesCopy(sale);
          row['paidPaise'] = _salesPaid(state, sale['id'] as String);
          return row;
        }).toList(),
      };
    }

    if (parts.length == 3 && parts[2] == 'payments') {
      _salesFind(state, parts[1]);
      final payments = (state.paymentsBySale[parts[1]] ?? const <Map<String, dynamic>>[])
          .map(_salesCopy)
          .toList()
        ..sort((a, b) => (b['collectedAt'] as String).compareTo(a['collectedAt'] as String));
      return {'payments': payments};
    }
    if (parts.length == 3 && parts[2] == 'returns') {
      _salesFind(state, parts[1]);
      final returns = (state.returnsBySale[parts[1]] ?? const <Map<String, dynamic>>[])
          .map(_salesCopy)
          .toList()
        ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
      return {'returns': returns};
    }
    _salesError(404, 'NOT_FOUND', 'Counter-sale history not found.');
  }

  Future<Map<String, dynamic>?> _writeSalesDemo(
    String path,
    Map<String, Object?> body,
    String key,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'counter-sales', 'wash-catalog'}.contains(parts.first)) {
      return null;
    }
    final state = _salesDemoState;
    if (parts.first == 'wash-catalog') {
      return _writeWashCatalogDemo(parts, body, key, state);
    }

    if (parts.length == 1) {
      final shopId = _salesText(body['shopId'], 'branch', max: 80);
      final scope = _salesScope(shopId);
      if (scope == 'all') _salesError(400, 'VALIDATION_ERROR', 'Choose one branch to record a counter sale.');
      const route = 'POST:/counter-sales';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      final customerName = _salesText(body['customerName'] ?? '', 'customer name', max: 80, required: false);
      final rawLines = body['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > 30) {
        _salesError(400, 'VALIDATION_ERROR', 'Add one or more stock items to this sale.');
      }
      final itemIds = <String>{};
      final prepared = <({PartStockItem item, int quantityMilli, int amountPaise})>[];
      var totalPaise = 0;
      for (final rawLine in rawLines) {
        if (rawLine is! Map) _salesError(400, 'VALIDATION_ERROR', 'Check the selected sale items.');
        final itemId = _salesText(rawLine['itemId'], 'stock item', max: 100);
        final quantityMilli = _salesInt(rawLine['quantityMilli'], 'quantity', min: 1, max: 1000000000);
        if (!itemIds.add(itemId)) {
          _salesError(400, 'VALIDATION_ERROR', 'Combine quantities for each stock item.');
        }
        final item = _parts.where((part) => part.id == itemId && part.shopId == scope).firstOrNull;
        if (item == null) {
          _salesError(409, 'CONFLICT', 'A selected item is no longer available at this branch. Refresh inventory.');
        }
        final availableMilli = (item.available * 1000).floor();
        if (quantityMilli > availableMilli) {
          _salesError(409, 'CONFLICT', 'The selected quantity is no longer available. Refresh inventory.');
        }
        final amountPaise = _roundSalesLine(quantityMilli, item.sellingPricePaise);
        prepared.add((item: item, quantityMilli: quantityMilli, amountPaise: amountPaise));
        totalPaise += amountPaise;
      }
      if (totalPaise <= 0 || totalPaise > 100000000) {
        _salesError(400, 'VALIDATION_ERROR', 'Counter sale total must be above zero and below the limit.');
      }

      final saleNumber = state.nextSaleNumberByShop[scope] ?? 1;
      state.nextSaleNumberByShop[scope] = saleNumber + 1;
      final saleId = 'demo-counter-sale-${scope.replaceAll('_', '-')}-${saleNumber.toString().padLeft(4, '0')}';
      final lines = <Map<String, dynamic>>[];
      for (final row in prepared) {
        final lineId = 'demo-counter-line-${state.nextLine++}';
        lines.add({
          'id': lineId,
          'itemId': row.item.id,
          'sku': row.item.sku,
          'name': row.item.name,
          'unit': row.item.unit,
          'quantityMilli': row.quantityMilli,
          'returnedMilli': 0,
          'unitPricePaise': row.item.sellingPricePaise,
          'lineTotalPaise': row.amountPaise,
        });
      }
      final at = _salesNow(state);
      const businessDate = '2026-12-12';
      final sale = <String, dynamic>{
        'id': saleId,
        'saleNumber': saleNumber,
        'shopId': scope,
        'customerName': customerName,
        'totalPaise': totalPaise,
        'businessDate': businessDate,
        'createdAt': at,
        'voidedAt': null,
        'voidReason': null,
        'paidPaise': 0,
        'lines': lines,
      };
      // Seed the movement ledger against the current stock snapshot before
      // applying this sale, then keep both local demo records in sync.
      final inventoryState = _inventoryDemoState;
      for (final row in prepared) {
        final index = _parts.indexWhere((item) => item.id == row.item.id);
        _parts[index] = row.item.copyWith(
          quantity: row.item.quantity - row.quantityMilli / 1000,
        );
        _inventoryRecordMovement(
          inventoryState,
          row.item,
          -row.quantityMilli,
          'Counter sale: $saleId',
          at,
          'COUNTER_SALE',
          saleId,
          'demo-move-$saleId-${row.item.id}',
        );
      }
      state.sales.insert(0, sale);
      state.paymentsBySale[saleId] = [];
      state.returnsBySale[saleId] = [];
      final response = <String, dynamic>{
        'id': saleId,
        'totalPaise': totalPaise,
        'lines': lines.map((line) => {
          'id': line['id'],
          'sku': line['sku'],
          'name': line['name'],
          'quantityMilli': line['quantityMilli'],
          'lineTotalPaise': line['lineTotalPaise'],
        }).toList(),
      };
      _salesRemember(state, route, body, key, response);
      return response;
    }

    if (parts.length == 3 && parts[2] == 'payments') {
      final sale = _salesFind(state, parts[1]);
      final route = 'POST:/counter-sales/${parts[1]}/payments';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      final tenders = _parseSaleTenders(body['tenders']);
      final amountPaise = tenders.fold<int>(0, (sum, tender) => sum + (tender['amountPaise'] as int));
      final remainingPaise = (sale['totalPaise'] as int) - _salesPaid(state, parts[1]);
      if (sale['voidedAt'] != null || amountPaise > remainingPaise) {
        _salesError(409, 'CONFLICT', 'Payment exceeds the open balance or this sale was voided. Refresh the sale.');
      }
      final register = _registers['${sale['shopId']}'];
      if (register == null) _salesError(404, 'NOT_FOUND', 'Cash register not found for this branch.');
      if (register.closedAt != null) {
        _salesError(409, 'CONFLICT', 'The cash register is closed. Reopen it before recording a counter-sale payment.');
      }
      final receiptNumber = state.nextReceipt++;
      final receiptId = 'demo-counter-receipt-$receiptNumber';
      final at = _salesNow(state);
      final payments = state.paymentsBySale.putIfAbsent(parts[1], () => []);
      for (var index = 0; index < tenders.length; index++) {
        payments.insert(0, {
          'id': 'demo-counter-payment-$receiptNumber-$index',
          'receiptId': receiptId,
          'mode': tenders[index]['mode'],
          'amountPaise': tenders[index]['amountPaise'],
          'reference': tenders[index]['reference'],
          'collectedAt': at,
          'reversedBusinessDate': null,
          'reversedAt': null,
          'reversalReason': null,
          'isReversed': false,
        });
      }
      sale['paidPaise'] = _salesPaid(state, parts[1]);
      _salesApplyRegisterTenders(register, tenders, reverse: false);
      final response = {'receiptId': receiptId, 'amountPaise': amountPaise};
      _salesRemember(state, route, body, key, response);
      return response;
    }

    if (parts.length == 5 && parts[2] == 'payments' && parts[4] == 'reverse') {
      final sale = _salesFind(state, parts[1]);
      if (!isOwner) {
        _salesError(403, 'BRANCH_FORBIDDEN', 'Only an owner can reverse a counter sale payment.');
      }
      final route = 'POST:/counter-sales/${parts[1]}/payments/${parts[3]}/reverse';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      final reason = _salesText(body['reason'], 'reversal reason', max: 200);
      final payments = state.paymentsBySale[parts[1]] ?? const <Map<String, dynamic>>[];
      final payment = payments.where((row) => row['id'] == parts[3]).firstOrNull;
      if (payment == null || payment['isReversed'] == true || payment['isReversed'] == 1) {
        _salesError(409, 'CONFLICT', 'Payment is missing or has already been reversed. Refresh the receipt history.');
      }
      final register = _registers['${sale['shopId']}'];
      if (register == null) _salesError(404, 'NOT_FOUND', 'Cash register not found for this branch.');
      if (register.closedAt != null) {
        _salesError(409, 'CONFLICT', 'The cash register is closed. Reopen it before reversing a counter-sale payment.');
      }
      final at = _salesNow(state);
      payment['isReversed'] = true;
      payment['reversedBusinessDate'] = '2026-12-12';
      payment['reversedAt'] = at;
      payment['reversalReason'] = reason;
      sale['paidPaise'] = _salesPaid(state, parts[1]);
      _salesApplyRegisterTenders(register, [
        {
          'mode': payment['mode'],
          'amountPaise': payment['amountPaise'],
        },
      ], reverse: true);
      final response = {'id': 'demo-counter-reversal-${parts[3]}', 'paymentId': parts[3]};
      _salesRemember(state, route, body, key, response);
      return response;
    }

    if (parts.length == 3 && parts[2] == 'returns') {
      final sale = _salesFind(state, parts[1]);
      final route = 'POST:/counter-sales/${parts[1]}/returns';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      if (sale['voidedAt'] != null) {
        _salesError(409, 'CONFLICT', 'This sale has already been voided.');
      }
      final reason = _salesText(body['reason'], 'return reason', max: 200);
      final rawLines = body['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > 30) {
        _salesError(400, 'VALIDATION_ERROR', 'Choose one or more sold items to return.');
      }
      final saleLines = _salesLines(sale);
      final seenLineIds = <String>{};
      final prepared = <({Map<String, dynamic> line, PartStockItem item, int quantityMilli, int refundPaise})>[];
      for (final rawLine in rawLines) {
        if (rawLine is! Map) _salesError(400, 'VALIDATION_ERROR', 'Check the returned items.');
        final lineId = _salesText(rawLine['saleLineId'], 'sale line', max: 120);
        final quantityMilli = _salesInt(rawLine['quantityMilli'], 'return quantity', min: 1, max: 1000000000);
        if (!seenLineIds.add(lineId)) {
          _salesError(400, 'VALIDATION_ERROR', 'Combine quantities for each returned line.');
        }
        final line = saleLines.where((row) => row['id'] == lineId).firstOrNull;
        if (line == null || quantityMilli > (line['quantityMilli'] as int) - (line['returnedMilli'] as int)) {
          _salesError(409, 'CONFLICT', 'A return quantity exceeds the remaining sold quantity. Refresh the sale.');
        }
        final item = _parts.where((row) => row.id == line['itemId'] && row.shopId == sale['shopId']).firstOrNull;
        if (item == null) _salesError(409, 'CONFLICT', 'The returned item is no longer available in this branch stock. Refresh inventory.');
        prepared.add((
          line: line,
          item: item,
          quantityMilli: quantityMilli,
          refundPaise: _roundSalesLine(quantityMilli, line['unitPricePaise'] as int),
        ));
      }
      final returnId = 'demo-counter-return-${state.nextReturn++}';
      final at = _salesNow(state);
      // Return stock and its movement are updated together after all requested
      // lines have passed validation.
      final inventoryState = _inventoryDemoState;
      final returnLines = <Map<String, dynamic>>[];
      var refundPaise = 0;
      for (final row in prepared) {
        row.line['returnedMilli'] = (row.line['returnedMilli'] as int) + row.quantityMilli;
        refundPaise += row.refundPaise;
        returnLines.add({
          'sku': row.line['sku'],
          'name': row.line['name'],
          'quantityMilli': row.quantityMilli,
          'refundPaise': row.refundPaise,
        });
        final itemIndex = _parts.indexWhere((item) => item.id == row.item.id && item.shopId == sale['shopId']);
        if (itemIndex < 0) _salesError(409, 'CONFLICT', 'The returned item is no longer available in this branch stock. Refresh inventory.');
        final currentItem = _parts[itemIndex];
        _parts[itemIndex] = currentItem.copyWith(quantity: currentItem.quantity + row.quantityMilli / 1000);
        _inventoryRecordMovement(
          inventoryState,
          currentItem,
          row.quantityMilli,
          'Counter sale return: $returnId',
          at,
          'COUNTER_SALE_RETURN',
          returnId,
          'demo-move-$returnId-${row.line['id']}',
        );
      }
      final record = <String, dynamic>{
        'id': returnId,
        'reason': reason,
        'businessDate': '2026-12-12',
        'createdAt': at,
        'refundPaise': refundPaise,
        'lines': returnLines,
      };
      state.returnsBySale.putIfAbsent(parts[1], () => []).insert(0, record);
      final response = {
        'id': returnId,
        'refundPaise': refundPaise,
        'inventoryReturned': true,
        'refundStatus': 'RECORDED_ONLY',
        'refundNote': 'Cash or UPI refunds are not issued by this return record.',
      };
      _salesRemember(state, route, body, key, response);
      return response;
    }
    _salesError(404, 'NOT_FOUND', 'Counter-sale action not found.');
  }

  List<Map<String, Object?>> _parseSaleTenders(Object? raw) {
    const modes = {'CASH', 'UPI_SHOP_QR', 'UPI_PERSONAL', 'BANK_TRANSFER'};
    if (raw is! List || raw.isEmpty || raw.length > 4) {
      _salesError(400, 'VALIDATION_ERROR', 'Add one or more payment methods.');
    }
    return raw.map((entry) {
      if (entry is! Map) _salesError(400, 'VALIDATION_ERROR', 'Check the payment details.');
      final mode = _salesText(entry['mode'], 'payment method', max: 40);
      if (!modes.contains(mode)) _salesError(400, 'VALIDATION_ERROR', 'Choose a supported payment method.');
      return <String, Object?>{
        'mode': mode,
        'amountPaise': _salesInt(entry['amountPaise'], 'payment amount', min: 1, max: 100000000),
        'reference': _salesText(entry['reference'] ?? '', 'payment reference', max: 100, required: false),
      };
    }).toList();
  }

  void _salesApplyRegisterTenders(
    CashRegisterSummary register,
    Iterable<Map<String, Object?>> tenders, {
    required bool reverse,
  }) {
    var cash = 0;
    var upi = 0;
    var bank = 0;
    for (final tender in tenders) {
      final amount = (tender['amountPaise'] as num).toInt() * (reverse ? -1 : 1);
      switch (tender['mode']) {
        case 'CASH':
          cash += amount;
          break;
        case 'UPI_SHOP_QR':
        case 'UPI_PERSONAL':
          upi += amount;
          break;
        case 'BANK_TRANSFER':
          bank += amount;
          break;
      }
    }
    _registers[register.shopId] = register.copyWith(
      cashCollectedPaise: register.cashCollectedPaise + cash,
      upiCollectedPaise: register.upiCollectedPaise + upi,
      bankCollectedPaise: register.bankCollectedPaise + bank,
    );
  }

  Future<Map<String, dynamic>?> _writeWashCatalogDemo(
    List<String> parts,
    Map<String, Object?> body,
    String key,
    _SalesDemoState state,
  ) async {
    if (parts.length == 1) {
      final shopId = _salesText(body['shopId'], 'branch', max: 80);
      if (!isOwner) _salesError(403, 'BRANCH_FORBIDDEN', 'Only an owner can manage wash prices.');
      final scope = _salesScope(shopId);
      if (scope == 'all') _salesError(403, 'BRANCH_FORBIDDEN', 'Choose one branch to manage wash prices.');
      const route = 'POST:/wash-catalog';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      final packageName = _salesText(body['packageName'], 'package name', max: 80);
      final segment = _salesText(body['segment'], 'vehicle segment', max: 40);
      final amountPaise = _salesInt(body['amountPaise'], 'price', min: 1, max: 100000000);
      final itemType = body['itemType'] == null ? 'SERVICE' : _salesText(body['itemType'], 'catalog item type', max: 20);
      if (!_salesDemoSegments.contains(segment) || !const {'SERVICE', 'ADD_ON'}.contains(itemType)) {
        _salesError(400, 'VALIDATION_ERROR', 'Check the package name, vehicle segment, and price.');
      }
      final duplicate = state.washCatalog.any((item) => item['shopId'] == scope &&
          item['segment'] == segment && (item['packageName'] as String).toLowerCase() == packageName.toLowerCase());
      if (duplicate) _salesError(409, 'CONFLICT', 'This package already exists for the selected segment at this branch.');
      final at = _salesNow(state);
      final item = <String, dynamic>{
        'id': 'demo-wash-price-${state.nextCatalogItem++}',
        'shopId': scope,
        'packageName': packageName,
        'segment': segment,
        'amountPaise': amountPaise,
        'itemType': itemType,
        'isActive': true,
        'version': 0,
        'createdAt': at,
        'updatedAt': at,
      };
      state.washCatalog.add(item);
      final response = {'item': _salesCopy(item)};
      _salesRemember(state, route, body, key, response);
      return response;
    }

    if (parts.length == 3 && parts[2] == 'update') {
      final item = state.washCatalog.where((row) => row['id'] == parts[1]).firstOrNull;
      if (item == null) _salesError(404, 'NOT_FOUND', 'Wash package not found.');
      if (!isOwner) _salesError(403, 'BRANCH_FORBIDDEN', 'Only an owner can manage wash prices.');
      final scope = _salesScope(item['shopId'] as String);
      final route = 'POST:/wash-catalog/${parts[1]}/update';
      final replay = _salesReplay(state, route, body, key);
      if (replay != null) return replay;
      final expectedVersion = _salesInt(body['expectedVersion'], 'package version', max: 1000000000);
      if (item['version'] != expectedVersion) {
        _salesError(409, 'CONFLICT', 'The package changed. Refresh the catalog and try again.');
      }
      final packageName = _salesText(body['packageName'], 'package name', max: 80);
      final segment = _salesText(body['segment'], 'vehicle segment', max: 40);
      final amountPaise = _salesInt(body['amountPaise'], 'price', min: 1, max: 100000000);
      final active = body['isActive'];
      final itemType = body['itemType'] == null ? 'SERVICE' : _salesText(body['itemType'], 'catalog item type', max: 20);
      if (active is! bool || !_salesDemoSegments.contains(segment) || !const {'SERVICE', 'ADD_ON'}.contains(itemType)) {
        _salesError(400, 'VALIDATION_ERROR', 'Check the package name, vehicle segment, and price.');
      }
      final duplicate = state.washCatalog.any((other) => other['id'] != item['id'] &&
          other['shopId'] == scope && other['segment'] == segment &&
          (other['packageName'] as String).toLowerCase() == packageName.toLowerCase());
      if (duplicate) _salesError(409, 'CONFLICT', 'Another package already uses this name and segment at this branch.');
      final at = _salesNow(state);
      item.addAll({
        'packageName': packageName,
        'segment': segment,
        'amountPaise': amountPaise,
        'itemType': itemType,
        'isActive': active,
        'version': expectedVersion + 1,
        'updatedAt': at,
      });
      final response = {'item': _salesCopy(item)};
      _salesRemember(state, route, body, key, response);
      return response;
    }
    _salesError(404, 'NOT_FOUND', 'Wash catalog action not found.');
  }
}
