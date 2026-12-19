import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/features/dashboard/domain/document_decision.dart';
import 'package:tmjappdrive/features/dashboard/presentation/widgets/notification_widgets.dart';
import 'package:tmjappdrive/services/document_decision_navigation.dart';
import 'package:tmjappdrive/services/ride_alert_notification_service.dart';
import 'package:tmjappdrive/features/profile/application/profile_providers.dart';
import 'package:tmjappdrive/features/profile/data/profile_api.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';
import 'package:tmjappdrive/features/profile/domain/profile_repository.dart';
import 'package:tmjappdrive/features/profile/presentation/screens/profile_documents_screen.dart';

DriverProfileDocuments _documents(String status) {
  const pending = DriverProfileDocumentItem(status: 'PENDING');
  return DriverProfileDocuments(
    cnhFront: pending,
    cnhBack: pending,
    selfie: pending,
    profilePhoto: pending,
    residenceProof: DriverProfileDocumentItem(status: status),
    criminalRecord: pending,
  );
}

class _DocumentsApi extends ProfileApi {
  final replies = <Completer<DriverProfileDocuments>>[];

  @override
  Future<DriverProfileDocuments> getDocuments() {
    final response = Completer<DriverProfileDocuments>();
    replies.add(response);
    return response.future;
  }
}

class _CachedProfile extends Fake implements ProfileRepository {
  @override
  Future<DriverProfilePayload> getProfilePayload() async =>
      DriverProfilePayload(
        profile: DriverProfile(
          id: 'ficticio',
          name: 'QA',
          email: '',
          phone: '',
          partnerSince: DateTime(2026),
          totalRides: 0,
        ),
        documents: _documents('PENDING'),
        security: const DriverProfileSecurity(
          privacyPolicyUrl: '',
          termsUrl: '',
          appVersion: '',
        ),
        vehicles: const [],
      );
}

Future<void> _screen(WidgetTester tester, _DocumentsApi api) async {
  tester.view.physicalSize = const Size(640, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        profileApiProvider.overrideWithValue(api),
        profileRepositoryProvider.overrideWithValue(_CachedProfile()),
      ],
      child: const MaterialApp(home: ProfileDocumentsScreen()),
    ),
  );
  await tester.pump();
}

Future<void> _resume(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}

void main() {
  testWidgets(
    'consulta de Documentos ao abrir substitui status pendente em cache',
    (tester) async {
      final api = _DocumentsApi();
      await _screen(tester, api);
      expect(find.text('Pendente'), findsWidgets);
      expect(api.replies, hasLength(1));
      api.replies.single.complete(_documents('APPROVED'));
      await tester.pumpAndSettle();
      expect(find.text('Aprovado'), findsWidgets);
    },
  );

  testWidgets('retomada consulta rejeição da API com a tela aberta', (
    tester,
  ) async {
    final api = _DocumentsApi();
    await _screen(tester, api);
    api.replies.single.complete(_documents('APPROVED'));
    await tester.pumpAndSettle();
    await _resume(tester);
    expect(api.replies, hasLength(2));
    api.replies.last.complete(_documents('REJECTED'));
    await tester.pumpAndSettle();
    expect(find.text('Rejeitado'), findsWidgets);
    expect(find.text('Aprovado'), findsNothing);
  });

  testWidgets('retomadas simultâneas não duplicam consulta em curso', (
    tester,
  ) async {
    final api = _DocumentsApi();
    await _screen(tester, api);
    await _resume(tester);
    await _resume(tester);
    expect(api.replies, hasLength(1));
    api.replies.single.complete(_documents('APPROVED'));
    await tester.pumpAndSettle();
    expect(find.text('Aprovado'), findsWidgets);
  });

  testWidgets(
    'falha identifica dado desatualizado e permite buscar novamente',
    (tester) async {
      final api = _DocumentsApi();
      await _screen(tester, api);
      api.replies.single.complete(_documents('APPROVED'));
      await tester.pumpAndSettle();
      await _resume(tester);
      api.replies.last.completeError(StateError('falha fictícia'));
      await tester.pumpAndSettle();
      final retry = find.text('Mostrando a última consulta. Tentar novamente');
      expect(retry, findsOneWidget);
      expect(find.text('Aprovado'), findsWidgets);
      await tester.tap(retry);
      await tester.pump();
      expect(api.replies, hasLength(3));
      api.replies.last.complete(_documents('REJECTED'));
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.text('Rejeitado'), findsWidgets);
    },
  );

  testWidgets(
    'sino abre Documentos no alvo autenticado e espera status atual',
    (tester) async {
      final api = _DocumentsApi();
      final nav = DocumentDecisionNavigation();
      final center = NotificationCenter.instance;
      center.clear();
      addTearDown(center.clear);
      final decision = DocumentDecision(
        id: 'decisao-atual',
        documentId: 'doc-ficticio',
        documentType: 'RESIDENCE_PROOF',
        status: 'REJECTED',
        title: 'Documento de teste',
        body: 'Apenas uma atualização',
        reviewedAt: DateTime(2026),
      );
      center.replaceDocumentDecisions([decision]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            profileApiProvider.overrideWithValue(api),
            profileRepositoryProvider.overrideWithValue(_CachedProfile()),
          ],
          child: MaterialApp(
            navigatorKey: nav.navigatorKey,
            home: NotificationsScreen(
              refresh: () async {},
              openDocumentDecision: (id) async {
                if (await nav.open(id, () async => [decision])) {
                  center.markAsRead(id);
                }
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Documento de teste'));
      await tester.pump();
      expect(find.text('Pendente'), findsNothing);
      expect(api.replies, hasLength(1));
      expect(await nav.open(decision.id, () async => [decision]), isFalse);
      api.replies.single.complete(_documents('REJECTED'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProfileDocumentsScreen>(find.byType(ProfileDocumentsScreen))
            .focusDocument,
        'residence',
      );
      expect(find.text('Rejeitado'), findsWidgets);
      expect(center.unreadCount, 0);
    },
  );

  testWidgets('push desconhecido ou indisponível não abre documento', (
    tester,
  ) async {
    final nav = DocumentDecisionNavigation();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav.navigatorKey,
        home: const Scaffold(body: Text('Início')),
      ),
    );
    expect(await nav.open('antigo', () async => []), isFalse);
    expect(
      await nav.open('falha', () async => throw StateError('offline em QA')),
      isFalse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Início'), findsOneWidget);
    expect(find.byType(ProfileDocumentsScreen), findsNothing);
  });

  test('toques locais e FCM reconhecem apenas a identidade de documentos', () {
    expect(
      RideAlertNotificationService.documentTapId('tmj-document:decisao'),
      'decisao',
    );
    expect(RideAlertNotificationService.documentTapId('corrida-nova'), isNull);
    expect(
      DocumentDecisionNavigation.remoteDocumentId({
        'type': 'DRIVER_DOCUMENT_STATUS',
        'id': 'decisao',
        'status': 'valor-da-notificacao-nao-autorizado',
      }),
      'decisao',
    );
    expect(
      DocumentDecisionNavigation.remoteDocumentId({
        'type': 'NEW_RIDE_REQUEST',
        'id': 'corrida-nova',
      }),
      isNull,
    );
  });
}
