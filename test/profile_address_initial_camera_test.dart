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
  @override
  Future<DriverProfilePayload> getProfilePayload() async =>
      throw StateError('Sem endereço cadastrado no cenário');
  @override
  Future<List<DriverProfileAddress>> getAddressHistory() async => [];
  @override
  Future<DriverProfileAddress> reverseAddress({
    required double latitude,
    required double longitude,
  }) async => DriverProfileAddress(
    formattedAddress: 'Endereço fictício em Olinda',
    latitude: latitude,
    longitude: longitude,
  );
}

Future<void> _open(
  WidgetTester tester,
  _Location location, {
  _Maps? maps,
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
      overrides: [profileRepositoryProvider.overrideWithValue(_Repo())],
      child: const MaterialApp(home: ProfileEditAddressScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

GoogleMap _map(WidgetTester tester) => tester.widget<GoogleMap>(
  find.byWidgetPredicate((w) => w is GoogleMap && w.onTap != null).first,
);

void main() {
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
