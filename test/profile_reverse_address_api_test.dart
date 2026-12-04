import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:tmjappdrive/features/profile/data/profile_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test(
    'busca passa endereço com acento no parâmetro q, nunca no caminho',
    () async {
      final baseApi = BaseApi();
      baseApi.client = MockClient((r) async {
        expect(r.url.path, '/api/v2/locations/search');
        expect(r.url.queryParameters['q'], 'Praça do Derby, Recife');
        return http.Response('{"data":[]}', 200);
      });
      await ProfileApi(
        baseApi: baseApi,
      ).searchAddresses(' Praça do Derby, Recife ');
    },
  );

  test('reverte coordenadas em endereço completo antes de salvar', () async {
    late http.Request request;
    final baseApi = BaseApi();
    baseApi.client = MockClient((value) async {
      request = value;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'data': <String, dynamic>{
            'formattedAddress': 'Rua do Sol, 123 - Recife, PE',
            'street': 'Rua do Sol',
            'number': '123',
            'city': 'Recife',
            'state': 'PE',
            'zipCode': '50000-000',
            'latitude': -8.0476,
            'longitude': -34.8770,
          },
        }),
        200,
      );
    });

    final address = await ProfileApi(
      baseApi: baseApi,
    ).reverseAddress(latitude: -8.0476, longitude: -34.8770);

    expect(request.url.path, '/api/v2/locations/reverse');
    expect(request.url.queryParameters['lat'], '-8.0476');
    expect(request.url.queryParameters['lng'], '-34.877');
    expect(address.formattedAddress, 'Rua do Sol, 123 - Recife, PE');
    expect(address.city, 'Recife');
  });
}
