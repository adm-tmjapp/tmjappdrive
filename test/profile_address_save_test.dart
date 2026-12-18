import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/features/profile/application/profile_controller.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';
import 'package:tmjappdrive/features/profile/domain/profile_repository.dart';

const older = DriverProfileAddress(
  formattedAddress: 'Rua Fictícia, 100 - Recife',
  street: 'Rua Fictícia',
  number: '100',
  district: 'Centro',
  city: 'Recife',
  state: 'PE',
  zipCode: '50000-000',
  latitude: -8.05,
  longitude: -34.9,
);
const corrected = DriverProfileAddress(
  formattedAddress: 'Rua Fictícia, 101 - Recife',
  street: 'Rua Fictícia',
  number: '101',
  district: 'Centro',
  city: 'Recife',
  state: 'PE',
  zipCode: '50000-001',
  complement: 'Sala fictícia',
  latitude: -8.05,
  longitude: -34.9,
);

DriverProfilePayload _profile() {
  const pending = DriverProfileDocumentItem(status: 'PENDING');
  return DriverProfilePayload(
    profile: DriverProfile(
      id: 'ficticio',
      name: 'QA',
      email: '',
      phone: '',
      partnerSince: DateTime(2026),
      totalRides: 0,
    ),
    documents: const DriverProfileDocuments(
      cnhFront: pending,
      cnhBack: pending,
      selfie: pending,
      profilePhoto: pending,
      residenceProof: pending,
      criminalRecord: pending,
    ),
    security: const DriverProfileSecurity(
      privacyPolicyUrl: '',
      termsUrl: '',
      appVersion: '',
    ),
    vehicles: const [],
    address: older,
  );
}

class _Repository extends Fake implements ProfileRepository {
  final calls = <String>[];
  Completer<DriverProfilePayload>? blockedProfile;
  DriverProfileAddress? verifiedAddress = corrected;
  bool saveFails = false;
  bool otherProfileQueryFails = false;

  @override
  Future<DriverProfilePayload> getProfilePayload() async {
    calls.add('perfil');
    if (otherProfileQueryFails) throw StateError('Perfil indisponível');
    return blockedProfile?.future ?? _profile();
  }

  @override
  Future<void> updateAddress(DriverProfileAddress input) async {
    calls.add('envio');
    expect(input.zipCode, corrected.zipCode);
    expect(input.number, corrected.number);
    expect(input.complement, corrected.complement);
    if (saveFails) throw StateError('Envio indisponível');
  }

  @override
  Future<DriverProfileAddress?> getAddress() async {
    calls.add('confirmação');
    return verifiedAddress;
  }
}

Future<ProfileController> _controller(_Repository repo) async {
  final controller = ProfileController(repo);
  addTearDown(controller.dispose);
  await Future<void>.delayed(Duration.zero);
  expect(controller.state.address, same(older));
  repo.calls.clear();
  return controller;
}

void main() {
  test(
    'confirma somente o endereço e não depende de outra consulta do perfil',
    () async {
      final repo = _Repository();
      final controller = await _controller(repo);
      repo.otherProfileQueryFails = true;
      expect(await controller.updateAddress(corrected), isTrue);
      expect(repo.calls, ['envio', 'confirmação']);
      await controller.load();
      expect(controller.state.address?.zipCode, corrected.zipCode);
      expect(controller.state.address?.number, corrected.number);
      expect(controller.state.address?.complement, corrected.complement);
    },
  );

  test(
    'não informa sucesso quando a API ainda devolve outro endereço',
    () async {
      final repo = _Repository()..verifiedAddress = older;
      final controller = await _controller(repo);
      expect(await controller.updateAddress(corrected), isFalse);
      expect(repo.calls, ['envio', 'confirmação']);
      expect(controller.state.address, same(older));
      expect(controller.state.successMessage, isNull);
      expect(controller.state.error, contains('Não foi possível confirmar'));
    },
  );

  test(
    'leitura iniciada antes do salvamento não substitui o CEP confirmado',
    () async {
      final repo = _Repository();
      final controller = await _controller(repo);
      final slowProfile =
          repo.blockedProfile = Completer<DriverProfilePayload>();
      final pendingLoad = controller.load();
      expect(await controller.updateAddress(corrected), isTrue);
      slowProfile.complete(_profile());
      await pendingLoad;
      expect(controller.state.address, same(corrected));
      expect(repo.calls, ['perfil', 'envio', 'confirmação']);
    },
  );

  test(
    'uma falha no envio não muda o endereço mostrado nem confirma a gravação',
    () async {
      final repo = _Repository()..saveFails = true;
      final controller = await _controller(repo);
      expect(await controller.updateAddress(corrected), isFalse);
      expect(repo.calls, ['envio']);
      expect(controller.state.address, same(older));
    },
  );
}
