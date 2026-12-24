import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/config/app_config.dart';
import 'models.dart';

String newOperationKey() =>
    'app-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';

class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.requestId,
    this.isNetworkError = false,
  });

  final int statusCode;
  final String code;
  final String message;
  final String? requestId;
  final bool isNetworkError;

  bool get isUnsupported => statusCode == 501 || code == 'NOT_IMPLEMENTED';

  bool get isPermissionError =>
      statusCode == 401 || statusCode == 403 || code == 'BRANCH_FORBIDDEN';

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

abstract class ClassicApiClient {
  Future<Map<String, dynamic>> readStaff(String path, {Map<String, String>? query});
  Future<Map<String, dynamic>> writeStaff(String path, {required Map<String, Object?> body, required String idempotencyKey});
  Future<BootstrapPayload> fetchBootstrap();
  Future<OverviewPayload> fetchOverview({required String shopId});
  Future<List<JobItem>> searchJobs({required String shopId, String query = ''});
  Future<JobItem> createJob(CreateJobInput input, {required String idempotencyKey});
  Future<JobDetailPayload> fetchJobDetail(String jobId);
  Future<void> updateJobStage({
    required String jobId,
    required String stage,
    String? note,
    int? expectedRevision,
    required String idempotencyKey,
  });
  Future<void> saveWorkshopRecord({required String jobId, required String path, required Map<String, Object?> body, required String idempotencyKey});
  Future<List<Map<String, dynamic>>> fetchPricing(String segment);
  Future<void> createPrice({required Map<String, Object?> body, required String idempotencyKey});
  Future<void> changePrice({required String id, required Map<String, Object?> body, required String idempotencyKey});

  Future<JobInvoice> issueJobInvoice({
    required String jobId,
    required String description,
    required int totalPaise,
    required String idempotencyKey,
  });
  Future<void> recordSplitPayment({
    required String jobId,
    required List<PaymentTender> tenders,
    required String idempotencyKey,
  });
  Future<void> recordJobPayment({
    required String jobId,
    required String mode,
    required int amountPaise,
    required String reference,
    required String idempotencyKey,
  });
  Future<List<WashOrder>> fetchWashes({required String shopId});
  Future<List<WashOrder>> fetchWashHistory({required String shopId});
  Future<List<Map<String, dynamic>>> fetchWashPayments(String washId);
  Future<WashOrder> createWash(CreateWashInput input, {required String idempotencyKey});
  Future<WashOrder> advanceWashStage(String washId, {required int expectedStageIndex, required String idempotencyKey});
  Future<void> recordWashPayment({required String washId, required List<PaymentTender> tenders, required String idempotencyKey});
  Future<void> assignWasher({required String washId, required String assignedWasher, required String expectedWasher, required String idempotencyKey});
  Future<List<PartStockItem>> fetchStock({required String shopId});
  Future<List<ExternalPurchaseItem>> fetchExternalPurchases({required String shopId});
  Future<void> adjustStock({
    required String partId,
    required double delta,
    required String idempotencyKey,
  });
  Future<void> transferStock({
    required String sku,
    required String fromShopId,
    required String toShopId,
    required double quantity,
    required String idempotencyKey,
  });
  Future<CashRegisterSummary> fetchCashSummary({required String shopId});
  Future<void> logCashExpense({
    required String shopId,
    required int amountPaise,
    required String description,
    required bool isOwnerPickup,
    required String idempotencyKey,
  });
  Future<void> saveCashClosing({
    required String shopId,
    required String businessDate,
    required int countedPaise,
    String? note,
    required String idempotencyKey,
  });
  Future<List<UdharDueItem>> fetchUdharDues({required String shopId});
  Future<void> collectUdhar({
    required String dueId,
    required String mode,
    required int amountPaise,
    required String idempotencyKey,
  });
}

class HttpClassicApiClient implements ClassicApiClient {
  HttpClassicApiClient({
    required this.config,
    http.Client? httpClient,
    this.authTokenProvider,
  }) : _http = httpClient ?? http.Client();

  final AppConfig config;
  final http.Client _http;
  final Future<String?> Function()? authTokenProvider;

