# Bey Arena: handover manual

As of 2026-12-09, at **v4.2** (drops 1 and 2 of 3 of v4). Put this file in `lib/features/bey_arena/` next to `AGENTS.md` (the rules for AI agents) and `TEST_SETUP.md`.

## 1. What it is
Bey Arena is an auto-battler built from real Beyblade X parts. It lives in one folder, `lib/features/bey_arena/`, and runs in the main app and in the invite-only test app.

**What works:**
- matches;
- test-mode progression (XP, shop, summons, crafter, skill trees);
- every screen, including the simulator.

**Not built yet:** the Supabase player data (`live/`). v4 drop 3 (roguelike stages, hordes, bosses, rivals, MC economy, part unlocks) are next.

**A match** is Pokemon-style:
- Up to 3 beys a side. The winner of a round stays in.
- The player's only control is the X-Dash button.
- Everything else runs on its own: abilities, statuses, and the finishes (burst, spin, over, Xtreme).

## 2. Folder map
About 9,700 lines of Dart in 58 files. Start with `bey_arena.dart`, which lists what a host imports.

| Path | What lives there | Key files |
| --- | --- | --- |
| `bey_arena.dart` | Public exports for host apps | |
| `engine/` | The game rules, pure Dart | `bey_arena_engine.dart` |
| `engine/config/` | Every number you can tune, plus the test and production presets | `arena_config.dart`, `env/arena_env.dart` |
| `engine/model/` | Parts and beys | `part_spec.dart` (`PartSpec`, `scopedId`, `carrier`, `conflict`), `bey_build.dart` |
| `engine/sim/` | Physics, rounds, 3v3 matches, events | `battle.dart`, `match.dart`, `resolver.dart`, `unit.dart` |
| `engine/mechanics/` | Keywords and statuses | `keyword.dart`, `builtin_keywords.dart`, `status.dart` |
| `engine/stadium/` | Stadiums built from SVG layers | `stadium.dart`, `svg_geometry.dart` |
| `engine/stats/` | Each bey's resolved stats | `stat_sheet.dart` |
| `engine/data/` | Reads `part_mechanics.json` | `part_mechanics.dart` |
| `data/` | Catalog to engine, asset loaders, profile store, images | `beyblade_adapter.dart`, `arena_parts_source.dart`, `arena_profile_store.dart`, `arena_images.dart` |
| `progression/` | Profile, curves, shop, summons, crafter, skill trees (pure Dart) | `arena_profile.dart`, `progression_rules.dart`, `progression_config.dart` |
| `presentation/controller/` | State for the screens | `arena_progress.dart`, `arena_controller.dart` |
| `presentation/pages/` | Hub, roster, bey, shop, summon, simulator, battle | |
| `presentation/widgets/` | Renderer, HUD, part picker, avatars | `arena_view.dart`, `progress_widgets.dart`, `bey_picker.dart` |
| `presentation/arena_text.dart` | All screen text | `ArenaText` |
| `di/` | GetIt registration and the `Arena` shortcuts | `bey_arena_dependencies.dart` |
| `routes/` | go_router routes | `bey_arena_routes.dart` |
| `ui/arena_ui.dart` | The one Material import | |
| `test_env/` | Test app only: local store and parts sources | `local_arena_store.dart`, `hive_arena_key_value.dart`, `fixture_parts_source.dart`, `bundled_catalog_parts_source.dart` |

Outside the folder:
- `assets/bey_arena/` holds:
  - `config/`: `progression.json`, `skill_trees.json`, `part_mechanics.json`, `abilities.json`, `stages.json`;
  - `stadiums/<id>/`: six stadiums, SVG layers and `stadium.json` each (`STADIUMS.md`);
  - `fallback/`: 5 archetype webp images.
- `tool/` holds offline command-line checks (section 9).

## 3. How it runs
```
Parts catalog (features/beyblade)    Config JSON                     ArenaProfileStore
  -> BeybladeAdapter                 (progression, skill_trees)      (memory | Hive | Supabase later)
     scoped ids, mechanics keywords    -> ArenaRules (pure)                 ^ load / save
  -> ArenaPartsSource                       |                               |
            \_______________________________v_______________________________/
                                    ArenaProgress
                 loads parts and profile, migrates old ids, applies rules, saves
                      |  team builds                           ^ result: XP, MC   
                      v                                        |
          Screens -> BattleSetup -> Battle page (ArenaController) -> Engine match
                                                                   (seeded 3v3, SVG stadium)
```
Screens only read `ArenaProgress`. A battle reports back through `recordBattle`, which applies `ArenaRules.applyBattle` and saves. Build ids starting `owned:` tell the rules which roster beys fought.

