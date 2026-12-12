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

  Response _response() => Response(jsonEncode({'enabled': enabled}), 200);

  @override
  Future<Response> get(Uri url, {Map<String, String>? headers}) async {
    expect(url.path, 'v2/driver/friend-ride/preference');
    return _response();
  }

  @override
  Future<Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) async {
    writes++;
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
}
