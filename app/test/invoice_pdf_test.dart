import 'dart:convert';

import 'package:classic_automotive/data/models.dart';
import 'package:classic_automotive/features/jobs/billing_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates an A4 PDF for an issued invoice with its approved estimate', () async {
    const invoice = JobInvoice(
      invoiceNumber: 'SHOP-1-101', shopName: 'Shop 1', customerName: 'Customer',
      registration: 'MH01XX1234', vehicleName: 'Test car', description: 'Workshop repair',
      totalPaise: 50000, businessDate: '2026-12-07', estimateRevisionId: 'estimate-1',
    );
    const job = JobItem(
      id: 'job-1', jobNumber: 101, shopId: 'shop_1', stage: 'READY_FOR_DELIVERY',
      complaintSummary: 'Repair', promisedAt: 'To be confirmed', isOverdue: false,
      estimatedTotalPaise: 50000, businessDate: '2026-12-07', registrationDisplay: 'MH01XX1234',
      makeModel: 'Test car', customerName: 'Customer', invoice: invoice,
      estimates: [
        {'id': 'estimate-1', 'lines': [
          {'description': 'Approved work', 'quantity': 1, 'unitPaise': 50000, 'totalPaise': 50000},
          {'description': 'Declined work', 'quantity': 1, 'unitPaise': 10000, 'totalPaise': 10000},
        ], 'decisions': ['ACCEPTED', 'DECLINED']},
      ],
    );
    final bytes = await buildInvoicePdf(job);
    expect(bytes.length, greaterThan(100));
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
  });
}
