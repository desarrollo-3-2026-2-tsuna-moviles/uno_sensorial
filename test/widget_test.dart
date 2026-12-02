import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/main.dart';
import 'package:uno_game/views/login_view.dart';
import 'package:uno_game/views/menu_view.dart';

void main() {
  testWidgets('Carga inicial de la app UnoGameApp', (WidgetTester tester) async {
    await tester.pumpWidget(const UnoGameApp());
    expect(find.byType(UnoGameApp), findsOneWidget);
  });

  testWidgets('MenuPrincipalView muestra Estadísticas y dispara onStats', (WidgetTester tester) async {
    bool statsTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MenuPrincipalView(
          user: const AppUser(name: 'Joan', initial: 'J', method: 'local'),
          onStartSoloGame: (_, _) {},
          onMultiplayer: () {},
          onSettings: () {},
          onStats: () => statsTapped = true,
        ),
      ),
    );

    final Finder statsFinder = find.text('Estadísticas');
    expect(statsFinder, findsOneWidget);
    await tester.ensureVisible(statsFinder);
    await tester.tap(statsFinder);
    await tester.pump();
    expect(statsTapped, isTrue);
  });
}
