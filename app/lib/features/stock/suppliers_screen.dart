import 'dart:convert';
import '../../widgets/garage_summary.dart';
import '../../data/models.dart';
import 'stock_quantity.dart';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_localizations.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../core/theme/classic_theme.dart';
import '../../core/format/indian_format.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';

class SuppliersScreen extends ConsumerStatefulWidget {
  const SuppliersScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends ConsumerState<SuppliersScreen> {
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _orders = [];
  final Map<String, Map<String, dynamic>> _orderDetails = {};
  final Set<String> _loadingOrderDetails = {};
  bool _loading = true;
  int _tab = 0;
  String _query = '';
  bool _pendingOnly = false;
  bool _pending(Map<String, dynamic> order) => (order['pendingStockCount'] as num? ?? 0) > 0;
  int _loadGeneration = 0;
  String? _requestedShop;
  String? _loadedShop;
  String? _error;

  DateTime get _businessToday =>
      ref.read(appConfigProvider).useSyntheticData ? DateTime(2026, 12, 12) : DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _refreshOrders() async {
    final visibleDetails = _orderDetails.keys.toList();
    final shop = ref.read(selectedShopProvider);
    await _load();
    if (!mounted || _loadedShop != shop || _error != null) return;
    await Future.wait(visibleDetails.where(_expanded.contains).map(_loadOrderDetail));
  }

  final _expanded = <String>{};
  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final shop = ref.read(selectedShopProvider);
    final branchChanged = _requestedShop != null && _requestedShop != shop;
    _requestedShop = shop;
    setState(() {
      _loading = true;
      _error = null;
      if (branchChanged) {
        _orderDetails.clear();
        _expanded.clear();
        _pendingOnly = false;
      }
    });
    try {
      final api = ref.read(apiClientProvider);
      final query = {'shop_id': shop};
      final values = await Future.wait([
        api.readStaff('suppliers', query: query),
        api.readStaff('purchase-orders', query: query),
      ]);
      if (!mounted || generation != _loadGeneration || shop != ref.read(selectedShopProvider)) {
        return;
      }
      setState(() {
        _suppliers = (values[0]['suppliers'] as List<dynamic>).cast<Map<String, dynamic>>();
        _orders = (values[1]['purchaseOrders'] as List<dynamic>).cast<Map<String, dynamic>>();
        _loading = false;
        _loadedShop = shop;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration || shop != ref.read(selectedShopProvider)) {
        return;
      }
      setState(() {
        _loading = false;
        _error = error is ApiException ? error.message : 'Could not load supplier records.';
      });
    }
  }

  Future<void> _addSupplier() async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _SupplierDialog(),
    );
    if (result == null || !mounted) return;
    final shop = ref.read(selectedShopProvider);
    if (shop == 'all') return;
    final body = <String, Object?>{...result, 'shopId': shop};
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Saving supplier',
            body: body,
            submit: (payload, key) => ref
                .read(apiClientProvider)
                .writeStaff('suppliers', body: payload, idempotencyKey: key)));
    if (saved != true || !mounted) {
      if (mounted) await _load();
      return;
    }
    await _load();
  }

  Future<void> _editSupplier(Map<String, dynamic> supplier) async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SupplierDialog(supplier: supplier),
    );
    if (result == null || !mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Saving supplier profile',
            body: result,
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'suppliers/${supplier['id']}/profile',
                body: payload,
                idempotencyKey: key)));
    if (mounted) await _load();
    if (saved != true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Supplier profile was not confirmed. The list has been refreshed.')));
    }
  }

  Future<void> _supplierHistory(Map<String, dynamic> supplier) async {
    await showDialog<void>(
        context: context,
        builder: (_) =>
            _SupplierHistoryDialog(client: ref.read(apiClientProvider), supplier: supplier));
  }

  Future<void> _newOrder(List<PartStockItem> parts) async {
    final active = _suppliers.where((s) => s['isActive'] == 1 || s['isActive'] == true).toList();
    if (active.isEmpty) {
      setState(() => _tab = 1);
      await _addSupplier();
      return;
    }
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PurchaseOrderDialog(
        suppliers: active,
        parts: parts,
        allowUnitCost: ref.read(bootstrapProvider).value?.actor.isOwner ?? false,
      ),
    );
    if (result == null || !mounted) return;
    final shop = ref.read(selectedShopProvider);
    if (shop == 'all') return;
    final body = <String, Object?>{...result, 'shopId': shop};
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Creating purchase order',
            body: body,
            submit: (payload, key) => ref
                .read(apiClientProvider)
                .writeStaff('purchase-orders', body: payload, idempotencyKey: key)));
    if (saved != true || !mounted) {
      if (mounted) await _load();
      return;
    }
    await _load();
  }

  Future<void> _changeSupplierStatus(Map<String, dynamic> supplier) async {
    final wasActive = supplier['isActive'] == 1 || supplier['isActive'] == true;
    final nextActive = !wasActive;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(nextActive ? 'Reactivate supplier?' : 'Deactivate supplier?'),
              content: Text(nextActive
                  ? 'This supplier will be available for new purchase orders.'
                  : 'This supplier will remain in existing purchase history but cannot be used for new orders.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: ClassicColors.stockAccent, foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(nextActive ? 'Reactivate' : 'Deactivate')),
              ],
            ));
    if (confirmed != true || !mounted) return;
    final body = <String, Object?>{
      'expectedUpdatedAt': '${supplier['updatedAt']}',
      'isActive': nextActive,
    };
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
              title: nextActive ? 'Reactivating supplier' : 'Deactivating supplier',
              body: body,
              submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                  'suppliers/${supplier['id']}/status',
                  body: payload,
                  idempotencyKey: key),
            ));
    if (!mounted) return;
    await _load();
    if (saved != true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Supplier status was not confirmed. The list has been refreshed.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final bootstrap = ref.watch(bootstrapProvider).value;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.stock);
    if (_requestedShop != shop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(selectedShopProvider) == shop && _requestedShop != shop) _load();
      });
    }
    final scopeLoaded = _loadedShop == shop && _error == null;
    final canWrite = scopeLoaded &&
        !_loading &&
        shop != 'all' &&
        (bootstrap?.actor.isOwner == true || bootstrap?.actor.assignedShopId == shop);
    final parts = ref.watch(stockProvider).value?.where((p) => p.shopId == shop).toList() ??
        const <PartStockItem>[];
    final visible = _orders
        .where((o) =>
            (!_pendingOnly || _pending(o)) &&
            [o['supplierName'], o['orderNumber'], o['partNames'], o['partCodes']]
                .join(' ')
                .toLowerCase()
                .contains(_query))
        .toList();
    final pendingCount = _orders.where(_pending).length;
    return RefreshIndicator(
      onRefresh: _refreshOrders,
      child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ClassicSpacing.page(context),
          children: [
            if (!widget.embedded)
              ClassicPageHeader(
                title: 'Purchases',
                eyebrow: shop == 'all'
                    ? 'All branches • view only'
                    : shop.replaceAll('_', ' ').toUpperCase(),
                area: ClassicArea.stock,
                bottomSpacing: 12,
                action: IconButton(
                  onPressed: _loading ? null : _refreshOrders,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                ),
              ),
            GarageTabs(
                labels: const ['Orders', 'Suppliers'],
                index: _tab,
                onSelect: (i) => setState(() => _tab = i),
                color: areaStyle.accent),
            if (_error != null)
              Card(
                  color: ClassicColors.dangerPale,
                  child: ListTile(
                      leading: const Icon(Icons.error_outline, color: ClassicColors.danger),
                      title: const Text('Could not load supplier records',
                          style:
                              TextStyle(color: ClassicColors.danger, fontWeight: FontWeight.w700)),
                      subtitle: Text(_error!),
                      trailing: TextButton(
                          onPressed: _loading ? null : _load, child: const Text('Retry')))),
            if (_loading) const LinearProgressIndicator(),
            if (_tab == 1) ...[
              if (canWrite)
                OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: areaStyle.accent,
                        side: BorderSide(color: areaStyle.accent)),
                    onPressed: canWrite ? _addSupplier : null,
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Add supplier')),
              const SizedBox(height: 12),
              if (scopeLoaded) _SectionTitle(title: 'Suppliers', count: _suppliers.length),
              if (scopeLoaded && _suppliers.isEmpty)
                const _EmptyState(text: 'No suppliers recorded at this branch.')
              else if (scopeLoaded)
                ..._suppliers.map((s) => Card(
                        child: ListTile(
                      leading: CircleAvatar(
                          backgroundColor: areaStyle.tint,
                          child: Icon(Icons.storefront_outlined, color: areaStyle.accent)),
                      title: Text('${s['name']}'),
                      subtitle: Text([
                        if ('${s['contactName']}'.isNotEmpty) '${s['contactName']}',
                        if ('${s['phone']}'.isNotEmpty) '${s['phone']}',
                        if ('${s['email']}'.isNotEmpty) '${s['email']}'
                      ].join(' • ')),
                      trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            switch (value) {
                              case 'history':
                                _supplierHistory(s);
                              case 'edit':
                                _editSupplier(s);
                              case 'status':
                                _changeSupplierStatus(s);
                            }
                          },
                          itemBuilder: (_) => [
                                const PopupMenuItem(
                                    value: 'history', child: Text('Profile history')),
                                if (canWrite)
                                  const PopupMenuItem(value: 'edit', child: Text('Edit supplier')),
                                if (canWrite)
                                  PopupMenuItem(
                                      value: 'status',
                                      child: Text(s['isActive'] == 1 || s['isActive'] == true
                                          ? 'Deactivate'
                                          : 'Reactivate')),
                              ]),
                    ))),
            ] else ...[
              if (canWrite)
                FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
                    onPressed: canWrite ? () => _newOrder(parts) : null,
                    icon: const Icon(Icons.post_add),
                    label: const Text('New purchase order')),
              const SizedBox(height: 12),
              const Text(
                  'Receive the delivery, then add it to stock. Track supplier payments separately.',
                  style: TextStyle(color: ClassicColors.muted, fontSize: 13)),
              const SizedBox(height: 12),
              TextFormField(
                  initialValue: _query,
                  onChanged: (v) => setState(() => _query = v.toLowerCase().trim()),
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search), hintText: 'Part, supplier or order number')),
              if (scopeLoaded && (pendingCount > 0 || _pendingOnly))
                Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                        label: Text('To add to stock · $pendingCount'),
                        selected: _pendingOnly,
                        onSelected: (v) => setState(() => _pendingOnly = v))),
              const SizedBox(height: 12),
              if (scopeLoaded && visible.isEmpty)
                _EmptyState(text: _orders.isEmpty ? 'No purchase orders yet.' : 'No orders match.')
              else if (scopeLoaded)
                ...visible.map((order) => Card(
                    key: ValueKey(order['id']),
                    child: ExpansionTile(
                      key: ValueKey(order['id']),
                      initiallyExpanded: _expanded.contains(order['id']),
                      title: Text('${order["supplierName"]}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (order['partNames'] != null)
                          Text('${order["partNames"]}',
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(
                            '${order["orderNumber"]}${shop == "all" ? " · ${order["shopId"]}" : ""}',
                            style: const TextStyle(fontSize: 12, color: ClassicColors.muted)),
                        const SizedBox(height: 5),
                        StatusBadge(
                          label: purchaseOrderStatusDisplay(
                                  '${order['status']}', AppLocalizations.of(context))
                              .label,
                          tone: purchaseOrderStatusDisplay(
                                  '${order['status']}', AppLocalizations.of(context))
                              .tone,
                        ),
                        if (_pending(order))
                          const Text('Add received parts to stock',
                              style: TextStyle(
                                  color: ClassicColors.stockAccent, fontWeight: FontWeight.w700)),
                      ]),
                      onExpansionChanged: (expanded) {
                        if (expanded) {
                          _expanded.add(order['id'] as String);
                        } else {
                          _expanded.remove(order['id']);
                        }
                        if (expanded) {
                          _loadOrderDetail('${order['id']}');
                        }
                      },
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        if (_loadingOrderDetails.contains('${order['id']}'))
                          const LinearProgressIndicator(),
                        if (_orderDetails['${order['id']}'] case final detail?) ...[
                          for (final line in (detail['lines'] as List<dynamic>)
                              .cast<Map<String, dynamic>>()) ...[
                            _PurchaseOrderLineTile(
                              line: line,
                              canReceive: canWrite &&
                                  ['ORDERED', 'PARTIALLY_RECEIVED'].contains(detail['status']) &&
                                  (line['receivedQuantityMilli'] as num) <
                                      (line['orderedQuantityMilli'] as num),
                              onReceive: () => _recordReceipt('${order['id']}', line),
                            ),
                            for (final receipt
                                in ((detail['receipts'] as List<dynamic>?) ?? const [])
                                    .cast<Map<String, dynamic>>()
                                    .where((r) => r['lineId'] == line['id']))
                              _ReceiptStockTile(
                                receipt: receipt,
                                unit: '${line['unit']}',
                                canWrite: canWrite,
                                onPost: () => _postReceiptToStock('${order['id']}', receipt),
                                returns: ((detail['supplierReturns'] as List<dynamic>?) ?? const [])
                                    .cast<Map<String, dynamic>>()
                                    .where((r) => r['receiptId'] == receipt['id'])
                                    .toList(),
                                credits: ((detail['supplierCreditReferences'] as List<dynamic>?) ??
                                        const [])
                                    .cast<Map<String, dynamic>>(),
                                onRecordCredit: (returnRow) => _recordCreditReference(
                                    '${order['id']}',
                                    returnRow,
                                    ((detail['invoiceReferences'] as List<dynamic>?) ?? const [])
                                        .cast<Map<String, dynamic>>()),
                                onVoidCredit: (returnRow, credit) =>
                                    _voidCreditReference('${order['id']}', returnRow, credit),
                                onReturn: () => _returnReceiptStock(
                                    '${order['id']}',
                                    receipt,
                                    '${line['unit']}',
                                    ((detail['supplierReturns'] as List<dynamic>?) ?? const [])
                                        .cast<Map<String, dynamic>>()
                                        .where((r) => r['receiptId'] == receipt['id'])
                                        .toList()),
                              ),
                          ],
                          if (order['status'] == 'DRAFT') ...[
                            const Text(
                                'Contact the supplier first. This only updates your records.',
                                style: TextStyle(color: ClassicColors.muted)),
                            FilledButton(
                                onPressed: canWrite ? () => _markOrdered('${order["id"]}') : null,
                                child: const Text('Mark ordered')),
                          ],
                          ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: const Text('Invoice references'),
                              children: [
                                for (final invoice
                                    in ((detail['invoiceReferences'] as List<dynamic>?) ?? const [])
                                        .cast<Map<String, dynamic>>())
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title:
                                        Text('${invoice['reference']} · ${invoice['invoiceDate']}'),
                                    subtitle: Text(invoice['voidedAt'] == null
                                        ? 'Recorded ${invoice['recordedAt']} · ${invoice['recordedBy']}'
                                        : 'Voided ${invoice['voidedAt']} · ${invoice['voidedBy']}\nReason: ${invoice['voidReason']}'),
                                    trailing: canWrite && invoice['voidedAt'] == null
                                        ? TextButton(
                                            onPressed: () =>
                                                _voidInvoiceReference('${order['id']}', invoice),
                                            child: const Text('Void'))
                                        : null,
                                  ),
                                if (canWrite)
                                  Align(
                                      alignment: Alignment.centerLeft,
                                      child: OutlinedButton.icon(
                                          onPressed: () =>
                                              _recordInvoiceReference('${order['id']}'),
                                          icon: const Icon(Icons.receipt_long_outlined),
                                          label: const Text('Record invoice reference'))),
                              ]),
                        ],
                      ],
                    ))),
            ],
          ]),
    );
  }

  Future<void> _recordInvoiceReference(String orderId) async {
    final body = await showDialog<Map<String, Object?>>(
        context: context, builder: (_) => _InvoiceReferenceDialog(businessToday: _businessToday));
    if (body == null || !mounted) return;
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Recording invoice reference',
            body: body,
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/invoice-references',
                body: payload,
                idempotencyKey: key)));
    if (mounted) await _loadOrderDetail(orderId);
  }

  Future<void> _voidInvoiceReference(String orderId, Map<String, dynamic> reference) async {
    final reason = await showDialog<String>(
        context: context,
        builder: (_) => _VoidInvoiceReferenceDialog(reference: '${reference['reference']}'));
    if (reason == null || !mounted) return;
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Voiding invoice reference',
            body: {'reason': reason},
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/invoice-references/${reference['id']}/void',
                body: payload,
                idempotencyKey: key)));
    if (mounted) await _loadOrderDetail(orderId);
  }

  Future<void> _returnReceiptStock(String orderId, Map<String, dynamic> receipt, String unit,
      List<Map<String, dynamic>> returns) async {
    final returned =
        returns.fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as num).toInt());
    final remaining = (receipt['quantityMilli'] as num).toInt() - returned;
    final body = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _SupplierReturnDialog(unit: unit, remainingMilli: remaining));
    if (body == null || !mounted) return;
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Recording physical supplier return',
            body: body,
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/receipts/${receipt['id']}/returns',
                body: payload,
                idempotencyKey: key)));
    if (mounted) {
      ref.invalidate(stockProvider);
      ref.invalidate(overviewProvider);
      await _loadOrderDetail(orderId);
    }
  }

  Future<void> _recordCreditReference(
      String orderId, Map<String, dynamic> returnRow, List<Map<String, dynamic>> invoices) async {
    final body = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _InvoiceReferenceDialog(
            isCredit: true, invoiceReferences: invoices, businessToday: _businessToday));
    if (body == null || !mounted) return;
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Recording supplier credit reference',
            body: body,
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/returns/${returnRow['id']}/credit-references',
                body: payload,
                idempotencyKey: key)));
    if (mounted) await _loadOrderDetail(orderId);
  }

  Future<void> _voidCreditReference(
      String orderId, Map<String, dynamic> returnRow, Map<String, dynamic> credit) async {
    final reason = await showDialog<String>(
        context: context,
        builder: (_) =>
            _VoidInvoiceReferenceDialog(reference: '${credit['reference']}', isCredit: true));
    if (reason == null || !mounted) return;
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Voiding supplier credit reference',
            body: {'reason': reason},
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/returns/${returnRow['id']}/credit-references/${credit['id']}/void',
                body: payload,
                idempotencyKey: key)));
    if (mounted) await _loadOrderDetail(orderId);
  }

  Future<void> _loadOrderDetail(String id) async {
    final shop = ref.read(selectedShopProvider);
    setState(() => _loadingOrderDetails.add(id));
    try {
      final data = await ref
          .read(apiClientProvider)
          .readStaff('purchase-orders/$id', query: {'shop_id': shop});
      if (!mounted || shop != ref.read(selectedShopProvider) || _loadedShop != shop) return;
      setState(() => _orderDetails[id] = data['purchaseOrder'] as Map<String, dynamic>);
    } catch (error) {
      if (mounted) {
        final message =
            error is ApiException ? error.message : 'Could not load purchase order lines.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _loadingOrderDetails.remove(id));
    }
  }

  Future<void> _recordReceipt(String orderId, Map<String, dynamic> line) async {
    final quantityMilli = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReceiptQuantityDialog(
        description: '${line['description']}',
        unit: '${line['unit']}',
        remainingMilli: (line['orderedQuantityMilli'] as num).toInt() -
            (line['receivedQuantityMilli'] as num).toInt(),
      ),
    );
    if (quantityMilli == null || !mounted) return;
    final body = <String, Object?>{
      'lines': [
        {'lineId': '${line['id']}', 'quantityMilli': quantityMilli}
      ],
      'note': '',
    };
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Recording received quantity',
            body: body,
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                  'purchase-orders/$orderId/receipts',
                  body: payload,
                  idempotencyKey: key,
                )));
    if (!mounted) return;
    _orderDetails.remove(orderId);
    await _load();
    if (mounted) await _loadOrderDetail(orderId);
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Received. Review the delivery below to add it to stock.')));
    }
  }

  Future<void> _markOrdered(String id) async {
    final body = <String, Object?>{};
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Marking order as ordered',
            body: body,
            submit: (payload, key) => ref
                .read(apiClientProvider)
                .writeStaff('purchase-orders/$id/order', body: payload, idempotencyKey: key)));
    if (mounted) {
      _orderDetails.remove(id);
      await _load();
      if (mounted) await _loadOrderDetail(id);
    }
  }

  Future<void> _postReceiptToStock(String orderId, Map<String, dynamic> receipt) async {
    final itemId = receipt['matchingItemId'];
    if (itemId is! String) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('Add to stock?'),
              content: Text(
                  'Add ${stockUnits((receipt['quantityMilli'] as num) / 1000)} to ${receipt['matchingItemName']}? Skip this if you already added it manually.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Cancel')),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: ClassicColors.stockAccent, foregroundColor: Colors.white),
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Add to stock')),
              ],
            ));
    if (confirmed != true || !mounted) return;
    final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PendingWriteDialog(
            title: 'Posting receipt to stock',
            body: {'itemId': itemId},
            submit: (payload, key) => ref.read(apiClientProvider).writeStaff(
                'purchase-orders/$orderId/receipts/${receipt['id']}/stock',
                body: payload,
                idempotencyKey: key)));
    if (!mounted) return;
    ref.invalidate(stockProvider);
    ref.invalidate(overviewProvider);
    _orderDetails.remove(orderId);
    await _load();
    if (mounted) await _loadOrderDetail(orderId);
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Receipt posted to stock.')));
    }
  }
}

