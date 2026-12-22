# Bey Arena

An auto-battler built from real Beyblade X parts. It's a self-contained feature folder that you can copy into any Flutter project next to `features/beyblade`, which supplies the parts data.

```
lib/features/
  beyblade/            parts catalog (Blade, Ratchet, Bit, stats, images)
  bey_arena/
    bey_arena.dart     what a host app imports (DI, routes, BattleSetup)
    HOST_SETUP.md      wiring for the main app and the test app
    engine/            pure Dart, no Flutter, no packages: the whole game rules
    data/              catalog parts -> engine, stadium and mechanics loaders, profile store
    di/                BeyArenaDependencies.init() (GetIt)
    routes/            BeyArenaRoutes.routes (go_router)
    ui/arena_ui.dart   the one line that picks the Material library
    progression/       pure Dart: profile, level curves, shop, summons, crafter, skill tree
    presentation/      hub, roster, bey, shop, summon, simulator, battle, renderer, HUD
    test_env/          local store for the invite-only test app (Hive), no uploads
    live/              (later, main app) Supabase player data, XP, roster, shop
```

The rule that keeps it portable and testable: everything under `engine/` only uses `dart:math` and `dart:collection`, with relative imports. It runs in `dart run`, in tests, on a server (to re-check results) and in Flutter. Rendering only reads the engine's state.

---

## 1. A match

Matches are Pokémon-style:
- Each side brings up to 3 beys and fights until a side has none left.
- A round is a fight to the death between the active beys. The loser is out, and the winner stays in for the next round. It keeps its HP, and its spin is restored when relaunched (`MatchConfig.relaunchRestoresSpin`).
- A bey is knocked out by:
  - **Burst** (HP 0, or a burst roll);
  - **Spin** (spin energy 0);
  - **Over** or **Xtreme** (it falls into a pocket of that kind).
- Abilities and passives come from the parts and the bey's skill tree. They cast themselves whenever their cooldown is ready.
- The player has one control: the **X-Dash** button. It charges over time and when the bey is hit. Tapping it throws the bey to the Xtreme line and guarantees the grab. **Silenced** blocks it.
- After `suddenDeathAfter` seconds, spin drains faster, so every round ends.

## 2. Numbers

**Two kinds of numbers:**
- **Physical**, from the parts and never scaled by levels: mass, radius, friction, dash/drive, height.
- **Combat:** HP, attack, defense, stamina, burst resistance. Levels, mastery and skills scale these.

**Missing data is `null`, never 0.** The engine fills any missing stat from `ArenaConfig.defaults`:
- The fill-in is chosen by part kind (blade, ratchet, bit) and by archetype (attack, defense, stamina, balance).
- Mass has its own defaults per part kind.
- The adapter turns the catalog's 0 or blank values into `null`.

**Dynamic stats** (`25/55` in the catalog, like Turbo):
- They become a `dynamic_stat` keyword: the value moves from first to second once a share of spin is spent (default ¾).

**Dual-mode stats** (`25-55`, like Operate or Unicorn):
- They become a `dual_mode` keyword. The mode is picked before the battle, in `BeyBuild.modes`.

**Combos: blade + ratchet + bit.** The ratchet is skipped only when it's built in (catalog `hasIntegratedRatchet`), either on the **blade** (e.g. Bullet Griffon) or on the **bit** (e.g. Turbo):
- `BeyBuild.ratchetCarrier` (or `PartSpec.carrier(blade, bit)`) names the part that carries the ratchet. Its mass and stats stand for the ratchet in battle.
- A blade and a bit that both have a built-in ratchet can't go together (same rule as the catalog's `integratedRatchetConflict`).
- Picker and bey page: the ratchet slot shows "Built into {part}" and can't be changed. For a normal bey a ratchet must be picked; there's no "none".
- Equip:
  - a built-in blade drops any ratchet;
  - a built-in bit sets the ratchet aside, and it comes back when a normal bit goes on;
  - a normal bey can't drop its ratchet, and one without a ratchet gets the first one the player owns.
- A normal bey with no ratchet can't battle from the roster ("Needs a ratchet"). Anywhere else (old saves, an empty catalog), the engine fills in the default ratchet instead of battling without one.

