import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/utils/duration_label.dart';

void main() {
  final start = DateTime(2026, 12, 1, 8);

  String? of(Duration d) => formatDuration(start, start.add(d));

  test('días, horas y minutos con plural', () {
    expect(
      of(const Duration(days: 2, hours: 3, minutes: 30)),
      '2 días, 3 horas y 30 minutos',
    );
    expect(of(const Duration(days: 1, hours: 1)), '1 día y 1 hora');
    expect(of(const Duration(hours: 8)), '8 horas');
    expect(of(const Duration(minutes: 1)), '1 minuto');
  });

  test('fin igual o anterior al inicio no tiene duración', () {
    expect(of(Duration.zero), isNull);
    expect(of(const Duration(hours: -2)), isNull);
  });
}