typedef _Submit = Future<void> Function(Map<String, Object?> body, String key);

class _PendingWriteDialog extends StatefulWidget {
  const _PendingWriteDialog({required this.title, required this.body, required this.submit});
  final String title;
  final Map<String, Object?> body;
  final _Submit submit;
  @override
  State<_PendingWriteDialog> createState() => _PendingWriteDialogState();
}

class _PendingWriteDialogState extends State<_PendingWriteDialog> {
  late final String _key = newOperationKey();
  late final Map<String, Object?> _body = Map.unmodifiable(widget.body);
  bool _saving = false;
  bool _complete = false;
  bool _canDismiss = false;
  String? _message;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _send());
  }

  Future<void> _send() async {
    if (!mounted) return;
    if (_saving || _complete) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.submit(_body, _key);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _complete = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop(true);
      });
    } catch (error) {
      if (!mounted) return;
      final detail = error is ApiException ? error.message : 'The server outcome is not confirmed.';
      final definite = error is ApiException &&
          ((error.statusCode >= 400 && error.statusCode < 500) || error.code == 'NOT_IMPLEMENTED');
      setState(() {
        _saving = false;
        _canDismiss = definite;
        _message = definite
            ? '$detail The request was rejected. Close this dialog and refresh before editing.'
            : '$detail Retry this exact request with the same key. Do not start another copy.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: _complete || _canDismiss,
      child: AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_saving) const LinearProgressIndicator(),
          Text(_message ?? (_saving ? 'Saving securely…' : 'Saved.')),
          if (_message != null)
            const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('The request details are locked while its result is uncertain.',
                    style: TextStyle(color: ClassicColors.muted))),
        ]),
        actions: [
          if (_canDismiss)
            TextButton(
                style: TextButton.styleFrom(foregroundColor: ClassicColors.stockAccent),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Close')),
          if (_message != null && !_canDismiss)
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: ClassicColors.stockAccent, foregroundColor: Colors.white),
                onPressed: _saving ? null : _send,
                child: const Text('Retry same request')),
        ],
      ));
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count});
  final String title;
  final int count;
  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.stock);
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('$title  ($count)',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: areaStyle.accent)));
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.stock);
    return ClassicSectionCard(
      area: ClassicArea.stock,
      tinted: true,
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(Icons.inventory_2_outlined, color: areaStyle.accent),
        title: Text(
          text,
          style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _InvoiceReferenceDialog extends StatefulWidget {
  const _InvoiceReferenceDialog(
      {required this.businessToday, this.isCredit = false, this.invoiceReferences = const []});
  final DateTime businessToday;
  final bool isCredit;
  final List<Map<String, dynamic>> invoiceReferences;
  @override
  State<_InvoiceReferenceDialog> createState() => _InvoiceReferenceDialogState();
}

class _InvoiceReferenceDialogState extends State<_InvoiceReferenceDialog> {
  final _reference = TextEditingController();
  late DateTime _date;
  String _invoiceReferenceId = '';
  @override
  void initState() {
    super.initState();
    _date = widget.businessToday;
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  String get _dateText =>
      '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isCredit
            ? 'Record supplier credit reference'
            : 'Record supplier invoice reference'),
        scrollable: true,
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                      'This records a document reference only. It does not add amounts, stock, tax, payables or payment.'),
                  TextField(
                      controller: _reference,
                      autofocus: true,
                      maxLength: 120,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                          labelText: widget.isCredit
                              ? 'Supplier credit reference'
                              : 'Supplier invoice reference')),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${widget.isCredit ? 'Credit' : 'Invoice'} date: $_dateText'),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: () async {
                        final picked = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2100));
                        if (picked != null && mounted) setState(() => _date = picked);
                      }),
                  if (widget.isCredit)
                    DropdownButtonFormField<String>(
                      initialValue: _invoiceReferenceId,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Related invoice reference (optional)'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('No invoice link')),
                        ...widget.invoiceReferences
                            .where((invoice) => invoice['voidedAt'] == null)
                            .map((invoice) => DropdownMenuItem(
                                value: invoice['id'] as String,
                                child: Text('${invoice['reference']} · ${invoice['invoiceDate']}',
                                    overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: (value) => setState(() => _invoiceReferenceId = value ?? ''),
                    ),
                ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: _reference.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, <String, Object?>{
                        'reference': _reference.text.trim(),
                        if (widget.isCredit) 'creditDate': _dateText else 'invoiceDate': _dateText,
                        if (widget.isCredit && _invoiceReferenceId.isNotEmpty)
                          'invoiceReferenceId': _invoiceReferenceId
                      }),
              child: const Text('Continue')),
        ],
      );
}

