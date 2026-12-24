import 'dart:convert';
import 'package:intl/intl.dart';

String displayPromise(String? value) {
  if (value == null || value.isEmpty) return 'To be confirmed';
  if (!value.contains('T')) return value;
  final date = DateTime.tryParse(value);
  return date == null ? value : DateFormat('d MMM yyyy, h:mm a').format(date.toLocal());
}

class BranchSummary {
  const BranchSummary({
    required this.id,
    required this.code,
    required this.name,
    required this.city,
    required this.timezone,
  });

  final String id;
  final String code;
  final String name;
  final String city;
  final String timezone;

  String get shortLabel => switch (id) {
        'shop_1' => 'Shop 1',
        'shop_2' => 'Shop 2',
        'shop_3' => 'Shop 3',
        _ => name,
      };

  factory BranchSummary.fromJson(Map<String, dynamic> json) => BranchSummary(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        city: json['city'] as String,
        timezone: json['timezone'] as String,
      );
}

class ActorProfile {
  const ActorProfile({
    required this.id,
    required this.displayName,
    required this.role,
    required this.assignedShopId,
  });

  final String id;
  final String displayName;
  final String role;
  final String? assignedShopId;

  bool get isOwner => role == 'OWNER_ADMIN';

  factory ActorProfile.fromJson(Map<String, dynamic> json) => ActorProfile(
        id: json['id'] as String,
        displayName: json['displayName'] as String,
        role: json['role'] as String,
        assignedShopId: json['assignedShopId'] as String?,
      );
}

class BootstrapPayload {
  const BootstrapPayload({
    required this.actor,
    required this.canSelectAllBranches,
    required this.branches,
    required this.businessDate,
  });

  final ActorProfile actor;
  final bool canSelectAllBranches;
  final List<BranchSummary> branches;
  final String businessDate;

  factory BootstrapPayload.fromJson(Map<String, dynamic> json) => BootstrapPayload(
        actor: ActorProfile.fromJson(json['actor'] as Map<String, dynamic>),
        canSelectAllBranches: json['canSelectAllBranches'] as bool? ?? false,
        branches: (json['branches'] as List<dynamic>)
            .map((e) => BranchSummary.fromJson(e as Map<String, dynamic>))
            .toList(),
        businessDate: json['businessDate'] as String,
      );
}

class JobLineItem {
  const JobLineItem({
    required this.id,
    required this.type,
    required this.title,
    required this.quantityLabel,
    required this.unitPricePaise,
    required this.totalPaise,
    this.costPaise,
    this.gstPercent = 18,
    this.conditionTag,
    this.approved = true,
  });

  final String id;
  final String type; // LABOUR | IN_HOUSE_PART | EXTERNAL_PART | SUBLET | WASH
  final String title;
  final String quantityLabel;
  final int unitPricePaise;
  final int totalPaise;
  final int? costPaise;
  final int gstPercent;
  final String? conditionTag;
  final bool approved;
}

class PaymentRecord {
  const PaymentRecord({
    required this.id,
    required this.jobId,
    required this.mode,
    required this.amountPaise,
    required this.reference,
    required this.collectedAt,
    this.isReversed = false,
    this.reversalReason,
    this.reversedBusinessDate,
  });

  final String id;
  final String jobId;
  final String mode; // CASH | UPI_SHOP_QR | UPI_PERSONAL | BANK_TRANSFER
  final int amountPaise;
  final String reference;
  final String collectedAt;
  final bool isReversed;
  final String? reversalReason;
  final String? reversedBusinessDate;

  PaymentRecord copyWith({
    bool? isReversed,
    String? reversalReason,
    String? reversedBusinessDate,
  }) => PaymentRecord(
    id: id,
    jobId: jobId,
    mode: mode,
    amountPaise: amountPaise,
    reference: reference,
    collectedAt: collectedAt,
    isReversed: isReversed ?? this.isReversed,
    reversalReason: reversalReason ?? this.reversalReason,
    reversedBusinessDate: reversedBusinessDate ?? this.reversedBusinessDate,
  );
}

