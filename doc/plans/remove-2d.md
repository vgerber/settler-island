# Remove the 2D board view

User decision 2026-11-29: the 2D board view goes entirely; the 3D table is the only game view. This reverses the
earlier rule "keep Board behind BoardView so 2D stays as fallback and test path".

## Scope
- Delete the 2D board (`scripts/board/board.gd`, `board_layer.gd`, `board_painter.gd`, the 2D path of
  `board_view.gd`) and keep what 3D uses (`board_geometry.gd`, `board_target.gd` and any shared math), renamed only if
  the old name misleads.
- Delete the 2D-only HUD: the non-table mode of `Hud` (`_table_mode` branches), `HudPlayerPanel`, `HudOwnSummary`,
  `HudActionBar`, the 2D `HudTradePanel`/builder/dialog, 2D toasts if the table has its own, `hud_hand` and others
  only the 2D layout uses. Find users by grep, not by name.
- Settings: drop the "Table 2D/3D" choice (`settings.gd` `BOARD_VIEWS`, `board_view`), migrate stored settings
  silently (an old "2d" value is ignored).
- Tools and tests: `game_screenshots.gd`, `screenshot.gd`, `ui_game.gd` and every Godot test lose their 2D mode;
  tests that only covered 2D code go with it; tests of shared logic (geometry, targets, picking, game state) move to
  the 3D path. The mouse-only playtest runs the 3D table (with and without resize).
- Docs: `AGENTS.md` (Godot section mentions), `client/README.md`, `doc/design/*` and `doc/state-analysis.md` lines
  about the 2D view; delete `doc/design` drafts only if they describe nothing but the 2D HUD.
- Web build keeps working (Compatibility renderer, 3D only).

## Acceptance
- `grep -rni "2d\b\|board_view\|table_mode" client/godot/scripts client/godot_tests client/godot/tools` finds no
  2D-view code paths (Vector2/Node2D usage is fine).
- Full gate green with the Godot test count reported; the mouse-only 3D playtest passes with and without resize.
- Fresh start with an old settings file holding `board_view = "2d"` opens the 3D table without errors.
- Lines of code removed reported.

## Follow-up: "Flat tiles" setting (after the removal merges)
User request 2026-11-29: in the 3D view, an option for flat tiles when something is occluded or hard to see.
- Settings: "Tiles: Detailed / Flat" (default Detailed), applied live without restarting the game.
- Flat: every land tile is a low flat hex slab in its terrain colour with a small flat terrain icon (the low-poly
  resource icons) and the number chip; no props, no mountain relief, no tall shapes; ports, pieces, robber and the sea
  unchanged. Target markers and picking work the same (same hex geometry).
- Acceptance: the ore occlusion raycast test (`ore_occlusion_test.gd`) also passes in Flat with zero blocked sight
  lines, including at camera pitch 30; screenshots of both modes on the review page; full gate green.
