# Conquest Tactics (working title)

A tactical RPG built in Godot 4.8 with a conquest theme.
Fire Emblem-style grid battles + an Age of Empires-style kingdom and overworld.

## Core loop
Choose an adjacent region -> tactical battle -> win territory, resources and loot
-> upgrade kingdom and army -> repeat.

## Getting started
1. Install Godot 4.8 (standard build, GDScript).
2. Clone this repo.
3. In the Godot Project Manager click **Import**, select `project.godot`.
4. Press F5 to run.

## Structure
- `scenes/`   - .tscn scenes, split by `battle/`, `overworld/`, `kingdom/`, `ui/`
- `scripts/`  - GDScript, same split; `autoload/` holds global singletons
- `data/`     - Resource files (units, items, regions)
- `assets/`   - art, audio, fonts
- `tests/`    - test and debug scenes

## Conventions
- Game rules stay separate from visuals.
- Content lives in data files (Resources), not hard-coded.
- Small, frequent commits.
