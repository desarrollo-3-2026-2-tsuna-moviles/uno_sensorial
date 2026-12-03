import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/models/skin_model.dart';
import 'package:uno_game/services/stats_service.dart';
import 'package:uno_game/viewmodels/settings_viewmodel.dart';

void main() {
  test('RF-05: PlayerStats se convierte a mapa y vuelve igual', () {
    const PlayerStats original = PlayerStats(gamesPlayed: 10, wins: 6, losses: 4, currentStreak: 2, bestStreak: 3);
    final PlayerStats copia = PlayerStats.fromMap(original.toMap());

    expect(copia.gamesPlayed, 10);
    expect(copia.wins, 6);
    expect(copia.losses, 4);
    expect(copia.currentStreak, 2);
    expect(copia.bestStreak, 3);
  });

  test('RF-07/RF-08: sin datos guardados se usan los valores de fábrica', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    expect(ajustes.musicaActiva, isTrue);
    expect(ajustes.volumenMusica, SettingsViewModel.volumenDefecto);
    expect(ajustes.sensibilidadSacudida, SettingsViewModel.sensibilidadDefecto);
  });

  test('RF-08: más sensibilidad = umbral más bajo y se puede restablecer', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    expect(ajustes.calcularUmbral(4.0, 5), closeTo(4.0, 0.001));
    expect(ajustes.calcularUmbral(4.0, 10), lessThan(4.0));
    expect(ajustes.calcularUmbral(4.0, 1), greaterThan(4.0));

    ajustes.cambiarSensibilidadGiro(9);
    ajustes.restablecerSensibilidad();
    expect(ajustes.sensibilidadGiro, SettingsViewModel.sensibilidadDefecto);
  });

  test('RF-06: elegir un skin cambia el skin actual', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    ajustes.elegirReverso('azul');
    ajustes.elegirTapete('rojo');

    expect(CatalogoSkins.reversoActual.id, 'azul');
    expect(CatalogoSkins.tapeteActual.id, 'rojo');
  });
}
