# Flat tiles setting

The main part of this plan (removing the 2D board view, 2026-11-29) has landed; the follow-up below is open.

## "Flat tiles" setting
User request 2026-11-29: in the 3D view, an option for flat tiles when something is occluded or hard to see.
- Settings: "Tiles: Detailed / Flat" (default Detailed), applied live without restarting the game.
- Flat: every land tile is a low flat hex slab in its terrain colour with a small flat terrain icon (the low-poly
  resource icons) and the number chip; no props, no mountain relief, no tall shapes; ports, pieces, robber and the sea
  unchanged. Target markers and picking work the same (same hex geometry).
- Acceptance: the ore occlusion raycast test (`ore_occlusion_test.gd`) also passes in Flat with zero blocked sight
  lines, including at camera pitch 30; screenshots of both modes on the review page; full gate green.
