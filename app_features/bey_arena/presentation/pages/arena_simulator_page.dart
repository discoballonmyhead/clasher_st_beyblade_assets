import 'dart:math' as math;

import '../../data/arena_effects.dart';
import '../../data/stadium_repository.dart';
import '../../di/bey_arena_dependencies.dart';
import '../../engine/config/arena_config.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/sim/battle.dart';
import '../../engine/sim/odds.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import '../widgets/arena_hud.dart';
import '../widgets/arena_panels.dart';
import '../widgets/arena_view.dart';
import '../widgets/bey_picker.dart';
import '../widgets/game_slow_overlay.dart';
import '../widgets/how_to_play.dart';
import '../widgets/launch_minigame.dart';
import '../widgets/odds_panel.dart';
import '../widgets/stadium_picker.dart';

/// Tests beys, mechanics and balance: pick teams, a stadium and a seed;
/// play, step, change speed or skip to the end; play hundreds of matches for
/// the odds; read the log and each bey's resolved numbers. The arena stays
/// in view, the rest is in tabs; wide screens get two columns.
class ArenaSimulatorPage extends StatefulWidget {
  const ArenaSimulatorPage({super.key});

  @override
  State<ArenaSimulatorPage> createState() => _ArenaSimulatorPageState();
}

class _ArenaSimulatorPageState extends State<ArenaSimulatorPage> {
  List<BeyBuild> _a = [], _b = [];
  List<StadiumInfo> _stadiums = [];
  String _stadiumId = 'standard';
  int _seed = 42;
  bool _aiA = true;

  /// Launch RPM per side (null = full spin), used every round.
  double? _rpmA, _rpmB;

  /// v5: game mode (time slow, drawn paths, auras) instead of simulation.
  bool _game = false;

  /// The whacky abilities, off for a plain test of the parts.
  bool _abilities = true;

