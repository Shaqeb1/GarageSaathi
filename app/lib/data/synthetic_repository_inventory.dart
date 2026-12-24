part of 'synthetic_repository.dart';

final Expando<_InventoryDemoState> _inventoryDemoStates =
    Expando<_InventoryDemoState>();

class _InventoryDemoState {
  final Map<String, List<Map<String, dynamic>>> movementsByItem = {};
  final Map<String, List<Map<String, dynamic>>> countsByItem = {};
  final List<Map<String, dynamic>> transfers = [];
  final Map<String, Map<String, dynamic>> completedWrites = {};
  int nextCount = 1;
  int nextItem = 1;
  int nextTransfer = 3;
  int nextReceipt = 1;
  int nextDiscrepancy = 1;
  int nextClosure = 1;
  int nextReopen = 1;
  int clockTick = 0;
}

extension _SyntheticInventoryRepository on SyntheticWorkshopRepository {
  _InventoryDemoState get _inventoryDemoState =>
      _inventoryDemoStates[this] ??= _seedInventoryDemo();

  _InventoryDemoState _seedInventoryDemo() {
    final state = _InventoryDemoState();
    for (final item in _parts) {
      state.movementsByItem[item.id] = [];
      state.countsByItem[item.id] = [];
    }

    void movement(
      String itemId,
      int deltaMilli,
      String reason,
      String createdAt,
      String sourceType,
      String? sourceReference,
      String id,
    ) {
      state.movementsByItem.putIfAbsent(itemId, () => []).add({
        'id': id,
        'deltaMilli': deltaMilli,
        'reason': reason,
        'createdAt': createdAt,
        'createdByName': 'Owner workspace',
        'sourceType': sourceType,
        'sourceReference': sourceReference,
      });
    }

    // The history below balances to the current demo stock quantities. It also
    // demonstrates how sales, returns, counts, job usage and transfers appear
    // in the same append-only movement ledger.
    movement('stk_1', 2000, 'Opening stock', '2026-12-01T05:00:00.000Z', 'OTHER', null, 'demo-move-stk1-open');
    movement('stk_1', -1000, 'Job parts issued · J-181', '2026-12-10T08:45:00.000Z', 'JOB_PART', 'J-181', 'demo-move-stk1-job');

    movement('stk_2', 20000, 'Opening stock', '2026-12-01T05:00:00.000Z', 'OTHER', null, 'demo-move-stk2-open');
    movement('stk_2', -1000, 'Counter sale · Sale #48', '2026-12-12T05:10:00.000Z', 'COUNTER_SALE', 'Sale #48', 'demo-move-stk2-sale48');
    movement('stk_2', -500, 'Stock count: shelf recount', '2026-12-12T06:30:00.000Z', 'STOCK_COUNT', null, 'scm_demo-stock-count-1');
    state.countsByItem['stk_2']!.add({
      'id': 'demo-stock-count-1',
      'expectedQuantityMilli': 15000,
      'countedQuantityMilli': 14500,
      'reason': 'Shelf recount',
      'createdAt': '2026-12-12T06:30:00.000Z',
      'createdByName': 'Owner workspace',
    });

    movement('stk_3', 8000, 'Opening stock', '2026-12-01T05:00:00.000Z', 'OTHER', null, 'demo-move-stk3-open');
    movement('stk_3', -2000, 'Counter sale · Sale #48', '2026-12-12T05:10:00.000Z', 'COUNTER_SALE', 'Sale #48', 'demo-move-stk3-sale48');
    movement('stk_3', -1000, 'Counter sale · Sale #47', '2026-12-11T08:25:00.000Z', 'COUNTER_SALE', 'Sale #47', 'demo-move-stk3-sale47');
    movement('stk_3', 1000, 'Counter sale return · Sale #48 return', '2026-12-12T07:00:00.000Z', 'COUNTER_SALE_RETURN', 'Sale #48 return', 'demo-move-stk3-return48');

    movement('stk_5', 8000, 'Opening stock', '2026-12-01T05:00:00.000Z', 'OTHER', null, 'demo-move-stk5-open');
    movement('stk_5', -1000, 'Counter sale · Sale #12', '2026-12-12T06:15:00.000Z', 'COUNTER_SALE', 'Sale #12', 'demo-move-stk5-sale12');

    movement('stk_6', 13000, 'Opening stock', '2026-12-01T05:00:00.000Z', 'OTHER', null, 'demo-move-stk6-open');

    state.transfers.add({
      'id': 'demo-stock-transfer-1',
      'sourceItemId': 'stk_6',
      'destinationItemId': 'stk_2',
      'sourceShopId': 'shop_3',
      'destinationShopId': 'shop_1',
      'sku': 'OIL-0W20',
      'itemName': '0W-20 engine oil',
      'brand': 'Castrol',
      'category': 'Engine Oil',
      'unit': 'L',
      'quantityMilli': 1000,
      'note': 'Demo branch replenishment',
      'status': 'IN_TRANSIT',
      'createdAt': '2026-12-12T03:45:00.000Z',
      'dispatchedByName': 'Owner workspace',
      'receipts': <Map<String, dynamic>>[],
      'discrepancies': <Map<String, dynamic>>[],
      'closures': <Map<String, dynamic>>[],
      'event': null,
    });
    movement('stk_6', -1000, 'Transfer dispatched: demo-stock-transfer-1', '2026-12-12T03:45:00.000Z', 'TRANSFER', 'demo-stock-transfer-1', 'strm_demo-stock-transfer-1_out');

    state.transfers.add({
      'id': 'demo-stock-transfer-2',
      'sourceItemId': 'stk_2',
      'destinationItemId': 'stk_7',
      'sourceShopId': 'shop_1',
      'destinationShopId': 'shop_2',
      'sku': 'OIL-0W20',
      'itemName': '0W-20 engine oil',
      'brand': 'Castrol',
      'category': 'Engine Oil',
      'unit': 'L',
      'quantityMilli': 2000,
      'note': 'Shop 2 replenishment; receive in multiple recorded quantities.',
      'status': 'IN_TRANSIT',
      'createdAt': '2026-12-12T03:30:00.000Z',
      'dispatchedByName': 'Owner workspace',
      'receipts': <Map<String, dynamic>>[],
      'discrepancies': <Map<String, dynamic>>[],
      'closures': <Map<String, dynamic>>[],
      'event': null,
    });
    movement('stk_2', -2000, 'Transfer dispatched: demo-stock-transfer-2', '2026-12-12T03:30:00.000Z', 'TRANSFER', 'demo-stock-transfer-2', 'strm_demo-stock-transfer-2_out');

    // Mark stock in the demo snapshot as already reflecting the sample sale,
    // stock count and dispatched transfer above.
    state.nextCount = 2;
    state.clockTick = 1;
    return state;
  }

