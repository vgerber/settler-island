# Board kit in Blender

Move the board's hand-shaped meshes from code (`ClayBuilder` calls) to painted `.blend` files, refined by Blender
specialists to one shared low-poly clay style, and organised as libraries. Decided 2026-11-28: board kit first
(pieces, robber, dice, ports and piers, terrain props); table furniture and cards follow in a later plan. Terrain props
become a prop library: several modelled variants per prop, still scattered per tile by seed in code.

Stays in code (functional geometry, not art): hex slabs and their relief, water hexes, number chips (stroke font), port
flag text and icons, blob shadows, the 3D table UI fixtures and cards.

## Pipeline (wave 0, one agent)
- Sources: `client/godot/tools/blender/*.blend` (`.gdignore`d). One file per library: `pieces.blend`,
  `robber.blend`, `dice.blend`, `ports.blend`, `props_<terrain>.blend` (wood, sheep, wheat, clay, ore, desert),
  `ore_mountain.blend`. Every exported object is a mesh object at the file's top level whose name is its model name
  (`settlement`, `pine_a`, `sheep_b`, ...); helpers and references live in a collection named `_scratch`, which is not
  exported.
- `export_models.py` exports each `.blend` to `client/godot/assets/models/<file>.glb` with every top-level mesh object
  as a named node (no `_scratch`), colours from the active colour attribute `Col`, y up, no materials, modifiers
  applied. `blender -b -P client/godot/tools/blender/export_models.py [name ...]`.
- `tools/blender/clay_style.py`: shared Blender helpers every author uses: the palette (read from
  `tools/blender/palette.json`), `paint_faces(object, rule)`, `shade(color, factor)`, `mute(color)`, flat shading,
  bevel presets, a `check(object, budget)` that reports triangles, non-flat faces, loose geometry and unpainted faces.
- `tools/blender/palette.json` is written by `client/godot/tools/export_palette.gd` from `Palette`/`ClayPalette`
  (muted values as the game uses them); a Godot test fails when it is stale, so the palette has one source.
- Godot: `scripts/board3d/art/model_library.gd`, `class_name ModelLibrary`:
  - `static func mesh(library: String, model: String) -> ArrayMesh`: flat-shaded mesh built through
    `ClayBuilder.add_facets` from the model's triangles and colours (linear to sRGB), cached.
  - `static func builder(library: String, model: String) -> ClayBuilder` (for code that merges models, e.g. props).
  - `static func models(library: String, prefix: String) -> PackedStringArray`: variant names (`pine_` -> `pine_a`,
    `pine_b`, ...), sorted.
  - `static func triangles(library: String, model: String) -> PackedVector3Array` (heights, as the ore mountain).
  - A missing library or model is a `push_error` and an empty mesh, never a crash.
- `OreMountainArt` moves onto `ModelLibrary` (its loader code goes).
- Existing public APIs stay: `PieceArt.road/settlement/city()`, `RobberArt.robber()`, `DieArt.die()` with
  `FACE_NORMALS`, `orientation`, `is_pip_color`, `PortArt.pier/flag()`, `TerrainPropsArt.props/builder()` and their
  constants. Callers do not change.

## Style (binding for every author)
`doc/design/table-ui-style.md` plus:
- Units: hex circumradius 1.0 = 1 Blender metre; origin at the base centre on the ground; Blender -Y is the game's
  +Z (toward the camera), +Z up. Pieces keep today's footprints and heights (within 10 %) so placement code holds.
- Silhouette first: chunky, toy-like, readable at the default camera (the board fills a 1280x720 window); every
  visible wooden or clay edge bevelled (0.01-0.02, one segment); no detail below 0.015.
- Flat faces, one colour per face from the palette, three tones per part (main, `shade 1.1` top/trim, `0.7-0.85`
  grooves/undersides); baked AO by darkening faces near the ground (`clay_style.ao`), as the code kit does.
- Seat pieces (road, settlement, city) are painted light grey tones only, so `ClayMaterials.piece(seat)` tints them.
- Variants of one prop share proportions and palette; they differ in pose, count of parts or silhouette.

## Waves
- Wave 0, pipeline: the section above; the agent also moves `ore_mountain.blend` onto it and writes a short author
  guide `client/godot/tools/blender/README.md`.
- Wave 1 (two agents, file-disjoint):
  - A: `pieces.blend`, `robber.blend`, `dice.blend`; `piece_art.gd`, `robber_art.gd`, `die_art.gd` load them.
  - B: `ports.blend` (pier, boat, crates, flag pole and cloth); `port_art.gd` loads them, flag text and icons stay.
- Props live in one file per terrain (`<terrain>_props_art.gd`, `class_name <Terrain>PropsArt`, entry `add`);
  `terrain_props_art.gd` dispatches and holds the shared placement helpers (`claim`, `front_scale`, `ground_at`,
  `placed`, `varied`). So waves 2 and 3 run in parallel, each as soon as a wave 1 slot frees.
- Wave 2: C: `props_wood.blend`, `props_sheep.blend`, `props_desert.blend`; `wood_`, `sheep_`, `desert_props_art.gd`
  scatter library variants.
- Wave 3: D: `props_wheat.blend`, `props_clay.blend`, `props_ore.blend` (mine, cart, crystals); `wheat_`, `clay_`,
  `ore_props_art.gd`.
- Wave 4: style review (fresh agent, renders every gallery shot, lists mismatches between libraries) and one fix agent.

## Acceptance
- Every model listed above comes from a `.blend`; no `ClayBuilder` shape calls remain in `piece_art.gd`,
  `robber_art.gd`, `die_art.gd`, `port_art.gd` and the prop functions of `terrain_props_art.gd` (placement only).
- `blender -b -P client/godot/tools/blender/export_models.py` re-exports every `.glb`; re-exporting an unchanged
  `.blend` changes no model's triangles or colours.
- The clay kit test passes: budgets unchanged (props 2700, tile 3100, piece 700, robber 600, die 300, port 900), flat
  shading, props deterministic per tile and on the tile, dice faces, ore heights; new: every library model exists,
  every face painted, palette.json fresh.
- Gallery stills (`tools/clay_gallery.gd`, both renderers) show one consistent style; the user approves them on the
  review page.
- Full gate green; the mouse-only 3D playtest passes.
