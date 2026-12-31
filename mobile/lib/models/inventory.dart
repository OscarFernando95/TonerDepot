import 'package:flutter/foundation.dart';

import 'service_ticket.dart';

/// Espejos de VisitKitDto / VisitKitItemDto / PartOptionDto / TonerEntryDto / UsedPartRequest
/// (backend/src/Toner.Application/Inventory/Dtos/InventoryDtos.cs, sección "Consumo en visitas y tóner").
/// El parseo tolera campos opcionales ausentes.

/// Pieza usada en una visita: viaja en `parts` del check-out.
class UsedPart {
  const UsedPart({required this.itemId, required this.quantity});

  final String itemId;
  final int quantity;

  Map<String, dynamic> toJson() => {'itemId': itemId, 'quantity': quantity};

  @override
  bool operator ==(Object other) =>
      other is UsedPart && other.itemId == itemId && other.quantity == quantity;

  @override
  int get hashCode => Object.hash(itemId, quantity);
}

class VisitKitItem {
  const VisitKitItem({
    required this.itemId,
    required this.itemName,
    required this.category,
    required this.groupName,
    required this.quantity,
    required this.stock,
    this.gramsPerBag,
    this.canRequest = false,
    this.requested = false,
  });

  final String itemId;
  final String itemName;
  final String category;
  final String groupName;

  /// Cantidad por defecto del kit. Para un revelador son los gramos por cambio, fijados por el kit del modelo.
  final int quantity;

  /// Saldo en la ubicación de inventario de la zona del equipo (gramos si es revelador).
  final int stock;

  /// Solo revelador: gramos por bolsa. Su cantidad no se ajusta en el check-out.
  final int? gramsPerBag;

  bool get isRevealer => gramsPerBag != null;

  /// Solo para el técnico: stock bajo el mínimo (puede pedirlo) / ya tiene un pedido abierto.
  final bool canRequest;
  final bool requested;

  factory VisitKitItem.fromJson(Map<String, dynamic> json) => VisitKitItem(
    itemId: json['itemId'] as String,
    itemName: json['itemName'] as String? ?? '',
    category: json['category'] as String? ?? '',
    groupName: json['groupName'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    stock: (json['stock'] as num?)?.toInt() ?? 0,
    gramsPerBag: (json['gramsPerBag'] as num?)?.toInt(),
    canRequest: json['canRequest'] as bool? ?? false,
    requested: json['requested'] as bool? ?? false,
  );
}

class VisitKit {
  const VisitKit({
    this.assetId,
    this.locationId,
    this.locationName = '',
    this.usesMainWarehouse = false,
    this.items = const [],
  });

  final String? assetId;
  final String? locationId;
  final String locationName;

  /// El municipio del equipo no tiene zona (o no está catalogado): se descuenta de la bodega principal.
  final bool usesMainWarehouse;
  final List<VisitKitItem> items;

