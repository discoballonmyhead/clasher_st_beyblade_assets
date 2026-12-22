# Bey Arena: rules for AI agents

Put this file in `lib/features/bey_arena/` as `AGENTS.md`, and copy it as `CLAUDE.md` (or the rules file your AI tool reads). Any AI working on the Bey Arena must follow it. The goal: the arena stays a drop-in feature folder, and the host app (the main app or the test app) links to it in three lines with nothing else to change.

Read `HANDOVER.md` for how the arena works and `TEST_SETUP.md` for the test project.

---

## 1. Hard rules (never break these)

**Code**
1. **Dart language 3.5** (`sdk: ^3.5.0`).
   - No wildcard parameters `(_, _)`. Use `(_, __)`, `(_, __, ___)`.
   - No null-aware collection elements (`[?x]`, `{?k: v}`). Use `if (x != null) x`.
2. **`engine/` and `progression/` are pure Dart.** Only `dart:math`, `dart:collection` and `dart:convert`, plus relative imports inside those folders. No Flutter, no packages. They must run under plain `dart run`.
3. **Relative imports only** inside `lib/features/bey_arena/`. Never `package:clasher_st/...` or any other app package name.
4. **The only links out of the folder** are:
   - `../../beyblade/domain/entities/entities.dart` and `../../beyblade/domain/repositories/beyblade_data_repo.dart` (the parts catalog);
   - `test_env/bundled_catalog_parts_source.dart` also uses `../../beyblade/data/models/models.dart`.
   Add no other host imports.
5. **Material comes from one file.** Screens import `ui/arena_ui.dart`, never `package:flutter/material.dart` or `package:material_ui/...` directly.
6. **All player-facing text** goes in `presentation/arena_text.dart` (`ArenaText`), with an English default.
7. **Determinism.** Nothing under `engine/` may use `DateTime.now()`, `Random()` without a seed, timers or I/O. Randomness goes through `ArenaRng` and a seed. The same seed and the same inputs must give the same match.
8. **Missing data is `null`, never 0.** The engine fills gaps from `ArenaConfig.defaults`.
9. **Part ids are scoped by kind:** `blade:12`, `ratchet:12`, `bit:12`, built with `PartSpec.scopedId`. Never use a raw catalog `dataId` as an arena id. The catalog numbers each sheet from 1, so raw ids collide.
10. **Tuning numbers live in config.** Movement, contact and feel numbers go in `MotionConfig` / `ContactConfig` (`engine/config/feel_config.dart`), never as literals in `battle.dart`. Part feel comes from catalog ratings (0–10), then the bit's tip shape, then its archetype.
11. **Obstructions move by battle time only** (`Obstruction.poseAt(t)`), never by wall-clock time or randomness, so seeded matches replay.
12. **Boss `scale` changes size only** (drawing and collision radius). Never scale stats or mass with it.
13. **Effects never touch the match.** Animations, debris and sprite effects use their own `math.Random`, never the battle's `ArenaRng`, and never change units. The launch minigame only produces a `LaunchInput`.
14. **Rules are pure.** `ArenaRules` methods take a profile and return a new one, or an error with the profile unchanged. They never change the profile they were given.

**Security**
15. **Don't touch signing or `key.properties`.**
16. **Secrets only in `env/*.json`**, passed with `--dart-define-from-file`. service_role, secret and payment keys never go in the app or in this folder.
17. **The arena never moves the app's real currencies.** Arena MC, gems, tokens and skill points live in `ArenaProfile` (the exchange only converts arena MC into arena gems or tokens). Anything that grants or spends real app currency, or gifts, must go through server functions in the future `live/` layer. Gifting must never move currency.

**Behaviour and delivery**
18. **Don't change existing behaviour that wasn't asked about.** Fix what you're asked to fix and don't touch unrelated code.
19. **Comment out dead UI as `// LEGACY:`.** Don't delete it.
20. **Line endings:** keep each file's existing line endings. Bey Arena files are LF. Many host files are CRLF; keep them CRLF.
21. **UI:**
    - Bottom sheets get a `SafeArea`.
    - No RenderFlex overflows.
    - Sizes are responsive, and truncating text is the last resort (use `Wrap`, wrapping text, `FittedBox`).
