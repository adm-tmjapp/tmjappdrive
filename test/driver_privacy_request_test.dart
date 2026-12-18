import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';
import 'package:tmjappdrive/features/profile/presentation/screens/profile_security_screen.dart';

void main() {
  testWidgets('mostra retenção antes de abrir rascunho e não envia e-mail', (
    tester,
  ) async {
    Uri? draft;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ProfileSecurityScreen(
            security: const DriverProfileSecurity(
              privacyPolicyUrl: 'https://example.test',
              termsUrl: 'https://example.test',
              appVersion: 'QA',
            ),
            openPrivacyEmail: (uri) async {
              draft = uri;
              return true;
            },
          ),
        ),
      ),
    );
    final entry = find.text('Solicitar exclusão da conta');
    await tester.scrollUntilVisible(entry, 150);
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('alguns dados pessoais poderão ser mantidos'),
      findsOneWidget,
    );
    expect(draft, isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(draft, isNull);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir e-mail'));
    await tester.pumpAndSettle();
    expect(draft?.scheme, 'mailto');
    expect(draft?.path, 'privacidade@tmjapp.com.br');
    expect(draft?.queryParameters['subject'], contains('TMJ Motorista'));
    expect(draft?.queryParameters.containsKey('body'), isFalse);
  });
}
