import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/auth_api.dart';
import 'package:tmjappdrive/repository/auth_repository.dart';
import 'package:tmjappdrive/utils/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'aplica Retry-After sem limpar a sessão ou revelar a resposta de 429',
    () async {
      final api = Authapi();
      api.baseApi.client = MockClient((request) async {
        expect(request.url.path, '/api/v2/auth/login');
        return http.Response(
          'ignored body',
          429,
          headers: {'retry-after': '61'},
          request: request,
        );
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(Strings.prefToken, 'sessão-fictícia');
      await expectLater(
        AuthRepository(auth: api).login('qa@example.test', 'synthetic'),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'mensagem',
            contains('Aguarde 2 minutos'),
          ),
        ),
      );
      expect(prefs.getString(Strings.prefToken), 'sessão-fictícia');
    },
  );

  test(
    '429 sem cabeçalho válido oferece espera genérica, 401 não vira limitação',
    () {
      expect(AuthRepository.rateLimitMessage(http.Response('', 401)), isNull);
      expect(
        AuthRepository.rateLimitMessage(http.Response('', 429)),
        contains('Aguarde um momento'),
      );
      expect(
        AuthRepository.rateLimitMessage(
          http.Response('', 429, headers: {'retry-after': '-1'}),
        ),
        contains('Aguarde um momento'),
      );
    },
  );
}
