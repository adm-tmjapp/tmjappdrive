import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:tmjappdrive/features/ride_history/data/ride_history_api.dart';
import 'package:tmjappdrive/features/ride_history/domain/ride_history_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('lê dinheiro e horários UTC retornados pela API de histórico', () async {
    late http.Request request;
    final baseApi = BaseApi();
    baseApi.client = MockClient((value) async {
      request = value;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'data': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'ride-123',
              'started_at': '2026-11-23T22:00:00.000Z',
              'completed_at': '2026-11-23T22:18:00.000Z',
              'distanceKm': 6.2,
              'originAddress': 'Origem',
              'destinationAddress': 'Destino',
              'netAmount': 18.31,
              'grossAmount': 20,
              'appFee': 1.69,
              'paymentMethod': 'CASH',
            },
          ],
        }),
        200,
      );
    });

    final rides = await RideHistoryApi(
      baseApi: baseApi,
    ).fetchHistory(range: RideHistoryRange.week);

    expect(request.url.path, '/api/v2/driver/rides/history');
    expect(rides.single.paymentMethod, 'Dinheiro');
    expect(rides.single.startedAt.isUtc, isFalse);
    expect(rides.single.startedAt.toUtc(), DateTime.utc(2026, 11, 23, 22));
    expect(rides.single.endedAt.toUtc(), DateTime.utc(2026, 11, 23, 22, 18));
  });

  test('lê o pagamento no detalhe quando a listagem não o informa', () async {
    late http.Request request;
    final baseApi = BaseApi();
    baseApi.client = MockClient((value) async {
      request = value;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'data': <String, dynamic>{
            'ride': <String, dynamic>{
              'id': 'ride-123',
              'started_at': '2026-11-23T22:00:00.000Z',
              'completed_at': '2026-11-23T22:18:00.000Z',
              'payment_method': 'CASH',
            },
          },
        }),
        200,
      );
    });

    final detail = await RideHistoryApi(
      baseApi: baseApi,
    ).getHistoryDetail('ride-123');

    expect(request.url.path, '/api/v2/driver/rides/ride-123');
    expect(detail.paymentMethodLabel, 'Dinheiro');
    expect(detail.startedAt?.toUtc(), DateTime.utc(2026, 11, 23, 22));
  });

  test(
    'mantém compatibilidade com history-detail em ambiente legado',
    () async {
      final paths = <String>[];
      final baseApi = BaseApi();
      baseApi.client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/history-detail')) {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'data': <String, dynamic>{
                'payment': <String, dynamic>{'method': 'PIX'},
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final detail = await RideHistoryApi(
        baseApi: baseApi,
      ).getHistoryDetail('ride-legacy');

      expect(paths, <String>[
        '/api/v2/driver/rides/ride-legacy',
        '/api/v2/driver/rides/ride-legacy/history-detail',
      ]);
      expect(detail.paymentMethodLabel, 'Pix');
    },
  );
}
