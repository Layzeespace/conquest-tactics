# Combat, items and elevation rules

## Elevation and ramps
- Units **cannot climb**. Neighbouring tiles of different heights are only connected by a ramp.
- In `data/maps/*.tres`, the terrain grid uses `< > ^ v` for ramps. The arrow points **up the slope**.
  A ramp tile's height is its LOW end; the tile in the arrow's direction must be exactly 1 higher,
  and the tile behind it the same height. (The test suite checks every ramp on the map.)
- Ramps can only be entered or left along their slope. Stepping onto one from the side is not allowed.
- Attacks ignore ramps and cliffs: range is measured on the flat grid, but **high ground** gives
  +1 damage per level of height advantage (max +/-2).

## Stats (data/units/*.tres)
HP, Strength, Skill, Speed, Luck, Defense, Move. Units can wield any weapon.

## Weapons (data/items/*.tres)
Might, Hit, Crit, Weight, min/max Range, Uses. Consumables: heal amount and uses.
Add a new `.tres` item and list it in a unit's `starting_items` (max 5 per unit).

## Formulas (scripts/battle/combat.gd)
| | |
|---|---|
| Damage | Strength + weapon Might - foe Defense - terrain defense +/- high ground |
| Attack Speed | Speed - max(0, weapon Weight - Strength) |
| Accuracy | weapon Hit + Skill x 2 + Luck / 2 |
| Avoid | foe Attack Speed x 2 + foe Luck + terrain avoid |
| Hit chance | Accuracy - Avoid (clamped 0-100), one roll per attack |
| Crit chance | weapon Crit + Skill / 2 - foe Luck; crits deal triple damage |
| Doubling | 4+ more Attack Speed than the foe = a second attack |
| Order | attacker, counter, then the double (if any). Dead units stop fighting. |
| Durability | every attack (hit or miss) costs the weapon 1 use; at 0 it breaks |

The forecast panel shown while aiming uses the very same functions as the real fight.

## Turn flow
Select unit -> choose tile (blue) -> action menu: **Attack** (pick weapon if several can reach),
**Items** (equip a weapon for free, or use a potion = ends the turn), **Wait**.
Cancel in the action menu undoes the move.