  int _tab = 0;
  static const _cpuAuras = ['slow_opponent', 'stun_opponent', 'haste_self'];
  ArenaController? _controller;
  ArenaEffects? _effects;
  String? _message;
  bool _loading = true;
  late final TextEditingController _seedCtrl =
      TextEditingController(text: '$_seed');

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      _stadiums = await Arena.stadiums.list();
      if (_stadiums.isNotEmpty) _stadiumId = _stadiums.first.id;
      var presets = <BeyBuild>[];
      try {
        presets = await Arena.parts.presets();
      } catch (_) {}
      if (presets.length < 2) {
        final blades = await Arena.parts.blades();
        final ratchets = await Arena.parts.ratchets();
        final bits = await Arena.parts.bits();
        final rng = math.Random(_seed);
        presets = [
          for (var i = 0; i < 6; i++)
            randomBey(rng, blades, ratchets, bits, 'random-$i'),
        ].whereType<BeyBuild>().toList();
      }
      if (presets.isEmpty) {
        _message = ArenaText.current.noParts;
        return;
      }
      final half = math.min(3, (presets.length / 2).ceil());
      _a = presets.take(half).toList();
      _b = presets.skip(half).take(3).toList();
      if (_b.isEmpty) _b = [presets.first];
      await _apply();
    } catch (e) {
      _message = '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  ArenaConfig get _config => Arena.config.copyWith(
      mode: _game ? ArenaMode.game : ArenaMode.simulation,
      abilities: _abilities);

  Map<int, LaunchInput> get _launch => {
        if (_rpmA != null) 0: LaunchInput(rpm: _rpmA!),
        if (_rpmB != null) 1: LaunchInput(rpm: _rpmB!),
      };

  /// The odds of what is picked now, or null with an empty team.
  Future<MatchOdds?> _odds(int matches) async {
    if (_a.isEmpty || _b.isEmpty) return null;
    return MatchOdds(
      config: _config,
      stadium: await Arena.stadiums.load(_stadiumId),
      teamA: _a,
      teamB: _b,
      matches: matches,
      seed: _seed,
      fixedLaunch: _launch,
      auraLoadout: const {0: _cpuAuras, 1: _cpuAuras},
    );
  }

  Future<void> _apply({bool play = false}) async {
    if (_a.isEmpty || _b.isEmpty) {
      setState(() => _message = ArenaText.current.needBeys);
      return;
    }
    final stadium = await Arena.stadiums.load(_stadiumId);
    if (!mounted) return;
    final ai = {if (_aiA) 0, 1};
    final launch = _launch;
    final effects = await Arena.effects();
    if (!mounted) return;
    final old = _controller;
    if (old != null &&
        identical(old.stadium, stadium) &&
        old.isGame == _game &&
        old.config.abilities == _abilities) {
      old.restart(
          seed: _seed, teamA: _a, teamB: _b, aiSides: ai, fixedLaunch: launch);
    } else {
      old?.dispose();
      _controller = ArenaController(
        config: _config,
        stadium: stadium,
        teamA: _a,
        teamB: _b,
        seed: _seed,
        aiSides: ai,
        fixedLaunch: launch,
        auraLoadout: const {0: _cpuAuras, 1: _cpuAuras},
      )..effectLife = effects.lifeOf;
    }
    _effects = effects;
    if (play) _controller?.play();
    setState(() => _message = null);
  }

  @override
  void dispose() {
    _controller?.dispose();
    _seedCtrl.dispose();
    super.dispose();
  }

  Widget _setup(BuildContext context) {
    final text = ArenaText.current;
    const palette = ArenaPalette();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamEditor(
          title: text.sideA,
          team: _a,
          parts: Arena.parts,
          color: palette.side(0),
          onChanged: (t) => setState(() => _a = t),
        ),
        const SizedBox(height: 10),
        TeamEditor(
          title: text.sideB,
          team: _b,
          parts: Arena.parts,
          color: palette.side(1),
          onChanged: (t) => setState(() => _b = t),
        ),
        const SizedBox(height: 10),
        StadiumPicker(
          stadiums: _stadiums,
          value: _stadiumId,
          onChanged: (v) {
            setState(() => _stadiumId = v ?? _stadiumId);
            _apply();
          },
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(text.abilitiesOn),
          subtitle: Text(text.abilitiesHint),
          value: _abilities,
          onChanged: (v) => setState(() => _abilities = v),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _seedCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: text.seed,
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.casino_outlined),
                    onPressed: () {
                      _seed = math.Random().nextInt(1 << 30);
                      _seedCtrl.text = '$_seed';
                    },
                  ),
                ),
                onChanged: (v) => _seed = int.tryParse(v) ?? _seed,
              ),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('${text.sideA} ${text.ai}'),
              Switch(value: _aiA, onChanged: (v) => setState(() => _aiA = v)),
            ]),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(text.modeSimulation)),
                ButtonSegment(value: true, label: Text(text.modeGame)),
              ],
              selected: {_game},
              onSelectionChanged: (v) => setState(() => _game = v.first),
            ),
            LaunchRpmPicker(
              label: text.sideA,
              config: Arena.config.launch,
              rpm: _rpmA,
              color: palette.side(0),
              onChanged: (v) => setState(() => _rpmA = v),
            ),
            LaunchRpmPicker(
              label: text.sideB,
              config: Arena.config.launch,
              rpm: _rpmB,
              color: palette.side(1),
              onChanged: (v) => setState(() => _rpmB = v),
            ),
            FilledButton.icon(
              onPressed: () => _apply(play: true),
              icon: const Icon(Icons.restart_alt),
              label: Text(text.start),
            ),
          ],
        ),
      ],
    );
  }

  Widget _controls(ArenaController c) {
    final text = ArenaText.current;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton.filled(
            tooltip: c.playing ? text.pause : text.play,
            onPressed: c.isOver ? null : c.togglePlay,
            icon: Icon(c.playing ? Icons.pause : Icons.play_arrow),
          ),
          IconButton(
            tooltip: text.step,
            onPressed: c.isOver ? null : () => c.stepOnce(),
            icon: const Icon(Icons.skip_next),
          ),
          TextButton(
              onPressed: c.isOver ? null : () => c.stepSeconds(1),
              child: Text(text.plusSecond)),
          TextButton(
              onPressed: c.isOver ? null : c.skipToEnd,
              child: Text(text.skipToEnd)),
          SegmentedButton<double>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0.25, label: Text('¼×')),
              ButtonSegment(value: 1, label: Text('1×')),
              ButtonSegment(value: 2, label: Text('2×')),
              ButtonSegment(value: 4, label: Text('4×')),
            ],
            selected: {c.speed},
            onSelectionChanged: (s) => c.speed = s.first,
          ),
          if (!_aiA) XDashButton(controller: c, size: 48),
          Text(
              '${text.round(c.match.round)} - ${c.roundTime.toStringAsFixed(1)} s'
              '${c.isOver ? ' - ${c.winnerSide == null ? text.draw : text.sideWins(c.winnerSide!)}' : ''}'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final c = _controller;
    return Scaffold(
      appBar: AppBar(title: Text(text.simulator), actions: [
        IconButton(
          tooltip: text.howToPlay,
          icon: const Icon(Icons.help_outline),
          onPressed: () => showHowToPlay(context),
        ),
      ]),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 900;
                final arena = c == null
                    ? const SizedBox.shrink()
                    : AspectRatio(
                        aspectRatio: 1,
                        child: ArenaView(
                          controller: c,
                          imageResolver: Arena.settings.imageResolver,
                          effects: _effects,
                          overlay: (context, tf) => ListenableBuilder(
                            listenable: c,
                            builder: (_, __) =>
                                c.slowing && !c.aiSides.contains(0)
                                    ? GameSlowOverlay(controller: c, tf: tf)
                                    : const SizedBox.shrink(),
                          ),
                        ),
                      );
                final huds = c == null
                    ? const SizedBox.shrink()
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                            Expanded(child: SideHud(controller: c, side: 0)),
                            const SizedBox(width: 16),
                            Expanded(child: SideHud(controller: c, side: 1)),
                          ]);
                final labels = [text.setup, text.odds, text.log, text.stats];
                final chips = SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var i = 0; i < labels.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(labels[i]),
                          selected: _tab == i,
                          onSelected: (_) => setState(() => _tab = i),
                        ),
                      ),
                  ]),
                );
                // Setup and odds take the height they need; the log and
                // the numbers scroll on their own.
                Widget tab({required bool fill}) {
                  final own = _tab < 2 || c == null;
                  final Widget child = _tab == 1
                      ? OddsPanel(start: _odds)
                      : _tab == 0 || c == null
                          ? _setup(context)
                          : _tab == 2
                              ? ArenaEventLog(controller: c)
                              : ArenaStatsPanel(
                                  config: c.config, teams: [c.teamA, c.teamB]);
                  if (fill) {
                    return own
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.all(12), child: child)
                        : child;
                  }
                  return own ? child : SizedBox(height: 360, child: child);
                }

                final message = _message == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(_message!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      );
                if (wide) {
                  return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: Column(children: [
                              if (c != null) _controls(c),
                              const SizedBox(height: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                    maxWidth:
                                        math.max(
                                        200.0, math.min(720.0, box.maxHeight - 120))),
                                child: arena,
                              ),
                              const SizedBox(height: 8),
                              huds,
                            ]),
                          ),
                        ),
                        SizedBox(
                          width: 380,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(12, 12, 12, 0),
                                    child: chips),
                                message,
                                Expanded(child: tab(fill: true)),
                              ]),
                        ),
                      ]);
                }
                return ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Center(
                      child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: math.max(
                                  200, math.min(600, box.maxHeight * 0.75))),
                          child: arena),
                    ),
                    const SizedBox(height: 8),
                    if (c != null) _controls(c),
                    const SizedBox(height: 8),
                    huds,
                    message,
                    const SizedBox(height: 8),
                    chips,
                    const SizedBox(height: 12),
                    tab(fill: false),
                  ],
                );
              }),
      ),
    );
  }
}
