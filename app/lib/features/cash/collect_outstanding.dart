import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../jobs/billing_dialog.dart';

Future<void> collectOutstanding(BuildContext context, WidgetRef ref, UdharDueItem due) async {
  void refresh() {
    ref.invalidate(udharDuesProvider);
    ref.invalidate(cashSummaryProvider);
    ref.invalidate(overviewProvider);
  }

  final drawer = ref.read(cashSummaryProvider);
  if (drawer.isLoading ||
      drawer.hasError ||
      drawer.value?.closed != false ||
      drawer.value?.shopId != due.shopId ||
      ref.read(selectedShopProvider) != due.shopId) {
    return;
  }
  final messenger = ScaffoldMessenger.of(context);

  try {
    final client = ref.read(apiClientProvider);
    final job = due.isOpening
        ? JobItem(
            id: due.id,
            jobNumber: 0,
            shopId: due.shopId,
            stage: 'CHECKED_IN',
            complaintSummary: 'Opening balance',
            promisedAt: 'To be confirmed',
            isOverdue: false,
            estimatedTotalPaise: due.totalPaise,
            paidPaise: due.paidPaise,
            businessDate: '',
            registrationDisplay: due.plate,
            makeModel: '',
            customerName: due.customerName)
        : (await client.fetchJobDetail(due.id)).job;
    if (!context.mounted ||
        ref.read(selectedShopProvider) != due.shopId ||
        client != ref.read(apiClientProvider)) {
      return;
    }
    if (job.balanceDuePaise <= 0) {
      refresh();
      messenger.showSnackBar(const SnackBar(content: Text('This bill has already been paid.')));
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => JobBillingDialog(
          client: client,
          job: job,
          issueInvoice: false,
          openingDueId: due.isOpening ? due.id : null),
    );
    if (!context.mounted) return;
    if (saved != true) {
      refresh();
      return;
    }
    ref.invalidate(udharDuesProvider);
    ref.invalidate(openJobsProvider);
    ref.invalidate(cashSummaryProvider);
    ref.invalidate(overviewProvider);
    messenger.showSnackBar(SnackBar(content: Text('Receipt saved for ${due.customerName}')));
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ref.invalidate(udharDuesProvider);
    messenger.showSnackBar(SnackBar(content: Text(error.message)));
  } catch (_) {
    if (context.mounted) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not load this bill. Please try again.')));
    }
  }
}
