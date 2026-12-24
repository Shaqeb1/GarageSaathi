import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_localizations.dart';
import '../core/theme/classic_theme.dart';

({String label, StatusTone tone}) stageDisplay(
  String stage, [AppLocalizations? l10n]) {
  final mapping = switch (stage) {
    'CHECKED_IN' => (key: 'stageCheckedIn', fallback: 'Checked in', tone: StatusTone.steel),
    'INSPECTION_AND_ESTIMATE' => (key: 'stageInspection', fallback: 'Inspection', tone: StatusTone.blue),
    'WAITING_APPROVAL' => (key: 'stageAwaitingApproval', fallback: 'Awaiting approval', tone: StatusTone.amber),
    'WORK_IN_PROGRESS' => (key: 'stageInProgress', fallback: 'In progress', tone: StatusTone.blue),
    'WAITING_FOR_PARTS' => (key: 'stageWaitingParts', fallback: 'Waiting for parts', tone: StatusTone.amber),
    'QUALITY_CHECK_AND_WASH' => (key: 'stageQualityCheck', fallback: 'Quality check', tone: StatusTone.teal),
    'READY_FOR_DELIVERY' => (key: 'stageReady', fallback: 'Ready for pickup', tone: StatusTone.green),
    'DELIVERED_AND_CLOSED' => (key: 'stageDelivered', fallback: 'Delivered', tone: StatusTone.steel),
    _ => (
        key: stage.trim().isEmpty ? 'statusUnavailable' : '',
        fallback: stage.trim().isEmpty ? 'Status unavailable' : _humanizeStatus(stage),
        tone: StatusTone.steel,
      ),
  };
  return (
    label: mapping.key.isEmpty ? mapping.fallback : l10n?.text(mapping.key) ?? mapping.fallback,
    tone: mapping.tone,
  );
}

/// Returns a readable, localized label for the stored payroll entry kind.
String staffEntryKindDisplay(String kind, AppLocalizations l10n) => switch (kind) {
      'ADVANCE' => l10n.text('staffEntryAdvance'),
      'SALARY_PAYMENT' => l10n.text('staffEntrySalaryPayment'),
      'ADJUSTMENT_ADD' => l10n.text('staffEntryAddition'),
      'ADJUSTMENT_DEDUCT' => l10n.text('staffEntryDeduction'),
      _ => _humanizeStatus(kind),
    };

({String label, StatusTone tone}) leaveRequestStatusDisplay(
  String status,
  AppLocalizations l10n,
) => switch (status) {
      'REQUESTED' => (label: l10n.text('leaveStatusPending'), tone: StatusTone.amber),
      'APPROVED' => (label: l10n.text('leaveStatusApproved'), tone: StatusTone.green),
      'REJECTED' => (label: l10n.text('leaveStatusRejected'), tone: StatusTone.red),
      _ => (label: _humanizeStatus(status), tone: StatusTone.steel),
    };

/// Returns a readable, localized label for transfer discrepancy/closure kinds.
String stockTransferKindDisplay(String kind, AppLocalizations l10n) => switch (kind) {
      'MISSING' => l10n.text('transferKindMissing'),
      'DAMAGED' => l10n.text('transferKindDamaged'),
      'OTHER' => l10n.text('transferKindOther'),
      _ => _humanizeStatus(kind),
    };

/// Returns a readable, localized label without changing the stored tender code.
String paymentModeDisplay(String mode, AppLocalizations l10n) => switch (mode) {
      'CASH' => l10n.text('paymentModeCash'),
      'UPI' => l10n.text('paymentModeUpi'),
      'UPI_SHOP_QR' => l10n.text('paymentModeUpiShopQr'),
      'UPI_PERSONAL' => l10n.text('paymentModeUpiPersonal'),
      'BANK_TRANSFER' => l10n.text('paymentModeBankTransfer'),
      _ => mode.trim().isEmpty ? l10n.text('paymentModeUnavailable') : _humanizeStatus(mode),
    };

({String label, StatusTone tone}) appointmentStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'BOOKED' => (label: _localizedLabel(l10n, 'appointmentStatusBooked', 'Booked'), tone: StatusTone.steel),
      'ARRIVED' => (label: _localizedLabel(l10n, 'appointmentStatusArrived', 'Arrived'), tone: StatusTone.green),
      'CANCELLED' => (label: _localizedLabel(l10n, 'appointmentStatusCancelled', 'Cancelled'), tone: StatusTone.steel),
      _ => (label: _localizedLabel(l10n, 'statusUnavailable', 'Status unavailable'), tone: StatusTone.steel),
    };