## 4. Engine
- **Deterministic.** The same teams, stadium, seed and X-Dash taps always give the same match, so a server can re-run one to check it.
- **Two kinds of numbers:**
  - physical (from the parts, never scaled): mass, radius, friction, dash, height;
  - combat (scaled by level, mastery and skills): HP, attack, defense, stamina, burst resistance.
- **Damage** = impulse × ratio(attack, defense) × (1 − guard).
  - Guard comes from defense and the current spin.
  - A pierce hit (`low_profile`) skips guard.
- **Burst** chance is 0 above the threshold (30% HP by default). Below it, the chance rises as HP falls.
- **Combos** are blade + ratchet + bit.
  - The ratchet is left out when the blade or the bit has it built in (`integratedRatchet`).
  - `PartSpec.carrier` names the part that carries it.
  - `PartSpec.conflict` blocks pairing two built-in parts.
- **Keywords** are the special rules.
  - Hooks: `onAttach`, `onRoundStart`, `onTick`, `modifyStats`, `onBeforeHit`, `onAfterHit`, `onKnockedOut`.
  - Built-in: `dynamic_stat`, `dual_mode`, `split`, `low_profile`, `burst_guard`, `burst_breaker`, `smash`, `spin_steal`, `haste`, `jolt`, `regen`.
  - Statuses: `stunned`, `slowed`, `hasted`, `silenced`, `regen`, `shielded`.
- **Config:** every number is in `ArenaConfig`.
  - `ArenaEnvironment.test` has a faster X-Dash charge (0.12/s) and sudden death at 45 s.
  - `.current` uses the production values.
- **Feel (v4.1):** bits orbit in their spin direction and break out toward the rail (aggression, attack, unbalance); unbalanced blades randomise the push of each hit and sometimes throw beys further; recoil bounces smash attackers; ratchet unbalance helps pocket comebacks; stable beys burst later. All numbers in `MotionConfig` / `ContactConfig`; per-part values from the catalog ratings, then tip shape, then archetype. Dash only matters on the rail.
- **Auras:** the `aura` keyword buffs or debuffs a stat of self, allies or enemies within a radius (`modifyOther` hook).
- **Bullet Griffon:** blades with catalog halves split into the real halves (top = attacker, bottom keeps the bit and its type).
- **Boss scale:** `BeyBuild.scale` = size only.
- **Stadiums** are SVG layers: a slanted platform with a dish, a rail on it, attached pockets, a boundary (`barriers.svg`), and optional moving obstructions. Rules: `STADIUMS.md`. Abilities: `ABILITIES.md`. Walls and barriers sit in a `SegmentGrid`; obstructions are tested in their rest frame; more than 16 beys switch to a grid broadphase.
  - A pocket whose id or class contains `xtreme` is an Xtreme pocket.
  - `stadium.json` holds the diameter (420 mm by default), the concavity and the spawn points.
  - Export flattened shapes, because group transforms aren't read.

## 5. Progression
- **`ArenaProfile` (JSON)** holds:
  - version, playerId, name, rng seed, xp, wallet;
  - roster (blade id → `OwnedBey`), spirits (per blade), parts (owned ratchet and bit ids), pity (per banner), team;
  - wins, losses, claimed level rewards, cleared stages (stage id → clears).
- **`OwnedBey`** holds the bey's xp, mastery, `ratchetId`, `bitId`, mode choices and unlocked skill nodes.
- **Ids are scoped** (`blade:5`, `ratchet:2`, `bit:7`). `ArenaProgress._scopeIds` moves saves from before v3.4 onto them.

| Config file | Holds |
| --- | --- |
| `progression.json` | currencies (MC, gems, tokens, skill points), starting wallet (500 MC, 60 gems), player and bey curves, starters (3 blades, 2 ratchets, 3 bits), an unlock every 3 levels, 10 spirits to unlock, mastery costs, banners, battle rewards, shop prices (blades by rarity, bits by stats, overrides), `exchange`, `skillPoints`, `currencyMigration`, `rarityByName` |
| `skill_trees.json` | 6 nodes per archetype, plus optional per-blade trees matched by name; nodes cost skill points |
| `stages.json` | chapters of stages; waves of hordes, bosses, mega bosses and rivals (README §5c) |
| `part_mechanics.json` | keywords per part (`"id": "bit:12"` or a name match) and per archetype (`"blade:attack"`) |

**Rules to know:**
- Rarity comes from `rarityByName`. When no name fragment matches, a stable hash of the id decides: 60% common, 30% rare, 10% epic.
- A shop part's unlock level (1–20) is a hash of `shop:<id>`.
- A new profile's seed comes from the clock, so the starters differ on each fresh start.
- **Equip:**
  - a built-in blade drops its ratchet;
  - a built-in bit sets the ratchet aside until a normal bit goes back on;
  - a normal bey always keeps a ratchet.
