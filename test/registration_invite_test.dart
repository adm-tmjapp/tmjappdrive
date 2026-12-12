import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/auth_api.dart';
import 'package:tmjappdrive/repository/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'consults the matching role and submits the trimmed invite only when present',
    () async {
      var reads = 0;
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          expect(request.url.path, '/api/v2/auth/registration/driver');
          reads++;
          return http.Response(
            reads == 1 ? '{"data":{"mode":"invite_only"}}' : 'not available',
            reads == 1 ? 200 : 503,
          );
        }
        expect(request.url.path, '/api/v2/auth/register');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['role'], 'driver');
        bodies.add(body);
        return http.Response(
          '{"success":false,"message":"Convite inválido"}',
          403,
          request: request,
        );
      });
      final auth = Authapi();
      auth.baseApi.client = client;
      expect(await auth.registrationMode(), 'invite_only');
      expect(await auth.registrationMode(), isNull);
      final repository = AuthRepository(auth: auth);
      for (final code in ['  ABCDEF123456ABCDEF123456 ', '']) {
        await expectLater(
          repository.signUp(
            '81981234567',
            '00000000000',
            'Conta',
            'Teste',
            'qa@example.invalid',
            'senha-ficticia',
            inviteCode: code,
          ),
          throwsA(
            predicate(
              (Object error) => error.toString().contains('Convite inválido'),
            ),
          ),
        );
      }
      expect(bodies.first['inviteCode'], 'ABCDEF123456ABCDEF123456');
      expect(bodies.last.containsKey('inviteCode'), isFalse);
    },
  );
}
