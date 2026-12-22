import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../data/arena_effects.dart';
import '../../di/bey_arena_dependencies.dart';
import '../../engine/config/arena_config.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/sim/events.dart';
import '../../engine/sim/stage_run.dart';
import '../../engine/stadium/stadium.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import '../controller/arena_progress.dart';
import '../widgets/arena_hud.dart';
import '../widgets/arena_view.dart';
import '../widgets/game_slow_overlay.dart';
import '../widgets/launch_minigame.dart';

/// What a battle needs (passed as the route's `extra`).
class BattleSetup {
  const BattleSetup({
    required this.teamA,
    required this.teamB,
    this.stadiumId = 'standard',
    this.seed,
    this.onFinished,
    this.stage,
    this.mode,
    this.auraLoadout = const {},
    this.auraLevels = const {},
    this.auras,
  });

  /// v5: simulation or game mode (null = Arena.config's). The game mode
  /// uses [auraLoadout] / [auraLevels] (side 0 = the player) and [auras]
  /// (definitions from progression.json; null = the built-in nine).
  final ArenaMode? mode;
  final Map<int, List<String>> auraLoadout;
  final Map<int, Map<String, int>> auraLevels;
  final List<AuraDef>? auras;

  ArenaConfig configFrom(ArenaConfig base) => base.copyWith(
        mode: mode,
        game: auras == null ? null : base.game.copyWith(auras: auras),
      );

  /// A roguelike stage instead of a match against [teamB] (which may then
  /// be empty): builds the run with the player's [teamA].
  final StageRun Function(ArenaConfig config, StadiumSpec stadium, int seed)?
      stage;

  bool get isValid => teamA.isNotEmpty && (teamB.isNotEmpty || stage != null);

  /// The player's team (side 0, X-Dash is theirs).
  final List<BeyBuild> teamA;
  final List<BeyBuild> teamB;
  final String stadiumId;
  final int? seed;

  /// Called once per finished match (rewards, saving). Returns lines for
  /// the result card, such as "+90 XP".
  final Future<List<String>> Function(BattleOutcome outcome)? onFinished;
}

/// The game screen: landscape while open, HUDs left and right, X-Dash
/// bottom-left (thumb), pause top. Falls back to a column on tall screens
/// where the platform ignores orientation (web, desktop).
class ArenaBattlePage extends StatefulWidget {
  const ArenaBattlePage({super.key, required this.setup});
  final BattleSetup? setup;

  @override
  State<ArenaBattlePage> createState() => _ArenaBattlePageState();
}