class JobInvoice {
  const JobInvoice({
    required this.invoiceNumber, required this.shopName, required this.customerName,
    required this.registration, required this.vehicleName, required this.description,
    required this.totalPaise, required this.businessDate,
    this.estimateRevisionId,
  });

  final String invoiceNumber;
  final String shopName;
  final String customerName;
  final String registration;
  final String vehicleName;
  final String description;
  final int totalPaise;
  final String businessDate;
  final String? estimateRevisionId;

  factory JobInvoice.fromJson(Map<String, dynamic> json) => JobInvoice(
        invoiceNumber: json['invoiceNumber'] as String,
        shopName: json['shopName'] as String,
        customerName: json['customerName'] as String,
        registration: json['registration'] as String,
        vehicleName: json['vehicleName'] as String,
        description: json['description'] as String,
        totalPaise: (json['totalPaise'] as num).toInt(),
        businessDate: json['businessDate'] as String,
        estimateRevisionId: json['estimateRevisionId'] as String?,
      );
}

class PaymentTender {
  const PaymentTender({required this.mode, required this.amountPaise, this.reference = ''});

  final String mode;
  final int amountPaise;
  final String reference;

  Map<String, Object> toJson() => {
        'mode': mode,
        'amountPaise': amountPaise,
        'reference': reference,
      };
}

class JobItem {
  const JobItem({
    required this.id,
    required this.jobNumber,
    required this.shopId,
    required this.stage,
    required this.complaintSummary,
    required this.promisedAt,
    required this.isOverdue,
    required this.estimatedTotalPaise,
    required this.businessDate,
    required this.registrationDisplay,
    required this.makeModel,
    required this.customerName,
    this.segment = 'HATCHBACK',
    this.odometerKm,
    this.fuelLevel = 'Not recorded',
    this.assignedStaffName,
    this.belongings = const [],
    this.intakeRecorded = false,
    this.oldPartsReturned = false,
    this.dviPhotoCount = 0,
    this.paidPaise = 0,
    this.isGstInvoice = true,
    this.lineItems = const [],
    this.payments = const [],
    this.invoice,
    this.stageRevision = 0,
    this.estimates = const [],
    this.qualityChecks = const [],
    this.inspections = const [],
    this.handover,
  });

  final String id;
  final int jobNumber;
  final String shopId;
  final String stage;
  final String complaintSummary;
  final String promisedAt;
  final bool isOverdue;
  final int estimatedTotalPaise;
  final String businessDate;
  final String registrationDisplay;
  final String makeModel;
  final String customerName;
  final String segment;
  final int? odometerKm;
  final String fuelLevel;
  final String? assignedStaffName;
  final List<String> belongings;
  final bool intakeRecorded;
  final bool oldPartsReturned;
  final int dviPhotoCount;
  final int paidPaise;
  final bool isGstInvoice;
  final List<JobLineItem> lineItems;
  final List<PaymentRecord> payments;
  final JobInvoice? invoice;
  final int stageRevision;
  final List<Map<String, dynamic>> estimates;
  final List<Map<String, dynamic>> qualityChecks;
  final List<Map<String, dynamic>> inspections;
  final Map<String, dynamic>? handover;

  int get balanceDuePaise {
    final total = invoice?.totalPaise ?? estimatedTotalPaise;
    return (total - paidPaise).clamp(0, total);
  }

