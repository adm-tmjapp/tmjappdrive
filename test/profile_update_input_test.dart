import 'package:flutter_test/flutter_test.dart';
import 'package:tmjappdrive/features/profile/domain/profile_models.dart';

void main() {
  DriverProfileUpdateInput input(String? cpf) => DriverProfileUpdateInput(
    name: 'Motorista TMJ',
    email: 'motorista@tmjapp.com.br',
    phone: '(81) 99999-0000',
    cpf: cpf,
  );

  test('não envia CPF mascarado de volta para a API', () {
    expect(input(null).toJson().containsKey('cpf'), isFalse);
  });

  test('envia somente CPF completo quando ele está disponível', () {
    expect(input('12345678909').toJson()['cpf'], '12345678909');
  });
}