class _VoidInvoiceReferenceDialog extends StatefulWidget {
  const _VoidInvoiceReferenceDialog({required this.reference, this.isCredit = false});
  final String reference;
  final bool isCredit;
  @override
  State<_VoidInvoiceReferenceDialog> createState() => _VoidInvoiceReferenceDialogState();
}

class _VoidInvoiceReferenceDialogState extends State<_VoidInvoiceReferenceDialog> {
  final _reason = TextEditingController();
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isCredit ? 'Void credit reference' : 'Void invoice reference'),
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Void the reference ${widget.reference}? The original and reason remain in the order history. This is not a financial reversal.'),
                  TextField(
                      controller: _reason,
                      maxLength: 300,
                      maxLines: 2,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Reason')),
                ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: _reason.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, _reason.text.trim()),
              child: const Text('Continue'))
        ],
      );
}

class _PurchaseOrderLineTile extends StatelessWidget {
  const _PurchaseOrderLineTile(
      {required this.line, required this.canReceive, required this.onReceive});
  final Map<String, dynamic> line;
  final bool canReceive;
  final VoidCallback onReceive;

  @override
  Widget build(BuildContext context) {
    final ordered = line['orderedQuantityMilli'] as num;
    final received = line['receivedQuantityMilli'] as num;
    final cost = line['unitCostPaise'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${line['description']}', style: const TextStyle(fontWeight: FontWeight.w700)),
          if ('${line['sku']}'.isNotEmpty)
            Text('SKU ${line['sku']}', style: const TextStyle(color: ClassicColors.muted)),
          const SizedBox(height: 4),
          Text(
              'Received ${stockUnits(received / 1000)} of ${stockAmount(ordered / 1000, line["unit"] as String)}'),
          if (cost is num)
            Text('Unit cost ${formatPaiseInr(cost.toInt())}',
                style: const TextStyle(color: ClassicColors.muted)),
          if (canReceive)
            Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: ClassicColors.stockAccent,
                        side: const BorderSide(color: ClassicColors.stockAccent)),
                    onPressed: onReceive,
                    icon: const Icon(Icons.move_to_inbox_outlined),
                    label: const Text('Receive parts'))),
        ]),
      ),
    );
  }
}

