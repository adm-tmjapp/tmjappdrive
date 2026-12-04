import 'package:shared_preferences/shared_preferences.dart';

import '../utils/strings.dart';
import '../features/dashboard/presentation/widgets/notification_widgets.dart';

/// Centraliza a remoção dos dados locais quando o token deixa de ser aceito.
class DriverSessionService {
  DriverSessionService._();

  static Future<void> clearExpiredSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(Strings.prefToken);
    await prefs.remove(Strings.prefDriverName);
    await prefs.remove(Strings.prefDriverId);
    await prefs.remove(Strings.prefDriverProfileImage);
    await prefs.remove(Strings.prefDriverCpfMasked);
    await prefs.remove(Strings.prefDriverWalletAvailableMasked);
    NotificationCenter.instance.clear();
  }
}
