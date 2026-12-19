import 'dart:async';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:tmjappdrive/screens/splash_screen.dart';
import 'package:tmjappdrive/screens/auth/services/driver_biometric_credentials.dart';
import 'package:tmjappdrive/services/ride_alert_notification_service.dart';
import 'package:tmjappdrive/services/document_decision_navigation.dart';
import 'package:tmjappdrive/utils/colors.dart';
import 'package:tmjappdrive/observability/app_observability.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
    // Mensagens com o bloco `notification` já são exibidas pelo Android em
    // segundo plano. Para data-only, criamos o alerta local explicitamente.
    if (message.notification == null &&
        message.data['type'] == 'NEW_RIDE_REQUEST') {
      await RideAlertNotificationService.showBackgroundNewRide(
        rideId: message.data['rideId']?.toString() ?? '',
        pickupAddress: message.data['pickupAddress']?.toString() ?? '',
      );
    } else if (message.notification == null &&
        message.data['type'] == 'DRIVER_DOCUMENT_STATUS' &&
        message.data['id'] is String) {
      await RideAlertNotificationService.showDocumentStatus(
        title: 'Atualização no TMJ Motorista',
        body: 'Abra o app para conferir uma atualização.',
        id: message.data['id'] as String,
      );
    }
  } catch (error, stackTrace) {
    await AppObservability.recordError(
      error,
      stackTrace,
      reason: 'background_push_handler_failed',
    );
  }
}

Future<void> main() async {
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      try {
        await DriverBiometricCredentials().removeLegacyPassword();
      } catch (_) {
        // Retry when loading login preferences; storage errors must not
        // prevent startup or manual sign-in.
      }
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
      var firebaseReady = false;
      try {
        await Firebase.initializeApp();
        firebaseReady = true;
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      } catch (_) {}

      await AppObservability.initialize(firebaseReady: firebaseReady);
      FlutterError.onError = (details) {
        unawaited(
          AppObservability.recordError(
            details.exception,
            details.stack ?? StackTrace.current,
            fatal: true,
            reason: 'flutter_framework_error',
          ),
        );
      };
      ui.PlatformDispatcher.instance.onError = (error, stack) {
        unawaited(AppObservability.recordError(error, stack, fatal: true));
        return true;
      };
      await RideAlertNotificationService.initialize();
      runApp(const ProviderScope(child: MyApp()));
    },
    (error, stack) {
      unawaited(AppObservability.recordError(error, stack, fatal: true));
    },
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Motorista',
      navigatorKey: documentDecisionNavigation.navigatorKey,
      debugShowCheckedModeBanner: false,
      navigatorObservers: <NavigatorObserver>[
        AppObservability.navigatorObserver,
      ],
      theme: ThemeData(
        // This is the theme of your application.
        //
        // Try running your application with "flutter run". You'll see the
        // application has a blue toolbar. Then, without quitting the app, try
        // changing the primarySwatch below to Colors.green and then invoke
        // "hot reload" (press "r" in the console where you ran "flutter run",
        // or simply save your changes to "hot reload" in a Flutter IDE).
        // Notice that the counter didn't reset back to zero; the application
        // is not restarted.
        primaryColor: CustomColor.primaryColor,
        // This makes the visual density adapt to the platform that you run
        // the app on. For desktop platforms, the controls will be smaller and
        // closer together (more dense) than on mobile platforms.
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: SplashScreen(),
    );
  }
}