  JobItem copyWith({
    String? stage,
    bool? isOverdue,
    int? estimatedTotalPaise,
    int? paidPaise,
    bool? oldPartsReturned,
    bool? isGstInvoice,
    List<JobLineItem>? lineItems,
    List<PaymentRecord>? payments,
    JobInvoice? invoice,
    int? stageRevision,
    List<Map<String, dynamic>>? estimates,
    List<Map<String, dynamic>>? qualityChecks,
    List<Map<String, dynamic>>? inspections,
    Map<String, dynamic>? handover,
  }) =>
      JobItem(
        id: id,
        jobNumber: jobNumber,
        shopId: shopId,
        stage: stage ?? this.stage,
        complaintSummary: complaintSummary,
        promisedAt: promisedAt,
        isOverdue: isOverdue ?? this.isOverdue,
        estimatedTotalPaise: estimatedTotalPaise ?? this.estimatedTotalPaise,
        businessDate: businessDate,
        registrationDisplay: registrationDisplay,
        makeModel: makeModel,
        customerName: customerName,
        segment: segment,
        odometerKm: odometerKm,
        fuelLevel: fuelLevel,
        assignedStaffName: assignedStaffName,
        belongings: belongings,
        intakeRecorded: intakeRecorded,
        oldPartsReturned: oldPartsReturned ?? this.oldPartsReturned,
        dviPhotoCount: dviPhotoCount,
        paidPaise: paidPaise ?? this.paidPaise,
        isGstInvoice: isGstInvoice ?? this.isGstInvoice,
        lineItems: lineItems ?? this.lineItems,
        payments: payments ?? this.payments,
        invoice: invoice ?? this.invoice,
        stageRevision: stageRevision ?? this.stageRevision,
        estimates: estimates ?? this.estimates,
        qualityChecks: qualityChecks ?? this.qualityChecks,
        inspections: inspections ?? this.inspections,
        handover: handover ?? this.handover,
      );

