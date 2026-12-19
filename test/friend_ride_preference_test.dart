import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:tmjappdrive/features/profile/presentation/screens/friend_ride_preference.dart';

class _PreferenceApi extends BaseApi {
  bool enabled = false;
  int writes = 0;
  Response? readError;
  Response? writeError;

  Response _response() => Response(jsonEncode({'enabled': enabled}), 200);

  @override
  Future<Response> get(Uri url, {Map<String, String>? headers}) async {
    expect(url.path, 'v2/driver/friend-ride/preference');
    return readError ?? _response();
  }

  @override
  Future<Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) async {
    writes++;
    if (writeError != null) return writeError!;
    enabled = (body as Map)['enabled'] as bool;
    return _response();
  }
}

void main() {
  testWidgets(
    'loads off by default and saves explicit authorization and revocation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final api = _PreferenceApi();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: FriendRidePreference(api: api))),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      expect(api.writes, 0);

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        true,
      );

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      expect(api.writes, 2);
    },
  );

  testWidgets(
    'GET distinguishes explicit unverified email; retry reads real state without PUT',
    (tester) async {
      final api =
          _PreferenceApi()
            ..readError = Response('{"code":"EMAIL_NOT_VERIFIED"}', 403);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: FriendRidePreference(api: api))),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Confirme o e-mail'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      api.readError = Response('{"code":"OTHER"}', 403);
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.text('Preferência indisponível'), findsOneWidget);
      expect(find.textContaining('Confirme o e-mail'), findsNothing);
      api.readError = null;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      expect(api.writes, 0);
    },
  );

  testWidgets('403 no PUT não confirma nem reenvia autorização', (
    tester,
  ) async {
    final api =
        _PreferenceApi()
          ..writeError = Response('{"code":"EMAIL_NOT_VERIFIED"}', 403);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: FriendRidePreference(api: api))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.textContaining('Confirme o e-mail'), findsOneWidget);
    expect(api.enabled, false);
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      false,
    );
    expect(api.writes, 1);
  });
}
