import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_localizations.dart';
import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/status_badge.dart';

class CounterSaleScreen extends ConsumerStatefulWidget {
  const CounterSaleScreen({super.key});
  @override
  ConsumerState<CounterSaleScreen> createState() => _CounterSaleScreenState();
}

class _CounterSaleScreenState extends ConsumerState<CounterSaleScreen> {
  final _customer = TextEditingController();
  final Map<String, int> _cart = {};
  List<PartStockItem> _items = const [];
  String? _loadedShop, _error, _saleId;
  int? _saleTotalPaise;
  bool _loading = false, _saving = false, _uncertain = false;
  String _paymentMode = 'CASH';
  String _saleKey = '', _paymentKey = '';
  List<Map<String, dynamic>> _sales = const [];
  final Map<String, String> _returnKeys = {};
  final Map<String, Map<String, Object?>> _returnBodies = {};
  final Map<String, String> _reverseKeys = {};
  final Map<String, Map<String, Object?>> _reverseBodies = {};
  final Map<String, String> _balancePaymentKeys = {};
  final Map<String, Map<String, Object?>> _balancePaymentBodies = {};

  @override
  void dispose() { _customer.dispose(); super.dispose(); }

  Future<void> _load(String shop) async {
    setState(() { _loading = true; _error = null; _items = const []; _sales = const []; });
    try {
      final rows = await ref.read(apiClientProvider).fetchStock(shopId: shop);
      final salesResponse = await ref.read(apiClientProvider).readStaff('counter-sales', query: {'shop_id': shop});
      if (mounted && ref.read(selectedShopProvider) == shop) {
        setState(() {
        _items = rows; _sales = (salesResponse['sales'] as List<dynamic>).cast<Map<String, dynamic>>(); _loadedShop = shop;
      });
      }
    } catch (_) {
      if (mounted) setState(() { _error = 'Could not load stock or sale history. Refresh and try again.'; _loadedShop = shop; });
    } finally { if (mounted) setState(() => _loading = false); }
  }

