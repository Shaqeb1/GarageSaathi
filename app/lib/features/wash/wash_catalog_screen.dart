import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../state/app_state.dart';
import '../../widgets/classic_page_header.dart';
import '../../widgets/classic_state_card.dart';

class WashCatalogScreen extends ConsumerStatefulWidget {
  const WashCatalogScreen({super.key});
  @override ConsumerState<WashCatalogScreen> createState() => _WashCatalogScreenState();
}

class _WashCatalogScreenState extends ConsumerState<WashCatalogScreen> {
  List<Map<String, dynamic>> _items = const [];
  Object? _error;
  String? _loadedShop, _loadingShop;
  bool _loading = false;

  int _loadGeneration = 0;

  Future<void> _load(String shopId) async {
    if (!mounted || ref.read(selectedShopProvider) != shopId) return;
    final generation = ++_loadGeneration;
    final client = ref.read(apiClientProvider);
    _loadingShop = shopId;
    setState(() {
      _loading = true;
      _error = null;
      if (_loadedShop != shopId) _items = const [];
    });
    bool current() => mounted && generation == _loadGeneration &&
        ref.read(selectedShopProvider) == shopId && ref.read(apiClientProvider) == client;
    try {
      final data = await client.readStaff('wash-catalog', query: {'shop_id': shopId});
      if (!current()) return;
      final rows = (data['items'] as List).cast<Map<String, dynamic>>().toList();
      setState(() {
        _items = rows;
        _loadedShop = shopId;
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        _error = error;
        if (error is ApiException && (error.isPermissionError || error.isUnsupported)) {
          _items = const [];
        }
        _loadedShop = shopId;
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loadingShop = null;
          _loading = false;
        });
      }
    }
  }

  Future<void> _openEditor(String shopId, {Map<String, dynamic>? item}) async {
    final client = ref.read(apiClientProvider);
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _WashCatalogDialog(
      shopId: shopId, item: item,
      onSave: (body, key) async {
        if (item == null) {
          await client.writeStaff('wash-catalog', body: body, idempotencyKey: key);
        } else {
          await client.writeStaff('wash-catalog/${item['id']}/update', body: body, idempotencyKey: key);
        }
      },
    ));
    if (saved == true && mounted) await _load(ref.read(selectedShopProvider));
  }

  @override
  Widget build(BuildContext context) {
    final shopId = ref.watch(selectedShopProvider);
    final bootstrap = ref.watch(bootstrapProvider).value;
    final owner = bootstrap?.actor.isOwner ?? false;
    final requestAllowed = _loadedShop != shopId && _loadingShop != shopId;
    if (requestAllowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _loadedShop != shopId && _loadingShop != shopId) _load(shopId);
    });
    }
    final visibleItems = _loadedShop == shopId ? _items : const <Map<String, dynamic>>[];
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.wash);
    return RefreshIndicator(onRefresh: () => _load(shopId), child: ListView(padding: ClassicSpacing.page(context), children: [
      ClassicPageHeader(
        eyebrow: shopId == 'all' ? 'All branches' : shopId.replaceAll('_', ' ').toUpperCase(),
        title: 'Wash prices',
        area: ClassicArea.wash,
        bottomSpacing: 8,
        action: owner ? FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: areaStyle.accent, foregroundColor: Colors.white),
          onPressed: shopId == 'all' ? null : () => _openEditor(shopId),
          icon: const Icon(Icons.add),
          label: const Text('Add package'),
        ) : null,
      ),
      ClassicSectionCard(
        area: ClassicArea.wash,
        tinted: true,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Icon(Icons.info_outline, color: areaStyle.accent),
          const SizedBox(width: 8),
          const Expanded(child: Text('Choose packages and add-ons by vehicle type when creating a wash. Price changes apply to new orders only.')),
        ]),
      ),
      if (owner && shopId == 'all') ClassicSectionCard(
        area: ClassicArea.wash,
        tinted: true,
        margin: const EdgeInsets.only(bottom: 12),
        padding: EdgeInsets.zero,
        child: ListTile(
          dense: true,
          leading: Icon(Icons.info_outline, color: areaStyle.accent),
          title: const Text('Select one branch to add or edit packages.'),
        ),
      ),
      if (_loading && visibleItems.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator())),
      if (_error != null && _loadedShop == shopId) ClassicStateCard.loadFailure(
          error: _error!,
          title: _items.isNotEmpty ? 'Showing last-loaded wash prices' : 'Could not load wash prices',
          area: ClassicArea.wash,
          stale: _items.isNotEmpty,
          onRetry: _loading ? null : () => _load(shopId),
        ),
      if (_error == null && !_loading && _loadedShop == shopId && visibleItems.isEmpty) const ClassicSectionCard(
        area: ClassicArea.wash,
        tinted: true,
        margin: EdgeInsets.only(top: 8),
        child: Center(child: Text('No wash prices have been recorded for this branch.')),
      ),
      for (final item in visibleItems) _CatalogItemCard(item: item, editable: owner && shopId != 'all', onEdit: () => _openEditor(shopId, item: item)),
    ]));
  }
}

