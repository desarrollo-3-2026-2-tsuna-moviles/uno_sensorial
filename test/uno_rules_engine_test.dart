import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/engine/uno_deck.dart';
import 'package:uno_game/engine/uno_rules_engine.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/models/player_model.dart';
import 'package:uno_game/services/stats_service.dart';

List<PlayerModel> _makePlayers(int count) => <PlayerModel>[
      for (int i = 0; i < count; i++)
        PlayerModel(id: 'p$i', name: 'Jugador $i', seatIndex: i),
    ];

void main() {
  group('RF-09 Mazo y reparto', () {
    test('genera exactamente 108 cartas con la distribución estándar de UNO', () {
      final List<UnoCard> deck = UnoDeck.generate(deckCount: 1, shuffle: false);
      expect(deck.length, 108);
      expect(deck.map((UnoCard c) => c.id).toSet().length, 108);

      for (final UnoColor color in UnoDeck.standardColors) {
        final List<UnoCard> ofColor = deck.where((UnoCard c) => c.color == color).toList();
        expect(ofColor.length, 25);
        expect(ofColor.where((UnoCard c) => c.type == UnoType.number && c.number == 0).length, 1);
        for (int n = 1; n <= 9; n++) {
          expect(ofColor.where((UnoCard c) => c.type == UnoType.number && c.number == n).length, 2);
        }
        expect(ofColor.where((UnoCard c) => c.type == UnoType.skip).length, 2);
        expect(ofColor.where((UnoCard c) => c.type == UnoType.reverse).length, 2);
        expect(ofColor.where((UnoCard c) => c.type == UnoType.drawTwo).length, 2);
      }

      expect(deck.where((UnoCard c) => c.type == UnoType.wild).length, 4);
      expect(deck.where((UnoCard c) => c.type == UnoType.wildDrawFour).length, 4);
    });

    test('baraja de forma determinista con Random y reparte 7 cartas + descarte inicial numérico', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(4);

      engine.startGame(players: players, random: Random(42), localPlayerId: 'p0');

      for (final PlayerModel p in engine.players) {
        expect(p.cards.length, 7);
      }
      expect(engine.topCard, isNotNull);
      expect(engine.topCard!.type, UnoType.number);
      expect(engine.deckCountMultiplier, 1);
      // 108 - (4 * 7) - 1 = 79 cartas restantes en el mazo
      expect(engine.deckCount, 79);
    });

    test('agrega mazos adicionales cuando hay más jugadores de los que alcanza un mazo', () {
      expect(UnoDeck.requiredDeckCount(12), 1);
      expect(UnoDeck.requiredDeckCount(13), 2);
      expect(UnoDeck.requiredDeckCount(20), 2);

      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(15);
      engine.startGame(players: players, random: Random(7), localPlayerId: 'p0');

      expect(engine.deckCountMultiplier, 2);
      for (final PlayerModel p in engine.players) {
        expect(p.cards.length, 7);
      }
      // 216 - (15 * 7) - 1 = 110 cartas restantes
      expect(engine.deckCount, 110);
      final Set<String> allIds = <String>{
        ...engine.players.expand((PlayerModel p) => p.cards.map((UnoCard c) => c.id)),
        engine.topCard!.id,
      };
      expect(allIds.length, 15 * 7 + 1);
    });

    test('rebaraja automáticamente el descarte cuando el mazo se vacía', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      const UnoCard red5 = UnoCard(id: 'r5', color: UnoColor.red, type: UnoType.number, number: 5);
      const UnoCard blue2 = UnoCard(id: 'b2', color: UnoColor.blue, type: UnoType.number, number: 2);
      const UnoCard green9 = UnoCard(id: 'g9', color: UnoColor.green, type: UnoType.number, number: 9);

      engine.debugSetState(
        players: players,
        topCard: red5,
        deck: const <UnoCard>[],
      );
      players[0].cards.addAll(const <UnoCard>[red5, blue2]);
      players[1].cards.add(green9);

      // Juega una carta para tener más de 1 en el descarte
      final MoveResult play = engine.playCard('p0', red5);
      expect(play.success, isTrue);
      expect(engine.discardPile.length, 2);

      // p1 roba cuando _deck está vacío -> debe rebarajar la carta inferior del descarte
      final MoveResult draw = engine.drawCard('p1');
      expect(draw.success, isTrue);
      expect(players[1].cards.length, 2);
      expect(engine.discardPile.length, 1);
    });
  });

  group('RF-10 Validación de jugadas', () {
    const UnoCard topRed5 = UnoCard(id: 't_r5', color: UnoColor.red, type: UnoType.number, number: 5);
    const UnoCard red8 = UnoCard(id: 'r8', color: UnoColor.red, type: UnoType.number, number: 8);
    const UnoCard blue5 = UnoCard(id: 'b5', color: UnoColor.blue, type: UnoType.number, number: 5);
    const UnoCard greenSkip = UnoCard(id: 'gs', color: UnoColor.green, type: UnoType.skip);
    const UnoCard redSkip = UnoCard(id: 'rs', color: UnoColor.red, type: UnoType.skip);
    const UnoCard yellow2 = UnoCard(id: 'y2', color: UnoColor.yellow, type: UnoType.number, number: 2);
    const UnoCard wild = UnoCard(id: 'w', color: UnoColor.wild, type: UnoType.wild);
    const UnoCard wild4 = UnoCard(id: 'w4', color: UnoColor.wild, type: UnoType.wildDrawFour);

    test('acepta color, número, símbolo o comodín y rechaza cartas incompatibles', () {
      expect(UnoRulesEngine.isCardPlayable(red8, topCard: topRed5, activeColor: UnoColor.red), isTrue);
      expect(UnoRulesEngine.isCardPlayable(blue5, topCard: topRed5, activeColor: UnoColor.red), isTrue);
      expect(UnoRulesEngine.isCardPlayable(wild, topCard: topRed5, activeColor: UnoColor.red), isTrue);
      expect(UnoRulesEngine.isCardPlayable(wild4, topCard: topRed5, activeColor: UnoColor.red), isTrue);
      expect(UnoRulesEngine.isCardPlayable(yellow2, topCard: topRed5, activeColor: UnoColor.red), isFalse);

      // Mismo símbolo de acción con diferente color
      expect(UnoRulesEngine.isCardPlayable(greenSkip, topCard: redSkip, activeColor: UnoColor.red), isTrue);
    });

    test('respeta el color elegido tras un comodín y rechaza otro color', () {
      expect(UnoRulesEngine.isCardPlayable(greenSkip, topCard: wild, activeColor: UnoColor.green), isTrue);
      expect(UnoRulesEngine.isCardPlayable(red8, topCard: wild, activeColor: UnoColor.green), isFalse);
    });
  });

  group('RF-11 Cartas de acción y RF-12 Turnos y sentido', () {
    const UnoCard red5 = UnoCard(id: 'r5', color: UnoColor.red, type: UnoType.number, number: 5);
    const UnoCard redSkip = UnoCard(id: 'rs', color: UnoColor.red, type: UnoType.skip);
    const UnoCard redReverse = UnoCard(id: 'rr', color: UnoColor.red, type: UnoType.reverse);
    const UnoCard redDraw2 = UnoCard(id: 'rd2', color: UnoColor.red, type: UnoType.drawTwo);
    const UnoCard wild = UnoCard(id: 'w', color: UnoColor.wild, type: UnoType.wild);
    const UnoCard wild4 = UnoCard(id: 'w4', color: UnoColor.wild, type: UnoType.wildDrawFour);
    const UnoCard blue1 = UnoCard(id: 'b1', color: UnoColor.blue, type: UnoType.number, number: 1);
    const UnoCard green1 = UnoCard(id: 'g1', color: UnoColor.green, type: UnoType.number, number: 1);

    test('Salta omite al siguiente jugador y avanza al subsiguiente', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      players[0].cards.addAll(const <UnoCard>[redSkip, red5]);
      players[1].cards.addAll(const <UnoCard>[blue1, green1]);
      players[2].cards.addAll(const <UnoCard>[blue1, green1]);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult res = engine.playCard('p0', redSkip);

      expect(res.success, isTrue);
      expect(res.affectedPlayerId, 'p1');
      expect(engine.currentPlayer?.id, 'p2');
    });

    test('Reversa invierte el sentido con 3+ jugadores y actúa como Salta con 2 jugadores', () {
      final UnoRulesEngine engine3 = UnoRulesEngine();
      final List<PlayerModel> p3 = _makePlayers(3);
      p3[0].cards.addAll(const <UnoCard>[redReverse, red5]);
      p3[1].cards.add(blue1);
      p3[2].cards.add(green1);

      engine3.debugSetState(players: p3, topCard: red5);
      expect(engine3.isClockwise, isTrue);
      engine3.playCard('p0', redReverse);
      expect(engine3.isClockwise, isFalse);
      expect(engine3.currentPlayer?.id, 'p2');

      // Con 2 jugadores mantiene el turno al jugador actual
      final UnoRulesEngine engine2 = UnoRulesEngine();
      final List<PlayerModel> p2 = _makePlayers(2);
      p2[0].cards.addAll(const <UnoCard>[redReverse, red5]);
      p2[1].cards.add(blue1);

      engine2.debugSetState(players: p2, topCard: red5);
      engine2.playCard('p0', redReverse);
      expect(engine2.isClockwise, isFalse);
      expect(engine2.currentPlayer?.id, 'p0');
    });

    test('+2 hace robar 2 cartas al siguiente jugador y le salta el turno', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      players[0].cards.addAll(const <UnoCard>[redDraw2, red5]);
      players[1].cards.add(blue1);
      players[2].cards.add(green1);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult res = engine.playCard('p0', redDraw2);

      expect(res.success, isTrue);
      expect(res.cardsDrawn, 2);
      expect(players[1].cards.length, 3);
      expect(engine.currentPlayer?.id, 'p2');
    });

    test('Comodín permite elegir color (diferido e inmediato)', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.addAll(const <UnoCard>[wild, red5]);
      players[1].cards.add(blue1);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult play = engine.playCard('p0', wild);
      expect(play.success, isTrue);
      expect(play.awaitingColorSelection, isTrue);
      expect(engine.currentPlayer?.id, 'p0');

      final MoveResult choose = engine.chooseWildColor(UnoColor.blue);
      expect(choose.success, isTrue);
      expect(engine.activeColor, UnoColor.blue);
      expect(engine.awaitingColorSelection, isFalse);
      expect(engine.currentPlayer?.id, 'p1');
    });

    test('Comodín +4 cambia el color, hace robar 4 cartas al rival y le salta el turno', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      players[0].cards.addAll(const <UnoCard>[wild4, red5]);
      players[1].cards.add(blue1);
      players[2].cards.add(green1);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult play = engine.playCard('p0', wild4, chosenColor: UnoColor.green);

      expect(play.success, isTrue);
      expect(play.cardsDrawn, 4);
      expect(engine.activeColor, UnoColor.green);
      expect(players[1].cards.length, 5);
      expect(engine.currentPlayer?.id, 'p2');
    });

    test('rechaza jugadas fuera de turno', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.add(red5);
      players[1].cards.add(redSkip);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult res = engine.playCard('p1', redSkip);

      expect(res.success, isFalse);
      expect(engine.currentPlayer?.id, 'p0');
    });
  });

  group('RF-13 Robar y regla de UNO', () {
    const UnoCard red5 = UnoCard(id: 'r5', color: UnoColor.red, type: UnoType.number, number: 5);
    const UnoCard red7 = UnoCard(id: 'r7', color: UnoColor.red, type: UnoType.number, number: 7);
    const UnoCard blue1 = UnoCard(id: 'b1', color: UnoColor.blue, type: UnoType.number, number: 1);

    test('robar una carta la añade a la mano y pasa el turno', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.add(blue1);
      players[1].cards.add(red7);

      engine.debugSetState(players: players, topCard: red5);
      final MoveResult res = engine.drawCard('p0');

      expect(res.success, isTrue);
      expect(players[0].cards.length, 2);
      expect(engine.currentPlayer?.id, 'p1');
    });

    test('quedar con 1 carta sin cantar UNO permite penalizar con +2 cartas', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.addAll(const <UnoCard>[red7, blue1]);
      players[1].cards.add(red5);

      engine.debugSetState(players: players, topCard: red5);
      engine.playCard('p0', red7);

      expect(engine.unoVulnerablePlayerId, 'p0');
      final MoveResult catchRes = engine.catchUnoFailure('p1');
      expect(catchRes.success, isTrue);
      expect(catchRes.cardsDrawn, 2);
      expect(players[0].cards.length, 3);
      expect(engine.unoVulnerablePlayerId, isNull);
    });

    test('cantar UNO con 2 cartas o inmediatamente después protege contra penalización', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.addAll(const <UnoCard>[red7, blue1]);
      players[1].cards.add(red5);

      engine.debugSetState(players: players, topCard: red5);
      expect(engine.callUno('p0').success, isTrue);
      engine.playCard('p0', red7);

      expect(engine.unoVulnerablePlayerId, isNull);
      expect(engine.catchUnoFailure('p1').success, isFalse);
    });
  });

  group('RF-14 Fin de partida y RF-05 Estadísticas', () {
    const UnoCard red5 = UnoCard(id: 'r5', color: UnoColor.red, type: UnoType.number, number: 5);
    const UnoCard redReverse = UnoCard(id: 'rr', color: UnoColor.red, type: UnoType.reverse);
    const UnoCard blue1 = UnoCard(id: 'b1', color: UnoColor.blue, type: UnoType.number, number: 1);

    test('quedarse sin cartas declara ganador, emite registro y actualiza StatsService', () {
      final StatsService statsService = StatsService();
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      players[0].cards.add(redReverse);
      players[1].cards.addAll(const <UnoCard>[blue1, red5]);

      engine.debugSetState(
        players: players,
        topCard: red5,
        requireReverseConfirmation: true,
        localPlayerId: 'p0',
        onGameFinished: (GameResultRecord record) {
          statsService.recordGameResult(userId: 'user_1', result: record);
        },
      );

      final MoveResult res = engine.playCard('p0', redReverse);
      expect(res.success, isTrue);
      expect(engine.isGameOver, isTrue);
      expect(engine.winner?.id, 'p0');
      expect(engine.awaitingReverseConfirmation, isFalse);
      expect(res.gameResult?.localPlayerWon, isTrue);
      expect(res.gameResult?.standings.first.playerId, 'p0');
      expect(res.gameResult?.standings.first.remainingCards, 0);

      final PlayerStats stats = statsService.getStats('user_1');
      expect(stats.gamesPlayed, 1);
      expect(stats.wins, 1);
      expect(stats.losses, 0);
      expect(stats.currentStreak, 1);
      expect(stats.bestStreak, 1);

      // No se puede jugar ni robar después de terminar la partida
      expect(engine.drawCard('p1').success, isFalse);
    });
  });
}
