import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:tmjappdrive/data/onboardingStatus.dart';
import 'package:tmjappdrive/data/response_login.dart';
import 'package:tmjappdrive/features/onboarding/application/onboarding_providers.dart';
import 'package:tmjappdrive/features/onboarding/domain/onboarding_models.dart';
import 'package:tmjappdrive/features/onboarding/domain/onboarding_repository.dart';
import 'package:tmjappdrive/features/onboarding/presentation/screens/onboarding_flow_screen.dart';
import 'package:tmjappdrive/features/profile/data/profile_api.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';

const recordId = '222222222222222222222222';
const approved = DriverProfileDocumentItem(status: 'approved');
const pending = DriverProfileDocumentItem(
  status: 'pending',
  url: 'https://example.test/signed-fixture',
);

class _Repository extends Fake implements DriverOnboardingRepository {
  _Repository(this.front);

  DriverProfileDocumentItem front;
  final calls = <(DriverReviewDocumentKind, String, String)>[];

  @override
  Future<DriverOnboardingSnapshot> getSnapshot(String userId) async =>
      DriverOnboardingSnapshot(
        onboardingStatus: OnboardingStatus.fromJson({
          'canDrive': false,
          'isCompleted': false,
          'isUnderReview': front.status == 'pending',
          'steps': {
            'profilePhoto': true,
            'email': true,
            'phone': true,
            'documents': {'underReview': front.status == 'pending'},
            'criminalRecord': true,
            'vehicle': true,
            'vehiclePhotos': true,
          },
        }),
        documents: DriverProfileDocuments(
          cnhFront: front,
          cnhBack: approved,
          selfie: approved,
          profilePhoto: approved,
          residenceProof: const DriverProfileDocumentItem(status: 'pending'),
          criminalRecord: approved,
        ),
      );

  @override
  Future<void> resubmitRejectedDocument({
    required DriverReviewDocumentKind kind,
    required String documentId,
    required File file,
  }) async {
    calls.add((kind, documentId, file.path));
    front = pending;
  }
}

class _FixturePicker extends FilePicker {
  _FixturePicker(this.fixture);
  final File fixture;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    PlatformFile(name: 'synthetic.jpg', size: 4, path: fixture.path),
  ]);
}

Widget _app(_Repository repository) => ProviderScope(
  overrides: [driverOnboardingRepositoryProvider.overrideWithValue(repository)],
  child: MaterialApp(
    home: OnboardingFlowScreen(
      responseLogin: ResponseLogin.fromJson({
        'success': true,
        'user': {'id': '111111111111111111111111', 'emailVerified': true},
      }),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('retoma cadastro devolvido e reenvia apenas a frente recusada', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('tmj-upd515-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/synthetic.jpg')
      ..writeAsBytesSync([0xff, 0xd8, 0xff, 0xe0]);
    FilePicker.platform = _FixturePicker(file);
    final repository = _Repository(
      const DriverProfileDocumentItem(
        status: 'rejected',
        resubmissionId: recordId,
        reason: 'Foto sem nitidez.',
      ),
    );

    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    expect(find.text('Cadastro em Análise'), findsOneWidget);
    expect(find.text('Foto sem nitidez.'), findsOneWidget);
    expect(find.text('Aprovado'), findsWidgets);
    expect(find.textContaining('24 horas'), findsNothing);
    expect(find.text('Reenviar Verso da CNH'), findsNothing);

    await tester.tap(find.text('Reenviar Frente da CNH'));
    await tester.pumpAndSettle();
    expect(find.text('Reenviar documento'), findsOneWidget);
    expect(find.text('Verso da CNH'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('Escolher arquivo'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
    expect(find.text('Arquivo selecionado'), findsOneWidget);
    await tester.tap(find.text('Enviar para análise'));
    await tester.pumpAndSettle();
    expect(repository.calls, [
      (DriverReviewDocumentKind.cnhFront, recordId, file.path),
    ]);
    expect(find.text('Em análise'), findsOneWidget);
    expect(find.text('Reenviar Frente da CNH'), findsNothing);
  });

  testWidgets('não inventa motivo nem oferece reenvio sem identificar o item', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(_Repository(const DriverProfileDocumentItem(status: 'rejected'))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('O motivo não foi informado.'), findsOneWidget);
    expect(find.text('Requer ação'), findsOneWidget);
    expect(find.text('Reenviar Frente da CNH'), findsNothing);
  });

  test(
    'a requisição carrega somente o item selecionado e o arquivo fictício',
    () async {
      final dir = Directory.systemTemp.createTempSync('tmj-upd515-api');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/synthetic.jpg')
        ..writeAsBytesSync([0xff, 0xd8, 0xff, 0xe0]);
      final api =
          BaseApi()
            ..client = MockClient((request) async {
              expect(request.method, 'POST');
              expect(
                request.url.path,
                '/api/v2/driver/profile/documents/resubmission',
              );
              final body = String.fromCharCodes(request.bodyBytes);
              expect(body, contains('name="file"; filename="synthetic.jpg"'));
              expect(body, contains('name="item"'));
              expect(body, contains('cnhFront'));
              expect(body, contains(recordId));
              expect(body, isNot(contains('name="user"')));
              expect(body, isNot(contains('cnhBack')));
              return http.Response('{"success":true}', 200);
            });
      await ProfileApi(baseApi: api).resubmitRejectedDocument(
        documentId: recordId,
        item: 'cnhFront',
        filePath: file.path,
      );
    },
  );
}
