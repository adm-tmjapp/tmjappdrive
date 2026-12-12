import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/features/wallet_pix/data/wallet_api.dart';
import 'package:tmjappdrive/features/wallet_pix/data/wallet_repository_impl.dart';
import 'package:tmjappdrive/features/wallet_pix/domain/wallet_models.dart';
import 'package:tmjappdrive/features/wallet_pix/presentation/screens/transfer_details_screen.dart';

const _protocol = 'protocol-fake';
const _date = '2026-01-01T12:00:00Z';

class _StatusWalletApi extends WalletApi {
  String? transferStatus;
  String transferId = _protocol;

  @override
  Future<Map<String, dynamic>> getTransfer(String transferId) async => {
    'success': true,
    'transfer': {
      'id': this.transferId,
      if (transferStatus != null) 'status': transferStatus,
      'amount': 55,
      'createdAt': _date,
    },
  };

  @override
  Future<Map<String, dynamic>> getActivities({int limit = 20}) async => {
    'success': true,
    'items': [
      for (final type in ['PIX_TRANSFER_HOLD', 'PIX_TRANSFER_DEBIT'])
        {
          'id': type,
          'referenceType': 'TRANSFER',
          'referenceId': _protocol,
          'type': type,
          'amount': -55,
          'createdAt': _date,
        },
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('extrato contábil sozinho não prova pagamento', () async {
    final repository = WalletRepositoryImpl(api: _StatusWalletApi());
    final activities = await repository.getActivities();
    expect(activities, hasLength(2));
    for (final activity in activities) {
      expect(activity.referenceId, _protocol);
      expect(activity.status, TransferStatus.awaitingUpdate);
    }
  });

  test('mapeia somente os estados explícitos dos detalhes', () async {
    final api = _StatusWalletApi();
    final repository = WalletRepositoryImpl(api: api);

    for (final mapping
        in <String?, TransferStatus>{
          null: TransferStatus.awaitingUpdate,
          '': TransferStatus.awaitingUpdate,
          'FUTURE_STATUS': TransferStatus.awaitingUpdate,
          'DONE': TransferStatus.awaitingUpdate,
          'REQUESTED': TransferStatus.requested,
          'APPROVED': TransferStatus.approved,
          'PENDING': TransferStatus.processing,
          'PROCESSING': TransferStatus.processing,
          'COMPLETED': TransferStatus.completed,
          'REJECTED': TransferStatus.rejected,
          'FAILED': TransferStatus.failed,
          'CANCELLED': TransferStatus.cancelled,
        }.entries) {
      api.transferStatus = mapping.key;
      expect((await repository.getTransfer(_protocol)).status, mapping.value);
    }

    api.transferId = 'different-protocol';
    await expectLater(
      repository.getTransfer(_protocol),
      throwsA(isA<WalletApiException>()),
    );
  });

  testWidgets('só mostra confirmação visual quando concluído', (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> show(TransferStatus status) => tester.pumpWidget(
      MaterialApp(
        home: TransferDetailsScreen(
          transaction: WalletTransaction(
            id: _protocol,
            type: 'PIX_TRANSFER_DEBIT',
            amount: 55,
            createdAt: DateTime.parse(_date),
            status: status,
          ),
        ),
      ),
    );

    await show(TransferStatus.awaitingUpdate);
    expect(find.text('Aguardando atualização'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);

    await show(TransferStatus.completed);
    expect(find.text('Concluída'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });
}
