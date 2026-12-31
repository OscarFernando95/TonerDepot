import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/widgets/model_form_sheet.dart';

void main() {
  testWidgets(
    'guarda solo con los datos completos y conserva lo escrito si falla',
    (t) async {
      t.view.physicalSize = const Size(360, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final sent = <ModelFormData>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModelFormSheet(
              onSave: (data) async {
                sent.add(data);
                return 'Ya existe.';
              },
            ),
          ),
        ),
      );

      expect(find.textContaining('Falta: nombre'), findsOneWidget);
      final fields = find.byType(TextField);
      // Nombre, general (impr./meses), unidades (impr./meses), insumos, límite.
      const values = ['M404', '100000', '6', '50000', '12', '20000'];
      for (var i = 0; i < values.length; i++) {
        await t.enterText(fields.at(i), values[i]);
      }
      await t.pumpAndSettle();

      expect(
        find.text(
          'Cada 100.000 impresiones o cada 6 meses, lo que llegue primero.',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Crear modelo'));
      await t.pumpAndSettle();

      expect(sent.single.rentalRetirementPrintThreshold, isNull);
      expect(sent.single.rentalRetirementWarningPrints, 50000);
      expect(find.text('Ya existe.'), findsOneWidget);
      expect(find.text('M404'), findsOneWidget);
    },
  );
}
