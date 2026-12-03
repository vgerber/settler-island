# Welcome scene and the opening deal

User request 2026-11-29: the start of the game should feel welcoming and immersive (an animated 3D board behind the
connect and lobby screens), and a game should open like a real one: the tiles are shuffled, laid face down, then
turned over one after another.

## A. Welcome scene (connect, lobby browser, lobby room)
- A `WelcomeBackdrop` (Node3D in a SubViewport or the root 3D world behind the 2D screens) shows the real 3D table
  with a full island from a fixed demo seed (`BoardView` 3D with a generated board, no game state): the sea moves,
  a slow camera orbit (one turn in about 90 s, lower pitch than the game camera), soft warm light, a few idle props
  (boats bob, flags wave if they already do). No pieces or a handful of decorative settlements in seat colours.
- The 2D frames from the UI style pass float over it; the wood plank floor of the screens goes. A subtle vignette
  keeps the frames readable. The title band of the connect frame carries the game name large (Bitter).
- Animations Off (reduced motion) stops the orbit and the sea; the backdrop renders at full resolution (3D capped at DPR 2).
  The backdrop is built once and kept across connect, lobby browser and lobby room; it is freed when a game starts.
- Web: must keep 30 fps or more in headless Chrome at 1280x720; otherwise drop to a still render.

## B. Opening deal (game start)
- When a game is first shown in its very first setup turn with no pieces placed (not on rejoin mid-game, not when
  Animations are Off), the board plays a deal before the setup prompt becomes active:
  1. The tile slabs appear as a shuffled stack beside the board (face down: a plain walnut/sea-blue back), the
     stack gives a short riffle.
  2. Tiles fly one by one onto their hexes in a spiral from the centre, landing face down.
  3. They turn over one after another (flip about the hex's x axis with a small lift), revealing terrain and props.
  4. Number chips drop onto the tiles in the game's chip order; the robber is set on the desert; port piers rise.
- Length about 8 s at normal speed, scaled by the animation speed setting; any click or key skips to the end.
  Input to the board is ignored until it ends; the server is not waited on (the deal is client-only).
- Sounds: tile clack on landing, a flip sound, chip tick (reuse existing card/piece sounds if no new ones).
- Lives in `scripts/board3d/motion/` (a `DealMotion` driven by `BoardMotion`), triggered from `Board3D` on the
  first board build; the 2D board view does not animate.

## Waves
- A and B are separate agents (A: screens + new backdrop files; B: board3d motion + Board3D hook). A starts when the
  water agent has merged (it uses the sea); B when the marker agent has merged (both touch Board3D).

## Acceptance
- Connect, lobby browser and lobby room show the animated island behind the frames; reduced motion freezes it;
  screenshots on the review page; the screen tests still pass.
- A new game opens with the deal (a frame sequence or GIF on the review page); rejoin and Animations Off show the
  board at once; a click skips; a test checks the deal only starts in a fresh setup and ends with every tile face up
  in its place.
- Full gate green; the mouse-only playtest passes; web build still loads.