  void close() => _http.close();

  @override
  Future<Map<String, dynamic>> readStaff(String path, {Map<String, String>? query}) =>
      _billingRequest('/api/v1/$path', query: query);
  @override
  Future<Map<String, dynamic>> writeStaff(String path, {required Map<String, Object?> body, required String idempotencyKey}) =>
      _billingRequest('/api/v1/$path', body: body, key: idempotencyKey);

  @override
  Future<List<Map<String, dynamic>>> fetchPricing(String segment) async {
    final data = await _billingRequest('/api/v1/pricing', query: {'segment': segment});
    return (data['prices'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  @override
  Future<void> createPrice({required Map<String, Object?> body, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/pricing', body: body, key: idempotencyKey);
  }

  @override
  Future<void> changePrice({required String id, required Map<String, Object?> body, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/pricing/$id/change', body: body, key: idempotencyKey);
  }

  @override
  Future<void> saveWorkshopRecord({required String jobId, required String path, required Map<String, Object?> body, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/jobs/$jobId/$path', body: body, key: idempotencyKey);
  }

  Future<Map<String, String>> _headers({String? idempotencyKey}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (config.useDevAuth) {
      headers['x-dev-user-id'] = config.devUserId;
    } else if (authTokenProvider != null) {
      final token = await authTokenProvider!();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
      headers['Idempotency-Key'] = idempotencyKey;
    }
    return headers;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    if (!config.hasValidApiUrl) {
      throw ApiException(
        statusCode: 0,
        code: 'CONFIG_ERROR',
        message: config.requiresHttps
            ? 'Staging and production builds require an HTTPS API_BASE_URL.'
            : 'API_BASE_URL is not configured for this environment.',
      );
    }
    final base = Uri.parse(config.apiBaseUrl);
    return base.replace(
      path: '${base.path.replaceAll(RegExp(r'/$'), '')}$path',
      queryParameters: query,
    );
  }

  Future<Map<String, dynamic>> _decodeResponse(http.Response response) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ApiException(
        statusCode: response.statusCode >= 200 && response.statusCode < 300 ? 0 : response.statusCode, code: 'INVALID_RESPONSE',
        message: 'The server did not return a valid response.',
        requestId: response.headers['x-request-id'],
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw ApiException(
        statusCode: response.statusCode >= 200 && response.statusCode < 300 ? 0 : response.statusCode, code: 'INVALID_RESPONSE',
        message: 'The server did not return a valid response.',
        requestId: response.headers['x-request-id'],
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = decoded['data'];
      if (data is Map<String, dynamic>) return data;
      throw ApiException(statusCode: 0, code: 'INVALID_RESPONSE',
        message: 'The server returned an incomplete response. Retry the same request.',
        requestId: response.headers['x-request-id']);
    }
    final err = decoded['error'] is Map<String, dynamic> ? decoded['error'] as Map<String, dynamic> : null;
    throw ApiException(
      statusCode: response.statusCode,
      code: (err?['code'] as String?) ?? 'HTTP_${response.statusCode}',
      message: (err?['message'] as String?) ?? 'Request failed',
      requestId: err?['requestId'] as String? ?? response.headers['x-request-id'],
    );
  }

  Future<Map<String, dynamic>> _billingRequest(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? key,
    bool patch = false,
  }) async {
    try {
      final uri = _uri(path, query);
      final headers = await _headers(idempotencyKey: key);
      final response = await (body == null
              ? _http.get(uri, headers: headers)
              : patch ? _http.patch(uri, headers: headers, body: jsonEncode(body))
              : _http.post(uri, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 20));
      return await _decodeResponse(response);
    } on http.ClientException {
      throw const ApiException(statusCode: 0, code: 'OFFLINE', message: 'Unable to reach the server. Retry this request.', isNetworkError: true);
    } on TimeoutException {
      throw const ApiException(statusCode: 0, code: 'TIMEOUT', message: 'The server did not respond. Retry this request.', isNetworkError: true);
    }
  }

  @override
  Future<BootstrapPayload> fetchBootstrap() async =>
      BootstrapPayload.fromJson(await _billingRequest('/api/v1/bootstrap'));

  @override
  Future<OverviewPayload> fetchOverview({required String shopId}) async =>
      OverviewPayload.fromJson(await _billingRequest('/api/v1/overview', query: {'shop_id': shopId}));

  @override
  Future<List<JobItem>> searchJobs({required String shopId, String query = ''}) async {
    final jobs = <JobItem>[];
    while (true) {
      final data = await _billingRequest('/api/v1/jobs', query: {
        'shop_id': shopId,
        'offset': '${jobs.length}',
        if (query.trim().isNotEmpty) 'q': query.trim(),
      });
      final page = (data['jobs'] as List<dynamic>)
          .map((item) => JobItem.fromJson(item as Map<String, dynamic>)).toList();
      jobs.addAll(page);
      if (page.length < 100) return jobs;
    }
  }

  @override
  Future<JobItem> createJob(CreateJobInput input, {required String idempotencyKey}) async {
    final data = await _billingRequest('/api/v1/jobs', body: input.toJson(), key: idempotencyKey);
    return JobItem.fromJson(data['job'] as Map<String, dynamic>);
  }

  @override
  Future<JobDetailPayload> fetchJobDetail(String jobId) async =>
      JobDetailPayload.fromJson(await _billingRequest('/api/v1/jobs/$jobId'));

  @override
  Future<void> updateJobStage({required String jobId, required String stage, String? note,
      int? expectedRevision, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/jobs/$jobId/stage', patch: true, key: idempotencyKey, body: {
      'stage': stage,
      if (expectedRevision != null) 'expectedRevision': expectedRevision,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
  }

  @override
  Future<JobInvoice> issueJobInvoice({
    required String jobId, required String description, required int totalPaise,
    required String idempotencyKey,
  }) async {
    final data = await _billingRequest('/api/v1/jobs/$jobId/invoice',
        body: {'description': description, 'totalPaise': totalPaise}, key: idempotencyKey);
    return JobInvoice.fromJson(data['invoice'] as Map<String, dynamic>);
  }

  @override
  Future<void> recordSplitPayment({
    required String jobId, required List<PaymentTender> tenders, required String idempotencyKey,
  }) async {
    await _billingRequest('/api/v1/jobs/$jobId/payments',
        body: {'tenders': tenders.map((tender) => tender.toJson()).toList()}, key: idempotencyKey);
  }

  @override
  Future<void> recordJobPayment({
    required String jobId,
    required String mode,
    required int amountPaise,
    required String reference,
    required String idempotencyKey,
  }) => recordSplitPayment(jobId: jobId, idempotencyKey: idempotencyKey,
      tenders: [PaymentTender(mode: mode, amountPaise: amountPaise, reference: reference)]);

  @override
  Future<List<WashOrder>> fetchWashes({required String shopId}) async {
    final data = await _billingRequest('/api/v1/washes', query: {'shop_id': shopId});
    return (data['washes'] as List<dynamic>)
        .map((item) => WashOrder.fromJson(item as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<WashOrder>> fetchWashHistory({required String shopId}) async {
    final data = await _billingRequest('/api/v1/washes/history', query: {'shop_id': shopId});
    return (data['washes'] as List<dynamic>)
        .map((item) => WashOrder.fromJson(item as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchWashPayments(String washId) async {
    final data = await _billingRequest('/api/v1/washes/$washId/payments');
    return (data['payments'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  @override
  Future<WashOrder> createWash(CreateWashInput input, {required String idempotencyKey}) async {
    final data = await _billingRequest('/api/v1/washes', key: idempotencyKey, body: {
      'shopId': input.shopId, 'registration': input.registration, 'segment': input.segment,
      'packageName': input.packageName, 'assignedWasher': input.assignedWasher,
      'amountPaise': input.amountPaise, 'paymentMode': input.paymentMode, 'addOns': input.addOns,
      'billingChoice': input.billingChoice, 'complimentaryReason': input.complimentaryReason,
      if (input.catalogPackage != null) 'catalogPackage': input.catalogPackage,
      if (input.repairJobId != null) 'repairJobId': input.repairJobId,
    });
    return WashOrder.fromJson(data['wash'] as Map<String, dynamic>);
  }

  @override
  Future<WashOrder> advanceWashStage(String washId, {required int expectedStageIndex, required String idempotencyKey}) async {
    final data = await _billingRequest('/api/v1/washes/$washId/advance',
        key: idempotencyKey, body: {'expectedStageIndex': expectedStageIndex});
    return WashOrder.fromJson(data['wash'] as Map<String, dynamic>);
  }

  @override
  Future<void> recordWashPayment({required String washId, required List<PaymentTender> tenders, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/washes/$washId/payments',
        key: idempotencyKey, body: {'tenders': tenders.map((tender) => tender.toJson()).toList()});
  }

  @override
  Future<void> assignWasher({required String washId, required String assignedWasher, required String expectedWasher, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/washes/$washId/assignment',
        key: idempotencyKey, body: {'assignedWasher': assignedWasher, 'expectedWasher': expectedWasher});
  }

  @override
  Future<List<PartStockItem>> fetchStock({required String shopId}) async =>
      ((await _billingRequest('/api/v1/inventory', query: {'shop_id': shopId}))['items'] as List<dynamic>)
          .map((item) => PartStockItem.fromJson(item as Map<String, dynamic>)).toList();

  @override
  Future<List<ExternalPurchaseItem>> fetchExternalPurchases({
    required String shopId,
  }) async => ((await _billingRequest('/api/v1/external-purchases', query: {'shop_id': shopId}))['purchases'] as List<dynamic>)
      .map((item) => ExternalPurchaseItem.fromJson(item as Map<String, dynamic>)).toList();

  @override
  Future<void> adjustStock({required String partId, required double delta, required String idempotencyKey}) async {
    await _billingRequest('/api/v1/inventory/$partId/adjust', key: idempotencyKey,
      body: {'deltaMilli': (delta * 1000).round(), 'reason': 'Stock received'});
  }

  @override
  Future<void> transferStock({
    required String sku,
    required String fromShopId,
    required String toShopId,
    required double quantity,
    required String idempotencyKey,
  }) async {
    await _billingRequest('/api/v1/inventory/transfer', key: idempotencyKey,
      body: {'sku': sku, 'fromShopId': fromShopId, 'toShopId': toShopId, 'quantityMilli': (quantity * 1000).round()});
  }

  @override
  Future<CashRegisterSummary> fetchCashSummary({required String shopId}) async =>
      CashRegisterSummary.fromJson(await _billingRequest('/api/v1/cash', query: {'shop_id': shopId}));

  @override
  Future<void> logCashExpense({
    required String shopId,
    required int amountPaise,
    required String description,
    required bool isOwnerPickup,
    required String idempotencyKey,
  }) async {
    await _billingRequest('/api/v1/shops/$shopId/cash/expenses',
        body: {'amountPaise': amountPaise, 'description': description, 'isOwnerPickup': isOwnerPickup}, key: idempotencyKey);
  }

  @override
  Future<void> saveCashClosing({
    required String shopId,
    required String businessDate,
    required int countedPaise,
    String? note,
    required String idempotencyKey,
  }) async {
    await _billingRequest('/api/v1/shops/$shopId/cash/close',
        body: {'businessDate': businessDate, 'countedPaise': countedPaise, 'note': note ?? ''}, key: idempotencyKey);
  }

  @override
  Future<List<UdharDueItem>> fetchUdharDues({required String shopId}) async {
    final data = await _billingRequest('/api/v1/dues', query: {'shop_id': shopId});
    return (data['dues'] as List<dynamic>).cast<Map<String, dynamic>>().map(UdharDueItem.fromJson).toList();
  }

  @override
  Future<void> collectUdhar({
    required String dueId,
    required String mode,
    required int amountPaise,
    required String idempotencyKey,
  }) => recordJobPayment(jobId: dueId, mode: mode, amountPaise: amountPaise, reference: '', idempotencyKey: idempotencyKey);
}
