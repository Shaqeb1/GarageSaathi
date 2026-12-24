import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/format/indian_format.dart';
import '../../core/theme/classic_theme.dart';
import '../../data/api_client.dart';

class PayslipsDialog extends StatefulWidget {
  const PayslipsDialog({super.key, required this.client, required this.employeeId, required this.month});
  final ClassicApiClient client;
  final String employeeId;
  final String month;
  @override
  State<PayslipsDialog> createState() => _PayslipsDialogState();
}

class _PayslipsDialogState extends State<PayslipsDialog> {
  late final Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.client.readStaff('employees/${widget.employeeId}/payslips', query: {'month': widget.month});
  }
  @override
  Widget build(BuildContext context) {
    final areaStyle = ClassicAreaStyle.forArea(ClassicArea.staff);
    return AlertDialog(
      title: Text(
        'Payslips · ${widget.month}',
        style: TextStyle(color: areaStyle.accent, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 420,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Unable to load payslips.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final slips = (snapshot.data!['payslips'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            if (slips.isEmpty) return const Text('No payslips issued for this month.');
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: slips.map((slip) {
                  String amount(String field) =>
                      formatPaiseInr((slip[field] as num).toInt());
                  final summary = [
                    'Classic Automotive · Payslip',
                    '${slip['employeeName']} · ${slip['roleTitle']}',
                    'Branch ${slip['shopId']} · ${slip['salaryMonth']} · Revision ${slip['revision']}',
                    'Monthly salary ${amount('basePaise')}',
                    'Additions ${amount('additionsPaise')}',
                    'Deductions ${amount('deductionsPaise')}',
                    'Advances ${amount('advancesPaise')}',
                    'Salary payments ${amount('salaryPaymentsPaise')}',
                    'Remaining ${amount('remainingPaise')}',
                    'Issued ${slip['issuedAt']}',
                  ].join('\n');
                  return Card(
                    color: areaStyle.tint,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(summary),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                                foregroundColor: areaStyle.accent),
                            onPressed: () async {
                              await Clipboard.setData(
                                  ClipboardData(text: summary));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Payslip copied')),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy payslip'),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: areaStyle.accent),
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
