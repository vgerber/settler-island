# Blender sources of the board kit

One `.blend` per library (`pieces`, `robber`, `dice`, `ports`, `props_<terrain>`, `ore_mountain`, `table`). The game loads the
exported `game/assets/models/<library>.glb` through `ModelLibrary`; Godot, tests and CI never need Blender.
The plan and the style rules are in `doc/plans/blender-board-kit.md` and `doc/design/table-ui-style.md`.

## Conventions
- A model is a mesh object at the top level of the file (no parent); its object name is the model name
  (`settlement`, `pine_a`, `pine_b`). Variants share a prefix: `ModelLibrary.models("props_wood", "pine_")`.
- Helpers and references go in a collection named `_scratch`; it is not exported.
- Units: hex circumradius 1.0 = 1 metre, origin at the base centre on the ground, +Z up, Blender -Y is the game's
  +Z (toward the camera). Apply scale and rotation before exporting (a mirrored scale flips the faces).
- Normals point out. Flat shading, one colour per face, three tones per part, bevels 0.01-0.02 with one segment.
- Colours live in the corner colour attribute `Col` (BYTE_COLOR). Paint with `clay_style.paint_faces`, which writes
  sRGB through `color_srgb`; glTF carries it linear and `ModelLibrary` converts it back, so palette colours arrive
  unchanged.

## Ore mountain
`build_ore_mountain.py` builds the mountain from parameters (terraces, robber ledge, tool shelf, summits, quarry),
joins the parts with an exact boolean union into one closed shell, cuts the quarry out with an exact difference, joins
its ore lumps, paints it, applies the bevel and fails on open edges, inward normals or faces turned down; edit the
script, not the mesh:
```
blender -b game/tools/blender/ore_mountain.blend --python game/tools/blender/build_ore_mountain.py
blender -b -P game/tools/blender/export_models.py -- ore_mountain
```
Pieces on the far corners and edges of an ore tile must stay visible from the game camera, so the summits stand
between the sight lines to them: the main one (0.68 high) between the back left road and the back corner, a saddle no
higher than about 0.4 toward the right summit, and shoulders (lower cones leaning into a summit's flank) toward the
camera, where the sight lines run high. The tool shelf widens the plateau in a sector at the back right and falls to
the terraces in steps of one stratum. The quarry is a stepped notch with vertical walls cut into the right summit's
flank toward the shelf (`QUARRY_*`): rust walls, floors in the ore colour, copper-rust lumps at the foot of each wall
(`ORE_LUMPS`); its lowest floor is the shelf top. No vertex reaches past `REACH` on the slab's edge normals. After
reshaping run `cargo test -p settler_island_client_generator --test godot ore_mountains`; it raycasts every piece spot
of the tile and its neighbours at the default and the lowest camera pitch. The clay kit test checks the shell, the
reach and that the tools stand on the shelf top.

## Ore props
`build_ore_props.py` rebuilds the leaning `pickaxe` and `shovel` in `props_ore.blend` (sized to read at the game
camera like the ore cart, not to scale), removes the retired mine models and closes the open bottom of every other
prop, since props at terrace edges show their undersides:
```
blender -b game/tools/blender/props_ore.blend --python game/tools/blender/build_ore_props.py
blender -b -P game/tools/blender/export_models.py -- props_ore
```
Where the cart, pickaxe, heap, crate and shovel stand is `OrePropsArt` (shelf frame, `TOOL_SCALE`, `*_AT`, `*_TURN`).

## Paint
`palette.json` holds the game's muted colours; the Godot test fails when it is stale, so after changing a colour run
`godot --headless --path game -s tools/export_palette.gd` and commit the file.

```python
import sys
sys.path.insert(0, "game/tools/blender")
import clay_style as clay

wood = clay.color("clay.WOOD_BROWN")
clay.flat(obj)
clay.paint_faces(obj, lambda face: clay.ao(clay.shade(wood, 1.1 if face.normal.z > 0.9 else 0.8), face.center.z))
print(clay.check(obj, 700))  # triangles, smooth faces, loose geometry, unpainted faces
```

`clay.color("seat.0")` and `clay.color("terrain.Wood")` read the other groups; `clay.bevel(obj)` adds the bevel
modifier (applied on export).

## Export
```
blender -b -P game/tools/blender/export_models.py              # every .blend
blender -b -P game/tools/blender/export_models.py -- pieces    # one library
```
Then run `godot --headless --path game --import`, check budgets (clay kit test:
`cargo test -p settler_island_client_generator clay_kit`) and commit the `.blend` and its `.glb` together.
Blender's `*.blend1` backups are ignored.
