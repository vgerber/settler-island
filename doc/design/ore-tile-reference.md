# Ore tile reference

What makes a mountain hex read in a hex-island trading game, and what it changes in our ore tile (concept A, one
bold massif). The original game is a reference for readability only; nothing of its artwork, palette or layout is
copied.

## Research

Web research gave little visual detail: the official pages and reviews do not describe the mountain hex, and no
images could be opened. The points marked (known) are from general familiarity with the board game's tiles, not from
a fetched page; they are the lessons used below.

- (known) Classic tiles show a mountain range as a group of two to four peaks of different heights, the tallest
  clearly in front or centre, filling most of the hex; the silhouette alone says "mountain".
- (known) Rock is a warm grey-brown or slate with a visible light side and dark side per peak; snow only on the
  tips. The ground between peaks is a different, flatter value, so peaks pop out of it.
- (known) The number token sits on open ground in the middle and is never overlapped by a peak; the peaks lean to
  the back of the hex, the foreground stays empty.
- (known) Hex edges stay clean and flat so neighbouring tiles tile without clutter.
- The 2015 (5th edition) redesign kept the tile size and cut and changed only the art; the 6th edition (2025) art is
  reported as more naturalistic, with the ore hex showing veins in the mountain
  ([Oreate summary](https://resources.oreateai.com/resources/catan-6th-edition-marks-a-modern-milestone-for-the-legendary-board-game),
  single weak source). The box art "bleeds into" the hex art
  ([CGM review](https://www.cgmagonline.com/review/catan-6th-edition-expansion)).
- The 3D edition's terrain tiles are described as hand-sculpted and hand-painted
  ([catan.com](https://www.catan.com/catan-3d-edition)); the 2005 collector's edition had hand-painted 3D tiles
  ([Wikipedia](https://en.wikipedia.org/wiki/Catan)).
- Low-poly hex tile packs keep a tile around 250 to 1300 triangles and get their read from few big facets, a
  distinct rock hue, and white caps only on the highest facets
  ([Hexlands](https://www.cgtrader.com/3d-models/exterior/landscape/86-hexlands-low-poly-3d-model),
  [TBS Stylized Hex](https://marketplace.unity.com/packages/3d/environments/tbs-stylized-hex-and-platforms-156221),
  [3DT Stylized Mountain Pack](https://www.cgtrader.com/3d-models/exterior/landscape/3dt-stylized-mountain-pack)).

## What reads as mountain on a hex

- A tall, pointed silhouette that breaks out of the hex outline at the back; height matters more than footprint.
- A group of peaks in three sizes (one dominant, two companions), not one lone cone.
- Rock whose hue differs from the flat ground, with one lit and one shaded side per peak.
- Snow on the top third only, so rock stays the main colour.
- Open ground for the number token, pieces and the mine.

## Changes to concept A

1. Main peak taller and on the back centre (1.0 high was too tall, 0.88 kept the back edge readable), with a steep
   face toward the chip so the plateau stays free.
2. Two companion peaks (0.62 and 0.56 high) flanking it, so the group reads as a range at the in-game zoom.
3. Rock turned from grey to a warm slate-brown in three tiers (darker at the foot, lighter higher), so the peaks
   separate from the cool grey terraces.
4. Light side and shade side per facet from one light direction (left, toward the camera), shade side bluish on the
   snow, so each peak has volume.
5. No ore on the rock: the iron shows where it is mined, in the mine (tunnel, loaded cart, `ore_heap_*`; `ore_props_art.gd`), because ore lies underground.
