import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/services/driver_foreground_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('não repete start em paralelo e respeita transições reais', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel(
      'br.com.tmjapp.tmjapp.drive/driver_foreground_service',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final release = Completer<void>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (calls.length == 1) await release.future;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final futures = [
      DriverForegroundService.setActive(true),
      DriverForegroundService.setActive(true),
      DriverForegroundService.setActive(false),
      DriverForegroundService.setActive(true),
      DriverForegroundService.setActive(true),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['start']);
    release.complete();
    await Future.wait(futures);
    expect(calls, ['start', 'stop', 'start']);
  });
}
