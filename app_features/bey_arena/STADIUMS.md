# Stadiums

A stadium is a **platform** that slants down from its own edges into a **concave dish** in the middle, with a **rail
lying on top** of it, **pockets attached** to its edge and a **boundary** around everything. Any outline works: the
slant follows the outline, so a triangle slants from its three sides, not from an imaginary circle.

| id | shape |
|---|---|
| `standard` | the classic round one: two Over pockets and the Xtreme pocket |
| `twin_oval` | a long oval |
| `tri_breaker` | three corners, three pockets, three rail exits |
| `hex_citadel` | a hexagon |
| `tilt_deck` | the whole floor leans toward the Xtreme pocket; the rail only runs along the top |
| `obstacles` | the classic with 2 barriers and a turning sweeper |

## Layers

One folder per stadium in `assets/bey_arena/stadiums/<id>/`, all SVGs in the same `viewBox`:

| file | what it is | rules |
|---|---|---|
| `platform.svg` | the floor beys spin on | one closed shape, any outline |
| `rail.svg` | the rail | a line (`stroke`) or a band **on** the platform. Beys ride it, so leave 22 mm between it and a wall. A rail may be open: beys leave at its ends |
| `pockets.svg` | the ways out | each one touches or overlaps the platform's edge (6 mm at most between them). `xtreme` in its `id` or `class` makes it an Xtreme pocket, anything else is Over |
| `barriers.svg` | still walls. A shape **with a hole around the middle** is the boundary | the hole leaves room for the platform and its pockets |
| `xtreme.svg` | the Xtreme line where beys dash off the rail | on the platform; a shape that reaches over the edge is an Xtreme pocket |
| `obstructions.svg` | things that move | by the rules in `stadium.json` (README, section 4) |
| `decorations.svg` | only drawn | |

A bey stays on the platform. It only leaves through a pocket: where there is no pocket, the edge is a wall.

## stadium.json

```json
{
  "id": "tilt_deck", "name": "Tilt Deck", "description": "Shown in the picker.",
  "diameterMm": 420,
  "concavity": 1.1,
  "floor": {
    "slant": 0.8,
    "dish": {"radius": 0.2, "depth": 2},
    "tilt": {"towards": 90, "amount": 0.12}
  },
  "spawns": [[-85, -20], [85, -20]]
}
```

* `diameterMm`: the platform's longer side. `concavity`: how strongly the floor pulls inward (1 = usual).
* `slant`: 0 = a round bowl, steeper toward the edge; 1 = an even slant down to the dish.
* `dish`: its share of the way to the edge, and how much deeper it is than the slant.
* `tilt`: the whole floor leans. `towards` in degrees (0 = right, 90 = down), `amount` as a share of the slant's pull.
* `spawns`: mm from the middle, optional.

## Add one

1. **By code:** copy a stadium in `app_features/tool/make_stadiums.py`, change its numbers and run it. It writes the
   SVGs and `stadium.json`, and never touches the hand-drawn `standard` and `obstacles`.
   ```bash
   python3 app_features/tool/make_stadiums.py hex_citadel
   ```
   **By hand:** draw the layers in any SVG editor (export flat shapes, no group transforms).
2. Add the folder to the app's `pubspec.yaml`.
3. Add the id to `BeyArenaSetup.defaultStadiums`, or pass your own `stadiumIds`.
4. Open Beyblade → Simulator, pick it, and watch a few seeds. `test/arena_stadium_test.dart` checks every listed
   stadium: pockets attached, rail on the platform, no bey off the platform without a pocket.
