import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart';

import '../../../api/base_api.dart';
import '../domain/profile_models.dart';

class ProfileApiException implements Exception {
  const ProfileApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ProfileApi {
  ProfileApi({BaseApi? baseApi}) : _baseApi = baseApi ?? BaseApi();

  final BaseApi _baseApi;

  MediaType _contentTypeFor(String path) {
    return switch (path.split('.').last.toLowerCase()) {
      'png' => MediaType('image', 'png'),
      'pdf' => MediaType('application', 'pdf'),
      _ => MediaType('image', 'jpeg'),
    };
  }

  Future<DriverProfile> getProfile() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile'),
      headers: await _baseApi.getHeaders(),
    );
    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao carregar perfil.',
    );

    return DriverProfile(
      id: _asString(payload['id']),
      name: _asString(payload['name']),
      email: _asString(payload['email']),
      phone: _asString(payload['phone']),
      cpfMasked: _nullableString(payload['cpfMasked']),
      profilePhotoUrl: _nullableString(payload['profilePhotoUrl']),
      partnerSince:
          _asDateTimeOrNull(payload['partnerSince']) ?? DateTime(2021, 1, 1),
      rating: _asDoubleOrNull(payload['rating']),
      totalRides: _asInt(payload['totalRides']),
    );
  }

  Future<DriverProfileVehicle?> getVehicle() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/vehicle'),
      headers: await _baseApi.getHeaders(),
    );

    if (response.statusCode == 404) {
      return null;
    }

    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao carregar veiculo ativo.',
    );

    if (payload.isEmpty) return null;

    return DriverProfileVehicle(
      id: _asString(payload['id']),
      manufacturer: _asString(payload['manufacturer']),
      modelName: _asString(payload['modelName']),
      year: _nullableString(payload['year']),
      vehiclePlate: _asString(payload['vehiclePlate']),
      color: _asString(payload['color']),
      vehicleType: _asString(payload['vehicleType']),
      status: _nullableString(payload['status']),
      documentationStatus: _nullableString(payload['documentationStatus']),
      photoUrl: _nullableString(payload['photoUrl']),
    );
  }

  Future<List<DriverProfileVehicle>> getVehicles() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/vehicles'),
      headers: await _baseApi.getHeaders(),
    );

    final body = _decodeBody(response.body);
    final status = response.statusCode;

    if (status != 200 && status != 201) {
      throw ProfileApiException(
        _extractErrorMessage(body, 'Falha ao carregar veiculos.'),
      );
    }

    final rawList =
        body['data'] is List
            ? body['data'] as List<dynamic>
            : body['vehicles'] is List
            ? body['vehicles'] as List<dynamic>
            : const <dynamic>[];

    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map((raw) => _mapVehicle(Map<String, dynamic>.from(raw)))
        .toList();
  }

  Future<DriverProfileDocuments> getDocuments() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/documents'),
      headers: await _baseApi.getHeaders(),
    );
    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao carregar documentos.',
    );

    DriverProfileDocumentItem mapItem(dynamic raw) {
      final item = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
      return DriverProfileDocumentItem(
        status: _asString(item['status']),
        url: _nullableString(item['url']),
        fileName: _nullableString(item['fileName'] ?? item['filename']),
        uploadedAt: _asDateTimeOrNull(item['uploadedAt'] ?? item['createdAt']),
        reviewedAt: _asDateTimeOrNull(item['reviewedAt'] ?? item['updatedAt']),
        reason: _nullableString(item['reason']),
        resubmissionId: _nullableString(item['resubmissionId']),
      );
    }

    return DriverProfileDocuments(
      cnhFront: mapItem(
        _pickFirst(payload, const ['cnhFront', 'cnh_front', 'cnhFrente']),
      ),
      cnhBack: mapItem(
        _pickFirst(payload, const ['cnhBack', 'cnh_back', 'cnhVerso']),
      ),
      selfie: mapItem(
        _pickFirst(payload, const ['selfie', 'proofSelfie', 'selfieProvaVida']),
      ),
      profilePhoto: mapItem(
        _pickFirst(payload, const ['profilePhoto', 'profile_photo']),
      ),
      residenceProof: mapItem(
        _pickFirst(payload, const [
          'residenceProof',
          'proofOfResidence',
          'proof_residence',
          'comprovanteResidencia',
        ]),
      ),
      criminalRecord: mapItem(
        _pickFirst(payload, const [
          'criminalRecord',
          'criminalBackground',
          'criminal_record',
          'antecedentesCriminais',
        ]),
      ),
    );
  }

  Future<void> resubmitRejectedDocument({
    required String documentId,
    required String item,
    required String filePath,
  }) async {
    final request = MultipartRequest(
      'POST',
      Uri.parse('${_baseApi.baseUrl}v2/driver/profile/documents/resubmission'),
    );
    request.fields['item'] = item;
    request.fields['documentId'] = documentId;
    request.files.add(
      await MultipartFile.fromPath(
        'file',
        filePath,
        contentType: _contentTypeFor(filePath),
      ),
    );
    final headers = await _baseApi.getHeaders();
    headers.remove('Content-Type');
    request.headers.addAll(headers);
    final response = await Response.fromStream(await _baseApi.send(request));
    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao reenviar o documento.',
    );
    if (payload['success'] != true) {
      throw const ProfileApiException(
        'O reenvio não foi confirmado pelo servidor.',
      );
    }
  }

  Future<DriverProfileSecurity> getSecurity() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/security'),
      headers: await _baseApi.getHeaders(),
    );
    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao carregar dados de seguranca.',
    );

    return DriverProfileSecurity(
      privacyPolicyUrl: _asString(payload['privacyPolicyUrl']),
      termsUrl: _asString(payload['termsUrl']),
      appVersion: _asString(payload['appVersion']),
    );
  }

  Future<DriverProfileAddress?> getAddress() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/address'),
      headers: await _baseApi.getHeaders(),
    );

    if (response.statusCode == 404) return null;

    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao carregar endereco.',
    );
    if (payload.isEmpty) return null;
    return _mapAddress(payload);
  }

  Future<List<DriverProfileAddress>> searchAddresses(String query) async {
    final response = await _baseApi.get(
      Uri(path: 'v2/locations/search', queryParameters: {'q': query.trim()}),
      headers: await _baseApi.getHeaders(),
    );
    final body = _decodeBody(response.body);
    final status = response.statusCode;
    if (status != 200 && status != 201) {
      throw ProfileApiException(
        _extractErrorMessage(body, 'Falha ao buscar enderecos.'),
      );
    }
    final rawList =
        body['data'] is List
            ? body['data'] as List<dynamic>
            : body['addresses'] is List
            ? body['addresses'] as List<dynamic>
            : const <dynamic>[];
    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map((raw) => _mapAddress(Map<String, dynamic>.from(raw)))
        .toList();
  }

  Future<DriverProfileAddress> reverseAddress({
    required double latitude,
    required double longitude,
  }) async {
    final response = await _baseApi.get(
      Uri(
        path: 'v2/locations/reverse',
        queryParameters: <String, String>{
          'lat': latitude.toString(),
          'lng': longitude.toString(),
        },
      ),
      headers: await _baseApi.getHeaders(),
    );
    final payload = _parsePayload(
      response,
      fallbackError: 'Nao foi possivel identificar o endereco selecionado.',
    );
    return _mapAddress(payload);
  }

  Future<List<DriverProfileAddress>> getAddressHistory() async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/address-history'),
      headers: await _baseApi.getHeaders(),
    );
    final body = _decodeBody(response.body);
    final status = response.statusCode;
    if (status == 404) return const <DriverProfileAddress>[];
    if (status != 200 && status != 201) {
      throw ProfileApiException(
        _extractErrorMessage(body, 'Falha ao carregar historico de enderecos.'),
      );
    }
    final rawList =
        body['data'] is List
            ? body['data'] as List<dynamic>
            : body['addresses'] is List
            ? body['addresses'] as List<dynamic>
            : const <dynamic>[];
    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map((raw) => _mapAddress(Map<String, dynamic>.from(raw)))
        .toList();
  }

  Future<void> updateAddress(DriverProfileAddress address) async {
    final response = await _baseApi.client.put(
      Uri.parse('${_baseApi.baseUrl}v2/driver/profile/address'),
      headers: await _baseApi.getHeaders(),
      body: jsonEncode(address.toJson()),
    );
    if (response.statusCode == 422) {
      throw const ProfileApiException(
        'Confira os dados do endereço e a localização no mapa antes de salvar.',
      );
    }
    _parsePayload(response, fallbackError: 'Falha ao atualizar endereço.');
  }

  Future<void> updateProfile(DriverProfileUpdateInput input) async {
    final response = await _baseApi.client.put(
      Uri.parse('${_baseApi.baseUrl}v2/driver/profile'),
      headers: await _baseApi.getHeaders(),
      body: jsonEncode(input.toJson()),
    );
    _parsePayload(response, fallbackError: 'Falha ao atualizar perfil.');
  }

  Future<String> createVehicle(DriverProfileCreateVehicleInput input) async {
    final response = await _baseApi.client.post(
      Uri.parse('${_baseApi.baseUrl}v2/driver/profile/vehicles'),
      headers: await _baseApi.getHeaders(),
      body: jsonEncode(<String, dynamic>{
        'manufacturer': input.manufacturer,
        'modelName': input.modelName,
        'year': input.year,
        'vehiclePlate': input.vehiclePlate.toUpperCase(),
        'color': input.color,
        'vehicleType': input.vehicleType,
      }),
    );

    final payload = _parsePayload(
      response,
      fallbackError: 'Falha ao cadastrar veiculo.',
    );
    return _asString(payload['id']);
  }

  Future<void> activateVehicle(String vehicleId) async {
    final response = await _baseApi.client.patch(
      Uri.parse(
        '${_baseApi.baseUrl}v2/driver/profile/vehicles/$vehicleId/activate',
      ),
      headers: await _baseApi.getHeaders(),
    );

    if (response.statusCode >= 400) {
      try {
        final body = _decodeBody(response.body);
        if (body['error'] == 'DOCUMENTATION_PENDING' ||
            body['code'] == 'DOCUMENTATION_PENDING') {
          throw const ProfileApiException(
            'A ativação foi bloqueada pela documentação do veículo. Confira os documentos deste veículo. Se estiverem aprovados, fale com o suporte.',
          );
        }
      } on FormatException {
        throw const ProfileApiException('Não foi possível ativar o veículo.');
      }
    }
    _parsePayload(response, fallbackError: 'Falha ao ativar o veículo.');
  }

  Future<void> uploadVehiclePhoto(String vehicleId, String filePath) async {
    final request = MultipartRequest(
      'POST',
      Uri.parse(
        '${_baseApi.baseUrl}v2/driver/profile/vehicles/$vehicleId/photo',
      ),
    );
    request.files.add(
      await MultipartFile.fromPath(
        'file',
        filePath,
        contentType: _contentTypeFor(filePath),
      ),
    );

    final headers = await _baseApi.getHeaders();
    headers.remove('Content-Type');
    request.headers.addAll(headers);

    final streamed = await _baseApi.send(request);
    final response = await Response.fromStream(streamed);
    _parsePayload(response, fallbackError: 'Falha ao enviar foto do veiculo.');
  }

  Future<List<DriverVehicleDocumentItem>> getVehicleDocuments(
    String vehicleId,
  ) async {
    final response = await _baseApi.get(
      Uri(path: 'v2/driver/profile/vehicles/$vehicleId/documents'),
      headers: await _baseApi.getHeaders(),
    );

    final body = _decodeBody(response.body);
    final status = response.statusCode;
    if (status != 200 && status != 201) {
      throw ProfileApiException(
        _extractErrorMessage(body, 'Falha ao carregar documentos do veiculo.'),
      );
    }

    final rawList =
        body['documents'] is List
            ? body['documents'] as List<dynamic>
            : body['data'] is List
            ? body['data'] as List<dynamic>
            : const <dynamic>[];

    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (raw) => DriverVehicleDocumentItem(
            type: _asString(raw['type']),
            status: _asString(raw['status']),
            url: _nullableString(raw['url']),
            reason: _nullableString(raw['reason']),
            fileName: _nullableString(raw['fileName']),
            uploadedAt: _asDateTimeOrNull(raw['uploadedAt']),
            reviewedAt: _asDateTimeOrNull(raw['reviewedAt']),
          ),
        )
        .toList();
  }

  Future<void> uploadVehicleDocument({
    required String vehicleId,
    required String type,
    required String filePath,
  }) async {
    final request = MultipartRequest(
      'POST',
      Uri.parse(
        '${_baseApi.baseUrl}v2/driver/profile/vehicles/$vehicleId/documents',
      ),
    );
    request.fields['type'] = type;
    request.files.add(
      await MultipartFile.fromPath(
        'file',
        filePath,
        contentType: _contentTypeFor(filePath),
      ),
    );

    final headers = await _baseApi.getHeaders();
    headers.remove('Content-Type');
    request.headers.addAll(headers);

    final streamed = await _baseApi.send(request);
    final response = await Response.fromStream(streamed);
    _parsePayload(
      response,
      fallbackError: 'Falha ao enviar documento do veiculo.',
    );
  }

  Future<void> uploadProfileDocument({
    required String userId,
    required String type,
    required String filePath,
  }) async {
    final uploadRequest = MultipartRequest(
      'POST',
      Uri.parse('${_baseApi.baseUrl}v2/uploads'),
    );
    uploadRequest.fields['context'] = 'driver_onboarding_$type';
    uploadRequest.files.add(
      await MultipartFile.fromPath(
        'file',
        filePath,
        contentType: _contentTypeFor(filePath),
      ),
    );

    final headers = await _baseApi.getHeaders();
    headers.remove('Content-Type');
    uploadRequest.headers.addAll(headers);

    final uploadStreamed = await _baseApi.send(uploadRequest);
    final uploadResponse = await Response.fromStream(uploadStreamed);
    final uploadPayload = _parsePayload(
      uploadResponse,
      fallbackError: 'Falha ao enviar o arquivo do documento.',
    );
    final fileUrl = _nullableString(uploadPayload['url']);
    if (fileUrl == null) {
      throw const ProfileApiException(
        'O servidor não retornou a URL do documento enviado.',
      );
    }

    final normalizedType = switch (type.trim().toLowerCase()) {
      'antecedentes_criminais' || 'criminal_record' => 'CRIMINAL_RECORD',
      'comprovante_residencia' || 'residence_proof' => 'RESIDENCE_PROOF',
      _ => type.trim().toUpperCase(),
    };
    final fileName = Uri.file(filePath).pathSegments.last;
    final documentResponse = await _baseApi.client.post(
      Uri.parse('${_baseApi.baseUrl}v2/driver/driver-documents'),
      headers: await _baseApi.getHeaders(),
      body: jsonEncode(<String, dynamic>{
        'user': userId,
        'type': normalizedType,
        'fileUrl': fileUrl,
        'filename': fileName,
      }),
    );
    _parsePayload(
      documentResponse,
      fallbackError: 'Falha ao registrar o documento enviado.',
    );
  }

  Future<void> uploadCnhDocuments({
    required File cnhFront,
    required File cnhBack,
    required File selfie,
  }) async {
    final request = MultipartRequest(
      'POST',
      Uri.parse('${_baseApi.baseUrl}v2/driver/onboarding/documents'),
    );
    request.files.add(
      await MultipartFile.fromPath(
        'cnhFront',
        cnhFront.path,
        contentType: _contentTypeFor(cnhFront.path),
      ),
    );
    request.files.add(
      await MultipartFile.fromPath(
        'cnhBack',
        cnhBack.path,
        contentType: _contentTypeFor(cnhBack.path),
      ),
    );
    request.files.add(
      await MultipartFile.fromPath(
        'selfie',
        selfie.path,
        contentType: _contentTypeFor(selfie.path),
      ),
    );

    final headers = await _baseApi.getHeaders();
    headers.remove('Content-Type');
    request.headers.addAll(headers);

    final streamed = await _baseApi.send(request);
    final response = await Response.fromStream(streamed);
    _parsePayload(response, fallbackError: 'Falha ao enviar CNH.');
  }

  Future<void> logout() async {
    final response = await _baseApi.client.post(
      Uri.parse('${_baseApi.baseUrl}v2/auth/logout'),
      headers: await _baseApi.getHeaders(),
    );

    if (response.statusCode == 200) {
      return;
    }

    if (response.statusCode == 401) {
      return;
    }

    _parsePayload(response, fallbackError: 'Falha ao encerrar sessao.');
  }

  Map<String, dynamic> _parsePayload(
    Response response, {
    required String fallbackError,
  }) {
    final body = _decodeBody(response.body);
    final status = response.statusCode;

    if (status == 200 || status == 201) {
      final data = body['data'];
      if (data is Map<String, dynamic>) {
        return data;
      }
      return body;
    }

    throw ProfileApiException(_extractErrorMessage(body, fallbackError));
  }

  Map<String, dynamic> _decodeBody(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  String _extractErrorMessage(Map<String, dynamic> body, String fallback) {
    final message = body['message'];
    final error = body['error'];
    if (message is String && message.trim().isNotEmpty) {
      if (error is String &&
          error.trim().isNotEmpty &&
          error.trim() != message.trim()) {
        return '${message.trim()}: ${error.trim()}';
      }
      return message.trim();
    }
    if (error is String && error.trim().isNotEmpty) {
      return error.trim();
    }
    return fallback;
  }

  String _asString(dynamic value) => value?.toString() ?? '';

  String? _nullableString(dynamic value) {
    final text = value?.toString();
    if (text == null || text.trim().isEmpty) return null;
    return text.trim();
  }

  int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is double) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  double? _asDoubleOrNull(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    return double.tryParse(value.toString());
  }

  DateTime? _asDateTimeOrNull(dynamic value) {
    final raw = value?.toString();
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  DriverProfileVehicle _mapVehicle(Map<String, dynamic> payload) {
    return DriverProfileVehicle(
      id: _asString(payload['id']),
      manufacturer: _asString(payload['manufacturer']),
      modelName: _asString(payload['modelName']),
      year: _nullableString(payload['year']),
      vehiclePlate: _asString(payload['vehiclePlate']),
      color: _asString(payload['color']),
      vehicleType: _asString(payload['vehicleType']),
      status: _nullableString(payload['status']),
      documentationStatus: _nullableString(payload['documentationStatus']),
      photoUrl: _nullableString(payload['photoUrl']),
    );
  }

  DriverProfileAddress _mapAddress(Map<String, dynamic> payload) {
    return DriverProfileAddress(
      id: _nullableString(payload['id']),
      label: _nullableString(payload['label']),
      street: _nullableString(payload['street']),
      number: _nullableString(payload['number']),
      district: _nullableString(payload['district']),
      city: _nullableString(payload['city']),
      state: _nullableString(payload['state']),
      zipCode: _nullableString(payload['zipCode']),
      complement: _nullableString(payload['complement']),
      latitude: _asDoubleOrNull(payload['latitude']),
      longitude: _asDoubleOrNull(payload['longitude']),
      formattedAddress:
          _nullableString(payload['formattedAddress']) ??
          _nullableString(payload['address']) ??
          _nullableString(payload['fullAddress']) ??
          '',
    );
  }

  dynamic _pickFirst(Map<String, dynamic> payload, List<String> keys) {
    for (final key in keys) {
      if (payload.containsKey(key)) return payload[key];
    }
    return null;
  }
}
