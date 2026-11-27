import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/features/dashboard/application/dashboard_controller.dart';
import 'package:tmjappdrive/features/dashboard/data/dashboard_api.dart';
import 'package:tmjappdrive/services/driver_session_service.dart';
import 'package:tmjappdrive/utils/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      Strings.prefToken: 'token-expirado',
      Strings.prefDriverId: 'driver-1',
      Strings.prefDriverName: 'Motorista',
    });
  });

  test(
    '401 é identificado como sessão expirada e limpa os dados locais',
    () async {
      const error = DashboardApiException(
        'Acesso não autorizado',
        statusCode: 401,
      );

      expect(DashboardController.isSessionInvalid(error), isTrue);
      await DriverSessionService.clearExpiredSession();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(Strings.prefToken), isNull);
      expect(prefs.getString(Strings.prefDriverId), isNull);
    },
  );
}
