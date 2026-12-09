import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/models/evidence.dart';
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
    bool r(bool resolved, bool t, bool o, [bool i = false]) =>
        checkoutRequiresSignature(
          resolved: resolved,
          hasTicket: t,
          hasOrder: o,
          hasInstallation: i,
        );
    expect(r(true, true, false), isTrue);
    expect(r(true, false, true), isTrue);
    expect(r(true, false, false, true), isTrue);
    expect(r(false, false, false, true), isFalse);
    expect(r(false, true, false), isFalse);
    expect(r(true, false, false), isFalse);
  });

  test('CheckOutRequest serializa signatureEvidenceId solo si existe', () {
    expect(
      CheckOutRequest(resolved: true)
          .toJson()
          .containsKey('signatureEvidenceId'),
      isFalse,
    );
    final json = CheckOutRequest(
      resolved: true,
      signatureEvidenceId: 'abc',
    ).toJson();
    expect(json['signatureEvidenceId'], 'abc');
  });

  test('EvidenceItem lee firma con nombre y cargo', () {
    final item = EvidenceItem.fromJson({
      'id': '1',
      'kind': 'Firma',
      'uploadedAt': '2026-01-01T10:00:00Z',
      'assetId': 'a1',
      'signerName': 'Ana Ruiz',
      'signerRole': 'Gerente',
    });
    expect(item.assetId, 'a1');
    expect(item.signerLabel, 'Ana Ruiz - Gerente');
    expect(
      EvidenceItem.fromJson({
        'id': '2',
        'kind': 'Antes',
        'uploadedAt': '2026-01-01T10:00:00Z',
      }).signerLabel,
      isNull,
    );
  });

  testWidgets('SignatureScreen: exige firma, nombre y cargo', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignatureScreen()));
    bool enabled() =>
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar'),
            )
            .onPressed !=
        null;
    expect(enabled(), isFalse);

    await tester.dragFrom(const Offset(100, 300), const Offset(150, 60));
    await tester.pump();
    expect(enabled(), isFalse);

    await tester.enterText(find.byType(TextField).at(0), 'Ana Ruiz');
    await tester.pump();
    expect(enabled(), isFalse);

    await tester.enterText(find.byType(TextField).at(1), '   ');
    await tester.pump();
    expect(enabled(), isFalse);

    await tester.enterText(find.byType(TextField).at(1), 'Gerente');
    await tester.pump();
    expect(enabled(), isTrue);
  });
}
