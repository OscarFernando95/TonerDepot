import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/counter_rules.dart';

void main() {
  test('solo marca un valor menor al último', () {
    expect(isCounterBelowLast('99', 100), isTrue);
    expect(isCounterBelowLast('100', 100.0), isFalse);
    expect(isCounterBelowLast('5', null), isFalse);
    expect(isCounterBelowLast('', 100), isFalse);
  });

  test('arma los textos', () {
    expect(lastCounterText(100.0), 'Último contador registrado: 100');
    expect(lastCounterText(null), 'Sin contador registrado');
    expect(counterError('99', 100), contains('100'));
    expect(counterError('101', 100), isNull);
  });
}
