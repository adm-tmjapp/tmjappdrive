import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Mantém o processo do motorista elegível para operação em segundo plano
/// enquanto ele estiver disponível para receber corridas ou em viagem.
///
/// O serviço nativo é do tipo `location` e exibe uma notificação persistente,
/// requisito do Android para rastreamento em segundo plano sem manter a
/// Activity visível.
class DriverForegroundService {
  DriverForegroundService._();

  static const MethodChannel _channel = MethodChannel(
    'br.com.tmjapp.tmjapp.drive/driver_foreground_service',
  );
  static bool? _isActive;
  static Future<void> _pending = Future<void>.value();

  static Future<void> setActive(bool active) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return Future<void>.value();
    }
    final operation = _pending.then((_) => _applyActive(active));
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  static Future<void> _applyActive(bool active) async {
    // O dashboard pode sincronizar o mesmo estado mais de uma vez. Não
    // reiniciamos o serviço nem republicamos a notificação nesse caso.
    if (_isActive == active) return;

    try {
      await _channel.invokeMethod<void>(active ? 'start' : 'stop');
      _isActive = active;
    } on MissingPluginException {
      // Não há implementação nativa em testes de widget ou desktop.
    } on PlatformException {
      // O dashboard continua utilizável; a falha é registrada pelo chamador.
      rethrow;
    }
  }
}