class _ReceiptStockTile extends StatelessWidget {
  const _ReceiptStockTile(
      {required this.receipt,
      required this.unit,
      required this.canWrite,
      required this.onPost,
      required this.returns,
      required this.onReturn,
      required this.credits,
      required this.onRecordCredit,
      required this.onVoidCredit});
  final Map<String, dynamic> receipt;
  final String unit;
  final bool canWrite;
  final VoidCallback onPost;
  final List<Map<String, dynamic>> returns;
  final VoidCallback onReturn;
  final List<Map<String, dynamic>> credits;
  final void Function(Map<String, dynamic>) onRecordCredit;
  final void Function(Map<String, dynamic>, Map<String, dynamic>) onVoidCredit;

  @override
  Widget build(BuildContext context) {
    final posted = receipt['stockPostedAt'] != null;
    final matched = receipt['matchingItemId'] != null;
    final returned =
        returns.fold<int>(0, (sum, row) => sum + (row['quantityMilli'] as num).toInt());
    final remaining = (receipt['quantityMilli'] as num).toInt() - returned;
    final quantity = stockAmount((receipt['quantityMilli'] as num) / 1000, unit);
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 8),
      child: Card(
          child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Received $quantity', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${garageDate(receipt['receivedAt'] as String)} · ${receipt['receivedBy']}',
              style: const TextStyle(color: ClassicColors.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
              posted
                  ? 'Added to stock · ${garageDate(receipt['stockPostedAt'] as String)}'
                  : matched
                      ? 'Waiting to add · ${receipt['matchingItemName']}'
                      : 'Create a part with this SKU and unit first.',
              style: const TextStyle(color: ClassicColors.muted)),
          if (!posted && matched && canWrite)
            Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: ClassicColors.stockAccent,
                        side: const BorderSide(color: ClassicColors.stockAccent)),
                    onPressed: onPost,
                    child: const Text('Review & add to stock'))),
          for (final row in returns) ...[
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    'Returned ${((row['quantityMilli'] as num) / 1000).toStringAsFixed(3)} $unit · ${row['createdAt']} · ${row['createdBy']}\nReason: ${row['reason']}',
                    style: const TextStyle(color: ClassicColors.muted))),
            for (final credit in credits.where((credit) => credit['returnId'] == row['id']))
              ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('Credit reference ${credit['reference']} · ${credit['creditDate']}'),
                  subtitle: Text(
                      '${credit['voidedAt'] == null ? 'Recorded ${credit['recordedAt']} · ${credit['recordedBy']}' : 'Voided ${credit['voidedAt']} · ${credit['voidedBy']}\nReason: ${credit['voidReason']}'}'
                      '${credit['invoiceReferenceId'] == null ? '' : '\nRelated invoice reference: ${credit['invoiceReference']}${credit['invoiceVoidedAt'] == null ? '' : ' (voided)'}'}'),
                  trailing: canWrite && credit['voidedAt'] == null
                      ? TextButton(
                          onPressed: () => onVoidCredit(row, credit), child: const Text('Void'))
                      : null),
            if (canWrite)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: ClassicColors.stockAccent),
                      onPressed: () => onRecordCredit(row),
                      icon: const Icon(Icons.note_add_outlined),
                      label: const Text('Record credit reference'))),
          ],
          if (posted && canWrite && remaining > 0)
            Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: ClassicColors.stockAccent,
                        side: const BorderSide(color: ClassicColors.stockAccent)),
                    onPressed: onReturn,
                    child: const Text('Return to supplier'))),
        ]),
      )),
    );
  }
}

