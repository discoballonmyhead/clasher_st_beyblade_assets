# Abilities

Whacky powers a blade, ratchet or bit can have. They cast themselves when their cooldown is ready and a bey is in
reach. Switch them all off with `ArenaConfig(abilities: false)`.

## Which parts have them

1. The part's **`abilities` column** in the workbook wins. Fill it in Clasher Studio (Data → a blade, ratchet or bit
   → Bey Arena → Abilities); it reaches the app with the catalog.
2. A blank cell uses the part's entry in `assets/bey_arena/config/part_mechanics.json`, if it has one.
3. `none` in the column means none on purpose, whatever the file says.

The column's text: `harden; magnet(seconds=3, pull=6000)`. Numbers left out use the usual ones below.

## The list

Times in seconds, reaches in bey widths, shares 0 to 1. "For" is what it was made for: other parts can have it
too, and the catalog check mentions it.

| id | for | what it does | numbers (usual) |
|---|---|---|---|
| `harden` | blade, bit | Turns to steel when a bey comes close: heavy, hard to hurt and impossible to burst. | `cooldown` 9, `seconds` 2.5, `range` 4 |
| `bubble` | blade, ratchet | A bubble that swallows one hit whole and flings the attacker away. | `cooldown` 12, `seconds` 4, `range` 6 |
| `spikes` | blade, ratchet | Grows spikes: attackers take part of their own hit. | `cooldown` 9, `seconds` 3, `range` 5 |
| `anchor` | bit, ratchet | Drops an anchor near the edge: too heavy to be thrown out. | `cooldown` 7, `seconds` 1.2, `edge` 0.72 |
| `second_wind` | blade, bit | Once per round, spins back up when it is almost out of spin. | `at` 0.2, `spin` 0.2 |
| `undying` | blade, ratchet | Once per round, snaps back together instead of bursting. | `hp` 0.15, `seconds` 1 |
| `boomerang` | blade, bit | Once per round, flies back out of a pocket. | `cost` 0.15 |
| `shockwave` | blade, bit | Slams the floor and throws nearby beys away. | `cooldown` 9, `range` 4, `push` 1500, `damage` 26 |
| `magnet` | blade, ratchet | Drags the other bey in for a while. | `cooldown` 9, `seconds` 2, `range` 7, `pull` 4000 |
| `ghost` | blade, bit | Turns to mist: the other bey goes straight through. | `cooldown` 8, `seconds` 1, `range` 4 |
| `giant` | blade | Grows huge and heavy for a few seconds. | `cooldown` 13, `seconds` 3.5, `range` 6 |
| `shrink_ray` | blade | Makes the other bey tiny and light. | `cooldown` 13, `seconds` 3.5, `range` 6 |
| `frost_trail` | bit | Leaves ice behind: beys on it slide out of control. | `every` 0.45, `life` 3, `size` 1.1, `seconds` 0.6 |
| `blaze_trail` | bit | Leaves fire behind: beys in it burn. | `every` 0.45, `life` 3, `size` 1.1, `seconds` 0.6, `damage` 10 |
| `tar_trail` | bit | Leaves tar behind: beys in it get stuck. | `every` 0.45, `life` 3, `size` 1.1, `seconds` 0.6 |
| `blink` | blade, bit | Vanishes and strikes from behind. | `cooldown` 10, `range` 9, `speed` 1300 |
| `pinball` | bit, ratchet | Shoots off walls faster than it came and hits harder after. | `boost` 1.35, `seconds` 1.2 |
| `vampire` | blade | Its hits heal it. | `share` 0.3 |
| `berserk` | blade | The more hurt it is, the harder it hits. | `attack` 0.6 |
| `whirlpool` | blade, bit | Opens a whirlpool that drags beys in and eats their spin. | `cooldown` 12, `seconds` 3, `size` 3.2, `pull` 3200, `spin` 2, `range` 6 |
| `rail_rush` | bit | Calls the rail and dashes along it. | `cooldown` 9 |
| `wildcard` | blade, ratchet, bit | Nobody knows, not even the bey: a random ability each time. | `cooldown` 7, `range` 6 |
| `smash` | blade | The next hit deals extra damage. | `cooldown` 7, `window` 2.5, `mult` 1.8 |
| `spin_steal` | blade | Takes spin from the opponent. | `cooldown` 8, `range` 3, `amount` 4, `keep` 0.7 |
| `haste` | bit, blade | Speeds up for a moment. | `cooldown` 9, `seconds` 2.5 |
| `jolt` | blade, ratchet | The next hit stuns the target. | `cooldown` 10, `window` 3, `seconds` 0.8 |

## Change or add one

* **Texts, usual numbers and limits:** `arena_abilities.json` (repo root) is what the data tools read, and
  `assets/bey_arena/config/abilities.json` is the app's copy. Change both the same way; the catalog check warns when
  they differ.
* **A new ability:** a class in `engine/mechanics/abilities.dart`, registered under its id, plus an entry in both
  files. The Studio's picker and the checks then know it.
