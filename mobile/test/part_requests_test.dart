import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/inventory.dart';
import 'package:toner_tecnico/services/api_client.dart';
import 'package:toner_tecnico/services/inventory_api.dart';
import 'package:toner_tecnico/services/push_service.dart';
import 'package:toner_tecnico/widgets/blinking_dot.dart';
import 'package:toner_tecnico/widgets/clay_surface.dart';
import 'package:toner_tecnico/widgets/part_request_button.dart';

class _FakeApi implements InventoryApi {
  _FakeApi({this.error});

  final String? error;
  final sent = <(String, String?, String?)>[];

  @override
  Future<void> requestPart({
    required String itemId,
    String? assetId,
    String? clientLocationId,
    String? inventoryLocationId,
  }) async {
    if (error != null) throw ApiException(error!, statusCode: 409);
    sent.add((itemId, assetId, clientLocationId));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PartRequest _request(String id, String technicianId) =>
    PartRequest.fromJson({'id': id, 'technicianId': technicianId});

Widget _inTile(InventoryApi api, VoidCallback onSelect) => MaterialApp(
  home: Scaffold(
    body: ListTile(
      title: const Text('Fusor'),
      subtitle: PartRequestButton(
        api: api,
        itemId: 'i1',
        assetId: 'a1',
        canRequest: true,
        requested: false,
      ),
      onTap: onSelect,
    ),
  ),
);

void main() {
  test('canRequest/requested se leen y por defecto son falsos', () {
    final option = PartOption.fromJson({'itemId': 'i', 'canRequest': true});
    expect(option.canRequest, isTrue);
    expect(option.requested, isFalse);
    expect(option.markRequested().requested, isTrue);
    expect(option.markRequested().canRequest, isFalse);
    final item = VisitKitItem.fromJson({'itemId': 'i', 'requested': true});
    expect(item.requested, isTrue);
    expect(item.canRequest, isFalse);
  });

  test('los pedidos de técnicos fuera de la lista no se pierden', () {
    final grouped = groupPartRequests(
      [_request('1', 't1'), _request('2', 'fuera'), _request('3', 't1')],
      ['t1', 't2'],
    );
    expect(grouped.others.map((r) => r.id), ['2']);
    expect(grouped.byTechnician['t1']!.map((r) => r.id), ['1', '3']);
    expect(grouped.byTechnician['t2'], isNull);
  });

  test('el push de un pedido abre Técnicos', () {
    expect(
      pushTargetPath({'type': 'partrequest', 'id': 'x', 'event': 'requested'}),
      '/technicians',
    );
  });

  testWidgets('pedir no elige el ítem y muestra "Pedido enviado"', (t) async {
    final api = _FakeApi();
    var selected = false;
    await t.pumpWidget(_inTile(api, () => selected = true));

    await t.tap(find.text('Pedir repuesto'));
    await t.pumpAndSettle();

    expect(api.sent, [('i1', 'a1', null)]);
    expect(selected, isFalse);
    expect(find.text('Pedido enviado'), findsOneWidget);
    expect(find.text('Pedir repuesto'), findsNothing);
  });

  testWidgets('un 409 se muestra y se puede reintentar', (t) async {
    await t.pumpWidget(_inTile(_FakeApi(error: 'No hace falta.'), () {}));

    await t.tap(find.text('Pedir repuesto'));
    await t.pumpAndSettle();

    expect(find.text('No hace falta.'), findsOneWidget);
    expect(find.text('Pedir repuesto'), findsOneWidget);
  });

  testWidgets('un ListTile dentro de una tarjeta clay no lanza el aviso', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClaySurface(child: ListTile(title: Text('x'))),
        ),
      ),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('el punto parpadea, salvo con reducir movimiento', (t) async {
    Widget app(bool reduce) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: const BlinkingDot(),
      ),
    );

    await t.pumpWidget(app(false));
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpWidget(app(true));
    await t.pump();
    expect(t.hasRunningAnimations, isFalse);
  });
}
