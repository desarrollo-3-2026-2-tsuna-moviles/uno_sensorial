import 'package:flutter/foundation.dart';
import '../engine/uno_rules_engine.dart';

/// Estadísticas acumuladas por usuario (RF-05).
class PlayerStats {
  final int gamesPlayed;
  final int wins;
  final int losses;
  final int currentStreak;
  final int bestStreak;

  const PlayerStats({
    this.gamesPlayed = 0,
    this.wins = 0,
    this.losses = 0,
    this.currentStreak = 0,
    this.bestStreak = 0,
  });

  double get winRate => gamesPlayed == 0 ? 0.0 : wins / gamesPlayed;

  PlayerStats copyWith({
    int? gamesPlayed,
    int? wins,
    int? losses,
    int? currentStreak,
    int? bestStreak,
  }) {
    return PlayerStats(
      gamesPlayed: gamesPlayed ?? this.gamesPlayed,
      wins: wins ?? this.wins,
      losses: losses ?? this.losses,
      currentStreak: currentStreak ?? this.currentStreak,
      bestStreak: bestStreak ?? this.bestStreak,
    );
  }
}

/// Servicio que recibe el registro de fin de partida desde RF-14
/// y actualiza las estadísticas del jugador por usuario (RF-05).
class StatsService extends ChangeNotifier {
  final Map<String, PlayerStats> _statsByUser = <String, PlayerStats>{};
  final List<GameResultRecord> _history = <GameResultRecord>[];

  List<GameResultRecord> get history => List<GameResultRecord>.unmodifiable(_history);

  PlayerStats getStats(String userId) => _statsByUser[userId] ?? const PlayerStats();

  /// Registra el resultado de una partida terminada (RF-14 -> RF-05).
  void recordGameResult({
    required String userId,
    required GameResultRecord result,
  }) {
    final PlayerStats current = getStats(userId);
    final bool won = result.localPlayerWon;
    final int nextStreak = won ? current.currentStreak + 1 : 0;
    final int nextBest = nextStreak > current.bestStreak ? nextStreak : current.bestStreak;

    _statsByUser[userId] = current.copyWith(
      gamesPlayed: current.gamesPlayed + 1,
      wins: current.wins + (won ? 1 : 0),
      losses: current.losses + (won ? 0 : 1),
      currentStreak: nextStreak,
      bestStreak: nextBest,
    );
    _history.add(result);
    notifyListeners();
  }

  void clearStats(String userId) {
    _statsByUser.remove(userId);
    notifyListeners();
  }
}