class _SupplierReturnDialog extends StatefulWidget {
  const _SupplierReturnDialog({required this.unit, required this.remainingMilli});
  final String unit;
  final int remainingMilli;
  @override
  State<_SupplierReturnDialog> createState() => _SupplierReturnDialogState();
}

class _SupplierReturnDialogState extends State<_SupplierReturnDialog> {
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  int get _milli => stockMilli(_quantity.text) ?? 0;
  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Return to supplier'),
        scrollable: true,
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Up to ${stockAmount(widget.remainingMilli / 1000, widget.unit)} from this delivery.'),
                  const SizedBox(height: 8),
                  const Text('This takes parts off the shelf. Record any credit separately.'),
                  TextField(
                      controller: _quantity,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration:
                          InputDecoration(labelText: 'Quantity to return (${widget.unit})')),
                  TextField(
                      controller: _reason,
                      maxLength: 300,
                      maxLines: 2,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Reason')),
                ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed:
                  _milli > 0 && _milli <= widget.remainingMilli && _reason.text.trim().isNotEmpty
                      ? () => Navigator.pop(context,
                          <String, Object?>{'quantityMilli': _milli, 'reason': _reason.text.trim()})
                      : null,
              child: const Text('Continue'))
        ],
      );
}

class _ReceiptQuantityDialog extends StatefulWidget {
  const _ReceiptQuantityDialog(
      {required this.description, required this.unit, required this.remainingMilli});
  final String description;
  final String unit;
  final int remainingMilli;
  @override
  State<_ReceiptQuantityDialog> createState() => _ReceiptQuantityDialogState();
}