  factory VisitKit.fromJson(Map<String, dynamic> json) => VisitKit(
    assetId: json['assetId'] as String?,
    locationId: json['locationId'] as String?,
    locationName: json['locationName'] as String? ?? '',
    usesMainWarehouse: json['usesMainWarehouse'] as bool? ?? false,
    items: (json['items'] as List<dynamic>? ?? [])
        .map((e) => VisitKitItem.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  /// Piezas del kit agrupadas por `groupName`, respetando el orden de aparición. Es lógica pesada: quien la use
  /// en un widget debe cachearla (no llamarla por render).
  Map<String, List<VisitKitItem>> get itemsByGroup {
    final groups = <String, List<VisitKitItem>>{};
    for (final item in items) {
      groups.putIfAbsent(item.groupName, () => []).add(item);
    }
    return groups;
  }
}

class PartOption {
  const PartOption({
    required this.itemId,
    required this.name,
    required this.category,
    this.unit,
    required this.stock,
    this.canRequest = false,
    this.requested = false,
  });

  final String itemId;
  final String name;
  final bool canRequest;
  final bool requested;

  PartOption markRequested() => PartOption(
    itemId: itemId,
    name: name,
    category: category,
    unit: unit,
    stock: stock,
    requested: true,
  );

  /// ConsumibleBase | Repuesto | Toner
  final String category;
  final String? unit;
  final int stock;

  factory PartOption.fromJson(Map<String, dynamic> json) => PartOption(
    itemId: json['itemId'] as String,
    name: json['name'] as String? ?? '',
    category: json['category'] as String? ?? '',
    unit: json['unit'] as String?,
    stock: (json['stock'] as num?)?.toInt() ?? 0,
    canRequest: json['canRequest'] as bool? ?? false,
    requested: json['requested'] as bool? ?? false,
  );
}

/// Pedido abierto de un técnico (PartRequestDto): lo ve el staff.
class PartRequest {
  const PartRequest({
    required this.id,
    required this.technicianId,
    required this.technicianName,
    required this.itemId,
    required this.itemName,
    required this.locationName,
    required this.stockAtRequest,
    required this.createdAt,
  });

  final String id;
  final String technicianId;
  final String technicianName;
  final String itemId;
  final String itemName;
  final String locationName;
  final int stockAtRequest;
  final DateTime createdAt;

  factory PartRequest.fromJson(Map<String, dynamic> json) => PartRequest(
    id: json['id'] as String,
    technicianId: json['technicianId'] as String? ?? '',
    technicianName: json['technicianName'] as String? ?? '',
    itemId: json['itemId'] as String? ?? '',
    itemName: json['itemName'] as String? ?? '',
    locationName: json['locationName'] as String? ?? '',
    stockAtRequest: (json['stockAtRequest'] as num?)?.toInt() ?? 0,
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );
}

/// Reparte los pedidos entre los técnicos de la lista cargada; los de un técnico que no está en ella quedan en
/// `others` (se muestran arriba para que ninguno se pierda). Conserva el orden (más antiguos primero).
({List<PartRequest> others, Map<String, List<PartRequest>> byTechnician})
groupPartRequests(
  Iterable<PartRequest> requests,
  Iterable<String> technicianIds,
) {
  final known = technicianIds.toSet();
  final others = <PartRequest>[];
  final byTechnician = <String, List<PartRequest>>{};
  for (final r in requests) {
    if (known.contains(r.technicianId)) {
      byTechnician.putIfAbsent(r.technicianId, () => []).add(r);
    } else {
      others.add(r);
    }
  }
  return (others: others, byTechnician: byTechnician);
}

class TonerEntry {
  const TonerEntry({
    required this.movementId,
    required this.itemId,
    required this.itemName,
    required this.quantity,
    required this.occurredAt,
    this.counterValue,
    this.notes,
    this.registeredBy,
    this.stockWarning,
  });

  final String movementId;
  final String itemId;
  final String itemName;
  final int quantity;
  final DateTime occurredAt;
  final int? counterValue;
  final String? notes;
  final String? registeredBy;

  /// Si este registro dejó el stock de la zona en negativo.
  final String? stockWarning;

  factory TonerEntry.fromJson(Map<String, dynamic> json) => TonerEntry(
    movementId: json['movementId'] as String? ?? '',
    itemId: json['itemId'] as String? ?? '',
    itemName: json['itemName'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    occurredAt:
        DateTime.tryParse(json['occurredAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    counterValue: (json['counterValue'] as num?)?.toInt(),
    notes: json['notes'] as String?,
    registeredBy: json['registeredBy'] as String?,
    stockWarning: json['stockWarning'] as String?,
  );
}

/// Repuesto agregado a mano en el check-out (fuera del kit).
class ExtraPart {
  ExtraPart({
    required this.itemId,
    required this.name,
    required this.stock,
    this.category = '',
    this.quantity = 1,
    this.canRequest = false,
    this.requested = false,
    this.requiredQty = 0,
  });

  /// Cantidad mínima exigida por el personal en el ticket (0 = no es obligatoria): no se puede quitar ni bajar.
  int requiredQty;
  final String itemId;
  final String name;
  int stock;
  final String category;
  int quantity;
  bool canRequest;
  bool requested;
}

/// Categoría de inventario que obliga a registrar el contador al resolver (cambio o entrega de tóner).
const tonerCategory = 'Toner';

/// Suma las cantidades de las piezas repetidas (mismo `itemId`) y descarta las de cantidad <= 0. Conserva el
/// orden de primera aparición.
List<UsedPart> mergeUsedParts(Iterable<UsedPart> parts) {
  final totals = <String, int>{};
  for (final p in parts) {
    if (p.quantity <= 0) continue;
    totals.update(p.itemId, (q) => q + p.quantity, ifAbsent: () => p.quantity);
  }
  return [
    for (final e in totals.entries) UsedPart(itemId: e.key, quantity: e.value),
  ];
}

/// Cuándo se entregó/cambió el tóner. Sin fecha elegida, o si es hoy: el momento del registro. Un día pasado
/// conserva la hora actual (el selector solo da fecha). Siempre en UTC para el backend.
DateTime resolveTonerOccurredAt(DateTime? picked, DateTime now) {
  if (picked == null ||
      (picked.year == now.year &&
          picked.month == now.month &&
          picked.day == now.day)) {
    return now.toUtc();
  }
  return DateTime(
    picked.year,
    picked.month,
    picked.day,
    now.hour,
    now.minute,
  ).toUtc();
}

/// Regla pura: ¿alguna de las categorías de las piezas enviadas es Toner?
bool partsIncludeToner({
  Iterable<String> kitCategories = const [],
  Iterable<String> extraCategories = const [],
}) => [...kitCategories, ...extraCategories].contains(tonerCategory);

/// Selección de "Piezas cambiadas" del check-out: el kit base (todo marcado por defecto, con su cantidad
/// editable) más los repuestos extra. No se puede usar más de lo que hay en la zona (el servidor lo rechaza): lo sin
/// saldo no se marca ni se agrega, y si el saldo baja después, [shortages] bloquea el check-out. `toUsedParts`
/// produce la lista para `parts`.
class PartsSelection extends ChangeNotifier {
  VisitKit? _kit;
  final Map<String, bool> _checked = {};
  final Map<String, int> _quantities = {};
  final List<ExtraPart> _extras = [];
  // Ítems pedidos desde esta hoja: el kit y los extras ya cargados no vuelven a ofrecer el botón.
  final Set<String> _requested = {};

  bool wasRequested(String itemId) => _requested.contains(itemId);

  void markRequested(String itemId) {
    if (_requested.add(itemId)) notifyListeners();
  }

  VisitKit? get kit => _kit;
  List<ExtraPart> get extras => List.unmodifiable(_extras);

  /// Carga el kit: marcado lo que tiene saldo, con la cantidad por defecto recortada a ese saldo. El revelador no se
  /// recorta (su gramaje lo fija el kit): sin los gramos completos queda sin marcar.
  void setKit(VisitKit kit) {
    _kit = kit;
    _checked.clear();
    _quantities.clear();
    for (final item in kit.items) {
      _quantities[item.itemId] = item.quantity;
      toggle(item.itemId, true);
    }
    notifyListeners();
  }

  /// Saldos recién consultados del mismo kit: conserva lo que el técnico marcó y las cantidades.
  void refreshKit(VisitKit kit) {
    _kit = kit;
    for (final item in kit.items) {
      _quantities.putIfAbsent(item.itemId, () => item.quantity);
    }
    notifyListeners();
  }

  /// Saldo recién consultado de un repuesto agregado.
  void updateExtra(PartOption option) {
    for (final e in _extras) {
      if (e.itemId != option.itemId) continue;
      e.stock = option.stock;
      e.canRequest = option.canRequest;
      e.requested = option.requested;
    }
    notifyListeners();
  }

  VisitKitItem? _kitItem(String itemId) {
    for (final item in _kit?.items ?? const <VisitKitItem>[]) {
      if (item.itemId == itemId) return item;
    }
    return null;
  }

  int _extraQuantity(String itemId) => _extras
      .where((e) => e.itemId == itemId)
      .fold(0, (sum, e) => sum + e.quantity);

  int _kitQuantity(String itemId) => isChecked(itemId) ? quantityOf(itemId) : 0;

  /// Lo que se descontaría de un ítem (kit + repuestos agregados).
  int totalOf(String itemId) => _kitQuantity(itemId) + _extraQuantity(itemId);

  /// Tope de la línea del kit: el saldo menos lo que ya va como repuesto agregado.
  int maxKitQuantity(VisitKitItem item) =>
      item.stock - _extraQuantity(item.itemId);

  /// Tope del repuesto agregado: el saldo menos lo que ya va en el kit.
  int maxExtraQuantity(ExtraPart extra) =>
      extra.stock - _kitQuantity(extra.itemId);

  bool canCheck(VisitKitItem item) =>
      maxKitQuantity(item) >= (item.isRevealer ? item.quantity : 1);

  final Map<String, int> _required = {};

  /// Cantidad exigida por el personal para el ítem (0 si no es obligatorio).
  int requiredOf(String itemId) => _required[itemId] ?? 0;

  /// Aplica las piezas obligatorias del ticket: las del kit quedan marcadas y bloqueadas, las ya agregadas como
  /// repuesto se bloquean. Devuelve las que faltan por agregar (con [addRequiredExtra]). Con lista vacía se liberan.
  List<RequiredPart> setRequired(List<RequiredPart> required) {
    _required
      ..clear()
      ..addEntries(required.map((r) => MapEntry(r.itemId, r.quantity)));
    final missing = <RequiredPart>[];
    for (final e in _extras) {
      e.requiredQty = requiredOf(e.itemId);
      if (e.requiredQty > e.quantity) e.quantity = e.requiredQty;
    }
    for (final r in required) {
      if (_kitItem(r.itemId) != null) {
        _checked[r.itemId] = true;
        if (quantityOf(r.itemId) < r.quantity) {
          _quantities[r.itemId] = r.quantity;
        }
      } else if (!_extras.any((e) => e.itemId == r.itemId)) {
        missing.add(r);
      }
    }
    notifyListeners();
    return missing;
  }

  /// Agrega una pieza obligatoria aunque no haya saldo: el faltante bloquea el cierre y se muestra al técnico.
  void addRequiredExtra(RequiredPart required, PartOption? option) {
    if (_extras.any((e) => e.itemId == required.itemId)) return;
    _extras.add(
      ExtraPart(
        itemId: required.itemId,
        name: required.itemName,
        stock: option?.stock ?? 0,
        category: option?.category ?? '',
        quantity: required.quantity,
        canRequest: option?.canRequest ?? false,
        requested: option?.requested ?? false,
        requiredQty: required.quantity,
      ),
    );
    notifyListeners();
  }

  bool isChecked(String itemId) => _checked[itemId] ?? false;

  int quantityOf(String itemId) => _quantities[itemId] ?? 0;

  void toggle(String itemId, bool value) {
    if (!value && requiredOf(itemId) > 0) return;
    final item = _kitItem(itemId);
    if (value && item != null) {
      if (!canCheck(item)) return;
      final max = maxKitQuantity(item);
      if (!item.isRevealer && quantityOf(itemId) > max) {
        _quantities[itemId] = max;
      }
    }
    _checked[itemId] = value;
    notifyListeners();
  }

  void setQuantity(String itemId, int quantity) {
    final item = _kitItem(itemId);
    if (item != null) quantity = _cap(quantity, maxKitQuantity(item));
    final min = requiredOf(itemId) > 0 ? requiredOf(itemId) : 1;
    _quantities[itemId] = quantity < min ? min : quantity;
    notifyListeners();
  }

  static int _cap(int quantity, int max) => quantity > max ? max : quantity;

  /// Devuelve false (y no agrega nada) si el saldo no alcanza.
  bool addExtra(PartOption option, {int quantity = 1}) {
    if (option.stock - totalOf(option.itemId) < quantity) return false;
    for (final e in _extras) {
      if (e.itemId == option.itemId) {
        e.stock = option.stock;
        e.quantity += quantity;
        notifyListeners();
        return true;
      }
    }
    _extras.add(
      ExtraPart(
        itemId: option.itemId,
        name: option.name,
        stock: option.stock,
        category: option.category,
        quantity: quantity,
        canRequest: option.canRequest,
        requested: option.requested,
      ),
    );
    notifyListeners();
    return true;
  }

  void setExtraQuantity(String itemId, int quantity) {
    for (final e in _extras) {
      if (e.itemId != itemId) continue;
      final capped = _cap(quantity, maxExtraQuantity(e));
      final min = e.requiredQty > 0 ? e.requiredQty : 1;
      e.quantity = capped < min ? min : capped;
    }
    notifyListeners();
  }

  void removeExtra(String itemId) {
    _extras.removeWhere((e) => e.itemId == itemId && e.requiredQty == 0);
    notifyListeners();
  }

  /// ¿La pieza marcada supera el saldo de la zona?
  bool kitItemShort(VisitKitItem item) =>
      isChecked(item.itemId) && item.stock < totalOf(item.itemId);

  /// Nombres de las piezas seleccionadas que ya no alcanzan: mientras haya alguna no se puede cerrar la visita.
  List<String> get shortages => {
    for (final item in _kit?.items ?? const <VisitKitItem>[])
      if (kitItemShort(item)) item.itemName,
    for (final e in _extras)
      if (e.stock < totalOf(e.itemId)) e.name,
  }.toList();

  /// ¿Entre las piezas que se enviarían hay al menos un ítem de categoría Toner? (kit marcado o repuesto agregado).
  bool get includesToner => partsIncludeToner(
    kitCategories: [
      for (final item in _kit?.items ?? const <VisitKitItem>[])
        if (isChecked(item.itemId) && quantityOf(item.itemId) > 0)
          item.category,
    ],
    extraCategories: [
      for (final e in _extras)
        if (e.quantity > 0) e.category,
    ],
  );

  /// Piezas del kit marcadas + extras, fusionando repetidas (suma de cantidades).
  List<UsedPart> toUsedParts() {
    final kitParts = [
      for (final item in _kit?.items ?? const <VisitKitItem>[])
        if (isChecked(item.itemId))
          UsedPart(itemId: item.itemId, quantity: quantityOf(item.itemId)),
    ];
    final extraParts = [
      for (final e in _extras) UsedPart(itemId: e.itemId, quantity: e.quantity),
    ];
    return mergeUsedParts([...kitParts, ...extraParts]);
  }
}