22. **Deliver as a plain zip** of changed files at their `lib/...` (and `assets/...`, `sql/...`) paths, with a short README. No move or install scripts.

---

## 2. The host contract (keep it stable)

Hosts depend only on what's listed here. Changing any of it breaks the main app or the test app. If a change is truly needed, keep the old form working (a deprecated alias, a default value) and say so in the README.

### 2.1 Public entry: `bey_arena.dart`
It exports the DI and setup, routes, `BattleSetup`, the parts source and profile store interfaces, `ArenaConfig`, `ArenaEnvironment`, `ArenaText`, `ArenaProgress`, progression types and `defaultArenaImageResolver`. Hosts import only this file, plus `test_env/*` in the test app.

### 2.2 Wiring (three lines in a host)
```dart
BeyArenaDependencies.init(BeyArenaSetup(...)); // after the catalog's DI, if any
routes: [...BeyArenaRoutes.routes]
context.push(BeyArenaRoutes.hub);
```
Assets in the host's `pubspec.yaml`:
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

### 2.3 `BeyArenaSetup` (every field optional; keep the defaults)
| Field | Type | Default |
| --- | --- | --- |
| `environment` | `ArenaEnvironment` | `.current` |
| `config` | `ArenaConfig?` | the environment's config |
| `stadiumIds` | `List<String>` | `BeyArenaSetup.defaultStadiums` (six) |
| `partsSource` | `ArenaPartsSource Function(GetIt)?` | the catalog if `BeybladeDataRepo` is registered, else an empty `StaticPartsSource` |
| `profileStore` | `ArenaProfileStore Function(GetIt)?` | `MemoryProfileStore` |
| `imageResolver` | `ArenaImageResolver` | `defaultArenaImageResolver` |
| `bundle` | `AssetBundle?` | `rootBundle` |
| `playerId` | `String Function(GetIt)?` | `'local'` |

`BeyArenaDependencies.init` is safe to call twice. `reset()` removes everything. Widgets use the `Arena.*` shortcuts (`settings`, `config`, `parts`, `stadiums`, `profile`, `progress`).

### 2.4 Routes (`BeyArenaRoutes`)
| Path | Notes |
| --- | --- |
| `/arena` (`hub`) | |
| `/arena/simulator` | |
| `/arena/roster` | |
| `/arena/bey/:bladeId` | build the path with `BeyArenaRoutes.beyPath(id)`, which URL-encodes the scoped id |
| `/arena/shop` | |
| `/arena/summon` | |
| `/arena/stages` | v4.3; starts a stage through `/arena/battle` with `BattleSetup.stage` |
| `/arena/battle` | needs `BattleSetup` as `extra`; `onFinished` returns the lines for the result card |

### 2.5 Interfaces hosts implement
```dart
abstract class ArenaPartsSource {
  Future<List<PartSpec>> blades();
  Future<List<PartSpec>> ratchets();
  Future<List<PartSpec>> bits();
  Future<List<BeyBuild>> presets();
  Future<BeyBuild?> build({required String id, required String bladeId, String? ratchetId,
      required String bitId, Map<PartKind, int> modes, int level, String? name});
}

abstract class ArenaProfileStore {
  Future<ArenaProfile?> loadProfile();
  Future<void> saveProfile(ArenaProfile profile);
  Future<void> clearProfile();
  Future<List<SavedTeam>> teams();
  Future<void> saveTeam(SavedTeam team);
  Future<void> deleteTeam(String id);
}
```
Ready-made implementations:
- Parts: `CatalogPartsSource`, `StaticPartsSource`, `test_env/FixturePartsSource`, `test_env/BundledCatalogPartsSource`.
- Profile stores: `MemoryProfileStore`, `test_env/LocalArenaStore`.

### 2.6 Saved data (backward compatible forever)
- `ArenaProfile` JSON (`toJson`/`fromJson`) and `SavedTeam`/`SavedBey` JSON are stored on players' devices, and later on the server.
  - New fields must be optional with defaults.
  - Never rename or reuse a key.
  - A format change needs a migration step in `ArenaProgress._load`, like `_scopeIds`.
  - Bump `ArenaProfile.version` when the shape changes.
  - Renamed currencies go in `progression.json` `currencyMigration` (old id → new id), which `ArenaRules.migrateWallet` applies on load. v4.3 moved `coins` to `mc`.
