# Adding Bey Arena to an app

`bey_arena` is a feature folder like the others. It sits next to `beyblade/` (which supplies the parts) in `lib/features/`, in both the main app and the test app.

## 1. Files
```
lib/features/bey_arena/    (this folder)
assets/bey_arena/          stadiums, part_mechanics.json, fallback images
tool/arena_*.dart          engine self-test, CLI match, balance report (optional)
```
In `pubspec.yaml`, under `flutter: assets:`, add:
```yaml
    - assets/bey_arena/stadiums/standard/
    - assets/bey_arena/stadiums/twin_oval/
    - assets/bey_arena/stadiums/tri_breaker/
    - assets/bey_arena/stadiums/hex_citadel/
    - assets/bey_arena/stadiums/tilt_deck/
    - assets/bey_arena/stadiums/obstacles/
    - assets/bey_arena/config/
    - assets/bey_arena/effects/
    - assets/bey_arena/fallback/
```
Add one line per new stadium folder (see [STADIUMS.md](STADIUMS.md)). A stadium whose folder isn't listed can't load. Packages used: `get_it`, `go_router`, `material_ui`; the main app already has them. The test app also uses `hive_ce` (only in `test_env/hive_arena_key_value.dart`).

## 2. Material library
`ui/arena_ui.dart` exports `package:material_ui/material_ui.dart`. A project still on the framework's built-in Material changes that one line to `package:flutter/material.dart`.

## 3. DI
**Main app**, where the other features' `init()` calls run, after the catalog:
```dart
BeybladeDependencies.init();
BeyArenaDependencies.init();          // current environment, catalog parts, Supabase store later
```

**Test app** (invite-only, no sign-in, local data). Use the same `main` shape:
```dart
import 'package:get_it/get_it.dart';
import 'features/beyblade/di/beyblade_dependencies.dart';
import 'features/bey_arena/bey_arena.dart';
import 'features/bey_arena/test_env/hive_arena_key_value.dart';
import 'features/bey_arena/test_env/local_arena_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();   // hive_ce_flutter; skip if the app already does it
  BeybladeDependencies.init();
  BeyArenaDependencies.init(BeyArenaSetup(
    environment: ArenaEnvironment.test,     // test config preset
    profileStore: (_) => LocalArenaStore(HiveArenaKeyValue()),  // on this device only
  ));
  runApp(const TestApp());
}
```

Using `shared_preferences` instead of Hive: implement the three methods of `ArenaKeyValue` (read, write, remove) and pass that to `LocalArenaStore`.

**What `BeyArenaSetup` can change** (all optional):

| field | default |
|---|---|
| `environment` | `ArenaEnvironment.current` (or `.test`) |
| `config` | the environment's `ArenaConfig`, e.g. one built from your app constants |
| `stadiumIds` | `defaultStadiums` (all six), the folders under `assets/bey_arena/stadiums/` |
| `partsSource` | the catalog (`BeybladeDataRepo`) when registered |
| `profileStore` | in-memory (lost on restart). Test app: `LocalArenaStore`; main app: the Supabase store from `live/` (later) |
| `playerId` | `'local'`; the main app passes the signed-in user id |
| `spRewards` | v5: skill points per result from the server; null = `progression.json`. Main app: `(_) async => Map<String, int>.from(((await Supabase.instance.client.rpc('arena_sp_rewards')) as Map).map((k, v) => MapEntry('$k', (v as num).toInt())))` after running `sql/160_arena_sp_rewards.sql` |
| `imageResolver` | network, asset, data-URI and downloaded catalog images (files not on web), else the fallback image. Pass your own to change that |

**Registered in GetIt:**
- `ArenaSettings`
- `MechanicsLoader`
- `StadiumRepository`
- `ArenaPartsSource`
- `ArenaProfileStore`
- `ProgressionLoader` (progression.json, skill_trees.json)
- `ArenaProgress` (the player's progress for the screens)

Widgets read them through `Arena.parts`, `Arena.config`, `Arena.progress` and so on. `BeyArenaDependencies.reset()` removes them.

## 4. Routes
In the app's router, next to the other features:
```dart
routes: [
  ...BeybladeRoutes.routes,
  ...BeyArenaRoutes.routes,   // /arena, /arena/simulator, /arena/battle,
                              // /arena/roster, /arena/bey/:bladeId, /arena/shop, /arena/summon
  ...
]
```
**Beyblade menu:** `beyblade/presentation/widgets/manage_hub.dart` has a "Bey Arena" group with two entries: **Game**
(`BeyArenaRoutes.hub`) and **Simulator** (`BeyArenaRoutes.simulator`). Their pictures are
`assets/images/beyblade_home/arena.webp` and `arena_simulator.webp`; until you add them the icons show.

Open them from anywhere else with `context.push(BeyArenaRoutes.hub)` or `.simulator`.

The battle route needs a `BattleSetup` as `extra`. The hub builds one. To start a battle from elsewhere:
```dart
context.push(BeyArenaRoutes.battle, extra: BattleSetup(teamA: mine, teamB: theirs));
```
`BattleSetup.onFinished` runs once per finished match and returns lines for the result card. The hub's Battle uses it to give XP and MC; Stages pass `BattleSetup.stage` and record the stage the same way.

## 5. Screens
- **Hub:**
  - your name (tap the pencil to rename), level, bracket, XP bar, wallet, record and team;
  - "Battle" (your team vs a CPU team near your level, with rewards);
  - "Your beys", "Shop", "Summon";
  - "Free team" (any parts, no rewards) with "Quick battle", and "Simulator";
  - test mode only: "Start over" (asks first).
- **Your beys / Bey / Shop / Summon:** see README §6.
- **Simulator** (portrait; two columns on wide screens):
  - Setup: teams, stadium, seed, and AI on or off for side A. With AI off, you press the X-Dash yourself.
  - Controls: play / pause, step, +1 s, skip to the end, speed ¼× to 4×.
  - Tabs: the event log, and a stats tab with each bey's resolved numbers, mechanics and which values came from defaults.
- **Battle** (landscape lock while open, restored on exit):
  - HUDs: HP bar with the burst line, spin bar, status and ability chips, team dots.
  - X-Dash bottom-left (Space on a keyboard; P pauses), and a result card at the end.
  - Tall screens (web) switch to a column.

## 6. Translating
All text is in `presentation/arena_text.dart`. Subclass `ArenaText` and set `ArenaText.current = MyArenaText();` at start-up.
