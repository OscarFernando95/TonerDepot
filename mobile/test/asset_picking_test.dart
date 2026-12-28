import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/asset.dart';
import 'package:toner_tecnico/models/asset_picking.dart';

void main() {
  Asset asset(String serial, String? client, String? city) => Asset.fromJson({
    'id': serial,
    'assetModelId': 'm',
    'assetBrandName': 'Ricoh',
    'model': 'MP 2555',
    'serialNumber': serial,
    'type': 'Impresora',
    'lifecycleStatus': 'Instalado',
    'currentClientName': client,
    'cityName': city,
    'createdAt': '2026-01-01T00:00:00Z',
  });

  final assets = [
    asset('A1', 'Beta', 'Bogotá'),
    asset('A2', 'Acme', 'Cali'),
    asset('A3', 'Acme', 'Bogotá'),
    asset('A4', null, null),
  ];

  List<String> serials(List<Asset> list) => [
    for (final a in list) a.serialNumber,
  ];

  test('filtra por ciudad, cliente y texto sin tildes', () {
    expect(serials(AssetPicking.filter(assets, city: 'Bogotá')), ['A3', 'A1']);
    expect(
      serials(AssetPicking.filter(assets, city: 'Bogotá', client: 'Acme')),
      ['A3'],
    );
    expect(serials(AssetPicking.filter(assets, query: 'acme bogota')), ['A3']);
  });

  test('cuenta por opción e incluye los que no tienen cliente', () {
    expect(AssetPicking.options(assets, AssetPicking.clientOf), [
      ('Acme', 2),
      ('Beta', 1),
      (AssetPicking.noClient, 1),
    ]);
  });
}
