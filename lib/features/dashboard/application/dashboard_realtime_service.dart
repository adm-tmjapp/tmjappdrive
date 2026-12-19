import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../utils/strings.dart';
import '../domain/document_decision.dart';

import '../data/dashboard_realtime_api.dart';
import '../data/passenger_photo_url.dart';
import '../domain/dashboard_models.dart';
import '../../../services/ride_alert_notification_service.dart';
import '../../../services/document_decision_navigation.dart';
import '../../../services/driver_foreground_service.dart';
import '../../../observability/app_observability.dart';
import '../presentation/widgets/notification_widgets.dart';

typedef NewRideRequestCallback = void Function(RideCardItem ride);

class DashboardRealtimeService with WidgetsBindingObserver {
  DashboardRealtimeService({
    required DashboardRealtimeApi api,
    FirebaseMessaging? messaging,
  }) : _api = api,
       _messaging = messaging ?? FirebaseMessaging.instance;

  final DashboardRealtimeApi _api;
  final FirebaseMessaging _messaging;

  Timer? _locationTimer;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _messageOpenedSubscription;
  StreamSubscription<String>? _localDocumentTapSubscription;

  bool _initialized = false;
  bool _isOnline = false;
  int _operationalRevision = 0;
  bool _isAppInForeground = true;
  bool _isForegroundLocationServiceActive = false;
  bool _isSendingLocation = false;
  DateTime? _lastRideAlertAt;
  final Set<String> _alertedRideIds = <String>{};
  NewRideRequestCallback? _onNewRideRequest;
  Future<List<DocumentDecision>>? _decisionsInFlight;
  String? _notificationsUser;
  final Set<String> _shownDocumentAlerts = <String>{};

  Future<void> openDocumentDecision(String id) async {
    final opened = await documentDecisionNavigation.open(
      id,
      _loadDocumentDecisions,
    );
    if (opened) NotificationCenter.instance.markAsRead(id);
  }

  void _handleOpenedMessage(RemoteMessage message) {
    if (message.data['type'] == 'DRIVER_DOCUMENT_STATUS') {
      final id = DocumentDecisionNavigation.remoteDocumentId(message.data);
      if (id != null) unawaited(openDocumentDecision(id));
      return;
    }
    _handleRemoteMessage(message);
  }

  Future<void> _openInitialDocumentTap() async {
    try {
      final id = await RideAlertNotificationService.initialDocumentTap();
      if (id != null && _initialized) await openDocumentDecision(id);
    } catch (_) {
      // A notificação não impede o Dashboard de abrir.
    }
  }

  Future<void> refreshDocumentDecisions() async {
    await _loadDocumentDecisions();
  }

  void _refreshDocumentDecisionsSilently() {
    unawaited(refreshDocumentDecisions().catchError((Object _) {}));
  }

