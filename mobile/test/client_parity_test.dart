import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/maintenance_order.dart';
import 'package:toner_tecnico/models/paged_result.dart';
import 'package:toner_tecnico/models/service_ticket.dart';
import 'package:toner_tecnico/services/paging.dart';

ServiceTicket ticket(
  String id, {
  String description = 'La impresora no imprime',
  String status = 'Abierto',
  String priority = 'Media',
  String location = 'Sede Norte',
  String? serial,
}) => ServiceTicket.fromJson({
  'id': id,
  'clientLocationId': 'loc-$id',
  'clientLocationName': location,
  'clientId': 'c1',
  'clientName': 'Farmacia',
  'reportedByUserId': 'u1',
  'reportedByUserName': 'Ana',
  'description': description,
  'status': status,
  'priority': priority,
  'createdAt': '2026-11-01T10:00:00Z',
  'assetId': serial == null ? null : 'a-$id',
  'assetSerialNumber': serial,
  'assetBrandName': serial == null ? null : 'Ricoh',
  'assetModel': serial == null ? null : 'MP2552',
});

MaintenanceOrder order(
  String id, {
  String status = 'Pendiente',
  String serial = 'SN-1',
  String model = 'MP2552',
  String location = 'Sede Norte',
}) => MaintenanceOrder.fromJson({
  'id': id,
  'maintenanceScheduleId': 's-$id',
  'assetId': 'a-$id',
  'assetBrandName': 'Ricoh',
  'assetModel': model,
  'assetSerialNumber': serial,
  'status': status,
  'clientLocationName': location,
  'scheduledDate': '2026-12-01T00:00:00Z',
  'createdAt': '2026-11-01T00:00:00Z',
});

void main() {
  group('fetchAllPages', () {
    test('pide páginas hasta que el servidor dice que no hay más', () async {
      final requested = <int>[];
      final result = await fetchAllPages<int>((page, pageSize) async {
        requested.add(page);
        return PagedResult<int>(
          items: [page * 10, page * 10 + 1],
          pageSize: pageSize,
          hasMore: page < 3,
        );
      });

      expect(requested, [1, 2, 3]);
      expect(result, [10, 11, 20, 21, 30, 31]);
    });

    test('el tope de páginas evita un bucle infinito', () async {
      var calls = 0;
      await fetchAllPages<int>((page, pageSize) async {
        calls++;
        return PagedResult<int>(
          items: [page],
          pageSize: pageSize,
          hasMore: true,
        );
      }, maxPages: 4);

      expect(calls, 4);
    });
  });

  group('filterTickets', () {
    final tickets = [
      ticket('1', description: 'Atasco de papel', serial: 'SN-100'),
      ticket('2', status: 'EnProceso', priority: 'Alta', location: 'Sede Sur'),
      ticket('3', status: 'Resuelto', description: 'Cambio de tóner'),
    ];

    test('sin filtros devuelve todo', () {
      expect(filterTickets(tickets).length, 3);
    });

    test('busca por descripción, sede y serie sin distinguir mayúsculas', () {
      expect(filterTickets(tickets, search: 'ATASCO').map((t) => t.id), ['1']);
      expect(filterTickets(tickets, search: 'sede sur').map((t) => t.id), [
        '2',
      ]);
      expect(filterTickets(tickets, search: 'sn-100').map((t) => t.id), ['1']);
    });

    test('filtra por estado y prioridad, y los combina', () {
      expect(filterTickets(tickets, status: 'EnProceso').map((t) => t.id), [
        '2',
      ]);
      expect(filterTickets(tickets, priority: 'Alta').map((t) => t.id), ['2']);
      expect(
        filterTickets(tickets, status: 'EnProceso', priority: 'Media'),
        isEmpty,
      );
    });
  });

  group('filterClientOrders', () {
    final orders = [
      order('1', serial: 'SN-100'),
      order('2', status: 'Completada', model: 'SP8300', location: 'Sede Sur'),
    ];

    test('busca por serie, modelo, marca o sede', () {
      expect(filterClientOrders(orders, search: 'sn-100').map((o) => o.id), [
        '1',
      ]);
      expect(filterClientOrders(orders, search: 'sp8300').map((o) => o.id), [
        '2',
      ]);
      expect(filterClientOrders(orders, search: 'ricoh').length, 2);
      expect(filterClientOrders(orders, search: 'sede sur').map((o) => o.id), [
        '2',
      ]);
    });

    test('filtra por estado', () {
      expect(
        filterClientOrders(orders, status: 'Completada').map((o) => o.id),
        ['2'],
      );
      expect(filterClientOrders(orders, status: 'Cancelada'), isEmpty);
    });
  });
}
