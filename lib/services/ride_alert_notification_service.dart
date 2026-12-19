import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../features/dashboard/domain/dashboard_models.dart';

class RideAlertNotificationService {
  RideAlertNotificationService._();

  static const String channelId = 'tmj_new_rides';
  static const String channelName = 'Novas corridas';
  static const String documentChannelId = 'tmj_documents';

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static bool _handledInitialTap = false;
  static const _documentPrefix = 'tmj-document:';
  static final _documentTaps = StreamController<String>.broadcast();

  static Stream<String> get documentTaps => _documentTaps.stream;

  static String? documentTapId(String? payload) {
    if (payload == null || !payload.startsWith(_documentPrefix)) return null;
    final id = payload.substring(_documentPrefix.length);
    return id.isEmpty ? null : id;
  }

  static Future<String?> initialDocumentTap() async {
    if (_handledInitialTap) return null;
    _handledInitialTap = true;
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true
        ? documentTapId(details?.notificationResponse?.payload)
        : null;
  }

  static Future<void> initialize() async {
    if (_initialized) return;

    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await _plugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (response) {
        final id = documentTapId(response.payload);
        if (id != null) _documentTaps.add(id);
      },
    );

    final android =
        _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        channelName,
        description: 'Alertas sonoros para novas corridas disponíveis.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(documentChannelId, 'Documentos', importance: Importance.high, playSound: true),
    );

    _initialized = true;
  }

  static Future<void> showDocumentStatus({required String title, required String body, required String id}) async {
    await initialize();
    await _plugin.show(
      id: _notificationId(id),
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(documentChannelId, 'Documentos', importance: Importance.high, priority: Priority.high, playSound: true),
        iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
      ),
      payload: _documentPrefix + id,
    );
  }

  static Future<void> showNewRide(RideCardItem ride) async {
    await initialize();

    final id = _notificationId(ride.id);
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'Alertas sonoros para novas corridas disponíveis.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    await _plugin.show(
      id: id,
      title: 'Nova corrida disponível',
      body:
          ride.pickupAddress.trim().isEmpty
              ? 'Você tem uma nova corrida próxima.'
              : ride.pickupAddress,
      notificationDetails: details,
      payload: ride.id,
    );
  }

  /// Usado pelo isolate de FCM quando o processo principal está em segundo
  /// plano. O Android pode encerrar a Activity; a notificação mantém a
  /// corrida acessível sem depender de um widget ou de uma rota viva.
  static Future<void> showBackgroundNewRide({
    required String rideId,
    required String pickupAddress,
  }) async {
    await initialize();
    final address = pickupAddress.trim();
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'Alertas sonoros para novas corridas disponíveis.',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        category: AndroidNotificationCategory.call,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    await _plugin.show(
      id: _notificationId(rideId),
      title: 'Nova corrida disponível',
      body: address.isEmpty ? 'Você tem uma nova corrida próxima.' : address,
      notificationDetails: details,
      payload: rideId,
    );
  }

  static int _notificationId(String rideId) {
    final hash = rideId.hashCode & 0x7fffffff;
    return hash == 0 ? 1 : hash;
  }
}
