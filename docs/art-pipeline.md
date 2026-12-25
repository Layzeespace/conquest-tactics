# Art pipeline

## Pixel-art sprites (units)
- Scale: **16 pixels = 1 tile**. A character is about 16 px wide and 16-24 px tall.
- Save PNGs to `assets/art/units/`, e.g. `knight.png`. In Godot's Import dock, pick the
  "2D Pixel" preset (no filtering, no mipmaps) and click Reimport.
- Open `data/units/knight.tres` and drag the PNG into the **Sprite** property.
  If Sprite is empty, a generated placeholder is used.
- Sprites are `Sprite3D` billboards (`BILLBOARD_FIXED_Y`): they always face the screen and
  stay upright. To make them tilt with the camera instead, set `sprite.billboard` to
  `BaseMaterial3D.BILLBOARD_ENABLED` in `unit_view.gd`.
- Bigger units (e.g. a 32x32 dragon) automatically cover more screen; the tile it stands on
  is still one cell unless you add multi-tile support later.

## 3D props (Blockbench)
- Build the model so its origin is the **centre of the tile floor**: cubes spanning x/z
  -8..8 and sitting on y = 0 (16 Blockbench units = 1 tile).
- Export with File > Export > glTF (`.glb`) into `assets/models/`.
- In `scripts/battle/battle_map.gd`, point a prop at it:
  `{"cell": Vector2i(2, 1), "kind": "tree", "model": "res://assets/models/tree.glb"}`
  Optional keys: `"scale"`, `"yaw"` (degrees), `"blocks"` (false = units can walk through).
- Check the size on first import. If it is off by a constant factor, use `"scale"`.
- Textures on imported models are forced to nearest-neighbour filtering automatically so
  pixel art stays crisp.
- If the `model` file does not exist, a placeholder tree/rock is shown instead.

## Terrain
Tiles are generated in code from `data/maps/*.tres` (two grids: terrain type + height).
Terrain colours live in `data/terrain/*.tres`. Textured tiles can come later.