  Future<List<DocumentDecision>> _loadDocumentDecisions() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString(Strings.prefDriverId);
    final token = prefs.getString(Strings.prefToken);
    if (userId == null || token == null) return const [];
    if (_notificationsUser != userId) {
      _notificationsUser = userId;
      _shownDocumentAlerts.clear();
      _decisionsInFlight = null;
      NotificationCenter.instance.clear();
    }
    final existing = _decisionsInFlight;
    if (existing != null) return existing;
    final request = _api.getDocumentDecisions().then((decisions) {
      if (prefs.getString(Strings.prefToken) != token ||
          prefs.getString(Strings.prefDriverId) != userId) {
        return const <DocumentDecision>[];
      }
      NotificationCenter.instance.replaceDocumentDecisions(decisions);
      return decisions;
    });
    _decisionsInFlight = request;
    try {
      return await request;
    } finally {
      if (identical(_decisionsInFlight, request)) _decisionsInFlight = null;
    }
  }

  Future<void> _refreshFromDocumentPush(
    Map<String, dynamic> data, {
    required bool foreground,
  }) async {
    try {
      final decisions = await _loadDocumentDecisions();
      if (!foreground || !_isAppInForeground) return;
      for (final decision in decisions) {
        final same =
            data['id'] == decision.id ||
            (data['id'] == null &&
                data['documentId'] == decision.documentId &&
                data['status'] == decision.status &&
                DateTime.now().difference(decision.reviewedAt).abs() <
                    const Duration(minutes: 10));
        if (!same) continue;
        if (!_shownDocumentAlerts.add(decision.id)) return;
        // Generic lock-screen copy never includes a document or rejection reason.
        await RideAlertNotificationService.showDocumentStatus(
          title: 'Atualização no TMJ Motorista',
          body: 'Consulte a análise do seu documento no app.',
          id: decision.id,
        );
        return;
      }
    } catch (_) {
      // The inbox can be retried even when the provider/network is unavailable.
    }
  }

  Future<void> initialize({
    required NewRideRequestCallback onNewRideRequest,
  }) async {
    _onNewRideRequest = onNewRideRequest;
    _refreshDocumentDecisionsSilently();
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _localDocumentTapSubscription = RideAlertNotificationService.documentTaps
        .listen((id) => unawaited(openDocumentDecision(id)));
    unawaited(_openInitialDocumentTap());

    try {
      _messageOpenedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleOpenedMessage,
      );
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null && _initialized) {
        _handleOpenedMessage(initialMessage);
      }
      final permission = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint(
        '[DashboardRealtimeService] notification permission=${permission.authorizationStatus}',
      );
      await _registerCurrentToken();
      _tokenRefreshSubscription = _messaging.onTokenRefresh.listen(
        _registerRefreshedToken,
      );
      _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen(
        (message) => _handleRemoteMessage(message, foreground: true),
      );
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'push_initialization_failed',
      );
      debugPrint(
        '[DashboardRealtimeService] initialization failed: $error\n$stackTrace',
      );
    }
  }

  /// Interrompe novas capturas enquanto a disponibilidade não está confirmada.
  /// O chamador deve resolver a tentativa em uma janela curta: o serviço
  /// foreground já iniciado e seu aviso não são recriados durante a leitura.
  Future<void> pauseLocationForAvailabilityRefresh() async {
    ++_operationalRevision;
    _isOnline = false;
    await _stopLocationTracking();
  }

  Future<void> updateOperationalState({required bool isOnline}) async {
    final revision = ++_operationalRevision;
    bool stale() => _operationalRevision != revision;
    _isOnline = isOnline;

    // O dashboard pode restaurar o status ONLINE logo após o login. Nesse
    // momento a permissão de localização pode ter sido revogada ou ainda não
    // concedida. Não tente iniciar um foreground service de localização sem
    // essa permissão: no Android 14+ isso pode encerrar o processo com uma
    // SecurityException.
    try {
      final hasPermission = !isOnline || await _hasLocationPermission();
      if (stale()) return;
      if (!hasPermission) {
        _isOnline = false;
        _isForegroundLocationServiceActive = false;
        await _stopLocationTracking();
        if (!stale()) await DriverForegroundService.setActive(false);
        return;
      }
      await DriverForegroundService.setActive(isOnline);
      if (stale()) return;
      _isForegroundLocationServiceActive = isOnline;
    } catch (error, stackTrace) {
      if (stale()) return;
      _isForegroundLocationServiceActive = false;
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'driver_foreground_service_update_failed',
        context: <String, Object?>{'is_online': isOnline},
      );
    }
    if (stale()) return;
    if (!isOnline || !_canTrackLocation) {
      await _stopLocationTracking();
      return;
    }

    await _startLocationTracking();
  }

  Future<bool> _hasLocationPermission() async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return true;
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'location_permission_check_failed',
      );
      return false;
    }
  }

  /// Valida os pré-requisitos antes de confirmar que o motorista ficará online.
  /// Assim o app não mostra ONLINE quando não conseguirá enviar localização.
  Future<String?> checkOnlineRequirements() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'Ative o serviço de localização para ficar online.';
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return 'Permita o acesso à localização nos Ajustes para ficar online.';
      }
      if (permission == LocationPermission.denied) {
        return 'Permita o acesso à localização para ficar online.';
      }
      return null;
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'online_requirements_check_failed',
      );
      return 'Não foi possível validar as permissões de localização.';
    }
  }

  Future<void> dispose() async {
    ++_operationalRevision;
    _isOnline = false;
    WidgetsBinding.instance.removeObserver(this);
    await DriverForegroundService.setActive(false);
    await _stopLocationTracking();
    await _tokenRefreshSubscription?.cancel();
    await _foregroundMessageSubscription?.cancel();
    _initialized = false;
    await _messageOpenedSubscription?.cancel();
    await _localDocumentTapSubscription?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _isAppInForeground = true;
        _refreshDocumentDecisionsSilently();
        if (_isOnline) unawaited(_startLocationTracking());
        return;
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _isAppInForeground = false;
        // Com o serviço foreground de localização ativo, a operação continua
        // durante navegação externa (Maps/YouTube) sem deixar o processo
        // sujeito ao low-memory killer. Sem o serviço, interrompe com segurança.
        if (!_isForegroundLocationServiceActive) {
          unawaited(_stopLocationTracking());
        }
        return;
    }
  }

  Future<void> _registerCurrentToken() async {
    final token = await _messaging.getToken();
    debugPrint(
      '[DashboardRealtimeService] current FCM token length=${token?.length ?? 0}',
    );
    if (token == null || token.trim().isEmpty) {
      debugPrint('[DashboardRealtimeService] current FCM token is empty');
      return;
    }
    await _registerRefreshedToken(token);
  }

  Future<void> _registerRefreshedToken(String token) async {
    try {
      debugPrint(
        '[DashboardRealtimeService] registering FCM token platform=$_platformLabel length=${token.length}',
      );
      await _api.registerDeviceToken(
        provider: 'fcm',
        token: token,
        platform: _platformLabel,
      );
      debugPrint('[DashboardRealtimeService] FCM token registered');
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'push_token_registration_failed',
        context: <String, Object?>{'platform': _platformLabel},
      );
      debugPrint(
        '[DashboardRealtimeService] register token failed: $error\n$stackTrace',
      );
    }
  }

  Future<void> _startLocationTracking() async {
    final revision = _operationalRevision;
    if (!_canUseLocation(revision) || _locationTimer != null) return;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled || !_canUseLocation(revision)) return;

      var permission = await Geolocator.checkPermission();
      if (!_canUseLocation(revision)) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (!_canUseLocation(revision) ||
          (permission != LocationPermission.always &&
              permission != LocationPermission.whileInUse)) {
        return;
      }

      await _captureAndSendCurrentPosition();
      if (!_canUseLocation(revision) || _locationTimer != null) return;
      _locationTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(_captureAndSendCurrentPosition()),
      );
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'location_tracking_start_failed',
      );
      debugPrint(
        '[DashboardRealtimeService] start tracking failed: $error\n$stackTrace',
      );
    }
  }

  Future<void> _stopLocationTracking() async {
    _locationTimer?.cancel();
    _locationTimer = null;
  }

  bool _canUseLocation(int revision) =>
      revision == _operationalRevision && _canTrackLocation;

  Future<void> _captureAndSendCurrentPosition() async {
    final revision = _operationalRevision;
    if (!_canUseLocation(revision)) return;
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.bestForNavigation,
      );
      if (!_canUseLocation(revision)) return;
      await _sendLocation(position, revision);
    } catch (error, stackTrace) {
      // Um callback de timer não pode deixar uma exceção de plataforma sem
      // tratamento quando o Android estiver alternando a Activity.
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'location_capture_failed',
      );
      debugPrint(
        '[DashboardRealtimeService] capture location failed: $error\n$stackTrace',
      );
    }
  }

  Future<void> _sendLocation(Position position, int revision) async {
    if (!_canUseLocation(revision) || _isSendingLocation) return;
    final lat = _finiteValue(position.latitude);
    final lng = _finiteValue(position.longitude);
    if (lat == null || lng == null) return;

    _isSendingLocation = true;
    try {
      await _api.updateDriverLocation(
        canDispatch: () => _canUseLocation(revision),
        lat: lat,
        lng: lng,
        heading: _nonNegativeFiniteValue(position.heading),
        speed: _nonNegativeFiniteValue(position.speed),
        accuracy: _positiveFiniteValue(position.accuracy),
      );
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'location_update_failed',
      );
      debugPrint(
        '[DashboardRealtimeService] send location failed: $error\n$stackTrace',
      );
    } finally {
      _isSendingLocation = false;
    }
  }

  void _handleRemoteMessage(RemoteMessage message, {bool foreground = false}) {
    final data = message.data;
    if (data['type'] == 'DRIVER_DOCUMENT_STATUS') {
      unawaited(_refreshFromDocumentPush(data, foreground: foreground));
      return;
    }
    if (data['type'] != 'NEW_RIDE_REQUEST') return;
    debugPrint('[DashboardRealtimeService] NEW_RIDE_REQUEST data=$data');
    final pickup = _mapValue(data['pickup']);
    final dropoff = _mapValue(data['dropoff']);
    final passenger =
        data['passenger'] ??
        data['rider'] ??
        data['passengerProfile'] ??
        data['passengerUser'] ??
        data['customer'];

    final ride = RideCardItem(
      id: _stringValue(data['rideId']),
      status: 'pending',
      type: 'Corrida próxima',
      route: '${_stringValue(data['pickupAddress'])} -> Aguardando destino',
      details:
          '${_distanceValue(data['distanceKm'])} km • ${_intValue(data['etaMin'])} min • Pagamento via app',
      price: _currencyValue(data['price']),
      netPrice:
          data['netAmount'] == null ? null : _currencyValue(data['netAmount']),
      serviceFee:
          data['serviceFee'] == null
              ? null
              : _currencyValue(data['serviceFee']),
      isHighPriority: false,
      isPassenger: true,
      pickupAddress: _stringValue(data['pickupAddress']),
      pickupLat: _nullableDoubleValue(data['pickupLat'] ?? pickup['lat']),
      pickupLng: _nullableDoubleValue(data['pickupLng'] ?? pickup['lng']),
      dropoffAddress: 'Aguardando destino',
      dropoffLat: _nullableDoubleValue(data['dropoffLat'] ?? dropoff['lat']),
      dropoffLng: _nullableDoubleValue(data['dropoffLng'] ?? dropoff['lng']),
      distanceKm: _doubleValue(data['distanceKm']),
      etaMin: _intValue(data['etaMin']),
      paymentMethodLabel: 'Pagamento via app',
      passengerName:
          resolvePassengerName(passenger, ride: data).isNotEmpty
              ? resolvePassengerName(passenger, ride: data)
              : 'Passageiro',
      passengerPhotoUrl: resolvePassengerPhotoUrl(passenger, ride: data),
      passengerPhone: resolvePassengerPhone(passenger, ride: data),
      passengerRating: _nullableDoubleValue(data['passengerRating']),
      dispatchTimeoutMs: _nullableIntValue(data['dispatchTimeoutMs']),
      startedAt: _nullableDateTimeValue(data['startedAt']),
      expiresAt: _nullableDateTimeValue(data['expiresAt']),
    );

    unawaited(_playNewRideAlert(ride));
    _onNewRideRequest?.call(ride);
  }

  Future<void> _playNewRideAlert(RideCardItem ride) async {
    if (ride.id.trim().isNotEmpty && _alertedRideIds.contains(ride.id)) {
      return;
    }

    final now = DateTime.now();
    if (_lastRideAlertAt != null &&
        now.difference(_lastRideAlertAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastRideAlertAt = now;
    if (ride.id.trim().isNotEmpty) {
      _alertedRideIds.add(ride.id);
      if (_alertedRideIds.length > 100) {
        _alertedRideIds.remove(_alertedRideIds.first);
      }
    }

    try {
      await RideAlertNotificationService.showNewRide(ride);
    } catch (error, stackTrace) {
      await AppObservability.recordError(
        error,
        stackTrace,
        reason: 'ride_alert_notification_failed',
        context: <String, Object?>{
          'ride_id_present': ride.id.trim().isNotEmpty,
        },
      );
      debugPrint(
        '[DashboardRealtimeService] ride alert sound failed: $error\n$stackTrace',
      );
    }
  }

  String get _platformLabel {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
      default:
        return 'android';
    }
  }

  String _stringValue(dynamic value) => value?.toString() ?? '';

  double _doubleValue(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;

  double? _nullableDoubleValue(dynamic value) =>
      double.tryParse(value?.toString() ?? '');

  int _intValue(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;

  int? _nullableIntValue(dynamic value) =>
      int.tryParse(value?.toString() ?? '');

  DateTime? _nullableDateTimeValue(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  String _distanceValue(dynamic value) {
    final distance = _doubleValue(value);
    return distance.toStringAsFixed(1).replaceAll('.', ',');
  }

  String _currencyValue(dynamic value) {
    final amount = _doubleValue(value);
    return 'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  Map<String, dynamic> _mapValue(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, val) => MapEntry(key.toString(), val));
    }
    return <String, dynamic>{};
  }

  double? _finiteValue(double value) {
    if (!value.isFinite) return null;
    return value;
  }

  bool get _canTrackLocation =>
      _isOnline && (_isAppInForeground || _isForegroundLocationServiceActive);

  double? _nonNegativeFiniteValue(double value) {
    if (!value.isFinite || value < 0) return null;
    return value;
  }

  double? _positiveFiniteValue(double value) {
    if (!value.isFinite || value <= 0) return null;
    return value;
  }
}
