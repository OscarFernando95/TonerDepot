import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/meter_reading_asset.dart';

MeterReadingAsset _asset(Map<String, dynamic> extra) =>
    MeterReadingAsset.fromJson({
      'assetId': 'a1',
      'assetBrandName': 'Ricoh',
      'model': 'MP2554',
      'serialNumber': 'S1',
      ...extra,
    });

void main() {
  test('sin tóner registrado no hay fecha', () {
    expect(_asset({}).lastTonerDateLabel, isNull);
  });

  test('la fecha sale en español corto y distingue quién lo dejó', () {
    final changed = _asset({
      'lastTonerAt': '2026-12-12T15:00:00Z',
      'lastTonerDeliveredToUser': false,
      'lastTonerItemName': 'Toner MP2552',
    });
    expect(changed.lastTonerDateLabel, '12 dic 2026');
    expect(changed.lastTonerDeliveryLabel, 'Lo cambió el técnico');
    expect(changed.lastTonerItemName, 'Toner MP2552');

    final left = _asset({
      'lastTonerAt': '2026-01-03T15:00:00Z',
      'lastTonerDeliveredToUser': true,
    });
    expect(left.lastTonerDateLabel, '3 ene 2026');
    expect(
      left.lastTonerDeliveryLabel,
      'Se dejó al usuario para que lo cambie',
    );
  });

  test('un registro viejo sin dato se toma como cambiado por el técnico', () {
    final old = _asset({'lastTonerAt': '2026-05-05T15:00:00Z'});
    expect(old.lastTonerDeliveredToUser, isNull);
    expect(old.lastTonerDeliveryLabel, 'Lo cambió el técnico');
  });
}
