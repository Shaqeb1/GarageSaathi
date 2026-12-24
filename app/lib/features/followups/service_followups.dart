import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';
import '../../widgets/garage_summary.dart';
import '../../widgets/status_badge.dart';
import '../customers/customer_contact_dialog.dart';

typedef _Visit = Map<String, dynamic>;

class ServiceFollowups extends StatefulWidget {
  const ServiceFollowups(
      {super.key, required this.api, required this.shop, required this.today, required this.demo});
  final ClassicApiClient api;
  final String shop;
  final DateTime today;
  final bool demo;
  @override
  State<ServiceFollowups> createState() => _ServiceFollowupsState();
}

class _ServiceFollowupsState extends State<ServiceFollowups> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _busy = false;
  int _offset = 0;
  late Future<Map<String, dynamic>> _visits;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _load() {
    _visits = widget.api.readStaff('service-followups', query: {
      if (widget.shop != 'all') 'shop_id': widget.shop,
      'q': _query,
      'offset': '$_offset'
    });
  }

  void _find(String q) {
    _debounce?.cancel();
    setState(() {
      _offset = 0;
      _query = q.trim();
      _load();
    });
  }

  void _page(int step) => setState(() {
        _offset += step;
        _load();
      });
  void _message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _date(_Visit row) async {
    final due = row['dueDate'] as String?;
    final min = DateTime.parse(row['lastServiceDate'] as String).add(const Duration(days: 1));
    DateTime? picked;
    if (due == null) {
      picked = await showDatePicker(
          context: context,
          firstDate: min,
          lastDate: DateTime(2100),
          initialDate: widget.today.isAfter(min) ? widget.today : min,
          helpText: 'When is the next service due?');
      if (!mounted || picked == null) return;
    } else {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Close this reminder?'),
                  content: Text(
                      'Remove the ${garageDate(due)} follow-up for ${row['registration']} from the due list. The job history stays the same.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Close reminder'))
                  ]));
      if (confirmed != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.writeStaff(
          due == null ? 'vehicle-reminders' : 'vehicle-reminders/${row['reminderId']}/complete',
          idempotencyKey: newOperationKey(),
          body: due == null
              ? {
                  'shopId': row['shopId'],
                  'vehicleId': row['vehicleId'],
                  'kind': 'SERVICE',
                  'dueDate': picked!.toIso8601String().substring(0, 10),
                  'note': 'Service follow-up'
                }
              : {'expectedRevision': row['revision'], 'completionNote': 'Closed from Follow-ups'});
      _message(due == null ? 'Service date saved' : 'Reminder closed');
    } catch (_) {
      _message('Could not confirm the change. Check the refreshed list.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _offset = 0;
          _load();
        });
      }
    }
  }

  Future<void> _preview(_Visit row) async {
    final id = row['customerId'] as String;
    final shop = row['shopId'] as String;
    final due = row['dueDate'] as String;
    final last = row['lastServiceDate'] as String;
    final plate = row['registration'] as String;
    final name = row['customerName'] as String;
    final late = due.compareTo(widget.today.toIso8601String().substring(0, 10)) < 0;
    var body =
        'Hi $name, your last service for $plate at Classic Automotive was on ${garageDate(last)}. Your next service ${late ? 'was' : 'is'} due on ${garageDate(due)}. Please reply with a convenient day to book your service. Thank you!';
    setState(() => _busy = true);
    try {
      String? phone;
      if (!widget.demo) {
        final data = await Future.wait([
          for (final path in ['communication-preferences', 'contact'])
            widget.api.readStaff('customers/$id/$path', query: {'shop_id': shop})
        ]);
        if (!mounted) return;
        final preference = data.first['preference']['whatsapp'];
        if (preference == 'OPTED_OUT') {
          _message('This customer has asked us not to send WhatsApp messages.');
          return;
        }
        if (preference != 'PREFERRED' && preference != 'UNKNOWN') {
          _message('Check WhatsApp preferences in Customers first.');
          return;
        }
        final contact = data.last['contact'] as Map<String, dynamic>;
        final digits = '${contact['phone'] ?? ''}'.replaceAll(RegExp(r'[\s()+-]'), '');
        final match = RegExp(r'^(?:91|0)?([6-9][0-9]{9})$').firstMatch(digits);
        if (match == null || contact['checked'] != true) {
          await showCustomerContactDialog(
              context: context, client: widget.api, customerId: id, shopId: shop);
          _message('Check the mobile number, then open WhatsApp again.');
          return;
        }
        phone = '91${match.group(1)}';
      }
      if (!mounted) return;
      final open = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  scrollable: true,
                  title: Text(widget.demo ? 'WhatsApp preview' : 'Message $name'),
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.demo
                            ? 'Demo only · No message will be sent.'
                            : 'To +$phone · Send only with customer permission.'),
                        const SizedBox(height: 10),
                        const Text(
                            'Last visit comes from the last closed job. Check it was a service before sending.'),
                        const SizedBox(height: 12),
                        TextFormField(
                            initialValue: body,
                            onChanged: (text) => body = text,
                            minLines: 5,
                            maxLines: 10,
                            decoration: const InputDecoration(labelText: 'Message')),
                      ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                    TextButton(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: body));
                          if (ctx.mounted) Navigator.pop(ctx, false);
                        },
                        child: const Text('Copy')),
                    if (!widget.demo)
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Open WhatsApp')),
                  ]));
      if (!mounted) return;
      if (open == false) _message('Message copied');
      if (open != true || phone == null) return;
      final message = body.trim();
      if (message.isEmpty) {
        _message('Enter a message first.');
        return;
      }
      final uri = Uri.parse('whatsapp://send?phone=$phone&text=${Uri.encodeComponent(message)}');
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } on PlatformException {/* Offer a copy without launching a browser. */}
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Could not open WhatsApp'),
                  scrollable: true,
                  content: SelectableText(message),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                    FilledButton(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: message));
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text('Copy message'))
                  ]));
    } catch (_) {
      _message('Could not check the customer details. Refresh and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (text) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 220), () => _find(text));
            },
            onSubmitted: _find,
            decoration: InputDecoration(
                labelText: 'Customer or vehicle number',
                prefixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: 'Search',
                    onPressed: () => _find(_search.text)),
                suffixIcon: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      _find('');
                    }))),
        const SizedBox(height: 12),
        if (_busy) const LinearProgressIndicator(),
        FutureBuilder<Map<String, dynamic>>(
            future: _visits,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snap.hasError) {
                return TextButton(
                    onPressed: () => setState(_load),
                    child: const Text('Could not load past visits. Try again'));
              }
              final visits = (snap.data!['visits'] as List).cast<_Visit>();
              final today = widget.today.toIso8601String().substring(0, 10);
              final count = visits
                  .where((r) => r['dueDate'] != null && '${r['dueDate']}'.compareTo(today) <= 0)
                  .length;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (visits.isEmpty) const Text('No completed jobs found for these customers.'),
                if (visits.isNotEmpty) ...[
                  GarageStats([
                    stat('Due by today', count, ClassicColors.amber, ClassicColors.amberPale),
                    stat('Date needed', visits.where((r) => r['dueDate'] == null).length,
                        ClassicColors.customerAccent, ClassicColors.customerTint)
                  ]),
                  Text(
                      'Past visits · ${_offset + 1}–${_offset + visits.length}  ·  Counts on this page'),
                ],
                for (final row in visits) _card(row, today),
                Wrap(alignment: WrapAlignment.spaceBetween, children: [
                  if (_offset > 0)
                    TextButton(onPressed: () => _page(-50), child: const Text('Previous')),
                  if (snap.data!['hasMore'] == true)
                    TextButton(onPressed: () => _page(50), child: const Text('More customers')),
                ])
              ]);
            }),
      ]);

  Widget _card(_Visit row, String today) {
    final due = row['dueDate'] as String?;
    final late = due != null && due.compareTo(today) < 0;
    return Card(
        margin: const EdgeInsets.only(top: 10),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(runSpacing: 6, spacing: 8, alignment: WrapAlignment.spaceBetween, children: [
                Text('${row['customerName']}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                StatusBadge(
                    label: due == null
                        ? 'Set date'
                        : late
                            ? 'Overdue'
                            : due == today
                                ? 'Due today'
                                : 'Upcoming',
                    tone: late
                        ? StatusTone.red
                        : due == today
                            ? StatusTone.amber
                            : StatusTone.blue)
              ]),
              Text(
                  "${row['registration']} · ${row['makeModel']} · ${row['shopId'].toString().replaceFirst('shop_', 'Shop ')}"),
              const SizedBox(height: 10),
              Text("Last closed job · ${garageDate(row['lastServiceDate'] as String)}"),
              if (due != null)
                Text('Service due · ${garageDate(due)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Wrap(spacing: 6, children: [
                if (due != null)
                  FilledButton.icon(
                      onPressed: _busy ? null : () => _preview(row),
                      icon: const Icon(Icons.chat_outlined),
                      label: Text(widget.demo ? 'WhatsApp preview' : 'WhatsApp'),
                      style: FilledButton.styleFrom(
                          backgroundColor: ClassicColors.green, foregroundColor: Colors.white)),
                TextButton(
                    onPressed: _busy ? null : () => _date(row),
                    child: Text(due == null ? 'Set next service date' : 'Close reminder')),
              ])
            ])));
  }
}
