import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/wallet_api.dart';
import '../data/wallet_repository_impl.dart';
import '../domain/wallet_models.dart';
import '../domain/wallet_repository.dart';
import '../../../observability/app_observability.dart';

class WalletController extends StateNotifier<WalletState> {
  WalletController(this._repository) : super(WalletState.initial()) {
    load();
  }

  final WalletRepository _repository;
  ({String key, String cpf, double amount})? _pendingAttempt;

  String _newAttemptKey() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) state = state.copyWith(isLoading: true, clearError: true);
    final period = state.period;

    try {
      final results = await Future.wait<dynamic>([
        _repository.getSummary(period),
        _repository.getActivities(limit: 20),
      ]);

      final summary = results[0] as WalletSummaryData;
      final activities = results[1] as List<WalletTransaction>;

      if (!mounted || state.period != period) return;
      state = state.copyWith(
        isLoading: silent ? null : false,
        availableBalance: summary.availableBalance,
        pendingBalance: summary.pendingBalance,
        weekEarnings: summary.weekEarnings,
        totalAccumulated: summary.totalAccumulated,
        periodEarnings: summary.periodEarnings,
        history: activities,
        clearError: !silent,
      );
    } catch (e) {
      await AppObservability.event(
        'wallet_load_failed',
        parameters: {'period': period.name},
      );
      if (!mounted || silent || state.period != period) return;
      state = state.copyWith(
        isLoading: false,
        error: _errorMessage(e, 'Falha ao carregar carteira.'),
      );
    }
  }

  Future<void> setPeriod(WalletPeriod period) async {
    state = state.copyWith(period: period, clearError: true);
    await load();
  }

  void setCpfDraft(String value) {
    state = state.copyWith(cpfDraft: value, clearError: true);
  }

  void setAmountDraft(String value) {
    state = state.copyWith(amountDraft: value, clearError: true);
  }

  /// Normaliza o texto vindo do campo antes de enviá-lo à API. Mantém esta
  /// regra fora da interface para que colagem, máscara e teclado numérico
  /// tenham exatamente o mesmo comportamento.
  static String normalizeCpf(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static bool isValidCpf(String value) {
    final cpf = normalizeCpf(value);
    if (cpf.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(cpf)) {
      return false;
    }

    int digit(int length) {
      var sum = 0;
      for (var index = 0; index < length; index++) {
        sum += int.parse(cpf[index]) * (length + 1 - index);
      }
      final remainder = sum % 11;
      return remainder < 2 ? 0 : 11 - remainder;
    }

    return digit(9) == int.parse(cpf[9]) && digit(10) == int.parse(cpf[10]);
  }

  Future<bool> submitTransfer({String? cpf}) async {
    if (state.isSubmitting) return false;
    final rawCpf = normalizeCpf(cpf ?? state.cpfDraft);
    final pending = _pendingAttempt;
    final amount = double.tryParse(state.amountDraft.replaceAll(',', '.'));

    if (pending != null &&
        (pending.cpf != rawCpf || pending.amount != amount)) {
      state = state.copyWith(
        error:
            'Confira o saque anterior na carteira. Para verificar essa solicitação, use o mesmo CPF e valor.',
      );
      return false;
    }

    if (rawCpf.length != 11) {
      state = state.copyWith(error: 'Informe os 11 dígitos do CPF.');
      return false;
    }

    if (!isValidCpf(rawCpf)) {
      state = state.copyWith(
        error: 'CPF inválido. Verifique os dígitos informados.',
      );
      return false;
    }

    if (amount == null || !amount.isFinite || amount <= 0) {
      state = state.copyWith(error: 'Valor inválido.');
      return false;
    }

    if (pending == null && amount > state.availableBalance) {
      state = state.copyWith(error: 'Saldo insuficiente para transferência.');
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);

    try {
      final attempt =
          pending ?? (key: _newAttemptKey(), cpf: rawCpf, amount: amount);
      _pendingAttempt = attempt;
      final tx = await _repository.createPixTransfer(
        cpf: rawCpf,
        amount: amount,
        idempotencyKey: attempt.key,
      );

      _pendingAttempt = null;
      if (!mounted) return true;
      state = state.copyWith(
        isSubmitting: false,
        cpfDraft: '',
        amountDraft: '',
        lastTransfer: tx,
      );

      // A resposta do POST é o protocolo. Atualizar o extrato é independente.
      unawaited(load(silent: true));
      return true;
    } catch (e) {
      final rejected = e is WalletApiException && e.rejectsTransfer;
      if (rejected) _pendingAttempt = null;
      unawaited(
        AppObservability.event(
          'wallet_transfer_failed',
          parameters: {'reason': rejected ? 'rejected' : 'unconfirmed'},
        ),
      );
      if (!mounted) return false;
      state = state.copyWith(
        isSubmitting: false,
        error:
            rejected
                ? e.message
                : 'Não foi possível confirmar o saque. Confira a carteira ou tente verificar novamente com o mesmo CPF e valor.',
      );
      return false;
    }
  }

  Future<WalletTransaction?> fetchTransferDetails(String transferId) async {
    try {
      return await _repository.getTransfer(transferId);
    } catch (_) {
      return null;
    }
  }

  String _errorMessage(Object error, String fallback) {
    final message = error.toString().trim();
    if (message.isEmpty) return fallback;
    return message;
  }
}

final walletApiProvider = Provider<WalletApi>((ref) {
  return WalletApi();
});

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  final api = ref.watch(walletApiProvider);
  return WalletRepositoryImpl(api: api);
});

final walletControllerProvider =
    StateNotifierProvider<WalletController, WalletState>((ref) {
      final repository = ref.watch(walletRepositoryProvider);
      return WalletController(repository);
    });
