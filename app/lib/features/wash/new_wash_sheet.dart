import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/indian_format.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/shop_staff_picker.dart';

class NewWashSheet extends ConsumerStatefulWidget {
  const NewWashSheet({
    super.key,
    required this.initialShopId,
    required this.branches,
    this.repairJob,
  });

  final String initialShopId;
  final List<BranchSummary> branches;
  final JobItem? repairJob;

  @override
  ConsumerState<NewWashSheet> createState() => _NewWashSheetState();
}

class _NewWashSheetState extends ConsumerState<NewWashSheet> {
  final _formKey = GlobalKey<FormState>();
  final _plateController = TextEditingController();
  final _washerController = TextEditingController();
  final _complimentaryReasonController = TextEditingController();

  late String _shopId;
  String _segment = 'HATCHBACK';
  String _packageName = 'Foam wash';
  final _details = ExpansibleController();
  String _paymentMode = 'PENDING';
  bool _complimentary = false;
  bool _saving = false;
  bool _uncertain = false;
  String _requestKey = newOperationKey();
  CreateWashInput? _pendingInput;
  String? _error;
  List<Map<String, dynamic>> _catalogPrices = const [];
  // A matching shop rate takes precedence over a built-in rate.
  Map<String, dynamic>? _service(String name) => _catalogPrices
      .where((p) =>
          p['itemType'] != 'ADD_ON' &&
          (p['packageName'] as String).trim().toLowerCase() == name.trim().toLowerCase())
      .firstOrNull;
  Map<String, dynamic>? get _selectedCatalogPrice => _service(_packageName);
  final Set<String> _selectedAddOnIds = <String>{};
  String? _catalogKey, _catalogLoadingKey, _catalogMessage;
  int _catalogRequest = 0;

  static const _basePricesPaise = {
    'Exterior wash': 35000,
    'Foam wash': 45000,
    'Full wash': 75000,
    'Interior dry clean': 120000,
  };

  static const _segmentAdderPaise = {
    'TWO_WHEELER': -15000,
    'HATCHBACK': 0,
    'SEDAN': 5000,
    'COMPACT_SUV': 10000,
    'SUV_7': 15000,
  };

  int get _computedPaise => _priceFor(_packageName);
  int _priceFor(String name) {
    final catalogPrice = (_service(name)?['amountPaise'] as num?)?.toInt();
    if (catalogPrice != null) return catalogPrice;
    final base = _basePricesPaise[name]!;
    final adder = _segmentAdderPaise[_segment] ?? 0;
    return (base + adder).clamp(10000, 500000);
  }

  List<Map<String, dynamic>> get _availableAddOns =>
      _catalogPrices.where((item) => item['itemType'] == 'ADD_ON').toList();
  int get _washTotalPaise =>
      _computedPaise +
      _availableAddOns
          .where((item) => _selectedAddOnIds.contains(item['id']))
          .fold<int>(0, (sum, item) => sum + (item['amountPaise'] as num).toInt());
  int get _chargePaise => _complimentary ? 0 : _washTotalPaise;

