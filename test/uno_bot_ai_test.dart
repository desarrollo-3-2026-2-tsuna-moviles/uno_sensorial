import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/engine/bot/uno_belief_tracker.dart';
import 'package:uno_game/engine/bot/uno_bot_ai.dart';
import 'package:uno_game/engine/bot/uno_bot_models.dart';
import 'package:uno_game/engine/bot/uno_ismcts_engine.dart';
import 'package:uno_game/engine/uno_rules_engine.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/models/player_model.dart';
import 'package:uno_game/services/lan_network_service.dart';
import 'package:uno_game/viewmodels/game_3d_viewmodel.dart';
import 'package:uno_game/viewmodels/lobby_viewmodel.dart';

List<PlayerModel> _makePlayers(int count, {bool allBots = true}) => <PlayerModel>[
      for (int i = 0; i < count; i++)
        PlayerModel(
          id: 'p$i',
          name: 'Jugador $i',
          seatIndex: i,
          isBot: allBots ? (i > 0) : false,
        ),
    ];

/// Simula una partida 1v1 completa entre dos IAs usando [UnoRulesEngine] y [UnoBeliefTracker].
int _simulateMatch1v1({
  required UnoBotAI aiA,
  required UnoBotDifficulty diffA,
  required UnoBotAI aiB,
  required UnoBotDifficulty diffB,
  required Random random,
}) {
  final UnoRulesEngine engine = UnoRulesEngine();
  final List<PlayerModel> players = <PlayerModel>[
    PlayerModel(id: 'p0', name: 'Bot A', seatIndex: 0, isBot: true),
    PlayerModel(id: 'p1', name: 'Bot B', seatIndex: 1, isBot: true),
  ];
  engine.startGame(players: players, random: random);

  final UnoBeliefTracker beliefA = UnoBeliefTracker()
    ..reset(playerIds: <String>['p0', 'p1']);
  final UnoBeliefTracker beliefB = UnoBeliefTracker()
    ..reset(playerIds: <String>['p0', 'p1']);

  int safetyTurns = 0;
  while (!engine.isGameOver && safetyTurns < 300) {
    safetyTurns++;
    final PlayerModel current = engine.currentPlayer!;
    final bool isA = current.id == 'p0';
    final BotObservation obs = BotObservation.fromEngine(engine, current.id);
    final BotDecision decision = (isA ? aiA : aiB).chooseDecision(
      obs,
      difficulty: isA ? diffA : diffB,
      belief: isA ? beliefA : beliefB,
      random: random,
    );

    if (decision.shouldCatchUno) {
      final MoveResult catchRes = engine.catchUnoFailure(current.id);
      if (catchRes.success && catchRes.affectedPlayerId != null) {
        beliefA.recordPenaltyDraw(
            playerId: catchRes.affectedPlayerId!, count: catchRes.cardsDrawn);
        beliefB.recordPenaltyDraw(
            playerId: catchRes.affectedPlayerId!, count: catchRes.cardsDrawn);
      }
    }

    if (decision.move.isDraw) {
      final UnoColor prevColor = engine.activeColor;
      final UnoCard? prevTop = engine.topCard;
      final MoveResult drawRes = engine.drawCard(current.id);
      if (drawRes.success) {
        beliefA.recordDraw(
            playerId: current.id, activeColor: prevColor, topCard: prevTop);
        beliefB.recordDraw(
            playerId: current.id, activeColor: prevColor, topCard: prevTop);
      }
    } else {
      if (decision.shouldCallUno) {
        engine.callUno(current.id);
      }
      final UnoCard card = decision.move.card!;
      final MoveResult playRes = engine.playCard(
        current.id,
        card,
        chosenColor: decision.move.chosenColor,
      );
      if (playRes.success) {
        beliefA.recordPlay(
          playerId: current.id,
          card: card,
          chosenWildColor: decision.move.chosenColor,
        );
        beliefB.recordPlay(
          playerId: current.id,
          card: card,
          chosenWildColor: decision.move.chosenColor,
        );
        if (playRes.cardsDrawn > 0 && playRes.affectedPlayerId != null) {
          beliefA.recordPenaltyDraw(
              playerId: playRes.affectedPlayerId!, count: playRes.cardsDrawn);
          beliefB.recordPenaltyDraw(
              playerId: playRes.affectedPlayerId!, count: playRes.cardsDrawn);
        }
      }
    }
  }

  if (engine.winner != null) {
    return engine.winner!.id == 'p0' ? 0 : 1;
  }
  return players[0].cardCount <= players[1].cardCount ? 0 : 1;
}

