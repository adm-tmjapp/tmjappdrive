import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/features/wallet_pix/application/wallet_controller.dart';
import 'package:tmjappdrive/features/wallet_pix/data/wallet_api.dart';
import 'package:tmjappdrive/features/wallet_pix/data/wallet_repository_impl.dart';
import 'package:tmjappdrive/features/wallet_pix/domain/wallet_models.dart';

const _testCpf = '52998224725';

class _FakeWalletApi extends WalletApi {
  final attempts = <String>[];
  final replies = <Future<Map<String, dynamic>> Function()>[];
  bool refreshUnavailable = false;
  int detailCalls = 0;
  int availableBalance = 100;

  @override
  Future<Map<String, dynamic>> getSummary(WalletPeriod period) async {
    if (refreshUnavailable) throw StateError('fonte indisponível');
    return {
      'balances': {'available': availableBalance},
    };
  }

  @override
  Future<Map<String, dynamic>> getActivities({int limit = 20}) async {
    if (refreshUnavailable) throw StateError('fonte indisponível');
    return {'items': []};
  }

  @override
  Future<Map<String, dynamic>> createPixTransfer({
    required String cpf,
    required double amount,
    required String idempotencyKey,
  }) async {
    attempts.add(idempotencyKey);
    return replies.removeAt(0)();
  }

  @override
  Future<Map<String, dynamic>> getTransfer(String transferId) async {
    detailCalls++;
    throw StateError('fonte indisponível');
  }
}

Future<Map<String, dynamic>> _accepted() async => {
  'success': true,
  'transferId': 'protocol-test-only',
  'status': 'REQUESTED',
  'createdAt': '2026-01-01T15:00:00Z',
  'receiptUrl': null,
};

Future<WalletController> _open(_FakeWalletApi api) async {
  final controller = WalletController(WalletRepositoryImpl(api: api));
  addTearDown(controller.dispose);
  await Future<void>.delayed(Duration.zero);
  controller.setCpfDraft(_testCpf);
  controller.setAmountDraft('45,00');
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'protocolo sobrevive à indisponibilidade dos detalhes e extrato',
    () async {
      final api = _FakeWalletApi()..replies.add(_accepted);
      final controller = await _open(api);
      api.refreshUnavailable = true;

      expect(await controller.submitTransfer(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.lastTransfer?.id, 'protocol-test-only');
      expect(controller.state.lastTransfer?.amount, 45);
      expect(controller.state.lastTransfer?.status, TransferStatus.requested);
      expect(controller.state.error, isNull);
      expect(controller.state.isSubmitting, isFalse);
      expect(api.attempts, hasLength(1));
      expect(api.detailCalls, 0);
    },
  );

  test(
    'resposta perdida mantém a chave; novo valor só após resposta confirmada',
    () async {
      final api =
          _FakeWalletApi()
            ..replies.addAll([
              () => Future.error(TimeoutException('resposta simulada perdida')),
              _accepted,
              _accepted,
            ]);
      final controller = await _open(api);

      expect(await controller.submitTransfer(), isFalse);
      expect(controller.state.error, contains('Não foi possível confirmar'));
      controller.setAmountDraft('50,00');
      expect(await controller.submitTransfer(), isFalse);
      expect(api.attempts, hasLength(1));

      // Uma solicitação já aceita pode ter reservado parte do saldo no servidor.
      api.availableBalance = 30;
      await controller.load();
      controller.setAmountDraft('45,00');
      expect(await controller.submitTransfer(), isTrue);
      expect(api.attempts[1], api.attempts[0]);
      expect(api.attempts.first, matches(RegExp(r'^[0-9a-f]{32}$')));

      controller.setCpfDraft(_testCpf);
      controller.setAmountDraft('10,00');
      expect(await controller.submitTransfer(), isTrue);
      expect(api.attempts[2], isNot(api.attempts[1]));
    },
  );

  test('recusa explícita permite iniciar outra tentativa', () async {
    final api =
        _FakeWalletApi()
          ..replies.addAll([
            () => Future.error(
              const WalletApiException(
                'Saldo disponível insuficiente para transferência.',
                statusCode: 422,
                code: 'INSUFFICIENT_BALANCE',
              ),
            ),
            _accepted,
          ]);
    final controller = await _open(api);

    expect(await controller.submitTransfer(), isFalse);
    expect(controller.state.error, contains('Saldo disponível insuficiente'));
    controller.setAmountDraft('10,00');
    expect(await controller.submitTransfer(), isTrue);
    expect(api.attempts[1], isNot(api.attempts[0]));
  });

  test('toque concorrente não envia outro POST', () async {
    final response = Completer<Map<String, dynamic>>();
    final api = _FakeWalletApi()..replies.add(() => response.future);
    final controller = await _open(api);

    final first = controller.submitTransfer();
    expect(await controller.submitTransfer(), isFalse);
    response.complete(await _accepted());
    expect(await first, isTrue);
    expect(api.attempts, hasLength(1));
  });
}