- A profile with no beys, made before the catalog synced, starts over. If it has already played, it keeps its progress and is given the starters.
- **Stores:**
  - `MemoryProfileStore` is the default and is lost on restart.
  - `LocalArenaStore` (Hive) is for the test app.
  - The Supabase store for the main app isn't built yet.

## 6. UI
| Route | Page | Notes |
| --- | --- | --- |
| `/arena` | `ArenaHubPage` | level, XP, wallet, team; Battle, Your beys, Shop, Summon, Free team, Simulator; Start over (test mode) |
| `/arena/roster` | `ArenaRosterPage` | owned and locked beys, shown with `ComboAvatar` |
| `/arena/bey/:bladeId` | `ArenaBeyPage` | level, mastery, spirits, ratchet and bit, modes, crafter, skill tree |
| `/arena/shop` | `ArenaShopPage` | ratchets and bits; two prices and an unlock level each |
| `/arena/summon` | `ArenaSummonPage` | 1 or 10 pulls, odds, pity |
| `/arena/simulator` | `ArenaSimulatorPage` | teams, stadium, seed, AI on/off, step and speed controls, log, stats |
| `/arena/battle` | `ArenaBattlePage` | landscape; needs `BattleSetup` as `extra` |

**Widgets:**
- `BladeAvatar` draws the blade image, or the archetype fallback.
- `ComboAvatar` draws the blade large, with the ratchet and the bit stacked small at its top right. A link badge stands in for a built-in ratchet.
- `BeySprite` is the battle sprite: a glow in the side colour, with the blade turning in its spin direction.

**Images:** `defaultArenaImageResolver` loads web URLs, `assets/` paths, `data:` URIs and catalog images downloaded to the device (not on web). Anything else shows the archetype fallback. Hosts can pass their own resolver.
- The catalog sheets hold no pictures. The main app downloads them per generation as an image pack (`beyblade_images_<generation>.zip` on its GitHub release) and writes the local file paths into the parts.
- So in the main app, arena pictures appear only for generations whose pack was downloaded on that phone. On web they never appear.
- The test app reads the pack from `assets/beyblade_images/` through `test_env/bundled_catalog_images.dart`.

## 7. Host integration
See `AGENTS.md` section 2 for the full contract. In short:
```dart
BeybladeDependencies.init();      // main app: the catalog first
BeyArenaDependencies.init();      // catalog parts, in-memory store until live/ exists
routes: [...BeyArenaRoutes.routes]
context.push(BeyArenaRoutes.hub); // the Beyblade menu's "Game"; "Simulator" next to it (manage_hub.dart)
```
- **pubspec assets:** each folder in `assets/bey_arena/stadiums/`, plus `config/`, `effects/` and `fallback/` (full list in `HOST_SETUP.md`).
- **Packages:** `get_it`, `go_router`, `material_ui`; the test app also needs `hive_ce` and `hive_ce_flutter`; the catalog entities need `equatable`.
- **Translation:** subclass `ArenaText` and set `ArenaText.current`.

## 8. Common tasks
- **New mechanic:**
  1. Extend `KeywordInstance` (or `ActiveKeyword` for something with a cooldown).
  2. Register it in `builtin_keywords.dart`.
  3. Attach it in `part_mechanics.json` or `skill_trees.json`.
  4. Add a self-test case.
  ```dart
  class MyKeyword extends KeywordInstance {
    MyKeyword(super.spec);
    @override
    void modifyStats(BeyUnit u, StatSink s) => s.mult(StatId.attack, 1.1);
  }
  ```
- **Mechanic on a part:** add `{"id": "bit:12", "keywords": [...]}` or `{"match": {"kind": "blade", "name": "griffon"}, ...}` to `part_mechanics.json`.
- **New stadium:**
  1. Create `assets/bey_arena/stadiums/<id>/` with the 5 SVGs and `stadium.json`.
  2. List the folder in `pubspec.yaml`.
  3. Add the id to `stadiumIds` in `BeyArenaSetup`.
- **Rewards, prices, curves, starters:** edit `progression.json`, then run the progression self-test.
- **Combat tuning:** change `ArenaConfig` or the env presets, then run the balance tool.
- **New text:** add a getter to `ArenaText`.
- **New parts source:** implement `ArenaPartsSource` with scoped ids.

## 9. The `tool/` scripts
Command-line checks that run with plain `dart`, with no device and no Flutter. They live outside `lib/`, so they're never built into either app. **Neither app needs them.** They're for whoever changes the engine or the rules.

