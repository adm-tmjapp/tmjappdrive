import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/screens/auth/services/driver_biometric_credentials.dart';
import 'package:tmjappdrive/utils/strings.dart';

const _identifier = 'motorista@example.invalid';
const _dummyPassword = 'unusable-test-value';

class _RecordingStorage extends FlutterSecureStorage {
  _RecordingStorage({this.failReads = false, this.failPasswordWrite = false});

  final bool failReads;
  final bool failPasswordWrite;
  final reads = <String>[];
  final values = <String, String>{
    DriverBiometricCredentials.identifierKey: _identifier,
    DriverBiometricCredentials.passwordKey: _dummyPassword,
  };

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    reads.add(key);
    if (failReads) throw PlatformException(code: 'unavailable');
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failPasswordWrite && key == DriverBiometricCredentials.passwordKey) {
      throw PlatformException(code: 'unavailable');
    }
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'load reads only identifier and deletes the old plain password',
    () async {
      SharedPreferences.setMockInitialValues({
        Strings.prefEmail: 'legacy@example.invalid',
        Strings.prefPassword: _dummyPassword,
        DriverBiometricCredentials.biometricEnabledKey: true,
      });
      final storage = _RecordingStorage();
      final loaded =
          await DriverBiometricCredentials(storage: storage).loadSavedLogin();

      expect(loaded.identifier, _identifier);
      expect(loaded.secureIdentifier, _identifier);
      expect(loaded.biometricEnabled, isTrue);
      expect(storage.reads, [DriverBiometricCredentials.identifierKey]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(Strings.prefPassword), isFalse);
    },
  );

  test(
    'secure store failure still removes old password and remembers email',
    () async {
      SharedPreferences.setMockInitialValues({
        Strings.prefEmail: _identifier,
        Strings.prefPassword: _dummyPassword,
      });
      final storage = _RecordingStorage(failReads: true);
      final loaded =
          await DriverBiometricCredentials(storage: storage).loadSavedLogin();

      expect(loaded.identifier, _identifier);
      expect(loaded.secureIdentifier, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(Strings.prefPassword), isFalse);
      expect(storage.reads, [DriverBiometricCredentials.identifierKey]);
    },
  );

  test('startup removal never reads secure credentials', () async {
    SharedPreferences.setMockInitialValues({
      Strings.prefPassword: _dummyPassword,
    });
    final storage = _RecordingStorage(failReads: true);
    await DriverBiometricCredentials(storage: storage).removeLegacyPassword();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(Strings.prefPassword), isFalse);
    expect(storage.reads, isEmpty);
  });

  test('canceled biometrics do not read any secure credential', () async {
    final storage = _RecordingStorage();
    final result = await DriverBiometricCredentials(
      storage: storage,
    ).authenticateAndRead(
      expectedIdentifier: _identifier,
      authenticate: () async => false,
      canContinue: () => true,
    );

    expect(result, isNull);
    expect(storage.reads, isEmpty);
  });

  test(
    'an account switch during biometrics does not read credentials',
    () async {
      final storage = _RecordingStorage();
      var screenUnchanged = true;
      final result = await DriverBiometricCredentials(
        storage: storage,
      ).authenticateAndRead(
        expectedIdentifier: _identifier,
        authenticate: () async {
          screenUnchanged = false;
          return true;
        },
        canContinue: () => screenUnchanged,
      );

      expect(result, isNull);
      expect(storage.reads, isEmpty);
    },
  );

  test(
    'an approved prompt does not read a different account password',
    () async {
      final storage = _RecordingStorage();
      final result = await DriverBiometricCredentials(
        storage: storage,
      ).authenticateAndRead(
        expectedIdentifier: 'other@example.invalid',
        authenticate: () async => true,
        canContinue: () => true,
      );

      expect(result, isNull);
      expect(storage.reads, [DriverBiometricCredentials.identifierKey]);
    },
  );

  test(
    'approved biometrics unlock the matching password after the prompt',
    () async {
      final storage = _RecordingStorage();
      final result = await DriverBiometricCredentials(
        storage: storage,
      ).authenticateAndRead(
        expectedIdentifier: _identifier,
        authenticate: () async {
          expect(storage.reads, isEmpty);
          return true;
        },
        canContinue: () => true,
      );

      expect(result?.identifier, _identifier);
      expect(result?.password, _dummyPassword);
      expect(storage.reads, [
        DriverBiometricCredentials.identifierKey,
        DriverBiometricCredentials.passwordKey,
      ]);
    },
  );

  test(
    'a failed write cannot bind the old password to the new account',
    () async {
      final storage = _RecordingStorage(failPasswordWrite: true);
      final gate = DriverBiometricCredentials(storage: storage);
      const newIdentifier = 'other@example.invalid';

      await expectLater(
        gate.saveValidatedLogin(
          const DriverLoginCredentials(newIdentifier, 'other-unusable-value'),
        ),
        throwsA(isA<PlatformException>()),
      );

      expect(
        storage.values[DriverBiometricCredentials.identifierKey],
        newIdentifier,
      );
      expect(storage.values[DriverBiometricCredentials.passwordKey], isNull);
    },
  );
}
