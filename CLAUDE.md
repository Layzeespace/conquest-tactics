# Conquest Tactics

A tactical RPG in Godot 4.8 (GDScript). Theme: conquest. Fire Emblem-style grid battles plus an
Age of Empires-style kingdom: an overworld of regions, the player attacks adjacent regions, each
attack is a tactical battle, and winning territory brings resources and loot to upgrade the
kingdom and army. Only the battle layer exists so far; the overworld and kingdom come later.

## Design decisions already made
- Battle map is **3D** but still a 2D grid with elevation levels. Orthographic camera, 90-degree rotation.
- Art: **2D pixel-art sprites that always face the screen** (Sprite3D billboards, 16 px = 1 tile)
  plus **3D props from Blockbench** (.glb in `assets/models/`). Placeholders are generated in code
  (`scripts/battle/pixel_art.gd`) until real art exists. See `docs/art-pipeline.md`.
- **Units cannot climb.** Different heights connect only through ramps (`< > ^ v` in map files).
- **Fire Emblem-style combat**: hit/miss rolls, crits, doubling, weapon weight, durability.
  Formulas are documented in `docs/combat-and-items.md` and implemented in `scripts/battle/combat.gd`.
- Each unit has an **inventory of 5 items** (weapons, potions...). First weapon in the list is equipped.
- Input: mouse, keyboard and **DualSense controller** (actions registered in `scripts/battle/input_setup.gd`).

## Code conventions
- Keep rules separate from visuals: `battle_grid.gd`, `combat.gd`, `battle_unit.gd` have no
  scene/visual code; `battle_map.gd`, `unit_view.gd`, `battle_camera.gd` handle presentation and input.
- Content is data: units, items, terrain and maps are Resources / `.tres` files under `data/`.
- Use tabs in GDScript. Prefer small, frequent commits.

## Testing
Headless test suite (rules, ramps, combat math, menus, enemy AI):
    godot --headless --path . --script res://tests/battle_smoke_test.gd
It must print `ALL CHECKS PASSED`. Run it after every change to battle code. Note: `--script` mode does
not draw frames; also run the game itself (F5, or `godot --headless --path . --quit-after 40`)
and look for SCRIPT ERROR lines, since some errors only appear when the real scene loads.

## Known limits / ideas
- Any unit can wield any weapon (no weapon types/triangle or class restrictions yet).
- No item drop/trade; no danger-zone overlay; enemy AI is simple.
- Next big milestone: overworld of regions that launches battles.
