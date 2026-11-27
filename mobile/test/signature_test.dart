import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/screens/signature_screen.dart';
import 'package:toner_tecnico/services/technician_api.dart';
import 'package:toner_tecnico/widgets/checkout_sheet.dart';
import 'package:toner_tecnico/widgets/signature_pad.dart';

void main() {
  group('hasSignature', () {
    test('sin trazos o con un solo punto no es firma', () {
      expect(hasSignature([]), isFalse);
      expect(
        hasSignature([
          [const Offset(5, 5)],
        ]),
        isFalse,
      );
      expect(
        hasSignature([
          [const Offset(5, 5), const Offset(5, 5)],
        ]),
        isFalse,
      );
    });

    test('un trazo con desplazamiento es firma', () {
      expect(
        hasSignature([
          [const Offset(5, 5), const Offset(40, 20)],
        ]),
        isTrue,
      );
    });
  });

  test('checkoutRequiresSignature solo al resolver ticket u orden', () {
    bool r(bool resolved, bool t, bool o) => checkoutRequiresSignature(
      resolved: resolved,
      hasTicket: t,
      hasOrder: o,
    );
    expect(r(true, true, false), isTrue);
    expect(r(true, false, true), isTrue);
    expect(r(false, true, false), isFalse);
    expect(r(true, false, false), isFalse);
  });

  test('CheckOutRequest serializa signatureEvidenceId solo si existe', () {
    expect(
      CheckOutRequest(resolved: true).toJson().containsKey('signatureEvidenceId'),
      isFalse,
    );
    final json = CheckOutRequest(
      resolved: true,
      signatureEvidenceId: 'abc',
    ).toJson();
    expect(json['signatureEvidenceId'], 'abc');
  });

  testWidgets('SignatureScreen: Confirmar deshabilitado al inicio', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SignatureScreen()));
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirmar'),
    );
    expect(confirm.onPressed, isNull);

    await tester.dragFrom(const Offset(100, 200), const Offset(150, 60));
    await tester.pump();
    final after = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirmar'),
    );
    expect(after.onPressed, isNotNull);
  });
}
