import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:tmjappdrive/features/dashboard/application/dashboard_controller.dart';
import 'package:tmjappdrive/features/dashboard/application/dashboard_realtime_service.dart';
import 'package:tmjappdrive/features/dashboard/data/dashboard_api.dart';
import 'package:tmjappdrive/features/dashboard/data/dashboard_realtime_api.dart';
import 'package:tmjappdrive/features/dashboard/data/dashboard_repository_impl.dart';
import 'package:tmjappdrive/features/dashboard/domain/dashboard_models.dart';
import 'package:tmjappdrive/features/dashboard/domain/dashboard_repository.dart';
import 'package:tmjappdrive/services/driver_foreground_service.dart';
import 'package:tmjappdrive/utils/strings.dart';

const online = DashboardSnapshot(
  availability: DriverAvailability.online,
  summary: DashboardSummary(
    todayRides: 0,
    todayEarnings: 'R\$ 0,00',
    progressPercent: 0,
  ),
  rides: [],
);
final offline = online.copyWith(availability: DriverAvailability.offline);
const unavailable = DashboardApiException('Indisponível', statusCode: 503);
const unauthorized = DashboardApiException('Sessão inválida', statusCode: 401);

class _Repository extends Fake implements DashboardRepository {
  _Repository(this.responses);
  final List<Object> responses;
  int reads = 0;

  @override
  Future<DashboardSnapshot> getDashboardSnapshot({
    required DashboardFilters filters,
    required DashboardPeriod period,
  }) async {
    final next = responses[reads++];
    if (next is DashboardSnapshot) return next;
    if (next is Future<DashboardSnapshot>) return next;
    throw next;
  }

  @override
  Future<DriverAvailability> updateAvailability(
    DriverAvailability availability,
  ) async => availability;
}

class _DashboardApi extends Fake implements DashboardApi {
  _DashboardApi(this.payload);
  final Map<String, dynamic> payload;
  @override
  Future<Map<String, dynamic>> getDashboard({
    required DashboardFilters filters,
    required DashboardPeriod period,
  }) async => payload;
}

class _Realtime extends Fake implements DashboardRealtimeService {
  int pauses = 0;
  final suspended = Completer<void>();
  @override
  Future<void> initialize({
    required NewRideRequestCallback onNewRideRequest,
  }) async {}
  @override
  Future<void> pauseLocationForAvailabilityRefresh() async {
    pauses++;
    if (!suspended.isCompleted) suspended.complete();
  }

  @override
  Future<void> updateOperationalState({required bool isOnline}) =>
      DriverForegroundService.setActive(isOnline);
  @override
  Future<void> dispose() async {}
}

class _UnusedMessaging extends Fake implements FirebaseMessaging {}

