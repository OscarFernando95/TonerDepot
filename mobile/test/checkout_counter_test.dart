import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/inventory.dart';
import 'package:toner_tecnico/widgets/checkout_sheet.dart';

void main() {
  group('checkoutRequiresCounter', () {
    bool r({
      bool resolved = true,
      bool order = false,
      bool inst = false,
      bool toner = false,
    }) => checkoutRequiresCounter(
      resolved: resolved,
      hasOrder: order,
      hasInstallation: inst,
      includesToner: toner,
    );

    test('ticket sin tóner: opcional; con tóner: obligatorio', () {
      expect(r(), isFalse);
      expect(r(toner: true), isTrue);
    });

    test('orden e instalación resueltas siempre lo exigen', () {
      expect(r(order: true), isTrue);
      expect(r(inst: true), isTrue);
    });

    test('con pausa no se exige nada, ni con tóner', () {
      expect(r(resolved: false, toner: true), isFalse);
      expect(r(resolved: false, order: true), isFalse);
      expect(r(resolved: false, inst: true), isFalse);
    });
  });

  test('checkoutRequiresCounterPhoto: orden e instalación al resolver', () {
    bool r(bool resolved, bool o, bool i) => checkoutRequiresCounterPhoto(
      resolved: resolved,
      hasOrder: o,
      hasInstallation: i,
    );
    expect(r(true, true, false), isTrue);
    expect(r(true, false, true), isTrue);
    expect(r(true, false, false), isFalse);
    expect(r(false, true, false), isFalse);
    expect(r(false, false, true), isFalse);
  });

  test('checkoutRequiresCounterPhoto: ticket con contrato exige foto si hay lectura', () {
    bool t({
      required bool contracted,
      required bool counter,
      bool resolved = true,
    }) => checkoutRequiresCounterPhoto(
      resolved: resolved,
      hasOrder: false,
      hasInstallation: false,
      contractedTicket: contracted,
      hasCounterValue: counter,
    );
    expect(t(contracted: true, counter: true), isTrue);
    // También al pausar: el servidor la pide con la lectura aunque el cierre sea parcial.
    expect(t(contracted: true, counter: true, resolved: false), isTrue);
    expect(t(contracted: true, counter: false), isFalse);
    expect(t(contracted: false, counter: true), isFalse);
  });

  group('partsIncludeToner / PartsSelection.includesToner', () {
    test('función pura', () {
      expect(partsIncludeToner(), isFalse);
      expect(partsIncludeToner(kitCategories: ['Repuesto']), isFalse);
      expect(partsIncludeToner(extraCategories: ['Toner']), isTrue);
      expect(
        partsIncludeToner(kitCategories: ['Toner'], extraCategories: ['x']),
        isTrue,
      );
    });

    VisitKit kit() => const VisitKit(
      items: [
        VisitKitItem(
          itemId: 'toner1',
          itemName: 'Tóner negro',
          category: 'Toner',
          groupName: 'Tóner',
          quantity: 1,
          stock: 5,
        ),
        VisitKitItem(
          itemId: 'fusor',
          itemName: 'Fusor',
          category: 'ConsumibleBase',
          groupName: 'Otros',
          quantity: 1,
          stock: 5,
        ),
      ],
    );

    test('kit con tóner marcado; desmarcado deja de contar', () {
      final s = PartsSelection()..setKit(kit());
      expect(s.includesToner, isTrue);
      s.toggle('toner1', false);
      expect(s.includesToner, isFalse);
    });

    test('repuesto agregado de categoría Toner cuenta; quitarlo no', () {
      final s = PartsSelection();
      expect(s.includesToner, isFalse);
      s.addExtra(
        const PartOption(
          itemId: 't2',
          name: 'Tóner cyan',
          category: 'Toner',
          stock: 3,
        ),
      );
      expect(s.includesToner, isTrue);
      s.removeExtra('t2');
      expect(s.includesToner, isFalse);
    });

    test('repuesto no tóner no cuenta', () {
      final s = PartsSelection()
        ..addExtra(
          const PartOption(
            itemId: 'r',
            name: 'Rodillo',
            category: 'Repuesto',
            stock: 1,
          ),
        );
      expect(s.includesToner, isFalse);
    });
  });

  test('pregunta por el tóner solo si el ticket lo menciona, se resuelve y no hay piezas', () {
    bool ask({
      bool resolved = true,
      bool ticket = true,
      bool parts = false,
      String? description = 'El usuario pide que se le cambie el tóner',
      String? notes,
    }) => checkoutNeedsTonerConfirmation(
      resolved: resolved,
      isTicket: ticket,
      hasParts: parts,
      description: description,
      notes: notes,
    );
    expect(ask(), isTrue);
    expect(
      ask(description: 'Falla', notes: 'Se cambia TONER en sitio'),
      isTrue,
    );
    expect(ask(parts: true), isFalse);
    expect(ask(resolved: false), isFalse);
    expect(ask(ticket: false), isFalse);
    expect(ask(description: 'Atasca el papel'), isFalse);
  });

  test('ticket reabierto: solo contador y su foto, sin firma', () {
    expect(
      checkoutRequiresSignature(
        resolved: true,
        hasTicket: true,
        hasOrder: false,
        hasInstallation: false,
        revisit: true,
      ),
      isFalse,
    );
    expect(
      checkoutRequiresCounter(
        resolved: true,
        hasOrder: false,
        hasInstallation: false,
        includesToner: false,
        revisitCounter: true,
      ),
      isTrue,
    );
    expect(
      checkoutRequiresCounterPhoto(
        resolved: true,
        hasOrder: false,
        hasInstallation: false,
        revisitCounter: true,
      ),
      isTrue,
    );
  });
}