class _ReceiptQuantityDialogState extends State<_ReceiptQuantityDialog> {
  late final _quantity = TextEditingController(text: stockUnits(widget.remainingMilli / 1000));
  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  int get _value => stockMilli(_quantity.text) ?? 0;
  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Receive parts'),
        content: SizedBox(
            width: 420,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.description, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                      '${stockAmount(widget.remainingMilli / 1000, widget.unit)} remaining. Check the quantity delivered, then add it to stock.'),
                  const SizedBox(height: 8),
                  TextField(
                      controller: _quantity,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(labelText: 'Quantity received (${widget.unit})')),
                ])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
              onPressed: _value > 0 && _value <= widget.remainingMilli
                  ? () => Navigator.of(context).pop(_value)
                  : null,
              child: const Text('Save receipt')),
        ],
      );
}

class _SupplierDialog extends StatefulWidget {
  const _SupplierDialog({this.supplier});
  final Map<String, dynamic>? supplier;
  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _notes = TextEditingController();
  @override
  void initState() {
    super.initState();
    final supplier = widget.supplier;
    if (supplier != null) {
      _name.text = '${supplier['name'] ?? ''}';
      _contact.text = '${supplier['contactName'] ?? ''}';
      _phone.text = '${supplier['phone'] ?? ''}';
      _email.text = '${supplier['email'] ?? ''}';
      _notes.text = '${supplier['notes'] ?? ''}';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    _email.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.supplier == null ? 'Add supplier' : 'Edit supplier profile'),
        content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 120,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Supplier name *')),
              TextField(
                  controller: _contact,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Contact name (optional)')),
              TextField(
                  controller: _phone,
                  maxLength: 40,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone (optional)')),
              TextField(
                  controller: _email,
                  maxLength: 160,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email (optional)')),
              TextField(
                  controller: _notes,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes (optional)')),
            ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: _name.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, {
                        if (widget.supplier != null)
                          'expectedUpdatedAt': '${widget.supplier!['updatedAt']}',
                        'name': _name.text.trim(),
                        'contactName': _contact.text.trim(),
                        'phone': _phone.text.trim(),
                        'email': _email.text.trim(),
                        'notes': _notes.text.trim(),
                      }),
              child: Text(widget.supplier == null ? 'Save supplier' : 'Save profile'))
        ],
      );
}

class _SupplierHistoryDialog extends StatelessWidget {
  const _SupplierHistoryDialog({required this.client, required this.supplier});
  final ClassicApiClient client;
  final Map<String, dynamic> supplier;
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${supplier['name']} profile history'),
        content: SizedBox(
            width: 460,
            child: FutureBuilder<Map<String, dynamic>>(
              future: client.readStaff('suppliers/${supplier['id']}/profile-history'),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Unable to load supplier profile history.');
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                final events =
                    (snapshot.data!['profileEvents'] as List<dynamic>).cast<Map<String, dynamic>>();
                if (events.isEmpty) return const Text('No profile changes recorded.');
                return ListView(
                    shrinkWrap: true,
                    children: events.map((event) {
                      final previous = jsonDecode(
                              (event['previousProfile'] as String?) ?? (event['profile'] as String))
                          as Map<String, dynamic>;
                      final profile =
                          jsonDecode(event['profile'] as String) as Map<String, dynamic>;
                      String summary(Map<String, dynamic> values) =>
                          '${values['name']} · ${values['contactName']} · ${values['phone']} · ${values['email']}${'${values['notes']}'.isEmpty ? '' : '\n${values['notes']}'}';
                      return ListTile(
                          dense: true,
                          title: Text('Profile edit · ${event['createdAt']}'),
                          subtitle: Text(
                              'Recorded by ${event['recordedBy']}\nBefore: ${summary(previous)}\nAfter: ${summary(profile)}'));
                    }).toList());
              },
            )),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
      );
}