class _CatalogItemCard extends StatelessWidget {
  const _CatalogItemCard({required this.item, required this.editable, required this.onEdit});
  final Map<String, dynamic> item;
  final bool editable;
  final VoidCallback onEdit;
  @override Widget build(BuildContext context) {
    final active = item['isActive'] == true;
    return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
      leading: Icon(active ? Icons.local_car_wash_outlined : Icons.pause_circle_outline, color: active ? ClassicColors.ink : ClassicColors.muted),
      title: Text('${item['itemType'] == 'ADD_ON' ? 'Add-on: ' : ''}${item['packageName'] as String? ?? 'Package'}', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${vehicleTypes[item['segment']] ?? item['segment']} · ${active ? 'Active' : 'Inactive'}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(formatPaiseInr((item['amountPaise'] as num?)?.toInt() ?? 0), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), if (editable) IconButton(onPressed: onEdit, icon: const Icon(Icons.edit_outlined), tooltip: 'Edit catalog price')]),
    ));
  }
}

class _CatalogDraft {
  const _CatalogDraft({required this.packageName, required this.segment, required this.amountPaise, required this.isActive, required this.itemType});
  final String packageName, segment;
  final int amountPaise;
  final bool isActive;
  final String itemType;
  Map<String, Object?> toBody({String? shopId, int? expectedVersion}) => {
    if (shopId != null) 'shopId': shopId,
    if (expectedVersion != null) 'expectedVersion': expectedVersion,
    'packageName': packageName, 'segment': segment, 'amountPaise': amountPaise, 'isActive': isActive, 'itemType': itemType,
  };
}

class _WashCatalogDialog extends StatefulWidget {
  const _WashCatalogDialog({required this.shopId, required this.onSave, this.item});
  final String shopId;
  final Map<String, dynamic>? item;
  final Future<void> Function(Map<String, Object?> body, String key) onSave;
  @override State<_WashCatalogDialog> createState() => _WashCatalogDialogState();
}

class _WashCatalogDialogState extends State<_WashCatalogDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _price;
  late String _segment;
  late bool _active;
  late String _itemType;
  bool _saving = false, _uncertain = false;
  String? _key, _message;
  _CatalogDraft? _draft;

  @override void initState() {
    super.initState();
    final item = widget.item;
    _name = TextEditingController(text: item?['packageName'] as String? ?? '');
    final paise = (item?['amountPaise'] as num?)?.toInt();
    _price = TextEditingController(text: paise == null ? '' : (paise / 100).toStringAsFixed(paise % 100 == 0 ? 0 : 2));
    _segment = item?['segment'] as String? ?? 'HATCHBACK';
    _active = item?['isActive'] as bool? ?? true;
    _itemType = item?['itemType'] as String? ?? 'SERVICE';
  }
  @override void dispose() { _name.dispose(); _price.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (!_uncertain && !_form.currentState!.validate()) return;
    _draft ??= _CatalogDraft(packageName: _name.text.trim(), segment: _segment,
      amountPaise: parseRupees(_price.text.trim())!, isActive: _active, itemType: _itemType);
    _key ??= newOperationKey();
    final body = _draft!.toBody(shopId: widget.item == null ? widget.shopId : null,
      expectedVersion: widget.item == null ? null : (widget.item!['version'] as num).toInt());
    setState(() { _saving = true; _message = null; });
    try { await widget.onSave(body, _key!); if (mounted) Navigator.pop(context, true); }
    on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _uncertain = e.statusCode == 0 || e.isNetworkError || e.statusCode >= 500;
        _message = _uncertain ? 'The save outcome is unclear. Retry this exact request to confirm it.' : e.message;
        if (!_uncertain) { _key = null; _draft = null; }
      });
    } catch (_) { if (mounted) setState(() { _uncertain = true; _message = 'The save outcome is unclear. Retry this exact request to confirm it.'; }); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_uncertain && !_saving, child: AlertDialog(
    title: Text(widget.item == null ? 'Add wash catalog item' : 'Edit wash catalog item'),
    content: SizedBox(width: 460, child: Form(key: _form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(controller: _name, enabled: !_uncertain && !_saving, decoration: const InputDecoration(labelText: 'Package name'), validator: (v) => v == null || v.trim().isEmpty ? 'Enter a package name' : null),
      const SizedBox(height: 10), DropdownButtonFormField<String>(initialValue: _itemType, decoration: const InputDecoration(labelText: 'Catalog item type'), items: const [DropdownMenuItem(value: 'SERVICE', child: Text('Wash service')), DropdownMenuItem(value: 'ADD_ON', child: Text('Add-on'))], onChanged: _uncertain || _saving ? null : (v) { if (v != null) setState(() => _itemType = v); }),
      const SizedBox(height: 10), DropdownButtonFormField<String>(initialValue: _segment, isExpanded: true, itemHeight: null, decoration: const InputDecoration(labelText: 'Vehicle type'), items: vehicleTypes.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(), onChanged: _uncertain || _saving ? null : (value) { if (value != null) setState(() => _segment = value); }),
      const SizedBox(height: 10), TextFormField(controller: _price, enabled: !_uncertain && !_saving, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Price in ₹', helperText: 'Saved as integer paise.'), validator: (v) => parseRupees(v ?? '') == null || parseRupees(v ?? '') == 0 ? 'Enter a valid price' : null),
      if (widget.item != null) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Package is active'), value: _active, onChanged: _uncertain || _saving ? null : (value) => setState(() => _active = value)),
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!, style: const TextStyle(color: ClassicColors.muted))),
    ])))),
    actions: [if (!_uncertain) TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Back')),
      FilledButton(onPressed: _saving ? null : _submit, child: Text(_uncertain ? 'Retry same save' : 'Save package'))],
  ));
}