**Damage:**
- `impulse × ratio(attack, defense) × (1 − guard)`, where `ratio` is clamped, then × the contact-points and unbalance spread.
- **Guard** comes from defense and the current spin. A **pierce** hit (Shark Scale's `low_profile`) ignores guard and hits HP directly.

**Burst:**
- The chance is 0 above the burst threshold, which is 30% HP by default.
- Below the threshold, it rises as HP falls: `maxChance × ((thr − hp%) / thr)^curve × hit strength × (1 − burst res)`.
- High defense lowers the threshold toward 25% (`BurstConfig.minThreshold`).
- Keywords can move the threshold. `burst_guard` lowers your own; `burst_breaker` raises the target's on hit.
- Stable beys (even blade and ratchet, low `unbalance`) lower it by up to 6 points more (`ContactConfig.stabilityThresholdDrop`).

**Feel (v4): how a bey moves and reacts.** From the catalog ratings (0–10), else the bit's tip shape, else its type (`MotionConfig`):
- **Bits** settle into an orbit (`orbitRadius`) in their spin direction and now and then **break out** toward the rail. How often: `aggression`, the attack stat and `unbalance` (bit), at full spin. Stable bits keep to their orbit even with high attack. `unbalance` also adds noise to the path; `friction` (grip) sets speed and control.
- **Dash only matters on the rail:** the X-Dash grab chance and the speed of an Xtreme run.
- **Blades:** `diameterMm` sets the collision size. Each hit's push turns off the line between the beys by a random angle (more with high `unbalance` and few `contactPoints`). Unbalanced blades may throw one or both beys further after a hit. `recoil` bounces a smash attacker back. Fewer contact points hit harder; unbalanced blades spread their damage.
- **Ratchets:** `unbalance` adds a pocket comeback chance (`ContactConfig.pocketEscapeChance`).
- **Boss size:** `BeyBuild.scale` changes how big the bey is drawn and its collision radius. Stats and mass never change.
- **Split blades:** a blade with `splitTopId` / `splitBottomId` (catalog `splitTopDataId` / `splitBottomDataId`) is linked to its halves by `linkSplitBlades`, which also hides the halves. At half HP (or `part_mechanics.json`'s `split` params) the top half spins on alone as an attacker and the bottom half keeps the bit and its type. Blades without halves still use the old `split` multipliers.

## 3. Mechanics: keywords (add new ones without touching the engine)

Every special rule is a **keyword**: a small class registered by id, attached to a part, a bey or a skill-tree node with parameters. This works like Dota 2 modifiers.

```dart
class MyKeyword extends KeywordInstance {
  MyKeyword(super.spec);
  @override void modifyStats(BeyUnit u, StatSink s) { s.mult(StatId.attack, 1.1); }
  @override void onHit(HitContext h) { if (h.attacker == unit) h.damage *= 1.2; }
}
KeywordRegistry.instance.register('my_keyword', MyKeyword.new);
```

**Hooks:**
- `onAttach`, `onRoundStart`, `onTick`;
- `modifyStats` (re-run every tick);
- `onBeforeHit` and `onAfterHit`, as attacker or defender;
- `onKnockedOut`;
- `modifyOther` for keywords with `affectsOthers` (auras): changes another bey's stats each tick.

**Actives** extend `ActiveKeyword` (they have a cooldown, a cast condition and `cast`).

**Built-in keywords:**

| id | Used for | What it does |
|---|---|---|
| `dynamic_stat` | Turbo bit | A stat goes from A to B after a share of spin is spent |
| `dual_mode` | Operate, Unicorn | A stat uses mode 1 or 2, chosen before battle |
| `split` | Bullet Griffon | At a trigger, the bey splits into two units with their own stat multipliers. It's out only when both are out |
| `low_profile` | Shark Scale | When lower than the target, hits pierce guard straight into HP |
| `burst_guard` | defense beys | Own burst threshold −x |
| `burst_breaker` | attack beys | Target's burst threshold +x on hit |
| `smash` | active | The next hit within a window deals ×dmg |
| `spin_steal` | active | Drain the target's spin and gain part of it |
| `haste` | active | Applies Hasted (drive up) |
| `jolt` | active | Applies a status (stun / slow / silence) to the target on the next hit |
| `regen` | passive | HP per second |
| `aura` | passive | Changes stats of itself, nearby allies or nearby enemies (buff or debuff). Params: `target` (`self`, `allies`, `enemies`, `all`), `radius` in bey radii (0 = whole stadium), `mult` / `add` maps. Drawn as a ring: green for buffs, purple for debuffs |

**Statuses** are a registry too: `stunned`, `slowed`, `hasted`, `silenced`, `regen`, `shielded`. Each has a duration, stacking rule and cap.

**Where keywords come from:**
- `assets/bey_arena/config/part_mechanics.json` (part id `<kind>:<dataId>`, e.g. `bit:12`, or name → keyword specs), for now. When the catalog data carries mechanics keywords, the adapter will read them from there and this file only keeps local overrides;
- the catalog's dynamic and dual-mode stats, added automatically;
- level, mastery and skill-tree nodes.

## 4. Stadium (SVG layers, no code per stadium)

**One folder per stadium**, holding up to 7 SVGs in the same `viewBox`:

| file | shape | used for |
|---|---|---|
| `platform.svg` | polygon / path | The floor, the walls along its edge, and the bowl's centre |
| `rail.svg` | polygon ring / polygon | Drawn; gives the rail direction for Xtreme dashes |
| `pockets.svg` | polygons | Exits. `id` or `class` containing `xtreme` makes an Xtreme pocket; anything else is Over |
| `xtreme.svg` | polygons | The Xtreme line zone, where beys grab and dash |
| `decorations.svg` | anything | Drawn only |
| `barriers.svg` (optional) | polygons | Still shapes inside the platform that beys bounce off |
| `obstructions.svg` (optional) | polygons | Shapes that move (or stay still) by `stadium.json` rules |

**Supported SVG shapes:** `polygon`, `polyline`, `rect`, `circle`, `ellipse`, and `path` (`M L H V C Q Z`, with curves flattened). Transforms on groups aren't supported, so export flattened shapes.

**Other `stadium.json` settings:** `diameterMm` (default 420), `concavity`, spawn points (optional) and the dash direction.

**Obstructions** are matched by their SVG `id` (or a `class` word) in `stadium.json`:
```json
"barrierRestitution": 0.55,
"obstructions": {
  "sweeper": { "rotate": { "speed": 60, "pivot": "centre" }, "restitution": 0.8, "damage": 2 },
  "gate":    { "slide": { "x": 0, "y": 40, "period": 3, "phase": 90 } }
}
```
- `rotate`: degrees/s (+ = clockwise on screen) around `"self"` (default), `"centre"` or `[x, y]` in mm from the stadium centre.
- `slide`: back and forth by `x`, `y` mm over `period` s. Both can be combined.
- `damage`: HP per hit at 1000 mm/s (0 = none). An obstruction with no entry stays still.
- **Cost:** walls and barriers sit in a grid (`SegmentGrid`), so a bey only tests the walls near it. Each obstruction is tested in its own rest position after one inverse transform, so moving ones cost the same as still ones. Motion is a function of battle time: seeded matches still replay exactly.
- Leave room: keep at least one bey width (about 45 mm) between barriers, obstructions and the rail, or a bey can get squeezed.
- The demo stadium `obstacles` (2 barriers and a sweeper) shows the setup.

## 5. Images and spin
- The battle draws the blade's catalog image: the `webp` URL, or the minified one when `ImageConfig.useMinified` is set.
- When the image is missing or fails to load, a fallback from `assets/bey_arena/fallback/` is used, picked by archetype.
- The image rotates by spin direction (left or right), and its spin speed follows the spin energy.

## 5b. Launch, spawn and burst (v4.2)
**Launch minigame (battle):** before every round the match waits (nothing moves) while the player:
1. taps where to drop the next bey (inside `LaunchConfig.dropMaxRadius` of the stadium, at least `dropMinGapRadii` bey radii from the other bey), then Ready;
2. sees 3, 2, 1, GO SHOOT! and swipes across as fast as they can. Swiping before GO doesn't count; no swipe within 3 s is a weak launch.
- RPM = `LaunchConfig.rpmFromSwipe(swipe speed ÷ screen short side)`: 4,000 to 16,000 RPM (a full-speed swipe is 4.5 screens/s).
- Spin at launch = max spin × (0.4 + 0.6 × RPM / 16,000); launch speed × 0.6–1.
- The CPU launches by its bit type: attack 14k, balance 13k, stamina 12.5k, defense 10.5k (±700), from the match seed, so replays match.
- Engine: `ArenaMatch(launchSides: {0})` waits (`awaitingLaunch`) until `setLaunch(0, LaunchInput(rpm:, dropAt:))`. `RoundEntry.launch` carries it into the round. Without launch sides, rounds start at once at full spin (as before).
- **Simulator:** each side has a launch RPM selector: Full (the old full spin), a slider, or "Swipe to set" (the same swipe in a dialog). It's used for every round (`fixedLaunch`).

**Spawn and burst animations:** `ArenaController(spawnSeconds: 0.9, outroSeconds: 1.1)` (the battle page; the simulator uses 0):
- **Spawn:** each round starts with the beys dropping in (bigger, fading in, a small bounce) and the `spawn` effect, before anything moves.
- **Burst:** the blade, ratchet and bit fly apart in random directions, spinning and fading; the next bey's launch comes after it. Other knock-outs play the `out` effect.
- Phases: `ArenaPhase.launch → spawn → play → outro → …`, then `over`. `showResult` waits for the last burst.

**Your own effects (sprite sheets):** `assets/bey_arena/effects/effects.json` plus PNG/WebP sheets in the same folder (list the folder in `pubspec.yaml`).
```json
{
  "effects": {
    "spark": {"sheet": "spark.png", "frames": 8, "columns": 8, "fps": 30, "sizeMm": 34, "blend": "plus"},
    "dust":  {"sheet": "dust.png", "frames": 10, "columns": 10, "fps": 18, "sizeMm": 70}
  },
  "events": {"spawn": "dust", "hit": "spark", "hitStrong": "spark", "burst": "burst_flash"}
}
```
- A sheet is a grid of equal frames, read left to right, then top to bottom (`frames`, `columns`; rows follow). Transparent background.
- `fps`: playback speed; one play lasts `frames ÷ fps` s. `sizeMm`: drawn width in stadium mm (420 = the whole stadium); hits scale it by damage, spawns by bey size.
- `blend`: `plus` (glows; good for sparks and flashes), `screen`, `multiply` or normal. `rotate` (default true) turns each play to a random angle. `loop` repeats within the effect's life.
- Events: `spawn`, `hit`, `hitStrong` (40+ damage), `pierce`, `xtreme`, `burst`, `out`. An event without an effect keeps the built-in drawing; a missing or broken file or sheet is skipped.
- Three samples are included (`spark`, `dust`, `burst_flash`). Replace them with your own art; keep each frame square-ish and 64–256 px.
- `ArenaEffects.withEvents` lets a stage or boss swap in its own effects (drop 3).

## 5c. Stages (v4.3)

Roguelike runs from `assets/bey_arena/config/stages.json`, played on the battle screen.

- **A stage is a list of waves.** Your team fights them in order, one bey at a time, and HP carries over. You launch every bey with the minigame, including the next one mid-wave: the battle pauses while you launch.
- **A wave** has fixed `enemies` (a boss, a mega boss, a rival's deck), a streaming `horde`, or both.
  - `maxOnField` is how many fixed enemies fight at once. A rival is 1.
  - `kind` (`boss`, `megaBoss`, `rival`) is the enemies' default role. The HUD shows panels for every role except minions.
- **A horde** is `count` minions drawn from `pool`, streamed in at most `maxOnField` at a time, one every `interval` battle seconds.
  - `statScale: [min, max]` weakens each minion by a random factor.
  - `scale` is the minion's size only.
  - An empty `pool` means random beys.
  - Thousands of minions work: only `maxOnField` exist at once, and the wall grid and broadphase keep it fast.
- **An enemy bey**:
  - `blade`, `ratchet` and `bit` are catalog data ids (`"12"`) or scoped ids (`"blade:12"`).
  - An unknown or missing part is picked at random, from `archetype` when it's given, and is logged. A stage always plays with any catalog.
  - `level`, `statScale` (stats), `scale` (size only, so a big boss is not stronger) and `keywords` (an aura, for example) are optional.
- **A stage** has `id`, `name`, `description`, `stadium`, `enemyLevel`, `xp`, `rewards` (every clear), `firstClear` (once), and optional `requires` (by default, the stage before it).
- **Rewards:** +10 XP per knock-out (up to 10 per stage), the stage XP and the currencies on a clear. A lost stage counts as a loss.
- **Engine:** `StageRun` (`engine/sim/stage_run.dart`) and `ArenaMatch` both implement `MatchRunner`, which the controller and battle page drive. `ArenaBattle` takes `reinforcements` per side and a `timeLimit`; `provideLaunch` lets the paused next bey in.
- **Data:** `StageCatalog` (`progression/stage_catalog.dart`) parses the file and turns a stage into engine waves; `Arena.stages()` loads it.

```json
{"id": "1-boss", "name": "Boss: Bastion", "enemyLevel": 5, "xp": 240,
 "rewards": {"mc": 320}, "firstClear": {"mc": 600, "gems": 40},
 "waves": [
   {"name": "Guard", "horde": {"pool": [{"archetype": "defense"}], "count": 40,
     "maxOnField": 8, "interval": 0.3, "statScale": [0.3, 0.45], "scale": 0.65}},
   {"name": "Bastion", "kind": "boss", "enemies": [
     {"blade": "5", "ratchet": "4", "bit": "3", "name": "Bastion", "level": 8,
      "statScale": 1.5, "scale": 1.9,
      "keywords": [{"id": "aura", "params": {"target": "allies", "radius": 3, "mult": {"defense": 1.15}}}]}]}
 ]}
```

## 5d. v5: physics, game mode, auras

**Physics (both modes)**
- **Rail:** a ring *on* the platform (from `rail.svg`, else `xtreme.svg`, else `XtremeConfig.railShare`), not a wall. Each touch catches the bey with `grabBase` (60%) + `grabPerDash` × dash, max 95%. A caught bey rides the ring, held by `railHold`.
- **Centre dish:** the middle `PhysicsConfig.centerShare` (22%) is more concave, up to `centerBoost` (×2) more pull.
- **Momentum:** velocities are mm/s; contacts exchange impulses by mass (p = m-v kept). Blades also rub sideways (`spinKick`): strong for same spin, almost none for opposite spin; equal and opposite.
- **Spirals:** short curves outward (toward the rail) or inward (`SpiralConfig`). Chance = base × `support` (the supporting coefficient) × (attack/100)^`attackExponent` × aggression × spin. Checked on every bey contact (`onContact`), wall bounce (`onWall`) and per second anywhere, staying mid included (`idlePerSec`). `inwardShare` of them go inward. The tangent follows the spin direction.
- **Contact randomness** (contact points, unbalance, displacement) runs before the spiral check.

**Modes:** `ArenaConfig.mode`: `simulation` (standard) or `game`. The hub has a toggle (saved in the profile) used by hub battles and stages; the simulator has its own.

**Game mode**
- **X-Dash = time slow.** The first press (charged meter) slows time to `slowFactor` for `slowSeconds` (3 s real). Only one slow at a time.
- **Gauges:** the presser gets `firstGauge` (100), the other side `secondGauge` (60).
- **Drawn paths:** both sides can draw on the stadium. Each mm costs `gaugePerMm`. The stroke stops when the gauge is empty. The path is simplified and rounded so no turn is tighter than `pathMinTurnRadiusMm` (`PathTools`). After the slow the bey follows it at `pathSpeed` for up to `pathMaxSeconds`.
- **Auras:** during the slow you can fire carried auras (up to 3, once each per round). They land when time runs again: stun (held still 0.4 s), slow (−50% speed 0.8 s) or haste (+50% 0.8 s), each for self, the opponent or both. Levels add time and power.
- **CPU:** draws a curve toward you (`cpuPathChance`) and fires an aura (`cpuAuraChance`).

**Auras as a skill tree** (hub → Auras): unlock (2 SP) and level (2, 3, 4… SP) each aura, and pick up to 3 to carry. New and old profiles start with Slow - opponent. Configure it in `progression.json` → `auras`.

**Skill points per result:** `progression.json` → `skillPoints.rewards` (`npc_win`, `npc_loss`, `campaign_clear`, `campaign_first_clear`, `campaign_loss`, `pvp_win`, `pvp_loss`). The server can override them: run `sql/160_arena_sp_rewards.sql` and pass `spRewards` in `BeyArenaSetup` (see HOST_SETUP). `ArenaProgress.recordPvp(won:)` is ready for PvP.

**Campaigns:** per-stat multipliers, keywords and auras per enemy: see `CAMPAIGNS.md`.

**To add later** (not in v5): PvP transport (both players' paths and aura picks must be sent with the X-Dash press time; the sim is deterministic per seed); visual trails for followed paths; aura hit effects in `effects.json` (`aura_stun`, `aura_slow`, `aura_haste` events are emitted as `AuraFired`).

## 6. Screens
- **Hub:** your level, XP, MC and team; Battle, Stages, Your beys, Shop, Summon; the free team (any parts, no rewards) and the simulator.
- **Stages:** chapters of stages with their waves, rewards and clears; a stage opens once the one before it is cleared.
- **Your beys:** owned beys (tap for details) and locked ones (unlock with 10 spirits).
- **Bey:** level and XP, mastery, spirits, ratchet and bit (from parts you own), modes, team, crafter and skill tree.
- **Shop:** blades, ratchets and bits; each has its prices and an unlock level. The exchange buys gems and tokens with MC.
- **Summon:** 1 or 10 pulls, odds and pity shown.
- **Simulator:** portrait. Pick 1–3 beys a side, a stadium, a seed and each side's launch RPM. Watch or step through, read the event log and the stats.
- **Battle:** landscape (locked while it's open). The launch minigame before every round, the drop-in, HP, spin and status icons, the X-Dash button, and the burst animation. A Battle from the hub shows its rewards on the result card.
- **Layout:** responsive for phones, tablets and web.

## 7. Progression

Game progression is separate from the app's XP.

| | Test mode (`test_env/`) | Main app (`live/`) |
|---|---|---|
| Storage | Local (Hive), no uploads, no sign-in | Supabase |
| **Game XP and level** | Battles, shared level curve | Same, saved server-side |
| Roster | Blades unlocked by level, shop and gacha | Same |
| Shop | MC first; blades, ratchets and bits (no CX breakdown parts); MC exchange | Same |
| Gacha | Spirits / duplicates | Same |
| Spirit crafter | Spirits raise a bey's mastery and level | Same |
| Skill tree per bey | Passive and active keyword nodes, unlocked with skill points | Same |
| Leaderboards | none | yes |

Both modes use one interface, `ArenaProfileStore`, so the screens don't care which one is behind them.

**How it works (phase 3, done for test mode):**
- `ArenaProfile` is plain JSON: game XP, wallet, roster (`OwnedBey`: XP, mastery, ratchet, bit, modes, skill nodes), spirits, owned parts, pity, team, record.
- `ArenaRules` holds every rule as a pure function: it takes a profile and returns a new one, or an error with the profile unchanged. The main app's server can run the same code later to check uploads.
- Random results (summons, level unlocks) use a seed stored in the profile, so a replay gives the same result.
- `ArenaProgress` (in DI) loads the profile, runs a rule and saves after every change. Screens listen to it.

**Numbers** (all in `assets/bey_arena/config/progression.json`, editable without code):

| | default |
|---|---|
| Currencies (v4.3) | **MC** (main), gems, tokens, **skill points** (`sp`). Saved `coins` move into MC on load (`currencyMigration`) |
| Start | 3 blades (one per archetype where possible, common), 2 ratchets, 3 bits, 500 MC, 60 gems |
| Player curve | 50 levels, level 2 at 100 XP, next = prev × 1.04 + 40; brackets Rookie, Blader, Ace, Champion, Legend |
| Bey curve | 30 levels, 80 XP first, next = prev × 1.03 + 30 |
| Battle | win 60 XP + 80 MC + 1 token; loss 25 XP + 30 MC; +10 XP per knock-out; beys that fought get the same XP |
| Level rewards | MC or gems at levels 5, 10, 15, 20, 30, 40, 50; a random locked blade every 3 levels; 1 skill point per player level and per bey level (`skillPoints`) |
| Shop | blade 600 MC × rarity (common 1, rare 1.8, epic 3); ratchet 150 MC or 3 tokens; bit 200 MC or 15 gems, × its stats against the average bit (`bitStatFactor`, ×0.6–×2.5); `overrides` fix single prices by scoped id or name; unlock level 1–20 per part; `"blade": []` takes blades out |
| Exchange | 1 gem = 10 MC, 1 token = 25 MC (`exchange`); MC is never bought |
| Summon | 100 MC (900 for 10); common 70% / rare 25% / epic 5%; 1 / 3 / 8 spirits; an epic at least every 30 pulls |
| Crafter | 10 spirits unlock a blade; mastery 1–10 costs spirits + MC; 1 spirit = 40 bey XP |
| Skill tree | 6 nodes per archetype in `skill_trees.json`; tier 1 any time, tier 2 needs mastery 1 and level 5, tier 3 mastery 3 and level 12; a node costs as many skill points as its tier |

Blade rarity comes from `rarityByName` (name fragment → rarity) or, if no fragment matches, a stable hash (60% common / 30% rare / 10% epic). A tree for one blade goes in `skill_trees.json` under `blades` with a `match` name fragment.

## 8. Level curves (shared by app XP, game XP, badge XP and card stars)

**Admin rules:**
- The admin sets the max level and the XP needed for each level, and gives a bracket name to ranges of levels (e.g. 1–9 Rookie, 10–19 Blader…).
- A level can grant an item automatically when reached.
- Levels are deleted **only from the top**. Players above the new top drop to it, with XP capped at the new maximum.
- Adding levels doesn't give anyone a level. Stored XP never goes over the old max, so players earn the new levels.
- **Generator:** `next = prev + c` (or `prev × r + c`), with an editable `c` and `r`. It only fills **new** levels; existing levels never change unless edited by hand.

**App XP:**
- Players earn `|Elo change|` per **verified** match. It never goes down, and unverified matches give nothing.

**Badges:**
- A player equips one badge on the deck they register with. It gains XP from that deck's verified matches, the same `|Elo change|`.
- Each level of a badge raises its tier, if the admin turned on progression for that badge.
- Admins can give any item at any tier directly.

**Tiers and rarity:**
- **Rarity order:** common → uncommon → rare → epic → legendary → **exalted** → **coveted**.
- **Tier icons:** one standard icon per tier, used by every item that has tiers, which the admin can override per item.
- **Trading cards** have rarity and **stars** (1–5, each star a level on the card's curve).

## 9. Build order
1. **Engine core (done):** config, parts with null defaults, stats, keywords and statuses, stadium from SVG, battle sim, 3v3 match, X-Dash, self-test and balance tool.
2. **Screens (done):** hub, simulator, landscape battle, the renderer (CustomPainter on a Ticker; Flame can replace it later), plus DI and routes.
3. **Test mode progression (done):** local profile, game XP, roster, shop, summons, spirit crafter, skill tree, screens.
4. App side, Supabase:
   - level curves and admin;
   - app XP from verified matches;
   - rarity with exalted and coveted, tier icons;
   - badge on deck plus badge XP;
   - card stars;
   - admin giving any tier.
5. `live/`: game data in Supabase; leaderboards.
6. Later: PvP over Supabase Realtime (both players share a seed; inputs are only X-Dash taps with a tick number), and roguelike runs.

## 10. Testing and tuning the engine
Run these from the project root. They need only `dart`, not Flutter.
```
dart run tool/arena_selftest.dart      # 44 scenario checks, exits non-zero on failure
dart run tool/arena_cli.dart 42        # one seeded 3v3 match, printed as a log
dart run tool/arena_balance.dart 20    # every sample bey vs every other: finishes, win rates
dart run tool/progression_selftest.dart  # 57 checks: curves, rewards, shop, summons, crafter, skills, store
```
- The same seed and the same inputs give the same match, so the server can re-run a seed to check a result.
- **Current balance** (6 sample beys, 300 rounds):
  - finishes: spin 36%, Xtreme 33%, burst 25%, over 6%;
  - wins: 42–61% per bey;
  - rounds average about 30 s.
- Tune in `ArenaConfig`, then re-run the balance tool.

## 11. Adding to a project
1. Copy `lib/features/bey_arena/`, `assets/bey_arena/`, `tool/arena_*.dart` and `tool/progression_selftest.dart`.
2. In `pubspec.yaml`, under `flutter: assets:`, add:
   - `assets/bey_arena/stadiums/standard/`
   - `assets/bey_arena/config/`
   - `assets/bey_arena/fallback/`
3. `data/beyblade_adapter.dart` expects `lib/features/beyblade/` next to it. The engine itself needs nothing.
