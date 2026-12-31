import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/inventory.dart';
import 'package:toner_tecnico/models/paged_result.dart';
import 'package:toner_tecnico/services/inventory_api.dart';
import 'package:toner_tecnico/widgets/part_picker_sheet.dart';

VisitKitItem _item(String id, int quantity, int stock, {int? gramsPerBag}) =>
    VisitKitItem(
      itemId: id,
      itemName: id,
      category: 'Repuesto',
      groupName: 'g',
      quantity: quantity,
      stock: stock,
      gramsPerBag: gramsPerBag,
    );

PartOption _option(String id, int stock, {bool canRequest = false}) =>
    PartOption(
      itemId: id,
      name: id,
      category: 'Repuesto',
      stock: stock,
      canRequest: canRequest,
    );

class _FakeApi implements InventoryApi {
  final sent = <String>[];

  @override
  Future<PagedResult<PartOption>> searchParts({
    String? assetId,
    String? clientLocationId,
    String? search,
    String? category,
    int page = 1,
    int pageSize = 30,
  }) async => PagedResult(
    items: [_option('Fusor', 0, canRequest: true)],
    pageSize: pageSize,
    hasMore: false,
  );

  @override
  Future<void> requestPart({
    required String itemId,
    String? assetId,
    String? clientLocationId,
    String? inventoryLocationId,
  }) async => sent.add(itemId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('sin saldo no se marca ni se agrega, y no bloquea el cierre', () {
    final s = PartsSelection()
      ..setKit(
        VisitKit(
          items: [
            _item('agotado', 1, 0),
            _item('revelador', 500, 300, gramsPerBag: 500),
          ],
        ),
      );
    s.toggle('agotado', true);
    s.toggle('revelador', true);
    expect(s.addExtra(_option('otro', 0)), isFalse);
    expect(s.toUsedParts(), isEmpty);
    expect(s.shortages, isEmpty);
  });

  test('la cantidad no pasa del saldo, sumando kit y repuestos', () {
    final s = PartsSelection()..setKit(VisitKit(items: [_item('a', 2, 3)]));
    expect(s.addExtra(_option('a', 3)), isTrue);
    expect(s.addExtra(_option('a', 3)), isFalse);
    s.setQuantity('a', 5);
    s.setExtraQuantity('a', 5);
    expect(s.toUsedParts().single.quantity, 3);
  });

  test('si el saldo baja, queda corto hasta quitar la pieza o reponer', () {
    final s = PartsSelection()
      ..setKit(
        VisitKit(items: [_item('revelador', 500, 600, gramsPerBag: 500)]),
      )
      ..addExtra(_option('x', 2), quantity: 2);

    s.refreshKit(
      VisitKit(items: [_item('revelador', 500, 400, gramsPerBag: 500)]),
    );
    s.updateExtra(_option('x', 1));
    expect(s.shortages, ['revelador', 'x']);

    s.toggle('revelador', false);
    s.updateExtra(_option('x', 2));
    expect(s.shortages, isEmpty);
  });

  testWidgets('un ítem sin stock no se elige, pero sí se puede pedir', (
    t,
  ) async {
    final api = _FakeApi();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PartPickerSheet(api: api)),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('Sin stock'), findsOneWidget);
    await t.tap(find.text('Fusor'));
    await t.pumpAndSettle();
    expect(find.byType(PartPickerSheet), findsOneWidget);

    await t.tap(find.text('Pedir repuesto'));
    await t.pumpAndSettle();
    expect(api.sent, ['Fusor']);
    expect(find.text('Pedido enviado'), findsOneWidget);
  });
}
