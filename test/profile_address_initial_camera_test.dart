import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
// ignore: depend_on_referenced_packages
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:tmjappdrive/features/profile/application/profile_providers.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';
import 'package:tmjappdrive/features/profile/domain/profile_repository.dart';
import 'package:tmjappdrive/features/profile/presentation/screens/profile_edit_address_screen.dart';

const recife = LatLng(-8.05, -34.9);
const olinda = LatLng(-8.01, -34.85);
const saoPaulo = LatLng(-23.55, -46.63);

Position _position(LatLng point) => Position(
  latitude: point.latitude,
  longitude: point.longitude,
  timestamp: DateTime(2026, 12, 18),
  accuracy: 20,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

class _Location extends GeolocatorPlatform {
  final live = Completer<Position>();
  bool allowed = true;
  int currentChecks = 0;
  int cacheChecks = 0;
  int permissionRequests = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      allowed ? LocationPermission.whileInUse : LocationPermission.denied;
  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return LocationPermission.denied;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    cacheChecks++;
    return _position(saoPaulo);
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    currentChecks++;
    return live.future;
  }
}

class _Maps extends GoogleMapsFlutterPlatform {
  final creation = <int, void Function(int)>{};
  final movement = <(int, Object)>[];
  @override
  Future<void> init(int mapId) async {}
  @override
  void dispose({required int mapId}) {}
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    void Function(int) onPlatformViewCreated, {
    required MapWidgetConfiguration widgetConfiguration,
    MapConfiguration mapConfiguration = const MapConfiguration(),
    MapObjects mapObjects = const MapObjects(),
  }) {
    if (mapConfiguration.scrollGesturesEnabled == true) {
      creation[creationId] = onPlatformViewCreated;
    }
    return const SizedBox.expand();
  }

  @override
  Future<void> animateCamera(CameraUpdate update, {required int mapId}) async {
    movement.add((mapId, update.toJson()));
  }

  @override
  Stream<MarkerTapEvent> onMarkerTap({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<MarkerDragStartEvent> onMarkerDragStart({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<MarkerDragEvent> onMarkerDrag({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<MarkerDragEndEvent> onMarkerDragEnd({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<InfoWindowTapEvent> onInfoWindowTap({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<PolylineTapEvent> onPolylineTap({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<PolygonTapEvent> onPolygonTap({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<CircleTapEvent> onCircleTap({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<MapTapEvent> onTap({required int mapId}) => const Stream.empty();
  @override
  Stream<MapLongPressEvent> onLongPress({required int mapId}) =>
      const Stream.empty();
  @override
  Stream<ClusterTapEvent> onClusterTap({required int mapId}) =>
      const Stream.empty();
  @override
  Future<void> updatePolygons(
    PolygonUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updatePolylines(
    PolylineUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateMarkers(
    MarkerUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateCircles(
    CircleUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateHeatmaps(
    HeatmapUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateTileOverlays({
    required Set<TileOverlay> newTileOverlays,
    required int mapId,
  }) async {}
  @override
  Future<void> updateClusterManagers(
    ClusterManagerUpdates update, {
    required int mapId,
  }) async {}
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates update, {
    required int mapId,
  }) async {}
}

class _Repo extends Fake implements ProfileRepository {
  _Repo({this.saved, this.replyGate, this.reverseSuggestion});
  final DriverProfileAddress? reverseSuggestion;
  final Completer<void>? replyGate;
  DriverProfileAddress? saved;
  final writes = <DriverProfileAddress>[];
  int reverseCalls = 0;
  int confirmations = 0;

  @override
  Future<DriverProfilePayload> getProfilePayload() async {
    if (replyGate != null) await replyGate!.future;
    final address = saved;
    if (address == null) throw StateError('Sem endereço cadastrado no cenário');
    const pend = DriverProfileDocumentItem(status: 'PENDING');
    return DriverProfilePayload(
      profile: DriverProfile(
        id: 'motorista-ficticio',
        name: 'QA',
        email: '',
        phone: '',
        partnerSince: DateTime(2026),
        totalRides: 0,
      ),
      documents: const DriverProfileDocuments(
        cnhFront: pend, cnhBack: pend, selfie: pend, profilePhoto: pend,
        residenceProof: pend, criminalRecord: pend,
      ),
      security: const DriverProfileSecurity(
        privacyPolicyUrl: '', termsUrl: '', appVersion: '',
      ),
      vehicles: const [],
      address: address,
    );
  }

  @override
  Future<DriverProfileAddress?> getAddress() async {
    confirmations++;
    return saved;
  }

  @override
  Future<void> updateAddress(DriverProfileAddress input) async {
    writes.add(input);
    saved = input;
  }
  @override
  Future<List<DriverProfileAddress>> getAddressHistory() async => [];
  @override
  Future<DriverProfileAddress> reverseAddress({
    required double latitude,
    required double longitude,
  }) async {
    reverseCalls++;
    return reverseSuggestion ?? DriverProfileAddress(
      formattedAddress: 'Endereço fictício em Olinda',
      zipCode: '50000-000',
      latitude: latitude,
      longitude: longitude,
    );
  }
}

Future<void> _open(
  WidgetTester tester,
  _Location location, {
  _Maps? maps,
  _Repo? repo,
}) async {
  final oldMap = GoogleMapsFlutterPlatform.instance;
  final oldLocation = GeolocatorPlatform.instance;
  GoogleMapsFlutterPlatform.instance = maps ?? _Maps();
  GeolocatorPlatform.instance = location;
  addTearDown(() {
    GoogleMapsFlutterPlatform.instance = oldMap;
    GeolocatorPlatform.instance = oldLocation;
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [profileRepositoryProvider.overrideWithValue(repo ?? _Repo())],
      child: MaterialApp(
        home: repo == null
            ? const ProfileEditAddressScreen()
            : _AddressHarness(awaitProfile: repo.replyGate == null),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _AddressHarness extends ConsumerWidget {
  const _AddressHarness({required this.awaitProfile});
  final bool awaitProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(profileControllerProvider);
    return Scaffold(
      body: TextButton(
        onPressed: () async {
          if (awaitProfile) {
            await ref.read(profileControllerProvider.notifier).load();
          }
          if (!context.mounted) return;
          await Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const ProfileEditAddressScreen()),
          );
        },
        child: const Text('Abrir editor de endereço'),
      ),
    );
  }
}

const _savedAddress = DriverProfileAddress(
  formattedAddress: 'Rua de Teste, 17 - Centro, Recife - PE',
  street: 'Rua de Teste',
  number: '17',
  district: 'Centro',
  city: 'Recife',
  state: 'PE',
  zipCode: '50000-017',
  complement: 'Sala de teste',
  latitude: -8.05,
  longitude: -34.9,
);

GoogleMap _map(WidgetTester tester) => tester.widget<GoogleMap>(
  find.byWidgetPredicate((w) => w is GoogleMap && w.onTap != null).first,
);

void main() {
  for (final (name, house, preserve, manual, nearby) in [
    ('mesmo imóvel', '17', true, false, const LatLng(-8.050009, -34.9)),
    ('imóvel vizinho', '19', false, false, const LatLng(-8.050009, -34.9)),
    ('sem número', null, false, false, const LatLng(-8.050009, -34.9)),
    ('ponto distante', '17', false, false, const LatLng(-8.0503, -34.9)),
    ('toque manual', '17', false, true, const LatLng(-8.050009, -34.9)),
  ]) {
    testWidgets('UPD-391: GPS deslocado — $name', (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo(
        saved: _savedAddress,
        reverseSuggestion: DriverProfileAddress(
          formattedAddress: 'Rua de Teste, $house - Centro, Recife - PE',
          street: '  Rua  de Teste ',
          number: house,
          district: 'CENTRO',
          city: 'Recife',
          state: 'PE',
          zipCode: '50000-000',
        ),
      );
      await _open(
        tester,
        _Location()..live.complete(_position(nearby)),
        repo: repo,
      );
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      if (manual) {
        _map(tester).onTap!(nearby);
      } else {
        final gps = find.text('Usar localização atual');
        await tester.ensureVisible(gps);
        await tester.tap(gps);
      }
      await tester.pumpAndSettle();
      expect(repo.reverseCalls, 1);
      expect(_map(tester).markers.single.position, nearby);
      await tester.tap(find.text('Confirmar no mapa'));
      await tester.pumpAndSettle();
      if (preserve) {
        final updated = repo.writes.single;
        expect(updated.zipCode, _savedAddress.zipCode);
        expect(updated.number, '17');
        expect(updated.complement, _savedAddress.complement);
        expect(updated.latitude, nearby.latitude);
        expect(updated.longitude, nearby.longitude);
      } else if (house != null) {
        final updated = repo.writes.single;
        expect(updated.zipCode, '50000-000');
        expect(updated.number, house);
        expect(updated.complement, isNull);
      } else {
        expect(repo.writes, isEmpty);
        final fields = tester.widgetList<TextFormField>(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          ),
        ).toList();
        expect(fields[1].controller?.text, isEmpty);
        expect(fields[5].controller?.text, '50000-000');
        expect(fields[6].controller?.text, isEmpty);
      }
    });
  }

  testWidgets('UPD-391: consulta parcial do mesmo ponto não apaga a seleção',
    (tester) async {
      final repo = _Repo(saved: _savedAddress);
      await _open(tester, _Location()..allowed = false, repo: repo);
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      expect(_map(tester).markers.single.position, recife);
      repo.saved = const DriverProfileAddress(
        formattedAddress: 'Rua de Teste, 17 - Centro, Recife - PE',
        latitude: -8.05,
        longitude: -34.9,
        zipCode: '50000-000',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileEditAddressScreen)),
        listen: false,
      );
      await container.read(profileControllerProvider.notifier).load();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar no mapa'));
      await tester.pumpAndSettle();
      expect(find.text('Complete o endereço'), findsNothing,
          reason: 'resposta parcial não deve apagar os campos já confirmados');
      expect(repo.writes.single.street, 'Rua de Teste');
      expect(repo.writes.single.number, '17');
      expect(repo.writes.single.zipCode, '50000-017');
      expect(repo.writes.single.complement, 'Sala de teste');
    },
  );

  testWidgets('UPD-391: consulta parcial de outro ponto não herda seleção',
    (tester) async {
      final repo = _Repo(saved: _savedAddress);
      await _open(tester, _Location()..allowed = false, repo: repo);
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      repo.saved = const DriverProfileAddress(
        formattedAddress: 'Outro endereço em Olinda',
        latitude: -8.01,
        longitude: -34.85,
        zipCode: '53000-000',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileEditAddressScreen)),
        listen: false,
      );
      await container.read(profileControllerProvider.notifier).load();
      await tester.pumpAndSettle();
      expect(_map(tester).markers.single.position, olinda);
      await tester.tap(find.text('Confirmar no mapa'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      final fields = tester.widgetList<TextFormField>(
        find.descendant(of: dialog, matching: find.byType(TextFormField)),
      );
      expect(fields.map((f) => f.controller?.text).take(2).toList(), ['', '']);
      expect(fields.elementAt(5).controller?.text, '53000-000');
      expect(repo.writes, isEmpty);
    },
  );

  testWidgets('UPD-391: hidrata a seleção com o GET atrasado ao abrir',
    (tester) async {
      final gate = Completer<void>();
      final repo = _Repo(saved: _savedAddress, replyGate: gate);
      await _open(tester, _Location()..allowed = false, repo: repo);
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      expect(_map(tester).markers, isEmpty);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(_savedAddress.formattedAddress), findsWidgets);
      expect(
        _map(tester).markers.map((m) => m.position),
        [recife],
        reason: 'o pin deve acompanhar o mesmo endereço estruturado do cartão',
      );
      await tester.tap(find.text('Confirmar no mapa'));
      await tester.pumpAndSettle();
      expect(find.text('Abrir editor de endereço'), findsOneWidget);
      expect(repo.writes.single.street, 'Rua de Teste');
      expect(repo.writes.single.number, '17');
      expect(repo.writes.single.zipCode, '50000-017');
      expect(repo.reverseCalls, 0);
    },
  );

  testWidgets('UPD-391: GET atrasado não sobrescreve seleção manual',
    (tester) async {
      final gate = Completer<void>();
      final repo = _Repo(saved: _savedAddress, replyGate: gate);
      await _open(tester, _Location()..allowed = false, repo: repo);
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      _map(tester).onTap!(olinda);
      await tester.pumpAndSettle();
      expect(_map(tester).markers.single.position, olinda);
      gate.complete();
      await tester.pumpAndSettle();
      expect(_map(tester).markers.single.position, olinda);
      expect(repo.reverseCalls, 1);
      expect(repo.writes, isEmpty);
    },
  );

  testWidgets('UPD-391: reabrir e tocar o pin salvo preserva rua número e CEP',
    (tester) async {
      final repo = _Repo(saved: _savedAddress);
      await _open(tester, _Location()..allowed = false, repo: repo);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Abrir editor de endereço'));
        await tester.pumpAndSettle();
        expect(_map(tester).markers.single.position, recife);
        _map(tester).onTap!(recife);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmar no mapa'));
        await tester.pumpAndSettle();
        expect(find.text('Complete o endereço'), findsNothing,
            reason: 'o mesmo endereço confirmado não vira sugestão incompleta');
        expect(find.text('Abrir editor de endereço'), findsOneWidget);
      }
      expect(repo.reverseCalls, 0);
      expect(repo.confirmations, 2);
      expect(repo.writes.map((a) => (a.street, a.number, a.zipCode, a.complement)),
          everyElement(('Rua de Teste', '17', '50000-017', 'Sala de teste')));
    },
  );

  testWidgets('UPD-391: um pin diferente não herda os campos do endereço salvo',
    (tester) async {
      final repo = _Repo(saved: _savedAddress);
      await _open(tester, _Location()..allowed = false, repo: repo);
      await tester.tap(find.text('Abrir editor de endereço'));
      await tester.pumpAndSettle();
      _map(tester).onTap!(olinda);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar no mapa'));
      await tester.pumpAndSettle();
      expect(find.text('Complete o endereço'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      final fields = tester.widgetList<TextFormField>(
          find.descendant(of: dialog, matching: find.byType(TextFormField)));
      expect(fields.map((f) => f.controller?.text).take(2).toList(), ['', '']);
      expect(fields.elementAt(5).controller?.text, '50000-000');
      expect(repo.reverseCalls, 1);
      expect(repo.writes, isEmpty);
    },
  );

  testWidgets('reposiciona a câmera quando o mapa fica pronto depois do GPS', (
    tester,
  ) async {
    final location = _Location();
    final maps = _Maps();
    await _open(tester, location, maps: maps);
    final initiallyCreated = maps.creation.entries.single;
    expect(
      _map(tester).initialCameraPosition.target,
      const LatLng(-8.0476, -34.8770),
    );

    location.live.complete(_position(recife));
    await tester.pumpAndSettle();
    expect(maps.movement, isEmpty);
    initiallyCreated.value(initiallyCreated.key);
    await tester.pumpAndSettle();
    expect(maps.movement, hasLength(1));
    expect(maps.movement.single.$1, initiallyCreated.key);
    expect(
      maps.movement.single.$2,
      CameraUpdate.newCameraPosition(
        const CameraPosition(target: recife, zoom: 15),
      ).toJson(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'abertura em Pernambuco ignora GPS antigo de São Paulo, sem marcar endereço',
    (tester) async {
      final location = _Location()..live.complete(_position(recife));
      await _open(tester, location);
      expect(location.cacheChecks, 0);
      expect(location.currentChecks, 1);
      expect(_map(tester).initialCameraPosition.target, recife);
      expect(_map(tester).markers, isEmpty);
    },
  );

  testWidgets('GPS inicial atrasado não substitui ponto escolhido no mapa', (
    tester,
  ) async {
    final location = _Location();
    await _open(tester, location);
    _map(tester).onTap!(olinda);
    await tester.pumpAndSettle();
    expect(find.text('Endereço fictício em Olinda'), findsWidgets);
    location.live.complete(_position(recife));
    await tester.pumpAndSettle();
    expect(_map(tester).initialCameraPosition.target, olinda);
    expect(_map(tester).markers.single.position, olinda);
  });

  testWidgets('sem permissão mantém referência regional sem pedir acesso', (
    tester,
  ) async {
    final location = _Location()..allowed = false;
    await _open(tester, location);
    expect(location.permissionRequests, 0);
    expect(location.currentChecks, 0);
    expect(location.cacheChecks, 0);
    expect(
      _map(tester).initialCameraPosition.target,
      const LatLng(-8.0476, -34.8770),
    );
    expect(_map(tester).markers, isEmpty);
  });
}