| Command | What it does |
| --- | --- |
| `dart run tool/arena_selftest.dart` | 44 engine checks (damage, burst, keywords, statuses, stadium, matches). Exits with an error if any fail |
| `dart run tool/progression_selftest.dart` | 71 checks: curves, rewards, shop, summons, crafter, skill trees, built-in ratchets, store |
| `dart run tool/arena_cli.dart 42` | Plays one seeded 3v3 match and prints its log |
| `dart run tool/arena_balance.dart 20` | Every sample bey against every other: finish types and win rates |
| `tool/arena_fixtures.dart` | Sample beys and the stadium loader the scripts share (not run on its own) |

Run them from the project root. They read `assets/bey_arena/` and import `../lib/features/bey_arena/...`. The latest copies are `arena_*.dart` from the v3.1 zip and `progression_selftest.dart` from the v3.2 zip.

## 10. Known issues, roadmap, history
**Known issues and open decisions:**
- v3.3 through v4.3 and the test kit were checked by script only, with no compile: brackets, imports, parameters and Dart 3.5 rules. Run `flutter analyze` and the self-tests.
- Starter beys differ on each new profile because the seed comes from the clock. A fixed test seed would need a new `BeyArenaSetup` option.
- An "unlock everything" switch for testers was offered but isn't built.
- The arena uses the host's base theme. It isn't on the soft or tournament styles yet, and its text isn't in TrTokens.
- `playerId` defaults to `'local'`. The main app must pass the user id once `live/` exists.
- Older copies of `part_mechanics.json` still have the Hells and Nether placeholders, which v3.1 removed.
- Images downloaded to the device aren't read on web.

**Roadmap:**
1. App side, in Supabase:
   - level curves and their admin;
   - app XP from verified matches;
   - exalted and coveted rarities, tier icons;
   - badges on decks with badge XP, card stars;
   - admins giving any tier.
2. `live/`: Supabase player data, the server re-checking seeded results, leaderboards.
3. Later: PvP over Supabase Realtime (a shared seed; only X-Dash taps are sent). Flame can replace the CustomPainter renderer.

| Version | What changed |
| --- | --- |
| v5.0 | Rail ring on the platform (60% catch), concave centre dish, spirals in/out (attack-scaled, supporting coefficient, contact checks), spin-friction momentum exchange; simulation/game modes; game mode time slow, gauges, drawn paths (smoothed), 9 auras with an aura skill tree; SP rewards per result (+ server table), PvP SP rule; campaign per-stat modifiers and auras (CAMPAIGNS.md) |
| v4.3 | Stages (`StageRun`, `stages.json`: hordes streamed by the thousand, bosses, mega bosses, rival decks), mid-battle launches, per-bey drop-in, `MatchRunner`; MC economy with gem/token exchange, skill points for skill trees, blades in the shop, bit prices by stats, coins → MC migration |
| v4.2 | Launch minigame before every round (drop point, 3-2-1-GO, swipe → RPM), CPU launches by bit type, simulator RPM selector, drop-in animation, burst debris animation, sprite-sheet effects (`effects.json`) with 3 samples |
| v4.1 | Bit orbits and breakouts, blade/ratchet/bit unbalance, contact randomness, recoil, stability, auras, Bullet Griffon from catalog halves, boss scale, barriers and moving obstructions, wall grid and horde broadphase, 15 new catalog columns, demo `obstacles` stadium |
| v3.4 | Part ids scoped by kind; old saves migrated; images read from downloaded files and data URIs. Test kit: simulated parts, bundled real catalog, launch configs |
| v3.3 | Starters given to old empty profiles; `ComboAvatar`; the battle sprite is the spinning blade; team slots in the picker |
| v3.2 | Ratchets built into blades or bits; "Built into {part}" slot; "Needs a ratchet" on the roster |
| v3.1 | Hells and Nether placeholder mechanics removed |
| v3 | Engine, screens, test-mode progression |

## 11. The catalog outside the arena (for reference)
- The main app bundles the catalog as JSON sheets in `assets/beyblade_data/` (`blades.json`, `ratchets.json`, `bits.json`, …, `manifest.json`).
- **Live updates use a manifest row** in `beyblade_inventory.catalog_releases`:
  - columns: `version`, `channel`, `release_tag`, `data_url`, `data_sha256`, `image_packs`, `notes`, `published_at`, `is_active`;
  - phones read it through `public.beyblade_catalog_manifest(p_channel)`, which returns the newest active row for the channel (`stable`);
  - phones download `data_url` (`catalog.zip`), check `data_sha256`, then replace their catalog.
- **Publishing:** the admin app's Catalog releases page (sql/151) adds releases and switches them on or off.