  @override
  void initState() {
    super.initState();
    _shopId = widget.initialShopId;
    final job = widget.repairJob;
    if (job != null) {
      _plateController.text = job.registrationDisplay;
      if (vehicleTypes.containsKey(job.segment)) _segment = job.segment;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCatalogPrices();
    });
  }

  @override
  void dispose() {
    _details.dispose();
    _plateController.dispose();
    _washerController.dispose();
    _complimentaryReasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_uncertain) {
      if (_complimentary && _complimentaryReasonController.text.trim().isEmpty) _details.expand();
      final invalid = _formKey.currentState!.validateGranularly();
      if (invalid.isNotEmpty) {
        final field = invalid.first;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (field.mounted) {
            Scrollable.ensureVisible(field.context,
                alignment: 0.3,
                duration: ClassicMotion.effective(context, ClassicMotion.selection));
          }
        });
        return;
      }
    }
    FocusScope.of(context).unfocus();
    _pendingInput ??= CreateWashInput(
      shopId: _shopId,
      registration: _plateController.text.trim().toUpperCase(),
      segment: _segment,
      packageName: _packageName,
      assignedWasher:
          _washerController.text.trim().isEmpty ? 'Unassigned' : _washerController.text.trim(),
      amountPaise: _computedPaise,
      paymentMode: _complimentary ? 'PENDING' : _paymentMode,
      billingChoice: _complimentary ? 'COMPLIMENTARY' : 'SEPARATE',
      complimentaryReason: _complimentary ? _complimentaryReasonController.text.trim() : '',
      repairJobId: widget.repairJob?.id,
      catalogPackage: _selectedCatalogPrice == null
          ? null
          : <String, Object?>{
              'id': _selectedCatalogPrice!['id'],
              'expectedVersion': _selectedCatalogPrice!['version'],
            },
      addOns: _availableAddOns
          .where((item) => _selectedAddOnIds.contains(item['id']))
          .map((item) => <String, Object?>{
                'id': item['id'],
                'expectedAmountPaise': item['amountPaise'],
                'expectedVersion': item['version'],
              })
          .toList(),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final wash =
          await ref.read(apiClientProvider).createWash(_pendingInput!, idempotencyKey: _requestKey);
      if (!mounted) return;
      ref.invalidate(washesProvider);
      ref.invalidate(overviewProvider);
      Navigator.of(context).pop(wash);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _uncertain = error.statusCode < 400 || error.statusCode >= 500;
        _error = _uncertain ? 'The result is unconfirmed. Retry the same order.' : error.message;
        if (!_uncertain) {
          _pendingInput = null;
          _requestKey = newOperationKey();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uncertain = true;
        _error = 'Could not confirm check-in. Retry this same wash.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _currentCatalogKey => '$_shopId|$_segment';

  Future<void> _loadCatalogPrices() async {
    final key = _currentCatalogKey;
    if (_catalogKey == key || _catalogLoadingKey == key) return;
    final request = ++_catalogRequest;
    _catalogLoadingKey = key;
    setState(() {
      _catalogMessage = null;
    });
    try {
      final data = await ref.read(apiClientProvider).readStaff('wash-catalog', query: {
        'shop_id': _shopId,
        'segment': _segment,
        'active': 'true',
      });
      if (!mounted || request != _catalogRequest || key != _currentCatalogKey) return;
      final prices = (data['items'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((item) => item['isActive'] == true)
          .toList();
      setState(() {
        _catalogPrices = prices;
        final selected = _selectedCatalogPrice;
        if (selected != null) _packageName = selected['packageName'] as String;
        _selectedAddOnIds.removeWhere(
            (id) => !prices.any((item) => item['id'] == id && item['itemType'] == 'ADD_ON'));
        _catalogKey = key;
      });
    } on ApiException catch (error) {
      if (!mounted || request != _catalogRequest || key != _currentCatalogKey) return;
      setState(() {
        _catalogPrices = const [];
        _catalogKey = key;
        _catalogMessage = error.statusCode == 501
            ? 'Catalog unavailable here. Preset package prices are available.'
            : 'Could not load catalog prices. Preset package prices are available.';
      });
    } catch (_) {
      if (!mounted || request != _catalogRequest || key != _currentCatalogKey) return;
      setState(() {
        _catalogPrices = const [];
        _catalogKey = key;
        _catalogMessage = 'Could not load catalog prices. Preset package prices are available.';
      });
    } finally {
      if (mounted && request == _catalogRequest) {
        _catalogLoadingKey = null;
        setState(() {});
      }
    }
  }

  void _reload({String? shop, String? segment}) {
    setState(() {
      if (shop != null) {
        _shopId = shop;
        _washerController.clear();
      }
      if (segment != null) _segment = segment;
      _catalogPrices = const [];
      _catalogKey = null;
      _catalogMessage = null;
      _selectedAddOnIds.clear();
      _error = null;
      if (!_basePricesPaise.containsKey(_packageName)) _packageName = 'Foam wash';
    });
    _loadCatalogPrices();
  }

  String tr(String en, String hi) =>
      AppLocalizations.of(context).locale.languageCode == 'hi' ? hi : en;
  Widget _packages() {
    final options = [
      for (final p in _catalogPrices)
        if (p['itemType'] != 'ADD_ON') p['packageName'] as String,
      for (final name in _basePricesPaise.keys)
        if (_service(name) == null) name
    ];
    return LayoutBuilder(builder: (context, c) {
      final twoColumns = c.maxWidth >= MediaQuery.textScalerOf(context).scale(278);
      final width = twoColumns ? (c.maxWidth - 8) / 2 : c.maxWidth;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final name in options)
          SizedBox(
              width: width,
              child: Semantics(
                  selected: _packageName == name,
                  button: true,
                  child: InkWell(
                      borderRadius: BorderRadius.circular(15),
                      onTap: () => setState(() => _packageName = name),
                      child: AnimatedContainer(
                          duration: ClassicMotion.effective(context, ClassicMotion.selection),
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              color: _packageName == name
                                  ? ClassicColors.washTint
                                  : ClassicColors.surface,
                              border: Border.all(
                                  width: 1.5,
                                  color: _packageName == name
                                      ? ClassicColors.washAccent
                                      : ClassicColors.line)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                            const SizedBox(height: 4),
                            Row(children: [
                              Expanded(
                                  child: Text(formatPaiseInr(_priceFor(name)),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 17,
                                          color: ClassicColors.washAccent))),
                              Icon(
                                  _packageName == name ? Icons.check_circle : Icons.circle_outlined,
                                  size: 19,
                                  color: _packageName == name
                                      ? ClassicColors.washAccent
                                      : ClassicColors.controlLine)
                            ])
                          ])))))
      ]);
    });
  }

  Widget _options(JobItem? job) => ExpansionTile(
          controller: _details,
          maintainState: true,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 10),
          title: Text(tr('More options', 'अन्य विकल्प'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(job == null
              ? tr('Staff, payment preference or free wash', 'कर्मचारी, भुगतान या निःशुल्क धुलाई')
              : tr('Staff and payment preference', 'कर्मचारी और भुगतान')),
          children: [
            ShopStaffPicker(
                key: ValueKey(_shopId),
                shopId: _shopId,
                controller: _washerController,
                enabled: !_saving),
            if (!_complimentary) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _paymentMode,
                  decoration: const InputDecoration(labelText: 'Payment preference'),
                  items: const [
                    DropdownMenuItem(value: 'PENDING', child: Text('Pay at pickup')),
                    DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                    DropdownMenuItem(value: 'UPI_SHOP_QR', child: Text('UPI · Shop QR')),
                    DropdownMenuItem(value: 'UPI_PERSONAL', child: Text('UPI · Personal')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _paymentMode = v);
                    }
                  }),
              const SizedBox(height: 6),
              const Text('This only sets a preference. Record the payment when received.'),
            ],
            if (job == null)
              SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Complimentary wash', 'निःशुल्क धुलाई')),
                  value: _complimentary,
                  onChanged: (value) => setState(() => _complimentary = value)),
            if (_complimentary)
              TextFormField(
                  controller: _complimentaryReasonController,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Reason for free wash *'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Enter a reason for the free wash.' : null)
          ]);

  Widget _fields(bool loading) {
    final job = widget.repairJob;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: Text(tr('Wash check-in', 'धुलाई दर्ज करें'),
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close))
      ]),
      const SizedBox(height: 10),
      if (job != null) ...[
        Text('Repair #${job.jobNumber} · Separate wash receipt',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 12)
      ],
      if (widget.branches.length > 1) ...[
        DropdownButtonFormField<String>(
            isExpanded: true,
            itemHeight: null,
            initialValue: _shopId,
            decoration: InputDecoration(labelText: tr('Shop', 'शाखा')),
            items: [
              for (final b in widget.branches) DropdownMenuItem(value: b.id, child: Text(b.name))
            ],
            onChanged: (v) {
              if (v != null && v != _shopId) _reload(shop: v);
            }),
        const SizedBox(height: 12),
      ],
      TextFormField(
          controller: _plateController,
          readOnly: job != null,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
              labelText: tr('Vehicle number *', 'गाड़ी नंबर *'), hintText: 'MH02 TT 2019'),
          validator: (v) {
            final plate = (v ?? '').trim();
            return normalizePlate(plate).length < 4 ||
                    !RegExp(r'^[a-zA-Z0-9 ]{4,18}$').hasMatch(plate)
                ? tr('Use letters, numbers and spaces, up to 18 characters.',
                    'गाड़ी नंबर सही लिखें।')
                : null;
          }),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
          isExpanded: true,
          itemHeight: null,
          initialValue: _segment,
          decoration: InputDecoration(labelText: tr('Vehicle type', 'गाड़ी का प्रकार')),
          items: [
            for (final t in vehicleTypes.entries)
              DropdownMenuItem(value: t.key, child: Text(t.value))
          ],
          onChanged: (v) {
            if (v != null && v != _segment) _reload(segment: v);
          }),
      Row(children: [
        Expanded(
            child: Text(tr('Choose a wash', 'धुलाई चुनें'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
        IconButton(
            tooltip: 'Refresh prices',
            onPressed: loading ? null : () => _reload(),
            icon: const Icon(Icons.refresh_rounded, size: 21))
      ]),
      if (_catalogMessage != null)
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(_catalogMessage!, style: const TextStyle(color: ClassicColors.amber))),
      if (loading) const LinearProgressIndicator() else _packages(),
      if (_availableAddOns.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text(tr('Extras', 'अतिरिक्त सेवाएं'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(spacing: 8, children: [
          for (final item in _availableAddOns)
            FilterChip(
                chipAnimationStyle: ClassicMotion.chipAnimationStyle(context),
                selected: _selectedAddOnIds.contains(item['id']),
                label: Text(
                    "${item['packageName']} · +${formatPaiseInr((item['amountPaise'] as num).toInt())}",
                    softWrap: true),
                onSelected: (add) => setState(() {
                      if (add) {
                        _selectedAddOnIds.add(item['id'] as String);
                      } else {
                        _selectedAddOnIds.remove(item['id']);
                      }
                    }))
        ])
      ],
      _options(job),
      const SizedBox(height: 8),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final loading = _catalogKey != _currentCatalogKey;
    final total = formatPaiseInr(_chargePaise);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (_uncertain) {
      return PopScope(
          canPop: false,
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_plateController.text, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(_error ?? 'Check-in unconfirmed.'),
                const SizedBox(height: 14),
                FilledButton(
                    onPressed: _saving ? null : _submit,
                    child: Text(_saving ? 'Retrying…' : 'Retry check-in'))
              ])));
    }
    return PopScope(
        canPop: !_saving,
        child: Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, keyboard + 12),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                      child: SingleChildScrollView(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          child: AbsorbPointer(
                              absorbing: _saving,
                              child: Form(key: _formKey, child: _fields(loading))))),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(_error!, style: const TextStyle(color: ClassicColors.danger))),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                      key: const ValueKey('wash-check-in'),
                      onPressed: _saving || loading ? null : _submit,
                      style: FilledButton.styleFrom(
                          backgroundColor: ClassicColors.washAccent,
                          minimumSize: const Size(0, 52)),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(
                          _saving
                              ? tr('Saving…', 'दर्ज हो रहा है…')
                              : loading
                                  ? tr('Loading prices…', 'दर लोड हो रही है…')
                                  : _complimentary
                                      ? tr('Check in · No charge', 'दर्ज करें · निःशुल्क')
                                      : tr('Check in · $total', 'दर्ज करें · $total'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                ])));
  }
}