({String label, StatusTone tone}) purchaseOrderStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'DRAFT' => (label: _localizedLabel(l10n, 'purchaseOrderStatusDraft', 'Draft'), tone: StatusTone.amber),
      'ORDERED' => (label: _localizedLabel(l10n, 'purchaseOrderStatusOrdered', 'Ordered'), tone: StatusTone.blue),
      'PARTIALLY_RECEIVED' =>
        (label: _localizedLabel(l10n, 'purchaseOrderStatusPartiallyReceived', 'Partially received'), tone: StatusTone.amber),
      'RECEIVED' => (label: _localizedLabel(l10n, 'purchaseOrderStatusReceived', 'Received'), tone: StatusTone.green),
      'CANCELLED' => (label: _localizedLabel(l10n, 'purchaseOrderStatusCancelled', 'Cancelled'), tone: StatusTone.steel),
      _ => (label: _localizedLabel(l10n, 'statusUnavailable', 'Status unavailable'), tone: StatusTone.steel),
    };

({String label, StatusTone tone}) attendanceStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'PRESENT' => (label: _localizedLabel(l10n, 'attendanceStatusPresent', 'Present'), tone: StatusTone.green),
      'ABSENT' => (label: _localizedLabel(l10n, 'attendanceStatusAbsent', 'Absent'), tone: StatusTone.red),
      'HALF_DAY' => (label: _localizedLabel(l10n, 'attendanceStatusHalfDay', 'Half day'), tone: StatusTone.amber),
      'LEAVE' => (label: _localizedLabel(l10n, 'attendanceStatusLeave', 'Leave'), tone: StatusTone.amber),
      'WEEKLY_OFF' => (label: _localizedLabel(l10n, 'attendanceStatusWeeklyOff', 'Weekly off'), tone: StatusTone.steel),
      _ => (label: _localizedLabel(l10n, 'statusUnavailable', 'Status unavailable'), tone: StatusTone.steel),
    };

({String label, StatusTone tone}) jobTaskStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'OPEN' => (label: _localizedLabel(l10n, 'jobTaskStatusOpen', 'Open'), tone: StatusTone.amber),
      'COMPLETED' => (label: _localizedLabel(l10n, 'jobTaskStatusCompleted', 'Completed'), tone: StatusTone.green),
      _ => (label: _localizedLabel(l10n, 'statusUnavailable', 'Status unavailable'), tone: StatusTone.steel),
    };

({String label, StatusTone tone}) rosterStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'PLANNED' => (label: _localizedLabel(l10n, 'rosterStatusPlanned', 'Planned'), tone: StatusTone.blue),
      'CANCELLED' => (label: _localizedLabel(l10n, 'rosterStatusCancelled', 'Cancelled'), tone: StatusTone.steel),
      _ => (label: _localizedLabel(l10n, 'statusUnavailable', 'Status unavailable'), tone: StatusTone.steel),
    };

({String label, StatusTone tone}) stockTransferStatusDisplay(
        String status, [AppLocalizations? l10n]) =>
    switch (status) {
      'IN_TRANSIT' => (label: _localizedLabel(l10n, 'stockTransferStatusInTransit', 'In transit'), tone: StatusTone.blue),
      'SHORT_CLOSED' => (label: _localizedLabel(l10n, 'stockTransferStatusShortClosed', 'Shortfall closed'), tone: StatusTone.amber),
      'RECEIVED' => (label: _localizedLabel(l10n, 'stockTransferStatusReceived', 'Received'), tone: StatusTone.green),
      'CANCELLED' => (label: _localizedLabel(l10n, 'stockTransferStatusCancelled', 'Cancelled'), tone: StatusTone.steel),
      _ => (label: _humanizeStatus(status), tone: StatusTone.steel),
    };

String _localizedLabel(AppLocalizations? l10n, String key, String fallback) =>
    l10n?.text(key) ?? fallback;

String _humanizeStatus(String status) {
  final words = status
      .trim()
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty);
  final label = words
      .map((word) => '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}')
      .join(' ');
  return label.isEmpty ? 'Status unavailable' : label;
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
  });

  final String label;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final style = StatusStyle.forTone(tone);
    final statusLabel = AppLocalizations.of(context).text('status');
    return Semantics(
      excludeSemantics: true,
      label: '$statusLabel: $label',
      child: AnimatedContainer(
        duration: ClassicMotion.effective(context, ClassicMotion.feedback),
        curve: ClassicMotion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: style.background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: style.foreground,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: style.foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
