import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/features/dashboard/presentation/widgets/passenger_ride_avatar.dart';

Widget _subject(String? url) => MaterialApp(
  home: Center(
    child: PassengerRideAvatar(photoUrl: url, borderColor: Colors.pink),
  ),
);

void main() {
  testWidgets('mostra ícone quando o passageiro não tem foto', (tester) async {
    await tester.pumpWidget(_subject(null));
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('mantém o avatar utilizável quando a foto falha', (tester) async {
    // O HTTP de teste do Flutter devolve 400, sem contactar servidor externo.
    await tester.pumpWidget(_subject('https://example.invalid/passageiro.jpg'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