Position _fixturePosition(double latitude) => Position(
  latitude: latitude,
  longitude: -34.9,
  timestamp: DateTime(2026, 12, 18),
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

class _Location extends GeolocatorPlatform {
  int captures = 0;
  bool allowed = true;
  Completer<Position>? blockFirst;
  final firstCapture = Completer<void>();
  Completer<LocationPermission>? blockPermission;
  final firstPermission = Completer<void>();

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async {
    if (!firstPermission.isCompleted) firstPermission.complete();
    if (blockPermission != null) return blockPermission!.future;
    return allowed ? LocationPermission.whileInUse : LocationPermission.denied;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    captures++;
    if (!firstCapture.isCompleted) firstCapture.complete();
    if (captures == 1 && blockFirst != null) return blockFirst!.future;
    return _fixturePosition(-8.05);
  }
}

class _HeadersApi extends BaseApi {
  final requested = Completer<void>();
  final headers = Completer<Map<String, String>>();
  @override
  Future<Map<String, String>> getHeaders() {
    if (!requested.isCompleted) requested.complete();
    return headers.future;
  }
}

class _LocationApi extends Fake implements DashboardRealtimeApi {
  int sends = 0;
  final latitudes = <double>[];
  @override
  Future<void> updateDriverLocation({
    required double lat,
    required double lng,
    required bool Function() canDispatch,
    double? heading,
    double? speed,
    double? accuracy,
  }) async {
    if (!canDispatch()) return;
    sends++;
    latitudes.add(lat);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(
    'br.com.tmjapp.tmjapp.drive/driver_foreground_service',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;

  setUp(() async {
    calls = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    await DriverForegroundService.setActive(false);
    calls.clear();
    SharedPreferences.setMockInitialValues({Strings.prefToken: 'ficticio'});
  });

  tearDown(() async {
    await DriverForegroundService.setActive(false);
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<DashboardController> make(
    _Repository repository,
    _Realtime service,
  ) async {
    final controller = DashboardController(repository, service);
    addTearDown(controller.dispose);
    await controller.load();
    return controller;
  }

  test('ONLINE contínuo mantém o mesmo aviso do Android', () async {
    final repo = _Repository([online, online, online]);
    final service = _Realtime();
    final controller = await make(repo, service);
    await controller.load();
    await controller.load();
    expect(service.pauses, 0);
    expect(calls, ['start']);
  });

  test(
    'ONLINE, 503 momentâneo, ONLINE: suspende captura sem reiniciar aviso',
    () async {
      final repo = _Repository([online, unavailable, online]);
      final service = _Realtime();
      final controller = await make(repo, service);
      await controller.load();
      expect(repo.reads, 3);
      expect(service.pauses, 1);
      expect(calls, ['start']);
      expect(controller.state.availability, DriverAvailability.online);
    },
  );

  test('ONLINE, 503, OFFLINE confirmado: para sem recriar o aviso', () async {
    final service = _Realtime();
    final controller = await make(
      _Repository([online, unavailable, offline]),
      service,
    );
    await controller.load();
    expect(service.pauses, 1);
    expect(calls, ['start', 'stop']);
    expect(controller.state.availability, DriverAvailability.offline);
  });

  test(
    'falha persistente para o aviso; voltar online legitimamente volta a exibi-lo',
    () async {
      final repo = _Repository([online, unavailable, unavailable, online]);
      final service = _Realtime();
      final controller = await make(repo, service);
      await controller.load();
      expect(repo.reads, 3);
      expect(service.pauses, 1);
      expect(calls, ['start', 'stop']);
      expect(controller.state.availability, DriverAvailability.offline);
      await controller.load();
      expect(calls, ['start', 'stop', 'start']);
    },
  );

  test(
    'OFFLINE seguido de 503 não inicia aviso nem tenta confirmar como ONLINE',
    () async {
      final repo = _Repository([offline, unavailable]);
      final service = _Realtime();
      final controller = await make(repo, service);
      await controller.load();
      expect(repo.reads, 2);
      expect(service.pauses, 0);
      expect(calls, isEmpty);
    },
  );

  test(
    'sem resposta em dois segundos, para; leitura atrasada não reabre',
    () async {
      final delayed = Completer<DashboardSnapshot>();
      final repo = _Repository([online, unavailable, delayed.future]);
      final service = _Realtime();
      final controller = await make(repo, service);
      await controller.load();
      expect(service.pauses, 1);
      expect(calls, ['start', 'stop']);
      delayed.complete(online);
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['start', 'stop']);
      expect(controller.state.availability, DriverAvailability.offline);
    },
  );

  test(
    'sessão expirada durante segunda leitura nunca preserva serviço ou o token',
    () async {
      final repo = _Repository([online, unavailable, unauthorized]);
      final controller = await make(repo, _Realtime());
      await controller.load();
      expect(calls, ['start', 'stop']);
      expect(controller.state.error, DashboardController.sessionExpiredMessage);
      expect(
        (await SharedPreferences.getInstance()).getString(Strings.prefToken),
        isNull,
      );
    },
  );

  test(
    'OFFLINE escolhido durante a verificação não é sobrescrito pela leitura antiga',
    () async {
      final delayed = Completer<DashboardSnapshot>();
      final repo = _Repository([online, unavailable, delayed.future]);
      final service = _Realtime();
      final controller = await make(repo, service);
      final checking = controller.load();
      await service.suspended.future;
      await Future<void>.delayed(Duration.zero);
      expect(repo.reads, 3);
      final toggling = controller.toggleAvailability();
      await Future<void>.delayed(Duration.zero);
      delayed.complete(online);
      await Future.wait([checking, toggling]);
      expect(calls, ['start', 'stop']);
      expect(controller.state.availability, DriverAvailability.offline);
    },
  );
  test(
    'disponibilidade ausente ou desconhecida não vira ONLINE ao interpretar a API',
    () async {
      final filters = DashboardFilters();
      for (final raw in [null, 'DESCONHECIDO']) {
        final api = _DashboardApi({'availability': raw});
        await expectLater(
          DashboardRepositoryImpl(
            api: api,
          ).getDashboardSnapshot(filters: filters, period: filters.period),
          throwsA(isA<DashboardApiException>()),
        );
      }
    },
  );
  test(
    'serviço real pausa capturas e envia só após confirmação, sem recriar aviso',
    () async {
      final prior = GeolocatorPlatform.instance;
      final location = _Location();
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = prior);
      final api = _LocationApi();
      final realtime = DashboardRealtimeService(
        api: api,
        messaging: _UnusedMessaging(),
      );
      await realtime.updateOperationalState(isOnline: true);
      expect(location.captures, 1);
      expect(api.sends, 1);
      expect(calls, ['start']);
      await realtime.pauseLocationForAvailabilityRefresh();
      // Passa pelo menos um intervalo do envio periódico (10s).
      // O limite de consulta de 2s é testado separadamente no controlador.
      await Future<void>.delayed(const Duration(seconds: 11));
      expect(location.captures, 1);
      expect(api.sends, 1);
      expect(calls, ['start']);
      await realtime.updateOperationalState(isOnline: true);
      expect(location.captures, 2);
      expect(api.sends, 2);
      expect(calls, ['start']);
      await realtime.dispose();
      expect(calls, ['start', 'stop']);
    },
  );

  test(
    'revogação de localização na revalidação encerra o aviso e o serviço',
    () async {
      final prior = GeolocatorPlatform.instance;
      final location = _Location();
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = prior);
      final api = _LocationApi();
      final realtime = DashboardRealtimeService(
        api: api,
        messaging: _UnusedMessaging(),
      );
      await realtime.updateOperationalState(isOnline: true);
      await realtime.pauseLocationForAvailabilityRefresh();
      location.allowed = false;
      await realtime.updateOperationalState(isOnline: true);
      expect(location.captures, 1);
      expect(api.sends, 1);
      expect(calls, ['start', 'stop']);
      await realtime.dispose();
    },
  );
  test('GPS já iniciado termina durante a pausa sem iniciar HTTP', () async {
    final location = _Location()..blockFirst = Completer<Position>();
    final oldPlatform = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = oldPlatform);
    final api = _LocationApi();
    final service = DashboardRealtimeService(
      api: api,
      messaging: _UnusedMessaging(),
    );
    addTearDown(service.dispose);
    final starting = service.updateOperationalState(isOnline: true);
    await location.firstCapture.future;
    await service.pauseLocationForAvailabilityRefresh();
    location.blockFirst!.complete(_fixturePosition(-8.25));
    await starting;
    expect(location.captures, 1);
    expect(api.latitudes, isEmpty);
    expect(calls, ['start']);
  });

  test(
    'GPS antigo não passa mesmo se resolver depois de ONLINE confirmado novamente',
    () async {
      final location = _Location()..blockFirst = Completer<Position>();
      final oldPlatform = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = oldPlatform);
      final api = _LocationApi();
      final service = DashboardRealtimeService(
        api: api,
        messaging: _UnusedMessaging(),
      );
      addTearDown(service.dispose);
      final starting = service.updateOperationalState(isOnline: true);
      await location.firstCapture.future;
      await service.pauseLocationForAvailabilityRefresh();
      await service.updateOperationalState(isOnline: true);
      expect(location.captures, 2);
      expect(api.latitudes, [-8.05]);
      location.blockFirst!.complete(_fixturePosition(-8.25));
      await starting;
      expect(api.latitudes, [-8.05]);
      expect(calls, ['start']);
    },
  );

  test(
    'OFFLINE vence uma checagem de permissão de ONLINE que ainda não terminou',
    () async {
      final location =
          _Location()..blockPermission = Completer<LocationPermission>();
      final oldPlatform = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = oldPlatform);
      final api = _LocationApi();
      final service = DashboardRealtimeService(
        api: api,
        messaging: _UnusedMessaging(),
      );
      addTearDown(service.dispose);
      final starting = service.updateOperationalState(isOnline: true);
      await location.firstPermission.future;
      await service.updateOperationalState(isOnline: false);
      location.blockPermission!.complete(LocationPermission.whileInUse);
      await starting;
      expect(location.captures, 0);
      expect(api.latitudes, isEmpty);
      expect(calls, isEmpty);
    },
  );

  test(
    'pausa durante a preparação de credenciais impede início real de POST',
    () async {
      final location = _Location();
      final oldPlatform = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = oldPlatform);
      var sends = 0;
      final baseApi =
          _HeadersApi()
            ..client = MockClient((_) async {
              sends++;
              return http.Response('{}', 200);
            });
      final service = DashboardRealtimeService(
        api: DashboardRealtimeApi(baseApi: baseApi),
        messaging: _UnusedMessaging(),
      );
      addTearDown(service.dispose);
      final starting = service.updateOperationalState(isOnline: true);
      await baseApi.requested.future;
      await service.pauseLocationForAvailabilityRefresh();
      baseApi.headers.complete({'Authorization': 'Bearer conta-ficticia'});
      await starting;
      expect(location.captures, 1);
      expect(sends, 0);
      expect(calls, ['start']);
    },
  );

  test(
    'um POST já iniciado em ONLINE pode terminar, sem iniciar outro na pausa',
    () async {
      final location = _Location();
      final oldPlatform = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = oldPlatform);
      final entered = Completer<void>();
      final response = Completer<http.Response>();
      var sends = 0;
      final baseApi =
          _HeadersApi()
            ..client = MockClient((_) async {
              sends++;
              if (!entered.isCompleted) entered.complete();
              return response.future;
            });
      baseApi.headers.complete({'Authorization': 'Bearer conta-ficticia'});
      final service = DashboardRealtimeService(
        api: DashboardRealtimeApi(baseApi: baseApi),
        messaging: _UnusedMessaging(),
      );
      addTearDown(service.dispose);
      final starting = service.updateOperationalState(isOnline: true);
      await entered.future;
      await service.pauseLocationForAvailabilityRefresh();
      response.complete(http.Response('{}', 200));
      await starting;
      expect(location.captures, 1);
      expect(sends, 1);
      expect(calls, ['start']);
    },
  );
}
