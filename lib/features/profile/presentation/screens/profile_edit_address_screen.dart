import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../application/profile_providers.dart';
import '../../domain/profile_models.dart';

class ProfileEditAddressScreen extends ConsumerStatefulWidget {
  const ProfileEditAddressScreen({super.key});

  @override
  ConsumerState<ProfileEditAddressScreen> createState() =>
      _ProfileEditAddressScreenState();
}

class _ProfileEditAddressScreenState
    extends ConsumerState<ProfileEditAddressScreen> {
  static const Color _bg = Color(0xFF050B16);
  static const Color _card = Color(0xFF0D1529);
  static const Color _panel = Color(0xFF111B30);
  static const Color _border = Color(0xFF1F2C45);
  static const Color _muted = Color(0xFF9CA3AF);
  static const Color _primary = Color(0xFFD62D86);
  static const double _confirmedGpsRadiusMeters = 10;
  static const CameraPosition _defaultCamera = CameraPosition(
    target: LatLng(-8.0476, -34.8770),
    zoom: 12,
  );

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  List<DriverProfileAddress> _results = const [];
  List<DriverProfileAddress> _history = const [];
  DriverProfileAddress? _selectedAddress;
  LatLng? _selectedLatLng;
  LatLng? _initialMapLatLng;
  GoogleMapController? _mapController;
  bool _loadingLocation = false;
  bool _loadingSearch = false;
  bool _resolvingAddress = false;
  bool _searchFailed = false;
  int _locationSelection = 0;
  int _searchSequence = 0;
  bool _loadingHistory = true;

  @override
  void initState() {
    super.initState();
    final currentAddress = ref.read(profileControllerProvider).address;
    _selectedAddress = currentAddress;
    if (currentAddress?.latitude != null && currentAddress?.longitude != null) {
      _selectedLatLng = LatLng(
        currentAddress!.latitude!,
        currentAddress.longitude!,
      );
    }
    ref.listenManual(
      profileControllerProvider.select((state) => state.address),
      (_, address) {
        if (!mounted || _locationSelection != 0 || address == null) return;
        final latitude = address.latitude;
        final longitude = address.longitude;
        if (latitude == null || longitude == null) return;
        final current = _selectedAddress;
        // Um retorno parcial do mesmo endereço não substitui a seleção completa.
        if (current != null &&
            current.hasRequiredProfileFields &&
            !address.hasRequiredProfileFields &&
            current.latitude == latitude &&
            current.longitude == longitude &&
            current.formattedAddress.trim() == address.formattedAddress.trim()) {
          return;
        }
        final point = LatLng(latitude, longitude);
        setState(() {
          _selectedAddress = address;
          _selectedLatLng = point;
        });
        unawaited(_animateMap(point));
      },
    );
    unawaited(_loadInitialMapLocation());
    _loadHistory();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation() async {
    if (_loadingLocation) return;
    final selection = ++_locationSelection;
    setState(() {
      _loadingLocation = true;
      _resolvingAddress = false;
    });
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _showInfo('Ative o GPS para usar sua localizacao.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showInfo('Permita acesso a localizacao para continuar.');
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (!mounted || selection != _locationSelection) return;
      await _reverseAndSelect(
        LatLng(position.latitude, position.longitude),
        preserveConfirmedNearby: true,
      );
    } catch (_) {
      if (mounted) _showInfo('Não foi possível obter sua localização.');
    } finally {
      if (mounted) setState(() => _loadingLocation = false);
    }
  }

  Future<void> _loadInitialMapLocation() async {
    if (_selectedLatLng != null) return;
    final selection = _locationSelection;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 5),
      );
      if (!mounted ||
          selection != _locationSelection ||
          _selectedLatLng != null) {
        return;
      }
      final location = LatLng(position.latitude, position.longitude);
      // A posição orienta a câmera, mas não seleciona um endereço.
      setState(() => _initialMapLatLng = location);
      unawaited(_animateMap(location));
    } catch (_) {
      // GPS indisponível: mantém a referência regional e a busca manual.
    }
  }

  Future<void> _reverseAndSelect(
    LatLng point, {
    bool preserveConfirmedNearby = false,
  }) async {
    final selection = ++_locationSelection;
    final saved = ref.read(profileControllerProvider).address;
    if (saved != null &&
        saved.hasRequiredProfileFields &&
        saved.latitude == point.latitude &&
        saved.longitude == point.longitude) {
      // Voltar ao pin salvo não troca os dados confirmados por uma sugestão.
      setState(() {
        _selectedLatLng = point;
        _selectedAddress = saved;
        _resolvingAddress = false;
      });
      unawaited(_animateMap(point));
      return;
    }
    final unresolved = DriverProfileAddress(
      formattedAddress: '',
      latitude: point.latitude,
      longitude: point.longitude,
    );
    setState(() {
      _selectedLatLng = point;
      _selectedAddress = unresolved;
      _resolvingAddress = true;
    });
    unawaited(_animateMap(point));

    DriverProfileAddress address = unresolved;
    try {
      final result = await ref
          .read(profileControllerProvider.notifier)
          .reverseAddress(latitude: point.latitude, longitude: point.longitude);
      if (!mounted || selection != _locationSelection) return;
      final confirmed = ref.read(profileControllerProvider).address;
      final (source, keptConfirmed) =
          preserveConfirmedNearby &&
                  confirmed != null &&
                  _sameNumberedProperty(confirmed, result, point)
              ? (confirmed, true)
              : (result, false);
      address = DriverProfileAddress(
        formattedAddress: source.formattedAddress,
        street: source.street,
        number: source.number,
        district: source.district,
        city: source.city,
        state: source.state,
        zipCode: source.zipCode,
        complement: keptConfirmed ? source.complement : null,
        latitude: point.latitude,
        longitude: point.longitude,
      );
    } catch (_) {
      if (mounted && selection == _locationSelection) {
        _showInfo(
          'Não conseguimos preencher o endereço. Confira o ponto ou preencha os dados manualmente.',
        );
      }
    }
    if (!mounted || selection != _locationSelection) return;
    setState(() {
      _selectedAddress = address;
      _resolvingAddress = false;
    });
  }

  bool _sameNumberedProperty(
    DriverProfileAddress confirmed,
    DriverProfileAddress suggestion,
    LatLng point,
  ) {
    final latitude = confirmed.latitude;
    final longitude = confirmed.longitude;
    if (!confirmed.hasRequiredProfileFields ||
        latitude == null ||
        longitude == null) {
      return false;
    }
    String normalize(String? text) =>
        (text ?? '').trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    String normalizeState(String? text) {
      final state = normalize(text);
      return RegExp(r'^br-[a-z]{2}$').hasMatch(state)
          ? state.substring(3)
          : state;
    }
    bool matches(String? a, String? b) =>
        normalize(a).isNotEmpty && normalize(a) == normalize(b);

    // GPS proximity is only a guard; an explicit house number and every
    // address component must agree before keeping the driver's verified CEP.
    return RegExp(r'^[1-9]\d*[a-z]?$').hasMatch(normalize(confirmed.number)) &&
        matches(confirmed.number, suggestion.number) &&
        matches(confirmed.street, suggestion.street) &&
        matches(confirmed.district, suggestion.district) &&
        matches(confirmed.city, suggestion.city) &&
        normalizeState(confirmed.state) == normalizeState(suggestion.state) &&
        Geolocator.distanceBetween(
              latitude,
              longitude,
              point.latitude,
              point.longitude,
            ) <=
            _confirmedGpsRadiusMeters;
  }

  Future<void> _animateMap(LatLng target) async {
    final controller = _mapController;
    if (controller == null) return;
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 15),
        ),
      );
    } on StateError {
      // O cartão pode sair da tela enquanto a plataforma troca o mapa.
      if (identical(_mapController, controller)) _mapController = null;
    }
  }

  void _selectAddress(DriverProfileAddress item) {
    ++_locationSelection;
    setState(() {
      _resolvingAddress = false;
      _selectedAddress = item;
      _selectedLatLng =
          item.latitude != null && item.longitude != null
              ? LatLng(item.latitude!, item.longitude!)
              : null;
    });
    if (item.latitude != null && item.longitude != null) {
      _animateMap(LatLng(item.latitude!, item.longitude!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(profileControllerProvider);
    final currentAddress = state.address;
    final cameraTarget = _selectedLatLng ?? _initialMapLatLng;
    final camera =
        cameraTarget == null
            ? _defaultCamera
            : CameraPosition(target: cameraTarget, zoom: 15);

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 12),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const Expanded(
                    child: Text(
                      'Alterar Endereço',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
                children: [
                  _SearchField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                  ),
                  const SizedBox(height: 22),
                  _ActionTile(
                    icon: Icons.gps_fixed_rounded,
                    title: 'Usar localização atual',
                    subtitle:
                        currentAddress?.formattedAddress.isNotEmpty == true
                            ? currentAddress!.formattedAddress
                            : 'Toque para localizar o aparelho',
                    isLoading: _loadingLocation,
                    onTap: _useCurrentLocation,
                  ),
                  const SizedBox(height: 16),
                  _MapCard(
                    address: _selectedAddress?.formattedAddress,
                    selected: _selectedLatLng,
                    camera: camera,
                    onMapReady: (c) {
                      _mapController = c;
                      final latest = _selectedLatLng ?? _initialMapLatLng;
                      if (latest != null) {
                        unawaited(_animateMap(latest));
                      }
                    },
                    onTap: (point) => unawaited(_reverseAndSelect(point)),
                  ),
                  if (_searchController.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 28),
                    const Text(
                      'Resultados da busca',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_loadingSearch)
                      const Center(child: CircularProgressIndicator())
                    else if (_searchFailed)
                      const Text(
                        'Não foi possível buscar endereços agora. Tente novamente ou selecione um ponto no mapa.',
                        style: TextStyle(color: _muted),
                      )
                    else if (_results.isEmpty)
                      const Text(
                        'Nenhum endereço encontrado.',
                        style: TextStyle(color: Colors.white70),
                      )
                    else
                      ..._results.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: _RecentAddressTile(
                            item: item,
                            selected: _isSameAddress(item, _selectedAddress),
                            onTap: () => _selectAddress(item),
                          ),
                        ),
                      ),
                  ] else ...[
                    const SizedBox(height: 28),
                    const Text(
                      'Endereços recentes',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_loadingHistory)
                      const Center(child: CircularProgressIndicator())
                    else if (_history.isEmpty)
                      const Text(
                        'Nenhum endereço recente encontrado.',
                        style: TextStyle(color: Colors.white70),
                      )
                    else
                      ..._history.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: _RecentAddressTile(
                            item: item,
                            selected: _isSameAddress(item, _selectedAddress),
                            onTap: () => _selectAddress(item),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
              child: SizedBox(
                width: double.infinity,
                height: 62,
                child: ElevatedButton.icon(
                  onPressed:
                      state.isUpdating || _resolvingAddress
                          ? null
                          : _confirmAddress,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    elevation: 8,
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon:
                      state.isUpdating
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                          : const Icon(Icons.place_outlined),
                  label: Text(
                    _resolvingAddress
                        ? 'Buscando endereço…'
                        : 'Confirmar no mapa',
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadHistory() async {
    try {
      final history =
          await ref
              .read(profileControllerProvider.notifier)
              .getAddressHistory();
      if (!mounted) return;
      setState(() {
        _history = history;
        _loadingHistory = false;
        // A lista de histórico não seleciona um endereço sem ação do usuário.
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final sequence = ++_searchSequence;
    final query = value.trim();
    setState(() {
      _results = const [];
      _searchFailed = false;
      _loadingSearch = query.length >= 3;
    });
    if (query.length < 3) return;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final results = await ref
            .read(profileControllerProvider.notifier)
            .searchAddresses(query);
        if (!mounted || sequence != _searchSequence) return;
        setState(() {
          _results = results;
          _loadingSearch = false;
        });
      } catch (_) {
        if (!mounted || sequence != _searchSequence) return;
        setState(() {
          _results = const [];
          _loadingSearch = false;
          _searchFailed = true;
        });
      }
    });
  }

  Future<void> _confirmAddress() async {
    if (_resolvingAddress) return;
    final selected = _selectedAddress;
    if (selected == null ||
        selected.latitude == null ||
        selected.longitude == null) {
      _showInfo(
        'Selecione um ponto no mapa ou um endereço da busca antes de confirmar.',
      );
      return;
    }
    final selection = ++_locationSelection;
    final address =
        selected.hasRequiredProfileFields
            ? selected
            : await showDialog<DriverProfileAddress>(
              context: context,
              builder: (_) => _CompleteAddressDialog(address: selected),
            );
    if (!mounted || address == null || selection != _locationSelection) return;
    setState(() => _selectedAddress = address);
    final success = await ref
        .read(profileControllerProvider.notifier)
        .updateAddress(address);
    if (!mounted) return;
    if (success) {
      Navigator.of(context).pop(address.formattedAddress);
      return;
    }
    _showInfo(
      ref.read(profileControllerProvider).error ??
          'Falha ao salvar o endereço.',
    );
  }

  bool _isSameAddress(DriverProfileAddress item, DriverProfileAddress? other) {
    if (other == null) return false;
    if (item.id != null && other.id != null) return item.id == other.id;
    return item.formattedAddress == other.formattedAddress;
  }

  void _showInfo(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _CompleteAddressDialog extends StatefulWidget {
  const _CompleteAddressDialog({required this.address});
  final DriverProfileAddress address;

  @override
  State<_CompleteAddressDialog> createState() => _CompleteAddressDialogState();
}

class _CompleteAddressDialogState extends State<_CompleteAddressDialog> {
  final _key = GlobalKey<FormState>();
  late final controllers =
      [
        widget.address.street,
        widget.address.number,
        widget.address.district,
        widget.address.city,
        widget.address.state,
        widget.address.zipCode,
        widget.address.complement,
      ].map((text) => TextEditingController(text: text ?? '')).toList();

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    if (_key.currentState?.validate() != true) return;
    final values = controllers.map((c) => c.text.trim()).toList();
    Navigator.pop(
      context,
      DriverProfileAddress(
        formattedAddress:
            '${values[0]}, ${values[1]} - ${values[2]}, ${values[3]} - ${values[4].toUpperCase()}',
        street: values[0],
        number: values[1],
        district: values[2],
        city: values[3],
        state: values[4].toUpperCase(),
        zipCode: values[5],
        complement: values[6],
        latitude: widget.address.latitude,
        longitude: widget.address.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const labels = [
      'Rua',
      'Número ou S/N',
      'Bairro',
      'Cidade',
      'UF',
      'CEP',
      'Complemento (opcional)',
    ];
    return AlertDialog(
      title: const Text('Complete o endereço'),
      content: SingleChildScrollView(
        child: Form(
          key: _key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Confira os dados do ponto selecionado antes de salvar.',
              ),
              for (var i = 0; i < labels.length; i++)
                TextFormField(
                  controller: controllers[i],
                  maxLength:
                      i == 4
                          ? 2
                          : i == 5
                          ? 9
                          : 120,
                  decoration: InputDecoration(
                    labelText: labels[i],
                    counterText: '',
                  ),
                  validator: (raw) {
                    final value = raw?.trim() ?? '';
                    if (i == 6) return null;
                    if (value.isEmpty) return 'Preencha este campo.';
                    if (i == 4 && !RegExp(r'^[A-Za-z]{2}$').hasMatch(value)) {
                      return 'Informe uma UF válida.';
                    }
                    if (i == 5 && !RegExp(r'^\d{5}-?\d{3}$').hasMatch(value)) {
                      return 'Informe um CEP válido.';
                    }
                    return null;
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        TextButton(onPressed: _apply, child: const Text('Salvar endereço')),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Buscar novo endereço...',
        hintStyle: const TextStyle(
          color: _ProfileEditAddressScreenState._muted,
        ),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: _ProfileEditAddressScreenState._primary,
          size: 30,
        ),
        filled: true,
        fillColor: _ProfileEditAddressScreenState._card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(
            color: _ProfileEditAddressScreenState._border,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(
            color: _ProfileEditAddressScreenState._border,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(
            color: _ProfileEditAddressScreenState._primary,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 18),
        isDense: true,
        alignLabelWithHint: true,
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Ink(
            height: 74,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF36162D), width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _StaticMap(
                    camera: _ProfileEditAddressScreenState._defaultCamera,
                    darkOverlay: true,
                    marker: null,
                    onTap: null,
                    onMapReady: (_) {},
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(
                      colors: [Color(0xCC0D0C18), Color(0x990D0C18)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFD62D86), Color(0xFFED5AA9)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.pink.withValues(alpha: 0.36),
                              blurRadius: 14,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Icon(icon, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _ProfileEditAddressScreenState._muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isLoading)
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white70,
                          ),
                        )
                      else
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white70,
                          size: 26,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapCard extends StatelessWidget {
  const _MapCard({
    required this.onTap,
    this.address,
    required this.camera,
    required this.onMapReady,
    this.selected,
  });

  final ValueChanged<LatLng> onTap;
  final String? address;
  final CameraPosition camera;
  final void Function(GoogleMapController) onMapReady;
  final LatLng? selected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        height: 126,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF36162D)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _StaticMap(
                  camera: camera,
                  marker: selected,
                  onTap: onTap,
                  onMapReady: onMapReady,
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _MapPainter()),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.map_outlined, color: Color(0xFFD62D86)),
                          SizedBox(width: 8),
                          Text(
                            'Selecionar no mapa',
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      if (address != null && address!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          address!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentAddressTile extends StatelessWidget {
  const _RecentAddressTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final DriverProfileAddress item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon =
        item.label?.toLowerCase() == 'casa'
            ? Icons.home_filled
            : item.label?.toLowerCase() == 'trabalho'
            ? Icons.work_rounded
            : Icons.history_rounded;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Row(
        children: [
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              color: _ProfileEditAddressScreenState._panel,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _ProfileEditAddressScreenState._border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white70, size: 30),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  item.subtitle,
                  style: const TextStyle(
                    color: _ProfileEditAddressScreenState._muted,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color:
                    selected
                        ? _ProfileEditAddressScreenState._primary
                        : Colors.white24,
                width: 2,
              ),
            ),
            child: Icon(
              selected ? Icons.add : Icons.star_border_rounded,
              color:
                  selected
                      ? _ProfileEditAddressScreenState._primary
                      : Colors.white54,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final linePaint =
        Paint()
          ..color = const Color(0x332C3B5B)
          ..strokeWidth = 3;
    final dashPaint =
        Paint()
          ..color = const Color(0x660E9EAF)
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke;

    final path1 =
        Path()
          ..moveTo(10, size.height * 0.15)
          ..lineTo(size.width * 0.35, size.height * 0.05)
          ..lineTo(size.width * 0.55, size.height * 0.22)
          ..lineTo(size.width * 0.92, size.height * 0.12);
    final path2 =
        Path()
          ..moveTo(0, size.height * 0.55)
          ..lineTo(size.width * 0.28, size.height * 0.42)
          ..lineTo(size.width * 0.52, size.height * 0.62)
          ..lineTo(size.width, size.height * 0.48);
    final path3 =
        Path()
          ..moveTo(size.width * 0.1, size.height)
          ..lineTo(size.width * 0.3, size.height * 0.78)
          ..lineTo(size.width * 0.56, size.height * 0.92)
          ..lineTo(size.width * 0.8, size.height * 0.7);

    canvas.drawPath(path1, linePaint);
    canvas.drawPath(path2, linePaint);
    canvas.drawPath(path3, linePaint);

    canvas.drawCircle(Offset(size.width / 2, size.height / 2), 58, dashPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StaticMap extends StatelessWidget {
  const _StaticMap({
    required this.camera,
    this.darkOverlay = false,
    this.marker,
    this.onTap,
    required this.onMapReady,
  });

  final CameraPosition camera;
  final bool darkOverlay;
  final LatLng? marker;
  final ValueChanged<LatLng>? onTap;
  final void Function(GoogleMapController) onMapReady;

  @override
  Widget build(BuildContext context) {
    final interactive = onTap != null;
    final markers =
        marker != null
            ? {Marker(markerId: const MarkerId('selected'), position: marker!)}
            : <Marker>{};

    return Stack(
      fit: StackFit.expand,
      children: [
        GoogleMap(
          initialCameraPosition:
              marker != null
                  ? CameraPosition(target: marker!, zoom: camera.zoom)
                  : camera,
          markers: markers,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          myLocationButtonEnabled: false,
          myLocationEnabled: false,
          compassEnabled: false,
          rotateGesturesEnabled: interactive,
          scrollGesturesEnabled: interactive,
          tiltGesturesEnabled: false,
          zoomGesturesEnabled: interactive,
          liteModeEnabled: !interactive,
          buildingsEnabled: false,
          onMapCreated: onMapReady,
          onTap: onTap,
        ),
        if (darkOverlay)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.35),
                  Colors.black.withValues(alpha: 0.55),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