void main() {
  group('1. Legalidad y seguridad N-jugadores', () {
    final UnoBotAI ai = UnoBotAI();

    for (final int count in <int>[2, 4, 10]) {
      for (final UnoBotDifficulty diff in UnoBotDifficulty.values) {
        test('$diff siempre elige jugada válida o roba en mesa de $count jugadores', () {
          final UnoRulesEngine engine = UnoRulesEngine();
          final List<PlayerModel> players = _makePlayers(count);
          engine.startGame(players: players, random: Random(100 + count));

          final UnoBeliefTracker belief = UnoBeliefTracker()
            ..reset(playerIds: players.map((PlayerModel p) => p.id).toList());
          final BotObservation obs =
              BotObservation.fromEngine(engine, engine.currentPlayer!.id);
          final BotDecision decision = ai.chooseDecision(
            obs,
            difficulty: diff,
            belief: belief,
            random: Random(7),
          );

          if (decision.move.isDraw) {
            expect(obs.validCards, isEmpty);
          } else {
            final UnoCard card = decision.move.card!;
            expect(engine.isValidPlay(card), isTrue);
            if (card.type == UnoType.wild || card.type == UnoType.wildDrawFour) {
              expect(decision.move.chosenColor, isNotNull);
              expect(decision.move.chosenColor, isNot(UnoColor.wild));
            }
          }
        });
      }
    }
  });

  group('2. Invariante Zero-Cheating', () {
    test('BotObservation no expone las cartas de los rivales', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      engine.startGame(players: players, random: Random(42));

      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');
      expect(obs.botId, 'p1');
      expect(obs.botHand.length, 7);
      expect(obs.players.length, 3);
      for (final BotPlayerSummary summary in obs.players) {
        expect(summary.cardCount, 7);
      }
      // Si modificamos la mano oculta de p0, la observación de p1 no contiene sus cartas.
      final Set<String> botIds = obs.botHand.map((UnoCard c) => c.id).toSet();
      for (final UnoCard oppCard in players[0].cards) {
        expect(botIds.contains(oppCard.id), isFalse);
      }
    });
  });

  group('3. Rastreador de creencias (UnoBeliefTracker)', () {
    test('calcula el pool no visto exacto y respeta pesos de robo y comodín', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(4);
      engine.startGame(players: players, random: Random(99));

      final UnoBeliefTracker belief = UnoBeliefTracker()
        ..reset(playerIds: players.map((PlayerModel p) => p.id).toList());
      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');

      final List<UnoCard> unseen = belief.computeUnseenPool(obs);
      // 108 - 7 (mano bot) - 1 (descarte) = 100
      expect(unseen.length, 100);

      // Si p0 roba sobre Azul, su peso para Azul cae drásticamente.
      belief.recordDraw(
        playerId: 'p0',
        activeColor: UnoColor.blue,
        topCard: const UnoCard(
            id: 't', color: UnoColor.blue, type: UnoType.number, number: 5),
      );
      expect(belief.colorWeight('p0', UnoColor.blue), lessThan(0.3));

      // Si p2 juega un Comodín y elige Verde, su peso para Verde sube.
      belief.recordPlay(
        playerId: 'p2',
        card: const UnoCard(id: 'w', color: UnoColor.wild, type: UnoType.wild),
        chosenWildColor: UnoColor.green,
      );
      expect(belief.colorWeight('p2', UnoColor.green), greaterThan(1.5));

      // sampleWorld reparte exactamente cardCount cartas a cada rival sin IDs duplicados.
      final DeterminizedWorld world = belief.sampleWorld(obs, Random(12));
      expect(world.hands.length, 4);
      for (int i = 0; i < 4; i++) {
        expect(world.hands[i].length, obs.players[i].cardCount);
      }
      final Set<String> allIds = <String>{
        for (final List<UnoCard> h in world.hands) ...h.map((UnoCard c) => c.id),
        ...world.drawPile.map((UnoCard c) => c.id),
        ...obs.discardPile.map((UnoCard c) => c.id),
      };
      expect(allIds.length, 108);
    });
  });

  group('4. Inteligencia táctica', () {
    final UnoBotAI ai = UnoBotAI();

    test('juega inmediatamente la última carta para ganar', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      const UnoCard red7 =
          UnoCard(id: 'r7', color: UnoColor.red, type: UnoType.number, number: 7);
      const UnoCard red2 =
          UnoCard(id: 'r2', color: UnoColor.red, type: UnoType.number, number: 2);
      players[1].cards.add(red7);
      players[0].cards.add(red2);

      engine.debugSetState(
        players: players,
        topCard: red2,
        currentTurnIndex: 1,
      );

      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');
      for (final UnoBotDifficulty diff in <UnoBotDifficulty>[
        UnoBotDifficulty.normal,
        UnoBotDifficulty.hard,
      ]) {
        final BotDecision dec =
            ai.chooseDecision(obs, difficulty: diff, random: Random(1));
        expect(dec.move.isDraw, isFalse);
        expect(dec.move.card!.id, 'r7');
      }
    });

    test('ataca a un rival con 1 carta usando +2 / +4 / Salta', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      const UnoCard topRed5 =
          UnoCard(id: 'tr5', color: UnoColor.red, type: UnoType.number, number: 5);
      const UnoCard red3 =
          UnoCard(id: 'r3', color: UnoColor.red, type: UnoType.number, number: 3);
      const UnoCard redDraw2 =
          UnoCard(id: 'rd2', color: UnoColor.red, type: UnoType.drawTwo);
      const UnoCard blue9 =
          UnoCard(id: 'b9', color: UnoColor.blue, type: UnoType.number, number: 9);

      // p1 en turno, p2 (siguiente) tiene 1 carta -> debe castigar con +2.
      players[0].cards.addAll(const <UnoCard>[blue9, blue9, blue9, blue9]);
      players[1].cards.addAll(const <UnoCard>[red3, redDraw2, blue9]);
      players[2].cards.add(blue9);

      engine.debugSetState(
        players: players,
        topCard: topRed5,
        currentTurnIndex: 1,
        isClockwise: true,
      );

      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');
      final BotDecision decNormal = ai.chooseDecision(
        obs,
        difficulty: UnoBotDifficulty.normal,
        random: Random(5),
      );
      expect(decNormal.move.card?.type, UnoType.drawTwo);
    });

    test('evita jugar Reversa en 3+ jugadores si el jugador anterior tiene 1 carta', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(3);
      const UnoCard topRed5 =
          UnoCard(id: 'tr5', color: UnoColor.red, type: UnoType.number, number: 5);
      const UnoCard redReverse =
          UnoCard(id: 'rrev', color: UnoColor.red, type: UnoType.reverse);
      const UnoCard red8 =
          UnoCard(id: 'r8', color: UnoColor.red, type: UnoType.number, number: 8);
      const UnoCard blue1 =
          UnoCard(id: 'b1', color: UnoColor.blue, type: UnoType.number, number: 1);

      // p1 en turno; p0 (anterior) tiene 1 carta; p2 (siguiente) tiene 5 cartas.
      players[0].cards.add(blue1);
      players[1].cards.addAll(const <UnoCard>[redReverse, red8, blue1]);
      players[2].cards.addAll(const <UnoCard>[blue1, blue1, blue1, blue1, blue1]);

      engine.debugSetState(
        players: players,
        topCard: topRed5,
        currentTurnIndex: 1,
        isClockwise: true,
      );

      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');
      final BotDecision dec = ai.chooseDecision(
        obs,
        difficulty: UnoBotDifficulty.normal,
        random: Random(3),
      );
      expect(dec.move.card?.type, UnoType.number);
      expect(dec.move.card?.id, 'r8');
    });

    test('conserva comodines si hay cartas de color fuertes y sin amenaza', () {
      final UnoRulesEngine engine = UnoRulesEngine();
      final List<PlayerModel> players = _makePlayers(2);
      const UnoCard topRed5 =
          UnoCard(id: 'tr5', color: UnoColor.red, type: UnoType.number, number: 5);
      const UnoCard red9 =
          UnoCard(id: 'r9', color: UnoColor.red, type: UnoType.number, number: 9);
      const UnoCard wild4 =
          UnoCard(id: 'w4', color: UnoColor.wild, type: UnoType.wildDrawFour);
      const UnoCard green2 =
          UnoCard(id: 'g2', color: UnoColor.green, type: UnoType.number, number: 2);

      players[0].cards.addAll(const <UnoCard>[green2, green2, green2, green2, green2]);
      players[1].cards.addAll(const <UnoCard>[red9, wild4, red9, green2]);

      engine.debugSetState(
        players: players,
        topCard: topRed5,
        currentTurnIndex: 1,
      );

      final BotObservation obs = BotObservation.fromEngine(engine, 'p1');
      final BotDecision dec = ai.chooseDecision(
        obs,
        difficulty: UnoBotDifficulty.normal,
        random: Random(11),
      );
      expect(dec.move.card?.type, UnoType.number);
    });
  });

  group('5. Rendimiento (RNF-02 < 100 ms)', () {
    final UnoBotAI ai = UnoBotAI();

    for (final int count in <int>[2, 6, 10]) {
      test('Difícil IS-MCTS decide en menos de 100 ms con $count jugadores', () {
        final UnoRulesEngine engine = UnoRulesEngine();
        final List<PlayerModel> players = _makePlayers(count);
        engine.startGame(players: players, random: Random(55 + count));

        // Aseguramos múltiples jugadas legales para que IS-MCTS ejecute búsqueda real.
        players[1].cards
          ..clear()
          ..addAll(<UnoCard>[
            UnoCard(
                id: 'x1',
                color: engine.activeColor,
                type: UnoType.number,
                number: 4),
            UnoCard(
                id: 'x2',
                color: engine.activeColor,
                type: UnoType.skip),
            const UnoCard(
                id: 'x3', color: UnoColor.wild, type: UnoType.wild),
            const UnoCard(
                id: 'x4', color: UnoColor.wild, type: UnoType.wildDrawFour),
          ]);
        engine.debugSetState(
          players: players,
          topCard: engine.topCard!,
          activeColor: engine.activeColor,
          currentTurnIndex: 1,
        );

        final UnoBeliefTracker belief = UnoBeliefTracker()
          ..reset(playerIds: players.map((PlayerModel p) => p.id).toList());
        final BotObservation obs = BotObservation.fromEngine(engine, 'p1');

        final Stopwatch sw = Stopwatch()..start();
        final BotDecision dec = ai.chooseDecision(
          obs,
          difficulty: UnoBotDifficulty.hard,
          belief: belief,
          random: Random(77),
        );
        sw.stop();

        expect(dec.move.isDraw, isFalse);
        expect(sw.elapsedMilliseconds, lessThan(100));
      });
    }
  });

  group('6. Benchmark empírico de fuerza (Torneo 1v1)', () {
    test('Normal y Difícil superan claramente a Fácil', () {
      final UnoBotAI aiFast = UnoBotAI(
        mctsEngine: const UnoIsMctsEngine(
          maxIterations: 70,
          timeBudget: Duration(milliseconds: 6),
        ),
      );
      final Random rng = Random(2026);

      int normalWinsVsEasy = 0;
      const int gamesNormal = 60;
      for (int i = 0; i < gamesNormal; i++) {
        final int winner = _simulateMatch1v1(
          aiA: aiFast,
          diffA: UnoBotDifficulty.normal,
          aiB: aiFast,
          diffB: UnoBotDifficulty.easy,
          random: Random(rng.nextInt(1 << 30)),
        );
        if (winner == 0) normalWinsVsEasy++;
      }

      int hardWinsVsEasy = 0;
      const int gamesHard = 60;
      for (int i = 0; i < gamesHard; i++) {
        final int winner = _simulateMatch1v1(
          aiA: aiFast,
          diffA: UnoBotDifficulty.hard,
          aiB: aiFast,
          diffB: UnoBotDifficulty.easy,
          random: Random(rng.nextInt(1 << 30)),
        );
        if (winner == 0) hardWinsVsEasy++;
      }

      expect(normalWinsVsEasy / gamesNormal, greaterThanOrEqualTo(0.55));
      expect(hardWinsVsEasy / gamesHard, greaterThanOrEqualTo(0.60));
    });
  });

  group('7. Integración con Game3DViewModel y RF-31 LAN Host', () {
    test('setupSoloGame ejecuta turnos completos en Fácil, Normal y Difícil', () {
      for (final String diff in <String>['Fácil', 'Normal', 'Difícil']) {
        final Game3DViewModel vm = Game3DViewModel(
          botTurnDelay: const Duration(milliseconds: 1),
        );
        addTearDown(vm.dispose);

        vm.setupSoloGame(botCount: 2, difficulty: diff, random: Random(33));
        expect(vm.players.length, 3);

        // Si el jugador local roba una carta, pasa turno al Bot 1 y ejecutamos los bots.
        vm.drawCard();
        int guard = 0;
        while (!vm.isGameOver &&
            vm.currentPlayer != null &&
            vm.currentPlayer!.isBot &&
            guard < 10) {
          vm.executeBotTurn();
          guard++;
        }
        expect(guard, greaterThan(0));
      }
    });

    test('RF-31: host LAN ejecuta el turno de un jugador desconectado marcado como isBot', () {
      final LanNetworkService net = LanNetworkService();
      final LobbyViewModel lobby = LobbyViewModel(netService: net);
      final Game3DViewModel vm = Game3DViewModel(
        botTurnDelay: const Duration(milliseconds: 5),
      );
      addTearDown(() {
        vm.dispose();
        lobby.dispose();
        net.dispose();
      });

      final List<PlayerModel> lanPlayers = <PlayerModel>[
        PlayerModel(id: 'host', name: 'Host', seatIndex: 0),
        PlayerModel(id: 'remote_1', name: 'Rival Bot', seatIndex: 1, isBot: true),
      ];

      vm.debugSetState(
        players: lanPlayers,
        topCard: const UnoCard(
            id: 't1', color: UnoColor.red, type: UnoType.number, number: 5),
        currentTurnIndex: 1,
        localPlayerId: 'host',
      );
      lanPlayers[1].cards.add(
        const UnoCard(
            id: 'bot_r9', color: UnoColor.red, type: UnoType.number, number: 9),
      );

      vm.executeBotTurn();
      expect(vm.isGameOver, isTrue);
      expect(vm.winner?.id, 'remote_1');
    });
  });
}