  factory JobItem.fromJson(Map<String, dynamic> json) => JobItem(
        id: json['id'] as String,
        jobNumber: (json['jobNumber'] as num).toInt(),
        shopId: json['shopId'] as String,
        stage: json['stage'] as String,
        complaintSummary: json['complaintSummary'] as String,
        promisedAt: displayPromise(json['promisedAt'] as String?),
        isOverdue: json['isOverdue'] as bool? ?? false,
        estimatedTotalPaise: (json['estimatedTotalPaise'] as num?)?.toInt() ?? 0,
        businessDate: json['businessDate'] as String,
        registrationDisplay: json['registrationDisplay'] as String,
        makeModel: json['makeModel'] as String,
        customerName: (json['customerName'] as String?) ?? 'Walk-in customer',
        segment: (json['segment'] as String?) ?? 'HATCHBACK',
        odometerKm: (json['odometerKm'] as num?)?.toInt(),
        assignedStaffName: json['assignedStaffName'] as String?,
        fuelLevel: (json['fuelLevel'] as String?) ?? 'Not recorded',
        belongings: (json['belongings'] as List<dynamic>? ?? const []).cast<String>(),
        intakeRecorded: json['belongings'] != null,
        stageRevision: (json['stageRevision'] as num?)?.toInt() ?? 0,
        estimates: (json['estimates'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>(),
        qualityChecks: (json['qualityChecks'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>(),
        inspections: (json['inspections'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>(),
        handover: json['handover'] as Map<String, dynamic>?,
        paidPaise: (json['paidPaise'] as num?)?.toInt() ?? 0,
        invoice: json['invoice'] == null
            ? null
            : JobInvoice.fromJson(json['invoice'] as Map<String, dynamic>),
        payments: (json['payments'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map((payment) => PaymentRecord(
                  id: payment['id'] as String,
                  jobId: json['id'] as String,
                  mode: payment['mode'] as String,
                  amountPaise: (payment['amountPaise'] as num).toInt(),
                  reference: payment['reference'] as String,
                  collectedAt: payment['collectedAt'] as String,
                  isReversed: payment['isReversed'] == 1 || payment['isReversed'] == true,
                  reversalReason: payment['reversalReason'] as String?,
                  reversedBusinessDate: payment['reversedBusinessDate'] as String?,
                ))
            .toList(),
      );
}

class OverviewKpis {
  const OverviewKpis({
    required this.openJobsCount,
    required this.readyForDeliveryCount,
    required this.overdueCount,
    required this.washQueueCount,
    required this.openingPaise,
    required this.cashCollectedPaise,
    required this.upiCollectedPaise,
    required this.cashExpensesPaise,
    required this.pendingDuesPaise,
    required this.expectedDrawerPaise,
    this.bankCollectedPaise = 0,
  });

  final int openJobsCount;
  final int readyForDeliveryCount;
  final int overdueCount;
  final int washQueueCount;
  final int openingPaise;
  final int cashCollectedPaise;
  final int upiCollectedPaise;
  final int cashExpensesPaise;
  final int pendingDuesPaise;
  final int expectedDrawerPaise;
  final int bankCollectedPaise;

  factory OverviewKpis.fromJson(Map<String, dynamic> json) => OverviewKpis(
        openJobsCount: (json['openJobsCount'] as num).toInt(),
        readyForDeliveryCount: (json['readyForDeliveryCount'] as num).toInt(),
        overdueCount: (json['overdueCount'] as num).toInt(),
        washQueueCount: (json['washQueueCount'] as num).toInt(),
        openingPaise: (json['openingPaise'] as num).toInt(),
        cashCollectedPaise: (json['cashCollectedPaise'] as num).toInt(),
        upiCollectedPaise: (json['upiCollectedPaise'] as num).toInt(),
        cashExpensesPaise: (json['cashExpensesPaise'] as num).toInt(),
        pendingDuesPaise: (json['pendingDuesPaise'] as num).toInt(),
        expectedDrawerPaise: (json['expectedDrawerPaise'] as num).toInt(),
        bankCollectedPaise: (json['bankCollectedPaise'] as num?)?.toInt() ?? 0,
      );
}

class OverviewPayload {
  const OverviewPayload({
    required this.businessDate,
    required this.kpis,
    required this.jobs,
  });

  final String businessDate;
  final OverviewKpis kpis;
  final List<JobItem> jobs;

  factory OverviewPayload.fromJson(Map<String, dynamic> json) => OverviewPayload(
        businessDate: json['businessDate'] as String,
        kpis: OverviewKpis.fromJson(json['kpis'] as Map<String, dynamic>),
        jobs: (json['jobs'] as List<dynamic>)
            .map((e) => JobItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class CreateJobInput {
  const CreateJobInput({
    required this.shopId,
    required this.registration,
    required this.makeModel,
    required this.customerName,
    required this.complaintSummary,
    required this.estimatedTotalPaise,
    this.segment = 'HATCHBACK',
    this.odometerKm,
    this.fuelLevel = '1/2',
    this.promisedAt = 'To be confirmed',
    this.assignedStaffName,
    this.belongings = const ['Spare wheel', 'Jack', 'Toolkit'],
    this.appointmentId,
    this.confirmedDifferentCustomerOwnerId,
  });

  final String shopId;
  final String registration;
  final String makeModel;
  final String customerName;
  final String complaintSummary;
  final int estimatedTotalPaise;
  final String segment;
  final int? odometerKm;
  final String fuelLevel;
  final String promisedAt;
  final String? assignedStaffName;
  final List<String> belongings;
  final String? appointmentId;
  /// Existing vehicle owner whose mismatch was explicitly reviewed at intake.
  final String? confirmedDifferentCustomerOwnerId;

  factory CreateJobInput.fromJson(Map<String, dynamic> json) => CreateJobInput(
    shopId: json['shopId'] as String, registration: json['registration'] as String,
    makeModel: json['makeModel'] as String, customerName: json['customerName'] as String,
    complaintSummary: json['complaintSummary'] as String, estimatedTotalPaise: (json['estimatedTotalPaise'] as num).toInt(),
    segment: json['segment'] as String, odometerKm: (json['odometerKm'] as num?)?.toInt(),
    fuelLevel: json['fuelLevel'] as String, promisedAt: json['promisedAt'] as String,
    assignedStaffName: json['assignedStaffName'] as String?, belongings: (json['belongings'] as List<dynamic>).cast<String>(),
    appointmentId: json['appointmentId'] as String?,
    confirmedDifferentCustomerOwnerId: json['confirmedDifferentCustomerOwnerId'] as String?,
  );

  Map<String, dynamic> toJson() => {
        'shopId': shopId,
        'registration': registration,
        'makeModel': makeModel,
        'segment': segment,
        'customerName': customerName,
        'complaintSummary': complaintSummary,
        if (appointmentId != null) 'appointmentId': appointmentId,
        if (confirmedDifferentCustomerOwnerId != null)
          'confirmedDifferentCustomerOwnerId': confirmedDifferentCustomerOwnerId,
        'estimatedTotalPaise': estimatedTotalPaise,
        'fuelLevel': fuelLevel,
        'belongings': belongings,
        'promisedAt': promisedAt,
        if (odometerKm != null) 'odometerKm': odometerKm,
        if (assignedStaffName != null && assignedStaffName!.isNotEmpty)
          'assignedStaffName': assignedStaffName,
      };
}

class StageHistoryEntry {
  const StageHistoryEntry({
    required this.id,
    required this.fromStage,
    required this.toStage,
    required this.note,
    required this.createdAt,
    required this.changedByName,
  });

  final String id;
  final String? fromStage;
  final String toStage;
  final String? note;
  final String createdAt;
  final String changedByName;

  factory StageHistoryEntry.fromJson(Map<String, dynamic> json) =>
      StageHistoryEntry(
        id: json['id'] as String,
        fromStage: json['fromStage'] as String?,
        toStage: json['toStage'] as String,
        note: json['note'] as String?,
        createdAt: json['createdAt'] as String,
        changedByName: (json['changedByName'] as String?) ?? 'Staff',
      );
}

class JobDetailPayload {
  const JobDetailPayload({
    required this.job,
    required this.stageHistory,
  });

  final JobItem job;
  final List<StageHistoryEntry> stageHistory;

  factory JobDetailPayload.fromJson(Map<String, dynamic> json) =>
      JobDetailPayload(
        job: JobItem.fromJson(json['job'] as Map<String, dynamic>),
        stageHistory: (json['stageHistory'] as List<dynamic>? ?? const [])
            .map((e) => StageHistoryEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class WashOrder {
  const WashOrder({
    required this.id,
    required this.washNumber,
    this.businessDate,
    required this.shopId,
    required this.registrationDisplay,
    required this.segment,
    required this.packageName,
    required this.assignedWasher,
    required this.amountPaise,
    required this.stageIndex,
    required this.paymentMode,
    required this.isPaid,
    this.paidPaise = 0,
    this.punchRemaining,
    this.addOns = const [],
    this.repairJobId,
    this.repairJobNumber,
    this.billingChoice = 'SEPARATE',
    this.complimentaryReason,
  });

  final String id;
  final int washNumber;
  final String? businessDate;
  final String shopId;
  final String registrationDisplay;
  final String segment;
  final String packageName;
  final String assignedWasher;
  final int amountPaise;
  final int stageIndex; // 0: Waiting, 1: Washing & drying, 2: Ready, 3: Delivered
  final String paymentMode; // CASH | UPI_SHOP_QR | UPI_PERSONAL | PENDING | PUNCH_CARD
  final bool isPaid;
  final int paidPaise;
  int get balanceDuePaise => (amountPaise - (isPaid ? amountPaise : paidPaise)).clamp(0, amountPaise);
  final int? punchRemaining;
  final List<Map<String, dynamic>> addOns;
  final String? repairJobId;
  final int? repairJobNumber;
  final String billingChoice;
  final String? complimentaryReason;

  factory WashOrder.fromJson(Map<String, dynamic> json) => WashOrder(
        id: json['id'] as String,
        businessDate: json['businessDate'] as String?,
        washNumber: (json['washNumber'] as num).toInt(),
        shopId: json['shopId'] as String,
        registrationDisplay: json['registrationDisplay'] as String,
        segment: json['segment'] as String,
        packageName: json['packageName'] as String,
        assignedWasher: json['assignedWasher'] as String,
        amountPaise: (json['amountPaise'] as num).toInt(),
        stageIndex: (json['stageIndex'] as num).toInt(),
        paymentMode: json['paymentMode'] as String,
        isPaid: json['isPaid'] as bool,
        paidPaise: (json['paidPaise'] as num?)?.toInt() ?? 0,
        addOns: _washAddOns(json['addOns']),
        repairJobId: json['repairJobId'] as String?,
        repairJobNumber: (json['repairJobNumber'] as num?)?.toInt(),
        billingChoice: json['billingChoice'] as String? ?? 'SEPARATE',
        complimentaryReason: json['complimentaryReason'] as String?,
      );

  WashOrder copyWith({int? stageIndex, bool? isPaid, String? paymentMode, int? paidPaise, String? assignedWasher}) =>
      WashOrder(
        id: id,
        washNumber: washNumber,
        businessDate: businessDate,
        shopId: shopId,
        registrationDisplay: registrationDisplay,
        segment: segment,
        packageName: packageName,
        assignedWasher: assignedWasher ?? this.assignedWasher,
        amountPaise: amountPaise,
        stageIndex: stageIndex ?? this.stageIndex,
        paymentMode: paymentMode ?? this.paymentMode,
        isPaid: isPaid ?? this.isPaid,
        paidPaise: paidPaise ?? this.paidPaise,
        punchRemaining: punchRemaining,
        addOns: addOns,
        repairJobId: repairJobId,
        repairJobNumber: repairJobNumber,
        billingChoice: billingChoice,
        complimentaryReason: complimentaryReason,
      );
}

List<Map<String, dynamic>> _washAddOns(dynamic value) {
  if (value is String) value = jsonDecode(value);
  if (value is! List) return const [];
  return value.whereType<Map<dynamic, dynamic>>().map((item) => Map<String, dynamic>.from(item)).toList();
}

class CreateWashInput {
  const CreateWashInput({
    required this.shopId,
    required this.registration,
    required this.segment,
    required this.packageName,
    required this.assignedWasher,
    required this.amountPaise,
    required this.paymentMode,
    this.addOns = const [],
    this.catalogPackage,
    this.repairJobId,
    this.billingChoice = 'SEPARATE',
    this.complimentaryReason = '',
  });

  final String shopId;
  final String registration;
  final String segment;
  final String packageName;
  final String assignedWasher;
  final int amountPaise;
  final String paymentMode;
  final List<Map<String, Object?>> addOns;
  final Map<String, Object?>? catalogPackage;
  final String? repairJobId;
  final String billingChoice;
  final String complimentaryReason;
}

class PartStockItem {
  const PartStockItem({
    required this.id,
    required this.shopId,
    required this.name,
    required this.sku,
    this.barcode = '',
    this.fitment = '',
    required this.brand,
    required this.category,
    required this.rack,
    required this.quantity,
    this.reserved = 0,
    required this.minimum,
    required this.unit,
    required this.sellingPricePaise,
    this.purchasePricePaise,
  });

  final String id;
  final String shopId;
  final String name;
  final String sku;
  final String barcode;
  final String fitment;
  final String brand;
  final String category;
  final String rack;
  final double quantity;
  final double reserved;
  double get available => quantity - reserved;
  final double minimum;
  final String unit;
  final int sellingPricePaise;
  final int? purchasePricePaise;

  factory PartStockItem.fromJson(Map<String, dynamic> json) => PartStockItem(
    id: json['id'] as String, shopId: json['shopId'] as String, name: json['name'] as String,
    sku: json['sku'] as String, barcode: json['barcode'] as String? ?? '', fitment: json['fitment'] as String? ?? '',
    brand: json['brand'] as String, category: json['category'] as String,
    rack: json['rack'] as String, quantity: (json['quantity'] as num).toDouble(),
    reserved: (json['reserved'] as num?)?.toDouble() ?? 0,
    minimum: (json['minimum'] as num).toDouble(), unit: json['unit'] as String,
    sellingPricePaise: (json['sellingPricePaise'] as num).toInt(),
    purchasePricePaise: (json['purchasePricePaise'] as num?)?.toInt(),
  );

  bool get isOut => quantity <= 0;
  bool get isLow => quantity > 0 && quantity < minimum;

  PartStockItem copyWith({double? quantity}) => PartStockItem(
        id: id,
        shopId: shopId,
        name: name,
        sku: sku,
        barcode: barcode,
        fitment: fitment,
        brand: brand,
        category: category,
        rack: rack,
        quantity: quantity ?? this.quantity,
        reserved: reserved,
        minimum: minimum,
        unit: unit,
        sellingPricePaise: sellingPricePaise,
        purchasePricePaise: purchasePricePaise,
      );
}

class ExternalPurchaseItem {
  const ExternalPurchaseItem({
    required this.id,
    required this.shopId,
    required this.jobPlate,
    required this.partName,
    required this.vendorName,
    required this.conditionTag,
    required this.buyerName,
    required this.billPricePaise,
    required this.paymentStatus,
    this.costPaise,
    this.warrantyNote,
    this.vendorDuePaise,
  });

  final String id;
  final String shopId;
  final String jobPlate;
  final String partName;
  final String vendorName;
  final String conditionTag; // GENUINE_OEM | OES_AFTERMARKET | USED_SECOND_HAND
  final String buyerName;
  final int billPricePaise;
  final String paymentStatus; // PAID_CASH | PAID_UPI | VENDOR_UDHAR
  final int? costPaise;
  final String? warrantyNote;
  final int? vendorDuePaise;

  factory ExternalPurchaseItem.fromJson(Map<String, dynamic> json) => ExternalPurchaseItem(
    id: json['id'] as String, shopId: json['shopId'] as String, jobPlate: json['jobPlate'] as String,
    partName: json['partName'] as String, vendorName: json['vendorName'] as String,
    conditionTag: json['conditionTag'] as String, buyerName: json['buyerName'] as String,
    billPricePaise: (json['billPricePaise'] as num).toInt(), paymentStatus: json['paymentStatus'] as String,
    costPaise: (json['costPaise'] as num?)?.toInt(), warrantyNote: json['warrantyNote'] as String?,
    vendorDuePaise: (json['vendorDuePaise'] as num?)?.toInt(),
  );
}

class CashRegisterSummary {
  bool get closed => countedClosingPaise != null || closedAt != null;

  const CashRegisterSummary({
    required this.shopId,
    required this.businessDate,
    required this.openingPaise,
    required this.cashCollectedPaise,
    required this.upiCollectedPaise,
    required this.cashExpensesPaise,
    required this.ownerPickupPaise,
    required this.pendingDuesPaise,
    this.countedClosingPaise,
    this.closingNote,
    this.closedAt,
    this.bankCollectedPaise = 0,
  });

  final String shopId;
  final String businessDate;
  final int openingPaise;
  final int cashCollectedPaise;
  final int upiCollectedPaise;
  final int cashExpensesPaise;
  final int ownerPickupPaise;
  final int pendingDuesPaise;
  final int? countedClosingPaise;
  final String? closingNote;
  final String? closedAt;
  final int bankCollectedPaise;

  factory CashRegisterSummary.fromJson(Map<String, dynamic> json) =>
      CashRegisterSummary(
        shopId: json['shopId'] as String,
        businessDate: json['businessDate'] as String,
        openingPaise: (json['openingPaise'] as num).toInt(),
        cashCollectedPaise: (json['cashCollectedPaise'] as num).toInt(),
        upiCollectedPaise: (json['upiCollectedPaise'] as num).toInt(),
        cashExpensesPaise: (json['cashExpensesPaise'] as num).toInt(),
        ownerPickupPaise: (json['ownerPickupPaise'] as num).toInt(),
        pendingDuesPaise: (json['pendingDuesPaise'] as num).toInt(),
        countedClosingPaise: (json['countedClosingPaise'] as num?)?.toInt(),
        closingNote: json['closingNote'] as String?,
        closedAt: json['closedAt'] as String?,
        bankCollectedPaise: (json['bankCollectedPaise'] as num?)?.toInt() ?? 0,
      );

  int get expectedDrawerPaise =>
      openingPaise + cashCollectedPaise - cashExpensesPaise - ownerPickupPaise;

  CashRegisterSummary copyWith({
    int? cashCollectedPaise,
    int? upiCollectedPaise,
    int? bankCollectedPaise,
    int? cashExpensesPaise,
    int? ownerPickupPaise,
    int? pendingDuesPaise,
    int? countedClosingPaise,
    String? closingNote,
    String? closedAt,
  }) =>
      CashRegisterSummary(
        shopId: shopId,
        businessDate: businessDate,
        openingPaise: openingPaise,
        cashCollectedPaise: cashCollectedPaise ?? this.cashCollectedPaise,
        upiCollectedPaise: upiCollectedPaise ?? this.upiCollectedPaise,
        cashExpensesPaise: cashExpensesPaise ?? this.cashExpensesPaise,
        ownerPickupPaise: ownerPickupPaise ?? this.ownerPickupPaise,
        pendingDuesPaise: pendingDuesPaise ?? this.pendingDuesPaise,
        countedClosingPaise: countedClosingPaise ?? this.countedClosingPaise,
        closingNote: closingNote ?? this.closingNote,
        closedAt: closedAt ?? this.closedAt,
        bankCollectedPaise: bankCollectedPaise ?? this.bankCollectedPaise,
      );
}

class UdharDueItem {
  const UdharDueItem({
    required this.id,
    required this.shopId,
    required this.jobNumber,
    required this.plate,
    required this.customerName,
    required this.totalPaise,
    required this.paidPaise,
    required this.daysOverdue,
    this.customerId,
    this.vehicleId,
    this.isOpening = false,
  });

  final String id;
  final String shopId;
  final int jobNumber;
  final String plate;
  final String customerName;
  final int totalPaise;
  final int paidPaise;
  final int daysOverdue;
  final String? customerId;
  final String? vehicleId;
  final bool isOpening;

  factory UdharDueItem.fromJson(Map<String, dynamic> json) => UdharDueItem(
        id: json['id'] as String,
        shopId: json['shopId'] as String,
        jobNumber: (json['jobNumber'] as num).toInt(),
        plate: json['plate'] as String,
        customerName: json['customerName'] as String,
        totalPaise: (json['totalPaise'] as num).toInt(),
        paidPaise: (json['paidPaise'] as num).toInt(),
        daysOverdue: (json['daysOverdue'] as num).toInt(),
        customerId: json['customerId'] as String?,
        vehicleId: json['vehicleId'] as String?,
        isOpening: json['isOpening'] == 1 || json['isOpening'] == true,
      );

  int get duePaise => (totalPaise - paidPaise).clamp(0, totalPaise);

  UdharDueItem copyWith({int? paidPaise}) => UdharDueItem(
        id: id,
        shopId: shopId,
        jobNumber: jobNumber,
        plate: plate,
        customerName: customerName,
        totalPaise: totalPaise,
        paidPaise: paidPaise ?? this.paidPaise,
        daysOverdue: daysOverdue,
        customerId: customerId,
        vehicleId: vehicleId,
        isOpening: isOpening,
      );
}
