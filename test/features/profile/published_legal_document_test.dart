import 'package:tmjappdrive/features/profile/presentation/screens/privacy_policy_screen.dart';
import 'dart:async';
import 'package:tmjappdrive/features/profile/presentation/screens/terms_of_use_screen.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tmjappdrive/features/profile/data/published_legal_documents_api.dart';
import 'package:tmjappdrive/features/profile/data/published_legal_document_repository.dart';
import 'package:tmjappdrive/features/profile/application/profile_controller.dart';
import 'package:tmjappdrive/features/profile/application/profile_providers.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';
import 'package:tmjappdrive/features/profile/domain/profile_repository.dart';
import 'package:tmjappdrive/features/profile/presentation/screens/profile_vehicle_document_screen.dart';
import 'package:tmjappdrive/features/profile/presentation/published_legal_document_screen.dart';

final _published = {
  'document': {
    'version': 2,
    'publishedAt': '2026-12-12T10:00:00Z',
    'blocks': [
      {
        'kind': 'h1',
        'align': 'center',
        'runs': [
          {
            'text': 'Teste documento',
            'bold': true,
            'font': 'serif',
            'size': 21,
          },
          {
            'text': ' Link',
            'italic': true,
            'underline': true,
            'href': 'https://example.com/info',
          },
        ],
      },
      {
        'kind': 'ol',
        'runs': [
          {'text': 'Item publicado'},
        ],
      },
    ],
  },
};

class _Store implements PublishedLegalDocumentStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

class _UnusedProfileRepository extends Fake implements ProfileRepository {}

class _VehicleProfileController extends ProfileController {
  _VehicleProfileController() : super(_UnusedProfileRepository());

  @override
  Future<void> load() async {}

  @override
  Future<List<DriverVehicleDocumentItem>> getVehicleDocuments(
    String vehicleId,
  ) async => const [];
}

String _document(int version) => jsonEncode({
  'document': {..._published['document']!, 'version': version},
});

PublishedLegalDocumentRepository _repo({
  required _Store store,
  required Future<http.Response> Function() response,
  String endpoint = 'https://example.test/api/',
  String environment = 'prod',
  LegalAudience audience = LegalAudience.driver,
}) => PublishedLegalDocumentRepository(
  api: PublishedLegalDocumentsApi(
    baseUrl: endpoint,
    audience: audience,
    clientFactory: () => MockClient((_) => response()),
  ),
  environment: environment,
  store: store,
);