  List<Map<String, dynamic>> _lines(Map<String, dynamic> sale) {
    final raw = sale['lines'];
    final decoded = raw is String ? jsonDecode(raw) : raw;
    return decoded is List ? decoded.whereType<Map<dynamic, dynamic>>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  Future<String?> _reasonDialog(String title) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(title), content: TextField(controller: controller, autofocus: true, maxLength: 200,
        decoration: const InputDecoration(labelText: 'Reason *')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () { if (controller.text.trim().isNotEmpty) Navigator.pop(context, controller.text.trim()); }, child: const Text('Continue'))],
    ));
    controller.dispose();
    return reason;
  }

  Future<void> _returnSale(Map<String, dynamic> sale) async {
    final saleId = sale['id'] as String;
    var body = _returnBodies[saleId];
    if (body == null) {
      final reason = await _reasonDialog('Return counter sale items');
      if (reason == null || !mounted) return;
      final lines = _lines(sale).where((line) => (line['quantityMilli'] as num).toInt() > (line['returnedMilli'] as num).toInt())
        .map((line) => {'saleLineId': line['id'], 'quantityMilli': (line['quantityMilli'] as num).toInt() - (line['returnedMilli'] as num).toInt()}).toList();
      if (lines.isEmpty) return;
      body = {'reason': reason, 'lines': lines};
      _returnBodies[saleId] = body;
      _returnKeys[saleId] = newOperationKey();
    }
    try {
      await ref.read(apiClientProvider).writeStaff('counter-sales/$saleId/returns', body: body,
        idempotencyKey: _returnKeys[saleId]!);
      _returnBodies.remove(saleId); _returnKeys.remove(saleId);
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Returned stock recorded. Any cash or UPI refund must be recorded separately.'))); await _load(ref.read(selectedShopProvider)); }
    } catch (e) {
      final rejected = e is ApiException && e.statusCode >= 400 && e.statusCode < 500;
      if (rejected) { _returnBodies.remove(saleId); _returnKeys.remove(saleId); if (mounted) await _load(ref.read(selectedShopProvider)); }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rejected
        ? 'Return was not accepted. Sale details refreshed: $e'
        : 'Return result may be unconfirmed. Retry this exact return: $e')));
      }
    }
  }

  Future<void> _reversePayment(String saleId, String paymentId) async {
    if (_reverseBodies[paymentId] == null) {
      final reason = await _reasonDialog('Reverse counter sale payment');
      if (reason == null || !mounted) return;
      _reverseBodies[paymentId] = {'reason': reason};
      _reverseKeys[paymentId] = newOperationKey();
    }
    try {
      await ref.read(apiClientProvider).writeStaff('counter-sales/$saleId/payments/$paymentId/reverse',
        body: _reverseBodies[paymentId]!, idempotencyKey: _reverseKeys[paymentId]!);
      _reverseBodies.remove(paymentId); _reverseKeys.remove(paymentId);
      if (mounted) { await _load(ref.read(selectedShopProvider)); setState(() {}); }
    } catch (e) {
      final rejected = e is ApiException && e.statusCode >= 400 && e.statusCode < 500;
      if (rejected) { _reverseBodies.remove(paymentId); _reverseKeys.remove(paymentId); if (mounted) await _load(ref.read(selectedShopProvider)); }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rejected
        ? 'Reversal was not accepted. Receipt details refreshed: $e'
        : 'Payment reversal result is unconfirmed. Retry the same request: $e')));
      }
    }
  }

  Future<void> _collectBalance(String saleId, int duePaise) async {
    final requestId = '$saleId|balance';
    if (_balancePaymentBodies[requestId] == null) {
      var mode = 'CASH';
      final selected = await showDialog<String>(context: context, builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Collect counter sale balance'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Balance due: ${formatPaiseInr(duePaise)}'),
          DropdownButton<String>(value: mode, isExpanded: true, items: const [
            DropdownMenuItem(value:'CASH',child:Text('Cash')), DropdownMenuItem(value:'UPI_SHOP_QR',child:Text('UPI · Shop QR')),
            DropdownMenuItem(value:'UPI_PERSONAL',child:Text('UPI · Personal')), DropdownMenuItem(value:'BANK_TRANSFER',child:Text('Bank transfer')),
          ], onChanged: (value) { if (value != null) update(() => mode = value); }),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, mode), child: const Text('Collect'))],
      )));
      if (selected == null || !mounted) return;
      _balancePaymentBodies[requestId] = {'tenders':[{'mode':selected,'amountPaise':duePaise}]};
      _balancePaymentKeys[requestId] = newOperationKey();
    }
    try {
      await ref.read(apiClientProvider).writeStaff('counter-sales/$saleId/payments',
        body: _balancePaymentBodies[requestId]!, idempotencyKey: _balancePaymentKeys[requestId]!);
      _balancePaymentBodies.remove(requestId); _balancePaymentKeys.remove(requestId);
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Counter sale payment recorded.'))); await _load(ref.read(selectedShopProvider)); }
    } catch (e) {
      final rejected = e is ApiException && e.statusCode >= 400 && e.statusCode < 500;
      if (rejected) { _balancePaymentBodies.remove(requestId); _balancePaymentKeys.remove(requestId); if (mounted) await _load(ref.read(selectedShopProvider)); }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rejected
        ? 'Payment was not accepted. Sale details refreshed: $e'
        : 'Payment result may be unconfirmed. Retry this exact receipt: $e')));
      }
    }
  }

  int _price(PartStockItem item) => (item.sellingPricePaise * (_cart[item.id] ?? 0) / 1000).round();
  int get _total => _items.fold(0, (sum, item) => sum + _price(item));

  Future<void> _submit() async {
    final client = ref.read(apiClientProvider);
    final shop = ref.read(selectedShopProvider);
    if (_saleId == null && _cart.isEmpty) return;
    setState(() { _saving = true; _error = null; });
    try {
      if (_saleId == null) {
        if (_saleKey.isEmpty) _saleKey = newOperationKey();
        final response = await client.writeStaff('counter-sales', idempotencyKey: _saleKey, body: {
          'shopId': shop, 'customerName': _customer.text.trim(),
          'lines': _cart.entries.map((e) => {'itemId': e.key, 'quantityMilli': e.value}).toList(),
        });
        _saleId = response['id'] as String;
        _saleTotalPaise = (response['totalPaise'] as num).toInt();
        _paymentKey = newOperationKey();
      }
      final saleId = _saleId!;
      await client.writeStaff('counter-sales/$saleId/payments', idempotencyKey: _paymentKey,
        body: {'tenders': [{'mode': _paymentMode, 'amountPaise': _saleTotalPaise ?? _total} ]});
      if (!mounted) return;
      ref.invalidate(overviewProvider);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Counter sale and payment receipt recorded.')));
      setState(() { _cart.clear(); _saleId = null; _saleTotalPaise = null; _saleKey = ''; _paymentKey = ''; _uncertain = false; });
      await _load(shop);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _uncertain = e.isNetworkError || e.statusCode >= 500;
        if (_saleId == null && !_uncertain) _saleKey = '';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() { _error = 'The result is unconfirmed. Retry this exact sale while this screen remains open.'; _uncertain = true; });
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(selectedShopProvider);
    final isOwner = ref.watch(bootstrapProvider).value?.actor.isOwner ?? false;
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.finance);
    if (shop == 'all') return const Center(child: Text('Choose one branch to record a counter sale.'));
    if (_loadedShop != shop && !_loading) { WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _load(shop); }); }
    final items = _items.where((item) => item.available > 0).toList();
    return ListView(padding: ClassicSpacing.page(context), children: [
      const ClassicPageHeader(
        title: 'Counter sale',
        area: ClassicArea.finance,
        bottomSpacing: 10,
      ),
      ClassicSectionCard(
        area: ClassicArea.finance,
        tinted: true,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, color: areaStyle.accent),
          const SizedBox(width: 10),
          const Expanded(child: Text('Stock is issued at the saved branch selling price. Returns restore returned quantities to stock; cash or UPI refunds must be handled separately.', style: TextStyle(color: ClassicColors.muted))),
        ]),
      ),
      const SizedBox(height: 16),
      if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: ClassicColors.danger)))),
      if (_loading) const LinearProgressIndicator(),
      TextField(controller: _customer, enabled: _saleId == null, decoration: const InputDecoration(labelText: 'Customer name (optional)')),
      const SizedBox(height: 12),
      if (_error == null && !_loading && items.isEmpty) const Text('No stock is available at this branch.'),
      ...items.map((item) => Card(child: ListTile(
        title: Text(item.name), subtitle: Text('${item.sku} · ${item.quantity} ${item.unit} available · ${formatPaiseInr(item.sellingPricePaise)} each'),
        trailing: SizedBox(width: 150, child: Row(children: [
          IconButton(onPressed: _saving || _saleId != null || (_cart[item.id] ?? 0) == 0 ? null : () => setState(() { final n = (_cart[item.id] ?? 0) - 1000; if (n <= 0) { _cart.remove(item.id); } else { _cart[item.id] = n; } }), icon: const Icon(Icons.remove_circle_outline)),
          Expanded(child: Text(((_cart[item.id] ?? 0) / 1000).toStringAsFixed(0), textAlign: TextAlign.center)),
        IconButton(onPressed: _saving || _saleId != null || (_cart[item.id] ?? 0) + 1000 > (item.available * 1000).round() ? null : () => setState(() => _cart[item.id] = (_cart[item.id] ?? 0) + 1000), icon: const Icon(Icons.add_circle_outline)),
        ])),
      ))),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Sale total', style: TextStyle(fontWeight: FontWeight.w700, color: areaStyle.accent)), Text(formatPaiseInr(_saleTotalPaise ?? _total), style: TextStyle(fontSize: 22,fontWeight: FontWeight.w800, color: areaStyle.accent))]),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: _paymentMode, decoration: const InputDecoration(labelText: 'Receipt payment method'),
        items: const [DropdownMenuItem(value:'CASH',child:Text('Cash')),DropdownMenuItem(value:'UPI_SHOP_QR',child:Text('UPI · Shop QR')),
          DropdownMenuItem(value:'UPI_PERSONAL',child:Text('UPI · Personal')),DropdownMenuItem(value:'BANK_TRANSFER',child:Text('Bank transfer'))],
        onChanged: _saving || _saleId != null ? null : (value) { if(value!=null) setState(()=>_paymentMode=value); }),
      const SizedBox(height: 12),
      FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: areaStyle.accent, foregroundColor: Colors.white), onPressed: _saving || (!_uncertain && _cart.isEmpty) ? null : _submit,
        icon: const Icon(Icons.point_of_sale_outlined), label: Text(_saving ? 'Saving…' : _uncertain ? 'Retry exact sale' : _saleId == null ? 'Issue stock and record payment' : 'Retry payment receipt')),
      if (_saleId != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sale $_saleId is saved. Retry the receipt with its original request if the result was uncertain.', style: const TextStyle(color: ClassicColors.muted))),
      const SizedBox(height: 28),
      Row(children: [Expanded(child: Text('Recent counter sales', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
        IconButton(tooltip: 'Refresh sales', onPressed: _loading ? null : () => _load(shop), icon: const Icon(Icons.refresh))]),
      if (_sales.isEmpty && !_loading) const Text('No counter sales recorded at this branch.'),
      ..._sales.map((sale) {
        final lines = _lines(sale);
        final saleId = sale['id'] as String;
        final isVoided = sale['voidedAt'] != null;
        final canReturn = !isVoided && lines.any((line) => (line['quantityMilli'] as num).toInt() > (line['returnedMilli'] as num).toInt());
        final duePaise = ((sale['totalPaise'] as num).toInt() - (sale['paidPaise'] as num).toInt()).clamp(0, 100000000);
        return Card(child: ExpansionTile(
          title: Text('Sale #${sale['saleNumber']} · ${formatPaiseInr((sale['totalPaise'] as num).toInt())}'),
          subtitle: Text('${sale['businessDate']} · ${sale['customerName'] == '' ? 'Walk-in customer' : sale['customerName']} · ${isVoided ? 'Voided' : 'Paid ${formatPaiseInr((sale['paidPaise'] as num).toInt())}'}'),
          children: [
            ...lines.map((line) => ListTile(dense: true, title: Text('${line['name']} · ${line['sku']}'),
              subtitle: Text('${((line['quantityMilli'] as num).toInt() / 1000).toStringAsFixed(3)} ${line['unit']} · Returned ${((line['returnedMilli'] as num).toInt() / 1000).toStringAsFixed(3)} · ${formatPaiseInr((line['lineTotalPaise'] as num).toInt())}'))),
            if (canReturn) Align(alignment: Alignment.centerRight, child: TextButton.icon(
              onPressed: () => _returnSale(sale), icon: const Icon(Icons.assignment_return_outlined),
              label: Text(_returnBodies.containsKey(saleId) ? 'Retry exact return' : 'Return all remaining items'))),
            FutureBuilder<Map<String, dynamic>>(
              future: ref.read(apiClientProvider).readStaff('counter-sales/$saleId/returns'),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const SizedBox.shrink();
                final returns = (snapshot.data!['returns'] as List<dynamic>).cast<Map<String, dynamic>>();
                return Column(children: returns.map((record) => ListTile(dense: true, leading: const Icon(Icons.assignment_return_outlined),
                  title: Text('Return · ${formatPaiseInr((record['refundPaise'] as num).toInt())} price value'),
                  subtitle: Text('${record['businessDate']} · ${record['reason']} · refund payout not recorded'),
                )).toList());
              },
            ),
            if (duePaise > 0 && !isVoided) Align(alignment: Alignment.centerRight, child: TextButton.icon(
              onPressed: () => _collectBalance(saleId, duePaise), icon: const Icon(Icons.payments_outlined),
              label: Text(_balancePaymentBodies.containsKey('$saleId|balance') ? 'Retry exact receipt' : 'Collect ${formatPaiseInr(duePaise)}'))),
            FutureBuilder<Map<String, dynamic>>(
              future: ref.read(apiClientProvider).readStaff('counter-sales/$saleId/payments'),
              builder: (context, snapshot) {
                if (snapshot.hasError) return const ListTile(title: Text('Receipt history unavailable. Expand later to retry.'));
                if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
                final payments = (snapshot.data!['payments'] as List<dynamic>).cast<Map<String, dynamic>>();
                return Column(children: payments.map((payment) {
                  final paymentId = payment['id'] as String;
                  final reversed = payment['isReversed'] == true || payment['isReversed'] == 1;
                  return ListTile(dense: true, leading: const Icon(Icons.receipt_long_outlined),
                    title: Text('${paymentModeDisplay(payment['mode'] as String? ?? '', AppLocalizations.of(context))} · ${formatPaiseInr((payment['amountPaise'] as num).toInt())}${reversed ? ' · Reversed' : ''}'),
                    subtitle: Text('${payment['collectedAt']}${(payment['reference'] as String? ?? '').isEmpty ? '' : ' · ${payment['reference']}'}${reversed ? '\nReversed ${payment['reversedAt']} · ${payment['reversalReason'] ?? 'Reason not available'}' : ''}'),
                    trailing: isOwner && !reversed ? TextButton(
                      style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                      onPressed: () => _reversePayment(saleId, paymentId),
                      child: Text(_reverseBodies.containsKey(paymentId) ? 'Retry reversal' : 'Reverse')) : null);
                }).toList());
              },
            ),
            const Padding(padding: EdgeInsets.all(12), child: Text('A stock return does not issue or confirm a cash/UPI refund. Payment reversals require owner access.', style: TextStyle(color: ClassicColors.muted,fontSize:12))),
          ],
        ));
      }),
    ]);
  }
}
