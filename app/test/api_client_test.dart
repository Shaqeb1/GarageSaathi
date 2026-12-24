import 'package:classic_automotive/core/config/app_config.dart';
import 'package:classic_automotive/data/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _config = AppConfig(
  environment: AppEnvironment.local,
  apiBaseUrl: 'http://localhost:8787',
  useDevAuth: true,
  devUserId: 'owner',
);

void main() {
  test('a malformed successful write response remains an uncertain result', () async {
    final client = HttpClassicApiClient(
      config: _config,
      httpClient: MockClient((request) async {
        expect(request.headers['Idempotency-Key'], 'receipt-key');
        return http.Response('invalid response', 201);
      }),
    );
    addTearDown(client.close);
    await expectLater(
      client.recordJobPayment(jobId: 'job-1', mode: 'CASH', amountPaise: 100,
        reference: '', idempotencyKey: 'receipt-key'),
      throwsA(isA<ApiException>().having((error) => error.statusCode, 'status', 0)
        .having((error) => error.code, 'code', 'INVALID_RESPONSE')),
    );
  });

  test('server errors preserve the request identifier and friendly message', () async {
    final client = HttpClassicApiClient(
      config: _config,
      httpClient: MockClient((_) async => http.Response(
        '{"error":{"code":"BRANCH_FORBIDDEN","message":"Access denied"}}',
        403, headers: {'x-request-id': 'request-123'},
      )),
    );
    addTearDown(client.close);
    await expectLater(
      client.fetchOverview(shopId: 'shop-2'),
      throwsA(isA<ApiException>().having((error) => error.statusCode, 'status', 403)
        .having((error) => error.requestId, 'request ID', 'request-123')
        .having((error) => error.message, 'message', 'Access denied')),
    );
  });
}