void main() {
  test('usa rota pública por app e por tipo sem mandar token', () async {
    var calls = 0;
    final api = PublishedLegalDocumentsApi(
      baseUrl: 'https://example.test/api/v2/',
      audience: LegalAudience.driver,
      clientFactory:
          () => MockClient((request) async {
            calls++;
            expect(request.method, 'GET');
            expect(
              request.url.toString(),
              'https://example.test/api/v2/legal-documents/driver/usage-policy',
            );
            expect(
              request.headers.keys.map((key) => key.toLowerCase()),
              isNot(contains('authorization')),
            );
            expect(request.followRedirects, isFalse);
            return http.Response(jsonEncode(_published), 200);
          }),
    );
    expect(api.uriFor(PublishedLegalKind.terms).pathSegments.last, 'terms');
    final value = await api.fetch(PublishedLegalKind.usagePolicy);
    expect(value?.version, 2);
    expect(value?.blocks.first.runs.first.bold, true);
    expect(value?.blocks.first.runs.first.size, 21);
    expect(value?.blocks.first.runs.last.href?.host, 'example.com');
    expect(calls, 1);
  });

  test(
    'não confunde indisponibilidade, documento não publicado e resposta inválida',
    () async {
      PublishedLegalDocumentsApi forResponse(int status, String body) =>
          PublishedLegalDocumentsApi(
            baseUrl: 'https://example.test/api/',
            audience: LegalAudience.driver,
            clientFactory:
                () => MockClient((_) async => http.Response(body, status)),
          );
      expect(
        await forResponse(404, '').fetch(PublishedLegalKind.terms),
        isNull,
      );
      expect(
        await forResponse(
          200,
          '{"document":null}',
        ).fetch(PublishedLegalKind.terms),
        isNull,
      );
      await expectLater(
        forResponse(503, '').fetch(PublishedLegalKind.terms),
        throwsFormatException,
      );
      await expectLater(
        forResponse(200, '{"draft":{}}').fetch(PublishedLegalKind.terms),
        throwsFormatException,
      );
      await expectLater(
        forResponse(200, 'x' * (97 * 1024)).fetch(PublishedLegalKind.terms),
        throwsFormatException,
      );
    },
  );

  test('não abre ligações não HTTPS', () {
    final run = PublishedLegalRun.fromJson({
      'text': 'Exemplo',
      'href': 'http://example.com',
    });
    expect(run.href, isNull);
  });

  testWidgets('exibe a versão e a formatação publicada', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublishedLegalDocumentScreen(
          title: 'Política de Uso',
          load:
              () async =>
                  PublishedLegalVersion.fromJson(_published['document']),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Revisão técnica 2'), findsOneWidget);
    final rows =
        tester.widgetList<SelectableText>(find.byType(SelectableText)).toList();
    final children = rows.first.textSpan!.children!.cast<TextSpan>();
    expect(rows.first.textAlign, TextAlign.center);
    expect(children.first.text, 'Teste documento');
    expect(children.first.style?.fontWeight, FontWeight.bold);
    expect(children.first.style?.fontFamily, 'serif');
    expect(children.last.style?.fontStyle, FontStyle.italic);
    expect(children.last.recognizer, isNotNull);
    expect(rows.last.textSpan?.toPlainText(), '1.  Item publicado');
  });

  testWidgets(
    'termos sem publicação mostram indisponibilidade e permitem tentar de novo',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PublishedLegalDocumentScreen(
            title: 'Termos de uso',
            load: () async {
              if (++calls == 1) throw const FormatException();
              return PublishedLegalVersion.fromJson(_published['document']);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Este documento não está disponível agora.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(
        find.text('Este documento não está disponível agora.'),
        findsNothing,
      );
      expect(find.textContaining('Revisão técnica 2'), findsOneWidget);
    },
  );

  testWidgets('política sem versão não exibe termos ou privacidade no lugar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublishedLegalDocumentScreen(
          title: 'Política de Uso',
          load: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Este documento não está disponível agora.'),
      findsOneWidget,
    );
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });
  testWidgets(
    'a tela usada em produção consulta os termos e a política do próprio app',
    (tester) async {
      final paths = <String>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(home: const TermsOfUseScreen(key: ValueKey("terms"))),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Revisão técnica 2'), findsOneWidget);
          await tester.pumpWidget(
            MaterialApp(
              home: const TermsOfUseScreen(
                key: ValueKey("usage-policy"),
                usagePolicy: true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Revisão técnica 2'), findsOneWidget);
        },
        () => MockClient((request) async {
          paths.add(request.url.path);
          return http.Response(jsonEncode(_published), 200);
        }),
      );
      expect(paths, [
        '/api/v2/legal-documents/driver/terms',
        '/api/v2/legal-documents/driver/usage-policy',
      ]);
    },
  );
  test(
    'reabre cópia válida após falha e protege escopo e bytes persistidos',
    () async {
      final store = _Store();
      const terms = PublishedLegalKind.terms;
      Future<http.Response> offline() async =>
          throw TimeoutException('offline');
      final online = _repo(
        store: store,
        response: () async => http.Response(_document(2), 200),
      );
      expect((await online.load(terms))?.isCached, isFalse);
      // New repository/backend wrapper, not the original in-memory model.
      final rebootedStore = _Store()..values.addAll(store.values);
      final reopened = _repo(store: rebootedStore, response: offline);
      final restored = await reopened.load(terms);
      expect(restored?.isCached, isTrue);
      expect(restored?.version, 2);
      expect(restored?.publishedAt, DateTime.utc(2026, 12, 12, 10));
      expect(
        restored?.blocks.first.runs.last.href.toString(),
        'https://example.com/info',
      );

      final original = Map<String, String>.of(rebootedStore.values);
      for (final response in [
        http.Response('unavailable', 503),
        http.Response('{"document":null}', 200),
        http.Response('{"draft":{"version":99}}', 200),
        http.Response('not JSON', 200),
      ]) {
        expect(
          (await _repo(
            store: rebootedStore,
            response: () async => response,
          ).load(terms))?.version,
          2,
        );
        expect(rebootedStore.values, original);
      }

      expect(await reopened.load(PublishedLegalKind.usagePolicy), isNull);
      expect(
        await _repo(
          store: rebootedStore,
          response: offline,
          environment: 'dev',
        ).load(terms),
        isNull,
      );
      expect(
        await _repo(
          store: rebootedStore,
          response: offline,
          endpoint: 'https://other.test/api/',
        ).load(terms),
        isNull,
      );
      expect(
        await _repo(
          store: rebootedStore,
          response: offline,
          audience: LegalAudience.passenger,
        ).load(terms),
        isNull,
      );

      final key = rebootedStore.values.keys.single;
      final serialized =
          jsonDecode(rebootedStore.values[key]!) as Map<String, dynamic>;
      rebootedStore.values[key] = jsonEncode({
        ...serialized,
        'scope': 'not this document',
      });
      expect(await reopened.load(terms), isNull);
      rebootedStore.values[key] = 'corrupt';
      expect(await reopened.load(terms), isNull);
      expect(
        (await _repo(
          store: rebootedStore,
          response: () async => http.Response(_document(3), 200),
        ).load(terms))?.version,
        3,
      );
      expect((await reopened.load(terms))?.version, 3);
    },
  );

  test(
    'uma resposta antiga atrasada não sobrescreve uma publicação mais nova',
    () async {
      final store = _Store();
      const terms = PublishedLegalKind.terms;
      final slowResponse = Completer<http.Response>();
      final slow = _repo(
        store: store,
        response: () => slowResponse.future,
      ).load(terms);
      final current = await _repo(
        store: store,
        response: () async => http.Response(_document(8), 200),
      ).load(terms);
      expect(current?.version, 8);
      slowResponse.complete(http.Response(_document(7), 200));
      final previous = await slow;
      expect(previous?.version, 8);
      expect(previous?.isCached, isTrue);
      final cached = await _repo(
        store: store,
        response: () async => http.Response('', 503),
      ).load(terms);
      expect(cached?.version, 8);
      final inconsistent = _document(
        8,
      ).replaceFirst('Teste documento', 'Mesmo número, outro texto');
      final mismatch = await _repo(
        store: store,
        response: () async => http.Response(inconsistent, 200),
      ).load(terms);
      expect(mismatch?.isCached, isTrue);
      expect(mismatch?.blocks.first.runs.first.text, 'Teste documento');
    },
  );

  testWidgets(
    'mostra aviso da cópia offline, data e retry que atualiza o texto',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PublishedLegalDocumentScreen(
            title: 'Política de Uso',
            load: () async {
              final version = PublishedLegalVersion.fromJson(
                (jsonDecode(_document(++calls)) as Map)['document'],
              );
              return calls == 1 ? version.asCached() : version;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Revisão técnica 1 · Publicado em'),
        findsOneWidget,
      );
      expect(find.textContaining('Cópia salva no aparelho'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Revisão técnica 2 · Publicado em'),
        findsOneWidget,
      );
      expect(find.textContaining('Cópia salva no aparelho'), findsNothing);
    },
  );

  testWidgets(
    'o aviso antes do envio do CRLV dá acesso aos termos do Motorista',
    (tester) async {
      final paths = <String>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                profileControllerProvider.overrideWith(
                  (ref) => _VehicleProfileController(),
                ),
              ],
              child: const MaterialApp(
                home: ProfileVehicleDocumentScreen(
                  vehicle: DriverProfileVehicle(
                    id: 'vehicle-test',
                    manufacturer: 'Teste',
                    modelName: 'Sintético',
                    vehiclePlate: 'TEST',
                    color: 'Preto',
                    vehicleType: 'CAR',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final entry = find.text('Ler Termos de Uso');
          await tester.scrollUntilVisible(entry, 250);
          await tester.tap(entry);
          await tester.pumpAndSettle();
          expect(find.textContaining('Revisão técnica 2'), findsOneWidget);
        },
        () => MockClient((request) async {
          paths.add(request.url.path);
          return http.Response(_document(2), 200);
        }),
      );
      expect(paths, ['/api/v2/legal-documents/driver/terms']);
    },
  );
  testWidgets(
    'telas do Motorista usam termos driver e política comum all separadamente',
    (tester) async {
      final store = _Store();
      final routes = <String>[];
      var isOffline = false;
      PublishedLegalDocumentRepository repo() =>
          PublishedLegalDocumentRepository(
            api: PublishedLegalDocumentsApi(
              baseUrl: 'https://example.test/api/',
              audience: LegalAudience.driver,
              clientFactory:
                  () => MockClient((request) async {
                    expect(
                      request.headers.keys.map((h) => h.toLowerCase()),
                      isNot(contains('authorization')),
                    );
                    expect(
                      request.headers.keys.map((h) => h.toLowerCase()),
                      isNot(contains('cookie')),
                    );
                    routes.add(request.url.path);
                    if (isOffline) {
                      return http.Response('Indisponível fictício', 503);
                    }
                    if (request.url.path.endsWith('/driver/terms')) {
                      return http.Response(
                        _document(7).replaceFirst(
                          'Teste documento',
                          'Termos do motorista fictício',
                        ),
                        200,
                        headers: {
                          'content-type': 'application/json; charset=utf-8',
                        },
                      );
                    }
                    if (request.url.path.endsWith('/all/privacy-policy')) {
                      return http.Response(
                        _document(4).replaceFirst(
                          'Teste documento',
                          'Privacidade comum fictícia',
                        ),
                        200,
                        headers: {
                          'content-type': 'application/json; charset=utf-8',
                        },
                      );
                    }
                    return http.Response('{"document":null}', 200);
                  }),
            ),
            environment: 'prod',
            store: store,
          );

      await tester.pumpWidget(
        MaterialApp(home: TermsOfUseScreen(repositoryFactory: repo)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Revisão técnica 7 · Publicado em'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Termos do motorista fictício', findRichText: true),
        findsOneWidget,
      );
      await tester.pumpWidget(
        MaterialApp(home: PrivacyPolicyScreen(repositoryFactory: repo)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Revisão técnica 4 · Publicado em'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Privacidade comum fictícia', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Termos do motorista fictício', findRichText: true),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      isOffline = true;
      await tester.pumpWidget(
        MaterialApp(home: PrivacyPolicyScreen(repositoryFactory: repo)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Cópia salva no aparelho'), findsOneWidget);
      expect(
        find.textContaining('Revisão técnica 4 · Publicado em'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Privacidade comum fictícia', findRichText: true),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TermsOfUseScreen(usagePolicy: true, repositoryFactory: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Este documento não está disponível agora.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Privacidade comum fictícia', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('Termos do motorista fictício', findRichText: true),
        findsNothing,
      );
      expect(routes, [
        '/api/v2/legal-documents/driver/terms',
        '/api/v2/legal-documents/all/privacy-policy',
        '/api/v2/legal-documents/all/privacy-policy',
        '/api/v2/legal-documents/driver/usage-policy',
      ]);
    },
  );

  testWidgets(
    'privacidade sem publicação ou cache não apresenta o texto legado como atual',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PrivacyPolicyScreen(
            repositoryFactory:
                () => _repo(
                  store: _Store(),
                  response: () async => http.Response('{"document":null}', 200),
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Política de Privacidade'), findsOneWidget);
      expect(
        find.text('Este documento não está disponível agora.'),
        findsOneWidget,
      );
      expect(find.textContaining('Publicado em'), findsNothing);
      expect(find.text('Política de Privacidade do TMJ Drive'), findsNothing);
    },
  );

  test(
    'política de uso não aparece diante de ausência publicada mesmo se houver cópia antiga',
    () async {
      const kind = PublishedLegalKind.usagePolicy;
      final store = _Store();
      expect(
        await _repo(
          store: store,
          response: () async => http.Response(_document(2), 200),
        ).load(kind),
        isNotNull,
      );
      final current = _repo(
        store: store,
        response: () async => http.Response('{"document":null}', 200),
      );
      expect(await current.load(kind), isNull);
    },
  );
}
