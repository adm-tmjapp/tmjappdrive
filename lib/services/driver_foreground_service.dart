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

  static Future<void> setActive(bool active) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await _channel.invokeMethod<void>(active ? 'start' : 'stop');
    } on MissingPluginException {
      // Não há implementação nativa em testes de widget ou desktop.
    } on PlatformException {
      // O dashboard continua utilizável; a falha é registrada pelo chamador.
      rethrow;
    }
  }
}