  String _inventoryNow(_InventoryDemoState state) =>
      DateTime.utc(2026, 12, 12, 4, state.clockTick++).toIso8601String();

  int _inventoryMilli(double quantity) => (quantity * 1000).round();

  int _inventoryInt(Object? raw, String label, {int min = 0, int max = 1000000000}) {
    if (raw is! num || raw != raw.toInt() || raw < min || raw > max) {
      _inventoryError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return raw.toInt();
  }

  String _inventoryText(Object? raw, String label, {int max = 300, bool required = true}) {
    if (raw is! String) {
      if (!required && (raw == null || raw == '')) return '';
      _inventoryError(400, 'VALIDATION_ERROR', 'Enter a valid $label.');
    }
    final value = raw.trim();
    if ((required && value.isEmpty) || value.length > max) {
      _inventoryError(400, 'VALIDATION_ERROR', 'Check the $label and try again.');
    }
    return value;
  }

  Never _inventoryError(int status, String code, String message) =>
      throw ApiException(statusCode: status, code: code, message: message);

  String _inventoryScope(String? requestedShopId) =>
      _operationalScope(requestedShopId ?? '')!['shopId'] as String;

  String _inventoryWriteIdentity(String route, String key) =>
      '${isOwner ? 'owner' : 'manager'}:$route:$key';

  String _inventoryCanonical(Object? value) {
    if (value is Map) {
      final entries = value.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}'));
      return 'm${entries.length}{${entries.map((entry) =>
        '${_inventoryCanonical('${entry.key}')}=${_inventoryCanonical(entry.value)}').join(';')}}';
    }
    if (value is List) return 'l${value.length}[${value.map(_inventoryCanonical).join(';')}]';
    if (value is String) return 's${value.length}:$value';
    return 'v${value.runtimeType}:$value';
  }

  Object? _inventoryClone(Object? value) {
    if (value is Map) {
      return <String, dynamic>{for (final entry in value.entries) '${entry.key}': _inventoryClone(entry.value)};
    }
    if (value is List) return value.map(_inventoryClone).toList();
    return value;
  }

  Map<String, dynamic> _inventoryCopy(Map<String, dynamic> value) =>
      _inventoryClone(value) as Map<String, dynamic>;

  List<Map<String, Object?>> _inventoryCatalogRows(
    Object? raw, {
    required bool importDefaults,
  }) {
    if (raw is! List || raw.isEmpty || raw.length > 100) {
      _inventoryError(400, 'VALIDATION_ERROR', 'Import rows are invalid.');
    }
    return raw.map((entry) {
      if (entry is! Map) _inventoryError(400, 'VALIDATION_ERROR', 'Import rows are invalid.');
      final sku = _inventoryText(entry['sku'], 'SKU', max: 60);
      final name = _inventoryText(entry['name'], 'part name', max: 120);
      final barcode = _inventoryText(entry['barcode'] ?? '', 'barcode', max: 80, required: false);
      final fitment = _inventoryText(entry['fitment'] ?? '', 'fitment', max: 300, required: false);
      final brand = _inventoryText(entry['brand'] ?? '', 'brand', max: 80, required: false);
      final category = _inventoryText(entry['category'] ?? '', 'category', max: 80, required: false);
      final rack = _inventoryText(entry['rack'] ?? '', 'rack', max: 80, required: false);
      final unit = _inventoryText(entry['unit'] ?? 'pcs', 'unit', max: 20);
      final minimumMilli = importDefaults && entry['minimumMilli'] == null
          ? 0 : _inventoryInt(entry['minimumMilli'], 'minimum quantity');
      final openingMilli = importDefaults && entry['openingMilli'] == null
          ? 0 : _inventoryInt(entry['openingMilli'], 'opening quantity');
      final sellingPaise = importDefaults && entry['sellingPaise'] == null
          ? 0 : _inventoryInt(entry['sellingPaise'], 'selling price', max: 100000000);
      final purchaseRaw = entry['purchasePaise'];
      final purchasePaise = purchaseRaw == null
          ? null : _inventoryInt(purchaseRaw, 'purchase cost', max: 100000000);
      return <String, Object?>{
        'sku': sku.toUpperCase(),
        'name': name,
        'barcode': barcode,
        'fitment': fitment,
        'brand': brand,
        'category': category,
        'rack': rack,
        'unit': unit,
        'minimumMilli': minimumMilli,
        'openingMilli': openingMilli,
        'sellingPaise': sellingPaise,
        'purchasePaise': purchasePaise,
      };
    }).toList();
  }

  List<String> _inventoryImportDuplicates(String shopId, List<Map<String, Object?>> rows) {
    final duplicates = <String>{};
    final seenSku = <String>{};
    final seenBarcode = <String>{};
    final existing = _parts.where((item) => item.shopId == shopId).toList();
    final existingSku = existing.map((item) => item.sku.toUpperCase()).toSet();
    final existingBarcode = existing.map((item) => item.barcode).where((value) => value.isNotEmpty).toSet();
    for (final row in rows) {
      final sku = (row['sku'] as String).toUpperCase();
      if (!seenSku.add(sku) || existingSku.contains(sku)) duplicates.add(sku);
      final barcode = row['barcode'] as String;
      if (barcode.isNotEmpty && (!seenBarcode.add(barcode) || existingBarcode.contains(barcode))) {
        duplicates.add('barcode:$barcode');
      }
    }
    return duplicates.toList();
  }

  PartStockItem _inventoryCreateItem(
    _InventoryDemoState state,
    String shopId,
    Map<String, Object?> row,
    String createdAt,
    String movementReason,
  ) {
    final openingMilli = row['openingMilli'] as int;
    final item = PartStockItem(
      id: 'demo-inventory-${shopId.replaceAll('_', '-')}-${state.nextItem++}',
      shopId: shopId,
      name: row['name'] as String,
      sku: row['sku'] as String,
      barcode: row['barcode'] as String,
      fitment: row['fitment'] as String,
      brand: row['brand'] as String,
      category: row['category'] as String,
      rack: row['rack'] as String,
      quantity: openingMilli / 1000,
      minimum: (row['minimumMilli'] as int) / 1000,
      unit: row['unit'] as String,
      sellingPricePaise: row['sellingPaise'] as int,
      purchasePricePaise: row['purchasePaise'] as int?,
    );
    _parts.add(item);
    state.movementsByItem[item.id] = [];
    state.countsByItem[item.id] = [];
    if (openingMilli > 0) {
      _inventoryRecordMovement(
        state,
        item,
        openingMilli,
        movementReason,
        createdAt,
        'OTHER',
        null,
        'demo-move-${item.id}-opening',
      );
    }
    return item;
  }

  Map<String, dynamic>? _inventoryReplay(
    _InventoryDemoState state,
    String route,
    Map<String, Object?> body,
    String key,
  ) {
    if (key.trim().isEmpty || key.length > 128) {
      _inventoryError(400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    }
    final prior = state.completedWrites[_inventoryWriteIdentity(route, key)];
    if (prior == null) return null;
    if (prior['signature'] != _inventoryCanonical(body)) {
      _inventoryError(409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
    }
    return _inventoryCopy(prior['response'] as Map<String, dynamic>);
  }

  void _inventoryRemember(
    _InventoryDemoState state,
    String route,
    Map<String, Object?> body,
    String key,
    Map<String, dynamic> response,
  ) {
    state.completedWrites[_inventoryWriteIdentity(route, key)] = {
      'signature': _inventoryCanonical(body),
      'response': _inventoryCopy(response),
    };
  }

  PartStockItem _inventoryFind(String id) {
    final item = _parts.where((row) => row.id == id).firstOrNull;
    if (item == null) _inventoryError(404, 'NOT_FOUND', 'Inventory item not found.');
    _inventoryScope(item.shopId);
    return item;
  }

  void _inventoryRecordMovement(
    _InventoryDemoState state,
    PartStockItem item,
    int deltaMilli,
    String reason,
    String createdAt,
    String sourceType,
    String? sourceReference,
    String id,
  ) {
    if (deltaMilli == 0) return;
    state.movementsByItem.putIfAbsent(item.id, () => []).insert(0, {
      'id': id,
      'deltaMilli': deltaMilli,
      'reason': reason,
      'createdAt': createdAt,
      'createdByName': isOwner ? 'Owner workspace' : managerActorName,
      'sourceType': sourceType,
      'sourceReference': sourceReference,
    });
  }

  Map<String, dynamic> _inventoryTransferView(Map<String, dynamic> transfer) {
    final source = _branches.where((row) => row.id == transfer['sourceShopId']).firstOrNull;
    final destination = _branches.where((row) => row.id == transfer['destinationShopId']).firstOrNull;
    final receipts = (transfer['receipts'] as List).cast<Map<String, dynamic>>();
    final closures = (transfer['closures'] as List).cast<Map<String, dynamic>>();
    final activeClosure = closures.where((closure) => closure['reopenedAt'] == null).firstOrNull;
    final event = transfer['event'] as Map<String, dynamic>?;
    final received = transfer['status'] == 'RECEIVED' && receipts.isEmpty
        ? transfer['quantityMilli'] as int
        : receipts.fold<int>(0, (sum, receipt) => sum + (receipt['quantityMilli'] as int));
    return {
      'id': transfer['id'],
      'sourceItemId': transfer['sourceItemId'],
      'sourceShopId': transfer['sourceShopId'],
      'sourceShopCode': source?.code ?? transfer['sourceShopId'],
      'sourceShopName': source?.name ?? transfer['sourceShopId'],
      'destinationItemId': transfer['destinationItemId'],
      'destinationShopId': transfer['destinationShopId'],
      'destinationShopCode': destination?.code ?? transfer['destinationShopId'],
      'destinationShopName': destination?.name ?? transfer['destinationShopId'],
      'sku': transfer['sku'],
      'itemName': transfer['itemName'],
      'unit': transfer['unit'],
      'quantityMilli': transfer['quantityMilli'],
      'receivedQuantityMilli': received,
      'note': transfer['note'],
      'status': activeClosure == null ? transfer['status'] : 'SHORT_CLOSED',
      'closureId': activeClosure?['id'],
      'shortfallMilli': activeClosure?['shortfallMilli'],
      'createdAt': transfer['createdAt'],
      'dispatchedByName': transfer['dispatchedByName'],
      'lastAction': event?['action'],
      'lastActionAt': event?['createdAt'],
      'lastActionByName': event?['createdByName'],
    };
  }

  Map<String, dynamic> _inventoryTransferHistory(Map<String, dynamic> transfer) {
    final row = _inventoryTransferView(transfer);
    final closures = (transfer['closures'] as List).cast<Map<String, dynamic>>();
    return {
      'receipts': (transfer['receipts'] as List).map((row) => _inventoryCopy(row as Map<String, dynamic>)).toList(),
      'discrepancies': (transfer['discrepancies'] as List).map((row) => _inventoryCopy(row as Map<String, dynamic>)).toList(),
      'status': row['status'],
      'outcomeAt': (transfer['event'] as Map<String, dynamic>?)?['createdAt'],
      'outcomeBy': (transfer['event'] as Map<String, dynamic>?)?['createdByName'],
      'legacyFullReceipt': false,
      'legacyQuantityMilli': null,
      'shortfallMilli': row['shortfallMilli'],
      'shortfallKind': closures.where((c) => c['reopenedAt'] == null).firstOrNull?['kind'],
      'shortfallReason': closures.where((c) => c['reopenedAt'] == null).firstOrNull?['reason'],
      'closureHistory': closures.map((closure) => _inventoryCopy(closure)).toList(),
    };
  }

  Future<Map<String, dynamic>?> _readInventoryDemo(
    String path,
    Map<String, String>? query,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'inventory', 'stock-transfers'}.contains(parts.first)) return null;
    final state = _inventoryDemoState;
    final requestedShop = query?['shop_id'] ?? query?['shopId'];
    final scope = _inventoryScope(requestedShop);

    if (parts.first == 'inventory' && parts.length == 1) {
      final term = (query?['q'] ?? '').trim().toLowerCase();
      final items = _parts.where((item) => (scope == 'all' || item.shopId == scope) &&
          (term.isEmpty || [item.sku, item.barcode, item.name, item.brand, item.category, item.fitment, item.rack]
              .any((value) => value.toLowerCase().contains(term)))).map((item) => {
        'id': item.id,
        'shopId': item.shopId,
        'sku': item.sku,
        'name': item.name,
        'barcode': item.barcode,
        'fitment': item.fitment,
        'brand': item.brand,
        'category': item.category,
        'rack': item.rack,
        'unit': item.unit,
        'quantity': item.quantity,
        'minimum': item.minimum,
        'reserved': item.reserved,
        'sellingPricePaise': item.sellingPricePaise,
        'purchasePricePaise': isOwner ? item.purchasePricePaise : null,
      }).toList()..sort((a, b) {
        final name = (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
        return name != 0 ? name : (a['sku'] as String).compareTo(b['sku'] as String);
      });
      return {'items': items};
    }

    if (parts.first == 'inventory' && parts.length == 2 && parts[1] == 'reconciliation') {
      const basis = 'On-hand quantity compared with the sum of recorded item movements; reserved quantity checked against on-hand. Not a physical count or valuation.';
      final mismatches = _parts.where((item) => scope == 'all' || item.shopId == scope).map((item) {
        final onHandMilli = _inventoryMilli(item.quantity);
        final movements = state.movementsByItem[item.id] ?? const <Map<String, dynamic>>[];
        final ledgerMilli = movements.fold<int>(0, (sum, row) => sum + (row['deltaMilli'] as int));
        final reservedMilli = _inventoryMilli(item.reserved);
        return {
          'id': item.id,
          'shopId': item.shopId,
          'sku': item.sku,
          'name': item.name,
          'unit': item.unit,
          'onHandMilli': onHandMilli,
          'ledgerMilli': ledgerMilli,
          'reservedMilli': reservedMilli,
        };
      }).where((row) => row['onHandMilli'] != row['ledgerMilli'] ||
          (row['reservedMilli'] as int) < 0 || (row['reservedMilli'] as int) > (row['onHandMilli'] as int)).toList()
        ..sort((a, b) {
          final shop = (a['shopId'] as String).compareTo(b['shopId'] as String);
          if (shop != 0) return shop;
          final name = (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
          if (name != 0) return name;
          final sku = (a['sku'] as String).compareTo(b['sku'] as String);
          return sku != 0 ? sku : (a['id'] as String).compareTo(b['id'] as String);
        });
      return {'items': mismatches.take(100).toList(), 'mismatchCount': mismatches.length, 'basis': basis};
    }

    if (parts.first == 'inventory' && parts.length == 3 &&
        const {'count-token', 'counts', 'movements'}.contains(parts[2])) {
      final item = _inventoryFind(parts[1]);
      if (parts[2] == 'count-token') {
        final movements = state.movementsByItem[item.id] ?? const <Map<String, dynamic>>[];
        return {
          'quantityMilli': _inventoryMilli(item.quantity),
          'movementRevision': movements.length,
          'reservedMilli': _inventoryMilli(item.reserved),
        };
      }
      if (parts[2] == 'counts') {
        final counts = (state.countsByItem[item.id] ?? const <Map<String, dynamic>>[])
            .map(_inventoryCopy).toList()
          ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
        return {'counts': counts.take(50).toList(), 'hasMore': counts.length > 50};
      }
      final movements = (state.movementsByItem[item.id] ?? const <Map<String, dynamic>>[])
          .map(_inventoryCopy).toList()
        ..sort((a, b) {
          final date = (b['createdAt'] as String).compareTo(a['createdAt'] as String);
          return date != 0 ? date : (b['id'] as String).compareTo(a['id'] as String);
        });
      return {'movements': movements.take(100).toList(), 'hasMore': movements.length > 100};
    }

    if (parts.first == 'inventory' && parts.length == 3 && parts[2] == 'availability') {
      final item = _inventoryFind(parts[1]);
      final availability = _branches.toList()..sort((a, b) => a.code.compareTo(b.code));
      return {
        'availability': availability.map((branch) {
          final match = _parts.where((part) => part.shopId == branch.id && part.sku == item.sku).firstOrNull;
          return {
            'shopId': branch.id,
            'quantity': match == null ? 0 : match.available,
            'unit': match?.unit ?? '',
          };
        }).toList(),
      };
    }

    if (parts.first == 'stock-transfers' && parts.length == 1) {
      final transfers = state.transfers.where((transfer) => scope == 'all' ||
          transfer['sourceShopId'] == scope || transfer['destinationShopId'] == scope)
          .map(_inventoryTransferView).toList()
        ..sort((a, b) => (b['createdAt'] as String).compareTo(a['createdAt'] as String));
      return {'transfers': transfers.take(200).toList()};
    }
    if (parts.first == 'stock-transfers' && parts.length == 3 && parts[2] == 'receipts') {
      final transfer = state.transfers.where((row) => row['id'] == parts[1]).firstOrNull;
      if (transfer == null) _inventoryError(404, 'NOT_FOUND', 'Stock transfer not found.');
      if (scope != 'all' && transfer['sourceShopId'] != scope && transfer['destinationShopId'] != scope) {
        _inventoryError(404, 'NOT_FOUND', 'Stock transfer not found.');
      }
      return _inventoryTransferHistory(transfer);
    }
    if (parts.first == 'stock-transfers') {
      _inventoryError(404, 'NOT_FOUND', 'Inventory history not found.');
    }
    return null;
  }

  Future<Map<String, dynamic>?> _writeInventoryDemo(
    String path,
    Map<String, Object?> body,
    String key,
  ) async {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty || !const {'inventory', 'stock-transfers'}.contains(parts.first)) return null;
    final state = _inventoryDemoState;

    if (parts.first == 'inventory' && parts.length == 3 && parts[1] == 'import' && parts[2] == 'validate') {
      if (!isOwner) _inventoryError(403, 'BRANCH_FORBIDDEN', 'Only the owner can validate inventory imports.');
      final shopId = _inventoryText(body['shopId'], 'branch', max: 80);
      _inventoryScope(shopId);
      final rows = _inventoryCatalogRows(body['items'], importDefaults: true);
      final duplicates = _inventoryImportDuplicates(shopId, rows);
      return {
        'valid': duplicates.isEmpty,
        'rowCount': rows.length,
        'duplicates': duplicates,
        'message': duplicates.isEmpty
            ? 'Rows validated; no records have been written.'
            : 'Resolve duplicate SKU/barcode values before committing.',
      };
    }

    if (parts.first == 'inventory' && parts.length == 1) {
      if (!isOwner) _inventoryError(403, 'BRANCH_FORBIDDEN', 'Only the owner can add inventory items.');
      final shopId = _inventoryText(body['shopId'], 'branch', max: 80);
      _inventoryScope(shopId);
      final row = _inventoryCatalogRows([body], importDefaults: false).single;
      const route = 'POST:/inventory';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      if (_parts.any((item) => item.shopId == shopId && item.sku.toUpperCase() == row['sku'])) {
        _inventoryError(409, 'CONFLICT', 'This SKU already exists in the branch.');
      }
      final item = _inventoryCreateItem(state, shopId, row, _inventoryNow(state), 'Opening stock');
      final response = {'id': item.id};
      _inventoryRemember(state, route, body, key, response);
      return response;
    }

    if (parts.first == 'inventory' && parts.length == 2 && parts[1] == 'import') {
      if (!isOwner) _inventoryError(403, 'BRANCH_FORBIDDEN', 'Only the owner can import inventory.');
      final shopId = _inventoryText(body['shopId'], 'branch', max: 80);
      _inventoryScope(shopId);
      final rows = _inventoryCatalogRows(body['items'], importDefaults: true);
      const route = 'POST:/inventory/import';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      final duplicates = _inventoryImportDuplicates(shopId, rows);
      if (duplicates.isNotEmpty) {
        _inventoryError(409, 'CONFLICT', 'Import contains duplicate SKU/barcode values: ${duplicates.take(10).join(', ')}');
      }
      final at = _inventoryNow(state);
      for (final row in rows) {
        _inventoryCreateItem(state, shopId, row, at, 'Validated catalogue import opening balance');
      }
      final response = {'imported': rows.length};
      _inventoryRemember(state, route, body, key, response);
      return response;
    }

    if (parts.first == 'inventory' && parts.length == 3 && parts[2] == 'counts') {
      final item = _inventoryFind(parts[1]);
      final route = 'POST:/inventory/${parts[1]}/counts';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      final expected = _inventoryInt(body['expectedQuantityMilli'], 'expected quantity');
      final revision = _inventoryInt(body['expectedMovementRevision'], 'movement revision');
      final counted = _inventoryInt(body['countedQuantityMilli'], 'counted quantity');
      final reason = _inventoryText(body['reason'], 'count reason');
      final movements = state.movementsByItem.putIfAbsent(item.id, () => []);
      if (expected != _inventoryMilli(item.quantity) || revision != movements.length) {
        _inventoryError(409, 'CONFLICT', 'Stock changed after the count began. Refresh inventory and recount.');
      }
      if (counted < _inventoryMilli(item.reserved)) {
        _inventoryError(409, 'CONFLICT', 'The available stock changed or is insufficient. Refresh inventory.');
      }
      final delta = counted - expected;
      final id = 'demo-stock-count-${state.nextCount++}';
      final at = _inventoryNow(state);
      state.countsByItem.putIfAbsent(item.id, () => []).insert(0, {
        'id': id,
        'expectedQuantityMilli': expected,
        'countedQuantityMilli': counted,
        'reason': reason,
        'createdAt': at,
        'createdByName': isOwner ? 'Owner workspace' : managerActorName,
      });
      if (delta != 0) {
        final index = _parts.indexWhere((part) => part.id == item.id);
        _parts[index] = item.copyWith(quantity: counted / 1000);
        _inventoryRecordMovement(state, item, delta, 'Stock count: $reason', at, 'STOCK_COUNT', null, 'scm_$id');
      }
      final response = {'id': id, 'itemId': item.id};
      _inventoryRemember(state, route, body, key, response);
      return response;
    }

    if (parts.first == 'inventory' && parts.length == 3 && parts[2] == 'reorder-draft') {
      final item = _inventoryFind(parts[1]);
      final route = 'POST:/inventory/${parts[1]}/reorder-draft';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      final supplierId = _inventoryText(body['supplierId'], 'supplier', max: 100);
      final quantityMilli = _inventoryInt(body['quantityMilli'], 'reorder quantity', min: 1);
      final expectedQuantityMilli = _inventoryInt(body['expectedQuantityMilli'], 'expected stock quantity');
      final expectedMinimumMilli = _inventoryInt(body['expectedMinimumMilli'], 'expected minimum quantity');
      if (_inventoryMilli(item.quantity) != expectedQuantityMilli ||
          _inventoryMilli(item.minimum) != expectedMinimumMilli || item.quantity >= item.minimum) {
        _inventoryError(409, 'CONFLICT', 'Stock or minimum changed. Refresh the item before planning a reorder.');
      }
      final operations = _operationalState;
      final activeOrder = operations.orders.where((order) => order['shopId'] == item.shopId &&
          const {'DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED'}.contains(order['status']) &&
          (order['lines'] as List).any((line) => '${(line as Map)['sku']}'.trim().toUpperCase() == item.sku.toUpperCase())).firstOrNull;
      if (activeOrder != null) {
        _inventoryError(409, 'CONFLICT', 'An active order for this SKU already exists (${activeOrder['orderNumber']}). Review it first.');
      }
      final supplier = operations.suppliers.where((row) => row['id'] == supplierId &&
          row['shopId'] == item.shopId && (row['isActive'] == 1 || row['isActive'] == true)).firstOrNull;
      if (supplier == null) _inventoryError(409, 'CONFLICT', 'Choose an active supplier for this branch.');
      final sequence = operations.nextOrder++;
      final at = _inventoryNow(state);
      final id = 'purchase_demo_$sequence';
      final orderNumber = 'PO-20261212-DEMO${sequence.toString().padLeft(2, '0')}';
      operations.orders.insert(0, {
        'id': id,
        'shopId': item.shopId,
        'orderNumber': orderNumber,
        'status': 'DRAFT',
        'notes': 'Low-stock reorder draft',
        'createdAt': at,
        'updatedAt': at,
        'supplierId': supplier['id'],
        'supplierName': supplier['name'],
        'lines': [
          {
            'id': 'po_line_demo_reorder_$sequence',
            'lineNumber': 1,
            'description': item.name,
            'sku': item.sku,
            'orderedQuantityMilli': quantityMilli,
            'receivedQuantityMilli': 0,
            'unit': item.unit,
            'unitCostPaise': null,
          },
        ],
        'receipts': <Map<String, dynamic>>[],
        'invoiceReferences': <Map<String, dynamic>>[],
        'supplierReturns': <Map<String, dynamic>>[],
        'supplierCreditReferences': <Map<String, dynamic>>[],
      });
      final response = {'id': id, 'orderNumber': orderNumber, 'status': 'DRAFT'};
      _inventoryRemember(state, route, body, key, response);
      return response;
    }

    if (parts.first == 'inventory' && parts.length == 3 && parts[2] == 'transfers') {
      final source = _inventoryFind(parts[1]);
      if (!isOwner) _inventoryError(403, 'BRANCH_FORBIDDEN', 'Only the owner can dispatch stock transfers.');
      final route = 'POST:/inventory/${parts[1]}/transfers';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      final destinationShopId = _inventoryText(body['destinationShopId'], 'destination branch', max: 80);
      final quantityMilli = _inventoryInt(body['quantityMilli'], 'transfer quantity', min: 1);
      final note = _inventoryText(body['note'] ?? '', 'transfer note', max: 200, required: false);
      if (!_branches.any((branch) => branch.id == destinationShopId) || destinationShopId == source.shopId) {
        _inventoryError(400, 'VALIDATION_ERROR', 'Choose a different active destination branch.');
      }
      if (quantityMilli > _inventoryMilli(source.available)) {
        _inventoryError(409, 'CONFLICT', 'Source stock changed or is insufficient. Refresh inventory.');
      }
      var destination = _parts.where((part) => part.shopId == destinationShopId && part.sku == source.sku).firstOrNull;
      if (destination != null && (destination.name != source.name || destination.brand != source.brand ||
          destination.category != source.category || destination.unit != source.unit)) {
        _inventoryError(409, 'CONFLICT', 'The destination item has different details for this SKU. Resolve the inventory catalog mismatch first.');
      }
      if (destination == null) {
        destination = PartStockItem(
          id: 'demo-stock-${destinationShopId.replaceAll('_', '-')}-${source.sku.toLowerCase()}',
          shopId: destinationShopId,
          name: source.name,
          sku: source.sku,
          barcode: source.barcode,
          fitment: source.fitment,
          brand: source.brand,
          category: source.category,
          rack: 'RECV-01',
          quantity: 0,
          minimum: source.minimum,
          unit: source.unit,
          sellingPricePaise: source.sellingPricePaise,
          purchasePricePaise: isOwner ? source.purchasePricePaise : null,
        );
        _parts.add(destination);
        state.movementsByItem[destination.id] = [];
        state.countsByItem[destination.id] = [];
      }
      final id = 'demo-stock-transfer-${state.nextTransfer++}';
      final at = _inventoryNow(state);
      final transfer = <String, dynamic>{
        'id': id,
        'sourceItemId': source.id,
        'destinationItemId': destination.id,
        'sourceShopId': source.shopId,
        'destinationShopId': destinationShopId,
        'sku': source.sku,
        'itemName': source.name,
        'brand': source.brand,
        'category': source.category,
        'unit': source.unit,
        'quantityMilli': quantityMilli,
        'note': note,
        'status': 'IN_TRANSIT',
        'createdAt': at,
        'dispatchedByName': 'Owner workspace',
        'receipts': <Map<String, dynamic>>[],
        'discrepancies': <Map<String, dynamic>>[],
        'closures': <Map<String, dynamic>>[],
        'event': null,
      };
      state.transfers.insert(0, transfer);
      final sourceIndex = _parts.indexWhere((part) => part.id == source.id);
      _parts[sourceIndex] = source.copyWith(quantity: source.quantity - quantityMilli / 1000);
      _inventoryRecordMovement(state, source, -quantityMilli, 'Transfer dispatched: $id', at, 'TRANSFER', id, 'strm_${id}_out');
      final response = {'id': id, 'status': 'IN_TRANSIT'};
      _inventoryRemember(state, route, body, key, response);
      return response;
    }

    if (parts.first == 'stock-transfers' && parts.length >= 3) {
      final transfer = state.transfers.where((row) => row['id'] == parts[1]).firstOrNull;
      if (transfer == null) _inventoryError(404, 'NOT_FOUND', 'Stock transfer not found.');
      if (!isOwner) _inventoryError(403, 'BRANCH_FORBIDDEN', 'Only the owner can manage stock transfers.');
      final action = parts[2];
      if (const {'receipts', 'receive', 'discrepancy-notes', 'shortfall-closure'}.contains(action)) {
        _inventoryScope(transfer['destinationShopId'] as String);
      } else {
        _inventoryScope(transfer['sourceShopId'] as String);
      }
      final route = 'POST:/$path';
      final replay = _inventoryReplay(state, route, body, key);
      if (replay != null) return replay;
      final receipts = (transfer['receipts'] as List).cast<Map<String, dynamic>>();
      final received = receipts.fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as int));
      final closures = (transfer['closures'] as List).cast<Map<String, dynamic>>();
      final activeClosure = closures.where((row) => row['reopenedAt'] == null).firstOrNull;
      final total = transfer['quantityMilli'] as int;
      final remaining = total - received;
      final at = _inventoryNow(state);

      if (action == 'receipts' && parts.length == 3) {
        // The receipt endpoint is scoped to the destination branch.
        _inventoryScope(transfer['destinationShopId'] as String);
        if (transfer['status'] != 'IN_TRANSIT' || activeClosure != null) {
          _inventoryError(409, 'CONFLICT', 'The transfer changed or the quantity exceeds the amount in transit. Refresh the transfer list.');
        }
        final quantityMilli = _inventoryInt(body['quantityMilli'], 'receipt quantity', min: 1);
        final note = _inventoryText(body['note'] ?? '', 'receipt note', max: 200, required: false);
        if (quantityMilli > remaining) {
          _inventoryError(409, 'CONFLICT', 'The transfer changed or the quantity exceeds the amount in transit. Refresh the transfer list.');
        }
        final item = _parts.where((part) => part.id == transfer['destinationItemId']).firstOrNull;
        if (item == null) _inventoryError(409, 'CONFLICT', 'Destination inventory changed. Refresh the transfer list.');
        final receiptId = 'demo-stock-receipt-${state.nextReceipt++}';
        final receipt = <String, dynamic>{
          'id': receiptId,
          'quantityMilli': quantityMilli,
          'note': note,
          'createdAt': at,
          'recordedBy': isOwner ? 'Owner workspace' : 'Branch manager',
        };
        receipts.add(receipt);
        final index = _parts.indexWhere((part) => part.id == item.id);
        _parts[index] = item.copyWith(quantity: item.quantity + quantityMilli / 1000);
        _inventoryRecordMovement(state, item, quantityMilli, 'Transfer receipt: ${transfer['id']}', at, 'TRANSFER', transfer['id'] as String, 'strmr_$receiptId');
        final nextReceived = received + quantityMilli;
        if (nextReceived == total) {
          transfer['status'] = 'RECEIVED';
          transfer['event'] = {
            'action': 'RECEIVED',
            'createdAt': at,
            'createdByName': isOwner ? 'Owner workspace' : 'Branch manager',
          };
        }
        final response = {'id': transfer['id'], 'receiptId': receiptId, 'quantityMilli': quantityMilli};
        _inventoryRemember(state, route, body, key, response);
        return response;
      }

      if (action == 'receive' && parts.length == 3 || action == 'cancel' && parts.length == 3) {
        if (transfer['status'] != 'IN_TRANSIT' || activeClosure != null ||
            (action == 'cancel' && receipts.isNotEmpty) ||
            (action == 'receive' && receipts.isNotEmpty && received != total)) {
          _inventoryError(409, 'CONFLICT', 'This transfer is no longer eligible for that action. Refresh the transfer list.');
        }
        if (action == 'receive' && receipts.isEmpty) {
          final item = _parts.where((part) => part.id == transfer['destinationItemId']).firstOrNull;
          if (item == null) _inventoryError(409, 'CONFLICT', 'Destination inventory changed. Refresh the transfer list.');
          final index = _parts.indexWhere((part) => part.id == item.id);
          _parts[index] = item.copyWith(quantity: item.quantity + total / 1000);
          _inventoryRecordMovement(state, item, total, 'Transfer received: ${transfer['id']}', at, 'TRANSFER', transfer['id'] as String, 'strm_${transfer['id']}_in');
        } else if (action == 'cancel') {
          final item = _parts.where((part) => part.id == transfer['sourceItemId']).firstOrNull;
          if (item == null) _inventoryError(409, 'CONFLICT', 'Source inventory changed. Refresh the transfer list.');
          final index = _parts.indexWhere((part) => part.id == item.id);
          _parts[index] = item.copyWith(quantity: item.quantity + total / 1000);
          _inventoryRecordMovement(state, item, total, 'Transfer cancelled: ${transfer['id']}', at, 'TRANSFER', transfer['id'] as String, 'strm_${transfer['id']}_cancel');
        }
        transfer['status'] = action == 'receive' ? 'RECEIVED' : 'CANCELLED';
        transfer['event'] = {
          'action': action == 'receive' ? 'RECEIVED' : 'CANCELLED',
          'createdAt': at,
          'createdByName': 'Owner workspace',
        };
        final response = {'id': transfer['id'], 'status': transfer['status']};
        _inventoryRemember(state, route, body, key, response);
        return response;
      }

      if (action == 'discrepancy-notes' && parts.length == 3) {
        _inventoryScope(transfer['destinationShopId'] as String);
        if (transfer['status'] != 'IN_TRANSIT' || activeClosure != null) {
          _inventoryError(409, 'CONFLICT', 'The transfer is no longer in transit. Refresh the transfer list.');
        }
        final kind = _inventoryText(body['kind'], 'observation type', max: 20);
        final quantityMilli = _inventoryInt(body['quantityMilli'], 'observed quantity', min: 1);
        final note = _inventoryText(body['note'], 'description', max: 200);
        if (!const {'MISSING', 'DAMAGED', 'OTHER'}.contains(kind) || quantityMilli > remaining) {
          _inventoryError(409, 'CONFLICT', 'The noted quantity exceeds the amount in transit. Refresh the transfer list.');
        }
        final noteId = 'demo-stock-discrepancy-${state.nextDiscrepancy++}';
        (transfer['discrepancies'] as List).add({
          'id': noteId,
          'kind': kind,
          'quantityMilli': quantityMilli,
          'note': note,
          'createdAt': at,
          'recordedBy': isOwner ? 'Owner workspace' : 'Branch manager',
        });
        final response = {'id': transfer['id'], 'noteId': noteId};
        _inventoryRemember(state, route, body, key, response);
        return response;
      }

      if (action == 'shortfall-closure' && parts.length == 3) {
        final kind = _inventoryText(body['kind'], 'shortfall type', max: 20);
        final expectedReceived = _inventoryInt(body['expectedReceivedMilli'], 'received quantity');
        final shortfall = _inventoryInt(body['shortfallMilli'], 'shortfall quantity', min: 1);
        final reason = _inventoryText(body['reason'], 'shortfall reason', max: 300);
        if (transfer['status'] != 'IN_TRANSIT' || activeClosure != null || expectedReceived != received || shortfall != remaining ||
            !const {'MISSING', 'DAMAGED', 'OTHER'}.contains(kind)) {
          _inventoryError(409, 'CONFLICT', 'The transfer changed or was already closed. Refresh before settling the remaining quantity.');
        }
        final closureId = 'demo-stock-closure-${state.nextClosure++}';
        closures.insert(0, {
          'id': closureId,
          'shortfallMilli': shortfall,
          'kind': kind,
          'reason': reason,
          'createdAt': at,
          'recordedBy': isOwner ? 'Owner workspace' : 'Branch manager',
          'reopenId': null,
          'reopenReason': null,
          'reopenedAt': null,
          'reopenedBy': null,
        });
        final response = {'id': transfer['id'], 'closureId': closureId, 'status': 'SHORT_CLOSED'};
        _inventoryRemember(state, route, body, key, response);
        return response;
      }

      if (action == 'shortfall-reopen' && parts.length == 3) {
        final expectedClosureId = _inventoryText(body['expectedClosureId'], 'shortfall closure', max: 128);
        final reason = _inventoryText(body['reason'], 'correction reason', max: 300);
        final closure = closures.where((row) => row['id'] == expectedClosureId).firstOrNull;
        if (closure == null) _inventoryError(404, 'NOT_FOUND', 'Transfer closure not found.');
        if (transfer['status'] != 'IN_TRANSIT' || closure['reopenedAt'] != null) {
          _inventoryError(409, 'CONFLICT', 'The closure changed or was already reopened. Refresh the transfer.');
        }
        final reopenId = 'demo-stock-reopen-${state.nextReopen++}';
        closure['reopenId'] = reopenId;
        closure['reopenReason'] = reason;
        closure['reopenedAt'] = at;
        closure['reopenedBy'] = isOwner ? 'Owner workspace' : 'Branch manager';
        final response = {'id': transfer['id'], 'reopenId': reopenId, 'status': 'IN_TRANSIT'};
        _inventoryRemember(state, route, body, key, response);
        return response;
      }
    }

    if (parts.first == 'stock-transfers') {
      _inventoryError(404, 'NOT_FOUND', 'Stock transfer action not found.');
    }
    return null;
  }
}
