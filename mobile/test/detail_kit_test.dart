import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toner_tecnico/widgets/detail_kit.dart';

/// Las pantallas de Admin y Coordinador se arman con estas piezas: no deben desbordarse en un celular angosto.
void main() {
  testWidgets('detalle completo en 320 px con textos largos y cinco acciones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var taps = 0;
    const long =
        'Comercializadora de Equipos de Oficina del Suroccidente S.A.S.';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              HeroCard(
                icon: Icons.business_outlined,
                title: long,
                subtitle: long,
                body: const [
                  FactRow(icon: Icons.mail_outline, label: long, value: long),
                  StatRow(
                    tiles: [
                      StatTile(
                        icon: Icons.speed_outlined,
                        value: '123.456.789',
                        label: 'Impresiones que faltan',
                      ),
                      StatTile(
                        icon: Icons.event_outlined,
                        value: '365',
                        label: 'Días que faltan',
                      ),
                      StatTile(
                        icon: Icons.sell_outlined,
                        value: '—',
                        label: 'Precio por página extra',
                      ),
                    ],
                  ),
                ],
                actions: [
                  for (final label in const [
                    'Editar',
                    'Sedes de acceso',
                    'Restablecer contraseña',
                    'Cerrar sesiones',
                    'Desactivar',
                  ])
                    HeroAction(
                      icon: Icons.edit_outlined,
                      label: label,
                      onTap: () => taps++,
                    ),
                ],
              ),
              SectionHeader(
                icon: Icons.storefront_outlined,
                title: 'Evidencia de la instalación',
                count: 12,
                actionLabel: 'Registrar',
                onAction: () => taps++,
              ),
              const EmptyHint(icon: Icons.history, text: long),
              const NoteBox(text: long),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Restablecer contraseña'));
    await tester.tap(find.text('Registrar'));
    expect(taps, 2);
  });
}