- `LocalArenaStore` keys: `bey_arena.profile.v1` and `bey_arena.teams.v1`.

### 2.7 Config files (data, not code)
- `assets/bey_arena/config/progression.json`
- `assets/bey_arena/config/skill_trees.json`
- `assets/bey_arena/config/stages.json` (v4.3). Parts are catalog data ids; unknown ones are picked at random and logged, never a crash.
- `assets/bey_arena/config/part_mechanics.json`. Its `"id"` entries use the scoped form (`"bit:12"`).

Keep the readers tolerant: a missing or broken file falls back to defaults and must not crash.

---

## 3. Where to make common changes

| Task | Where |
| --- | --- |
| New mechanic | A `KeywordInstance` or `ActiveKeyword` class, registered in `engine/mechanics/builtin_keywords.dart`. Never special-case it inside `sim/`. |
| Mechanic on a part | `part_mechanics.json` (`id`, `match` by name, or `archetypes`) |
| Balance numbers | `ArenaConfig` or the presets in `engine/config/env/arena_env.dart` |
| Rewards, prices, curves, starters | `progression.json` |
| Skill nodes | `skill_trees.json` (costs in `sp`, skill points) |
| Stages, hordes, bosses, rivals | `stages.json` (README §5c). Engine: `StageRun` / `MatchRunner`; don't add stage logic to `ArenaMatch` |
| Exchange rates, skill points per level, blade and bit prices | `progression.json` `exchange`, `skillPoints`, `shop` |
| New stadium | `assets/bey_arena/stadiums/<id>/` (layers and rules: `STADIUMS.md`), listed in `pubspec.yaml`, plus `stadiumIds` |
| Moving obstruction | A shape in `obstructions.svg` with an `id`, and its `rotate` / `slide` / `restitution` / `damage` in `stadium.json` `obstructions` |
| Buff or debuff aura | An `aura` keyword (`target`, `radius`, `mult` / `add`) on a part (`part_mechanics.json`) or a skill node |
| Spawn, hit or burst effect | A sprite sheet in `assets/bey_arena/effects/` and its entry in `effects.json` (README §5b) |
| Launch RPM range, CPU launches, drop rules | `LaunchConfig` (`engine/config/feel_config.dart`) |
| How bits move, contact randomness | `MotionConfig` / `ContactConfig` defaults and tip shapes; the catalog ratings per part |
| New catalog column for the arena | main app `entities.dart` + `models.dart` (keep CRLF), then `beyblade_adapter.dart`, then a `PartSpec` field (nullable) |
| New screen text | `ArenaText` |
| New parts source | Implement `ArenaPartsSource` and use scoped ids |
| Server-side player data | A new `live/` folder implementing `ArenaProfileStore`. Rewards are checked on the server. |

---

## 4. Before you hand work back

1. From the project root, run `dart run tool/arena_selftest.dart` and `dart run tool/progression_selftest.dart`. Both must pass. Add a check for anything new in the engine or the rules.
2. For balance changes, run `dart run tool/arena_balance.dart 20` and report the finish types and win rates.
3. `flutter analyze` must report no errors in `lib/features/bey_arena/`.
4. Grep your changes for these, and remove them:
   - `(_, _)`;
   - `[?` and `{?` (null-aware elements);
   - `package:` imports under `engine/` and `progression/`;
   - `DateTime.now` and unseeded `Random(` under `engine/`.
5. Check that the host contract (section 2) still matches: the same exports, `BeyArenaSetup` fields, routes and interfaces.
6. Check that old saves still load (`ArenaProfile.fromJson` on a v3.4 profile).
7. Write a README for the zip: what changed, which files, and anything the host must do. Keep it short.

## 5. Things that are not the arena's job
- Sign-in, the app's XP, app currencies, notifications and the main app's theme belong to the host.
- The arena uses the host's base theme. The soft and tournament styles aren't wired in yet. Ask before tying the arena to host theme code.
- Catalog sync and image downloads belong to the beyblade feature. The arena only reads parts through `ArenaPartsSource`.