class _PurchaseOrderDialog extends StatefulWidget {
  const _PurchaseOrderDialog(
      {required this.parts, required this.suppliers, required this.allowUnitCost});
  final List<Map<String, dynamic>> suppliers;
  final bool allowUnitCost;
  final List<PartStockItem> parts;
  @override
  State<_PurchaseOrderDialog> createState() => _PurchaseOrderDialogState();
}

class _PurchaseOrderDialogState extends State<_PurchaseOrderDialog> {
  String? _supplierId;
  PartStockItem? _selected;
  final _description = TextEditingController();
  final _sku = TextEditingController();
  final _quantity = TextEditingController();
  final _unit = TextEditingController(text: 'pcs');
  final _notes = TextEditingController();
  final _cost = TextEditingController();
  @override
  void dispose() {
    _description.dispose();
    _sku.dispose();
    _quantity.dispose();
    _unit.dispose();
    _notes.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('New purchase order'),
        content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _supplierId,
                  decoration: const InputDecoration(labelText: 'Supplier *'),
                  items: widget.suppliers
                      .map(
                          (s) => DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}')))
                      .toList(),
                  onChanged: (v) => setState(() => _supplierId = v)),
              const SizedBox(height: 12),
              if (widget.parts.isNotEmpty)
                DropdownButtonFormField<PartStockItem>(
                    isExpanded: true,
                    initialValue: _selected,
                    decoration: const InputDecoration(
                        labelText: 'Stock part', hintText: 'Choose an existing part'),
                    items: [
                      const DropdownMenuItem(child: Text('Enter a different part')),
                      for (final p in widget.parts)
                        DropdownMenuItem(
                            value: p,
                            child: Text('${p.name} · ${p.sku}', overflow: TextOverflow.ellipsis))
                    ],
                    onChanged: (p) => setState(() {
                          _selected = p;
                          _description.text = p?.name ?? '';
                          _sku.text = p?.sku ?? '';
                          _unit.text = p?.unit ?? 'pcs';
                        })),
              const SizedBox(height: 12),
              if (_selected == null) ...[
                TextField(
                    controller: _description,
                    maxLength: 160,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Item description *')),
                TextField(
                    controller: _sku,
                    maxLength: 80,
                    decoration: const InputDecoration(
                        labelText: 'SKU (optional)',
                        helperText: 'Use the stock SKU and unit to receive this part.',
                        helperMaxLines: 2)),
              ],
              TextField(
                  controller: _quantity,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: _selected == null ? 'Quantity *' : 'Quantity (${_selected!.unit})',
                      helperText: 'Up to 3 decimal places')),
              if (_selected == null)
                TextField(
                    controller: _unit,
                    maxLength: 30,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Unit *')),
              if (widget.allowUnitCost)
                TextField(
                    controller: _cost,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                        labelText: 'Unit cost (₹, optional)', helperText: 'For reference only.')),
              TextField(
                  controller: _notes,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Notes')),
            ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              onPressed: _valid
                  ? () {
                      final cost = parseRupees(_cost.text);
                      Navigator.pop(context, {
                        'supplierId': _supplierId!,
                        'notes': _notes.text.trim(),
                        'lines': [
                          {
                            'description': _description.text.trim(),
                            'sku': _sku.text.trim(),
                            'quantityMilli': _quantityMilli,
                            'unit': _unit.text.trim(),
                            if (widget.allowUnitCost && cost != null) 'unitCostPaise': cost
                          },
                        ]
                      });
                    }
                  : null,
              child: const Text('Create draft'))
        ],
      );

  int get _quantityMilli => stockMilli(_quantity.text) ?? 0;
  bool get _valid {
    final cost = parseRupees(_cost.text);
    return _supplierId != null &&
        _description.text.trim().isNotEmpty &&
        _unit.text.trim().isNotEmpty &&
        _quantityMilli > 0 &&
        (!widget.allowUnitCost ||
            _cost.text.trim().isEmpty ||
            (cost != null && cost >= 0 && cost <= 100000000));
  }
}