class _ArenaBattlePageState extends State<ArenaBattlePage> {
  ArenaController? _controller;
  ArenaEffects? _effects;
  Object? _error;
  bool _reported = false;
  List<String>? _rewards;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _start();
  }

  Future<void> _start() async {
    final s = widget.setup;
    if (s == null || !s.isValid) return;
    try {
      final StadiumSpec stadium = await Arena.stadiums.load(s.stadiumId);
      final effects = await Arena.effects();
      if (!mounted) return;
      setState(() {
        _effects = effects;
        // You launch every bey with the minigame; each round starts with
        // the drop-in, and a burst plays out before the next bey.
        final seed = s.seed ?? math.Random().nextInt(1 << 30);
        final stage = s.stage;
        final config = s.configFrom(Arena.config);
        _controller = (stage != null
            ? ArenaController.forStage(
                config: config,
                stadium: stadium,
                stage: (runSeed) => stage(config, stadium, runSeed),
                seed: seed,
                spawnSeconds: 0.9,
                outroSeconds: 1.1,
              )
            : ArenaController(
                config: config,
                stadium: stadium,
                teamA: s.teamA,
                teamB: s.teamB,
                seed: seed,
                aiSides: const {1},
                launchSides: const {0},
                spawnSeconds: 0.9,
                outroSeconds: 1.1,
                auraLoadout: s.auraLoadout,
                auraLevels: s.auraLevels,
              ))
          ..effectLife = effects.lifeOf
          ..addListener(_onChange)
          ..play();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _onChange() {
    final c = _controller;
    if (!mounted || c == null || !c.isOver) return;
    setState(() {});
    if (_reported) return;
    _reported = true;
    final report = widget.setup?.onFinished;
    if (report == null) return;
    final outcome = BattleOutcome(
      winnerSide: c.winnerSide,
      knockOuts: c.runner.knockOuts(0),
      fought: c.runner.fought(0),
    );
    report(outcome).then((lines) {
      if (mounted) setState(() => _rewards = lines);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChange);
    _controller?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _again() {
    _controller
      ?..restart(seed: math.Random().nextInt(1 << 30))
      ..play();
    setState(() {
      _reported = false;
      _rewards = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final c = _controller;
    if (widget.setup == null || !widget.setup!.isValid) {
      return _Message(text: text.battleMissing);
    }
    if (_error != null) return _Message(text: '$_error');
    if (c == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final arena = ArenaView(
      controller: c,
      imageResolver: Arena.settings.imageResolver,
      effects: _effects,
      overlay: (context, tf) => ListenableBuilder(
        listenable: c,
        builder: (_, __) => c.pendingLaunchSide == 0
            ? LaunchMinigame(
                key: ValueKey('launch-${c.runner.launches}'),
                controller: c,
                tf: tf,
                side: 0)
            : c.slowing
                ? GameSlowOverlay(
                    key: ValueKey('slow-${c.slowSide}-${c.battle?.round}'),
                    controller: c,
                    tf: tf)
                : const SizedBox.shrink(),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => c.requestDash(0),
        const SingleActivator(LogicalKeyboardKey.keyP): c.togglePlay,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xFF0D111A),
          body: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= box.maxHeight;
              final hudW =
                  wide ? math.min(260.0, box.maxWidth * 0.24) : box.maxWidth;
              final hudA = SideHud(
                  controller: c, side: 0, title: text.you, compact: !wide);
              final hudB = SideHud(
                  controller: c, side: 1, title: text.opponent, compact: !wide);
              final dash = XDashButton(controller: c, size: wide ? 84 : 72);
              final body = wide
                  ? Row(children: [
                      SizedBox(
                        width: hudW,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(children: [
                            // Small phones and split beys: the panel scrolls,
                            // the X-Dash stays under the thumb.
                            Expanded(child: Align(
                                    alignment: Alignment.topCenter,
                                    child: SingleChildScrollView(child: hudA))),
                            const SizedBox(height: 8),
                            dash,
                          ]),
                        ),
                      ),
                      Expanded(
                          child: Center(
                              child:
                                  AspectRatio(aspectRatio: 1, child: arena))),
                      SizedBox(
                          width: hudW,
                          child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Align(
                                  alignment: Alignment.topCenter,
                                  child: SingleChildScrollView(child: hudB)))),
                    ])
                  : Column(children: [
                      Padding(padding: const EdgeInsets.all(10), child: hudB),
                      Expanded(
                          child: Center(
                              child:
                                  AspectRatio(aspectRatio: 1, child: arena))),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          Expanded(child: hudA),
                          const SizedBox(width: 12),
                          dash
                        ]),
                      ),
                    ]);
              return Stack(children: [
                Positioned.fill(child: body),
                Positioned(
                  top: 4,
                  left: wide ? hudW : 4,
                  child: Row(children: [
                    IconButton(
                      tooltip: text.leave,
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    ListenableBuilder(
                      listenable: c,
                      builder: (_, __) => IconButton(
                        tooltip: c.playing ? text.pause : text.play,
                        icon: Icon(c.playing ? Icons.pause : Icons.play_arrow,
                            color: Colors.white70),
                        onPressed: c.phase == ArenaPhase.play && !c.isOver
                            ? c.togglePlay
                            : null,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: c,
                      builder: (_, __) => Text(
                        c.stage != null
                            ? '${text.stageWave(c.runner.round, c.stage!.waves.length)} - ${c.roundTime.toStringAsFixed(0)} s'
                            : '${text.round(c.match.round)} - ${c.roundTime.toStringAsFixed(0)} s',
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 12),
                      ),
                    ),
                  ]),
                ),
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: c,
                    builder: (_, __) => c.showResult
                        ? _Result(
                            controller: c, rewards: _rewards, onAgain: _again)
                        : const SizedBox.shrink(),
                  ),
                ),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result(
      {required this.controller, required this.onAgain, this.rewards});
  final ArenaController controller;
  final VoidCallback onAgain;
  final List<String>? rewards;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final w = controller.winnerSide;
    // Who won each round, and how.
    final rounds = <(int, bool, KoReason?)>[];
    KoReason? last;
    for (final e in controller.log) {
      if (e is KnockedOut) last = e.reason;
      if (e is RoundEnded && e.winnerSide != null) {
        rounds.add((e.round, e.winnerSide == 0, last));
      }
    }
    final title = controller.stage != null
        ? (w == 0 ? text.stageCleared : text.stageFailed)
        : (w == null ? text.draw : (w == 0 ? text.youWin : text.youLose));
    return ColoredBox(
      color: Colors.black54,
      child: Center(
        child: Card(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w900)),
              if (controller.stage == null && rounds.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final (n, won, reason) in rounds)
                  Text(text.roundLine(n, won, reason)),
              ],
              if (rewards case final lines? when lines.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxHeight: 160, maxWidth: 320),
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (final l in lines)
                        Text(l, textAlign: TextAlign.center)
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                OutlinedButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: Text(text.leave)),
                const SizedBox(width: 12),
                FilledButton(onPressed: onAgain, child: Text(text.again)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(text, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.maybePop(context),
                child: Text(ArenaText.current.backToArena),
              ),
            ]),
          ),
        ),
      );
}
