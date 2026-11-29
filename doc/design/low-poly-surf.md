# Low-poly surf

Surf on the coast is one thin, flat white line along the waterline of the water hexes next to land, computed per
fragment in `water.gdshader`.

## What stylised games do
- Low-poly surf (Bad North, Polytopia) is flat white, hard-edged and thin: no blur, no noise texture.
- Sources: Game Developer, "semi-procedural cartoon foam shader" (foam as shapes with hard cut-offs); Alexander Ameye,
  stylized water notes (shoreline foam from distance, quantised).

## Rejected
| Option | Why not |
|---|---|
| Per-hex foam bands, static outer grid row | Visible seams at hex corners; reads as a fuzzy band. |
| Foam tongue meshes (`SurfArt`) and per-hex surf bands | Sparse blobs read as noise; bands broke at hex seams. |
| Depth-texture foam | Needs the depth texture: a risk on Compatibility (WebGL). |

## Shore line
- Per land edge bit of `INSTANCE_CUSTOM.x` the shader takes the distance from the fragment to the edge line (apothem of
  the flat top minus the dot product with the edge normal) and the minimum over land edges. The line is drawn where
  that distance is near `d(t)`, so it is continuous along a straight coast across neighbouring hexes.
- `d` breathes between 0.02 and 0.08 with a 5 s period (two per wave loop); its phase drifts with the world position.
  Width 0.025, edges hard (one pixel of `fwidth` smoothing), opacity highest at the land and fading as it moves out;
  a faint second line follows 0.07 further out. Colour `#F4FAF8`.
- It follows `clock`, so Animations Off freezes it. No textures, no screen-space reads: it works on Compatibility.
- Corners: the minimum over a hex's land edges mitres the lines inside a hex; neighbours meet at the shared edge.
