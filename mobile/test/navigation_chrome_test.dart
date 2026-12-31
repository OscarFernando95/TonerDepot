import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toner_tecnico/widgets/shell_back_scope.dart';
import 'package:toner_tecnico/widgets/system_navigation_inset.dart';

GoRouter _router() => GoRouter(
  initialLocation: '/dashboard',
  routes: [
    ShellRoute(
      builder: (context, state, child) => ShellBackScope(
        path: state.matchedLocation,
        homePath: '/dashboard',
        onNavigate: context.go,
        builder: (context, goBack) => Scaffold(
          appBar: AppBar(
            leading: goBack == null ? null : BackButton(onPressed: goBack),
          ),
          body: child,
        ),
      ),
      routes: [
        for (final path in ['/dashboard', '/assets', '/brands'])
          GoRoute(path: path, builder: (context, state) => Text('en $path')),
      ],
    ),
  ],
);

void main() {
  testWidgets(
    'retrocede por los módulos visitados, con la barra y con el teléfono',
    (tester) async {
      final router = _router();
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      expect(find.byType(BackButton), findsNothing);

      router.go('/assets');
      await tester.pumpAndSettle();
      router.go('/brands');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('en /assets'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('en /dashboard'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
    },
  );

  testWidgets('la franja de navegación del teléfono queda fuera de las hojas', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SystemNavigationInset(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) =>
                    const SizedBox(height: 100, child: Text('hoja')),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(tester.getBottomLeft(find.byType(BottomSheet)).dy, 752);
  });
}
