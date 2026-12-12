import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../utils/strings.dart';

class DriverSavedLogin {
  const DriverSavedLogin({
    required this.identifier,
    required this.secureIdentifier,
    required this.biometricEnabled,
  });

  final String? identifier;
  final String? secureIdentifier;
  final bool biometricEnabled;
}

class DriverLoginCredentials {
  const DriverLoginCredentials(this.identifier, this.password);

  final String identifier;
  final String password;
}

class DriverBiometricCredentials {
  DriverBiometricCredentials({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const biometricEnabledKey = 'tmjappdrive.biometric.enabled';
  static const identifierKey = 'tmjappdrive.login.email';
  static const passwordKey = 'tmjappdrive.login.password';

  final FlutterSecureStorage _storage;

  Future<void> removeLegacyPassword() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(Strings.prefPassword)) {
      await prefs.remove(Strings.prefPassword);
    }
  }

  Future<DriverSavedLogin> loadSavedLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final legacyIdentifier = prefs.getString(Strings.prefEmail)?.trim();
    // Never copy the legacy plaintext password into secure storage. Delete it
    // before contacting secure storage so a platform error cannot retain it.
    await prefs.remove(Strings.prefPassword);

    String? secureIdentifier;
    try {
      secureIdentifier = (await _storage.read(key: identifierKey))?.trim();
      if (secureIdentifier?.isEmpty == true) secureIdentifier = null;
    } catch (_) {
      // Remembering the identifier is optional; manual login stays available.
    }

    return DriverSavedLogin(
      identifier:
          secureIdentifier ??
          (legacyIdentifier?.isNotEmpty == true ? legacyIdentifier : null),
      secureIdentifier: secureIdentifier,
      biometricEnabled: prefs.getBool(biometricEnabledKey) ?? false,
    );
  }

  Future<DriverLoginCredentials?> authenticateAndRead({
    required String expectedIdentifier,
    required Future<bool> Function() authenticate,
    required bool Function() canContinue,
  }) async {
    if (!canContinue() || !await authenticate() || !canContinue()) return null;
    final identifier = (await _storage.read(key: identifierKey))?.trim();
    if (identifier == null ||
        identifier != expectedIdentifier ||
        !canContinue()) {
      return null;
    }

    final password = await _storage.read(key: passwordKey);
    if (!canContinue() || password == null || password.isEmpty) return null;
    return DriverLoginCredentials(identifier, password);
  }

  Future<void> saveValidatedLogin(DriverLoginCredentials credentials) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(Strings.prefPassword);

    // Remove the old password before rebinding the identifier. A partial write
    // then cannot make a different account inherit the previous credential.
    await _storage.delete(key: passwordKey);
    await _storage.write(key: identifierKey, value: credentials.identifier);
    await _storage.write(key: passwordKey, value: credentials.password);
    await prefs.remove(Strings.prefEmail);
  }
}
