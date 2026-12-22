# Campaigns (stages.json)

Campaigns live in `assets/bey_arena/config/stages.json`. No code changes needed: edit, hot-restart, play (hub → Stages).

## Shape
```
{ "stadium": "standard",               default stadium id
  "chapters": [                        a campaign = chapters in order
    { "id": "ch1", "name": "Chapter 1",
      "stages": [ <stage>, ... ] } ] }
```

### Stage (one level)
| key | meaning |
| --- | --- |
| `id` | unique, never change it once players cleared it (saves use it) |
| `name`, `description` | shown on the card |
| `stadium` | stadium id (must be in `BeyArenaSetup.stadiumIds`, else the first one) |
| `enemyLevel` | level of enemies without their own `level` |
| `xp` | player XP for a clear (plus 10 per knock-out, up to 10) |
| `rewards` | currencies every clear, e.g. `{"mc": 150}` |
| `firstClear` | extra currencies on the first clear only |
| `requires` | stage id to clear first (default: the stage before it) |
| `waves` | fought in order; HP carries over |

### Wave
| key | meaning |
| --- | --- |
| `name` | shown on the card and HUD |
| `kind` | default role of its enemies: `boss`, `megaBoss`, `rival` (else plain) |
| `enemies` | fixed beys, in order |
| `maxOnField` | how many fixed enemies fight at once (a rival deck: 1) |
| `horde` | minions streamed in (see below); can be combined with `enemies` |
| `timeLimit` | seconds (default: enough for the horde) |

### Enemy bey
| key | meaning |
| --- | --- |
| `blade`, `ratchet`, `bit` | catalog **data ids** (`"12"`) or scoped (`"blade:12"`). Unknown/missing → random part (logged) |
| `archetype` | `attack` / `defense` / `stamina` / `balance` for random picks |
| `name`, `role` | display name; `boss`, `megaBoss`, `rival`, `minion` (overrides `kind`) |
| `level` | bey level |
| `statScale` | multiplies the main stats and HP (0.5 = half) |
| `scale` | size only (a 2.0 boss is twice as wide, not stronger) |
| `stats` | **per-stat multipliers** (1 = unchanged), see the list below |
| `keywords` | special abilities: `[{"id": "aura", "params": {...}}, {"id": "regen", "params": {...}}]` (ids in `part_mechanics.json` / README §3) |
| `auras` (or `abilities`) | game-mode auras it carries, e.g. `["stun_opponent"]` (a wave carries up to 3, from all its enemies) |
| `auraLevel` | level of those auras (1–5) |
| `modes` | part modes, e.g. `{"bit": 1}` |

`stats` names: `attack`, `defense`, `stamina`, `burstRes`, `dash`, `maxHp`, `maxSpin`,
`drive` (speed), `friction`, `spinDrain`, `damageDealt`, `damageTaken`, `burstChance`, `dashCharge`,
`massGrams` (heavier = more momentum), `aggression`, `moveVariance`, `orbitRadius`, `grip`,
`contactPoints`, `bladeUnbalance`, `recoilBias`, `pocketEscape`.
Additive ones (`guard`, `burstThreshold`, `xtremeGrab`, `regenPerSec`) add `value − 1`.

### Horde
| key | meaning |
| --- | --- |
| `pool` | enemy beys to draw from (same keys as above); empty = random beys |
| `count` | total minions (thousands are fine) |
| `maxOnField` | at most this many at once |
| `interval` | battle seconds between two minions |
| `statScale` | `[min, max]` random weakening per minion |
| `scale` | minion size |

## Example: boss stage
```json
{ "id": "1-boss", "name": "Boss: Bastion", "enemyLevel": 5, "xp": 240,
  "rewards": {"mc": 320, "tokens": 2}, "firstClear": {"mc": 600, "gems": 40},
  "waves": [
    {"name": "Guard", "horde": {"pool": [{"archetype": "defense"}], "count": 40,
      "maxOnField": 8, "interval": 0.3, "statScale": [0.3, 0.45], "scale": 0.65}},
    {"name": "Bastion", "kind": "boss", "enemies": [
      {"blade": "5", "ratchet": "4", "bit": "3", "name": "Bastion", "level": 8,
       "statScale": 1.5, "scale": 1.9,
       "stats": {"defense": 1.3, "stamina": 1.2, "drive": 0.8, "massGrams": 1.15},
       "keywords": [{"id": "aura", "params": {"target": "allies", "radius": 3, "mult": {"defense": 1.15}}}],
       "auras": ["slow_opponent", "stun_opponent"], "auraLevel": 2}]}
  ]}
```
Rival: a wave with `"kind": "rival", "maxOnField": 1` and three enemies.

## Game-mode auras
Ids: `stun_opponent|self|both` (0.4 s), `slow_opponent|self|both` and `haste_self|opponent|both` (0.8 s).
Change or add auras in `progression.json` → `auras.list` (`id, name, effect stun|slow|haste, target self|opponent|both, seconds, power, secondsPerLevel, powerPerLevel, maxLevel, charges`).

## Check
`dart run tool/arena_selftest.dart` builds every stage with any catalog and plays the first one. Unknown ids print `[bey_arena] Stage …` in the debug console.
