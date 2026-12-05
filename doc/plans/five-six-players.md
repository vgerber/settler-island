# Five and six players

User request 2026-12-05, after the expansion research: games for 5 and 6 players. Board shape, supplies, colours and
the build window are our own; the mechanics are generic (bigger island, more supplies, a short build window between
turns so waiting players stay involved).

Rollout: the rules engine and bots learn 5–6 seats first, behind the server's seat limit, so nothing changes for
players until the 3D table can show six seats.

## Rules
- **Seats** 3 to 6. 3–4 seats play exactly today's game (board, supplies, turn order, no build window).
- **Board size** follows the seat count: `Small` for 3–4, `Large` for 5–6. Board shapes are data: a list of row
  lengths, centred. `Small` is today's 3-4-5-4-3 hexagon (19 tiles). `Large` is our own wider island
  3-4-5-6-5-4-3 (30 tiles), with:
  - terrain: wood 6, sheep 6, wheat 6, clay 5, ore 5, desert 2;
  - number chips: 28, the `Small` set plus one each of 3, 4, 5, 6, 8, 9, 10, 11 and two extra 2-to-12 fillers chosen
    so each number's share stays close to its dice odds (fixed in wave 1, listed in the generator);
  - the "no 6 or 8 next to each other" rule as today; the robber starts on a desert;
  - ports: 11 (5 generic 3:1, one 2:1 per resource, one extra 2:1 chosen by the seed), on the coast as today.
- **Supplies per board size:** `Large` has 24 cards per resource in the bank and a deck of 34 development cards
  (knight 20, victory point 5, road building 3, year of plenty 3, monopoly 3). Pieces per player stay the same.
- **Build window** (5–6 seats only), our "harbour hour": after a player ends their turn, every other player gets one
  shared window to build roads, settlements and cities and buy development cards. No trades, no card play, no bank or
  port trades. All other seats act in the same window (each is a pending seat); a seat leaves it with
  `EndBuildWindow` or by its side clock running out. Builds apply in the order they arrive (the action log keeps that
  order, so replays match); a build that became illegal because another seat took the spot is rejected as usual. The
  next player's turn starts when every seat has left the window.
- **Winning** only happens on your own turn: points reached in a build window count when that player's next turn
  starts (checked before the roll).
- **Clocks:** the build window uses the side clock (`max(20, turn_seconds / 3)`), one per seat; bots leave it after
  their builds. With `turn_seconds` 0 the window still ends when everyone pressed Done.
- **Seat colours** 5 and 6: two new clay colours chosen in the design wave (readable next to Crimson, Cobalt, Rose,
  Plum and every terrain, distinguishable for the common colour-vision deficiencies, with a keyline rule like Plum).

## Interfaces (waves 1 and 2 fix them)
- `settler_island_game`: `MAX_SEATS = 6`. `pub enum BoardSize { Small, Large }` derived from seats
  (`BoardSize::for_seats`), not a separate setting. Board shapes, terrain counts, chips, ports, bank and deck move from
  constants into one `BoardLayout` per size. `topology::build` takes a shape (row lengths) instead of a radius.
  Ids `TileId`/`CornerId`/`EdgeId` widen to `u16` and the longest-road `u128` mask (`scoring.rs`) becomes an `EdgeSet`
  bitset sized from the board: `Large` already has more than 128 edges, and the ships plan needs both, so the protocol
  and records change once, here (see `doc/plans/expansions-roadmap.md`).
- `Phase::BuildWindow { pending: SeatSet }`, action `EndBuildWindow`, events `BuildWindowOpened` /
  `BuildWindowClosed`; `legal_actions` in the window returns only builds, buys and `EndBuildWindow`.
  `pending_seats` returns every seat still in the window.
- `ClockKind` gets no new kind: build windows use `Side`.
- Server: a config value `max_seats` (default 4) caps lobby creation until wave 6 ships; tests and bot games use 6.
- Protocol: `MIN_SEATS`/`MAX_SEATS` stay re-exported; regenerate the GDScript client with each protocol change.
- Records: `RULES_VERSION` 3; version 1 and 2 records (all 3–4 seats) replay unchanged.

## Waves
1. **Board layouts and supplies** (rules engine, most capable model): `BoardLayout`, shape-driven topology, `Large`
   board, per-size bank and deck, `MAX_SEATS = 6`, `u16` ids and `EdgeSet`. Bot games at 5 and 6 seats via the harness
   (no build window yet).
2. **Build window** (rules engine and protocol, most capable model): phase, action, events, win-on-own-turn,
   regenerated client. Edge-case tests listed under Acceptance.
3. **Server** (most capable model; concurrency): several pending seats at once with side clocks, away/stand-in bots
   in the window, restart in the middle of a window, `max_seats` config.
4. **Bots** (Sonnet): heuristic plays the build window (build if it is the best use of the hand, else leave);
   benchmark 2000 games each at 5 and 6 seats.
5. **Design pass** (design agent, read-only drafts, then the user decides): 6-seat table layout (where the stations
   sit, table size, camera fit, opponent scale), the two seat colours, HUD with six status cards, trade panel partner
   row, the build-window state ("Harbour hour: build now" plus the clock). Drafts in `~/table-ui-drafts/six-seats/`.
6. **3D client** (one agent per area, file-disjoint): table and seat stations (`board_art.gd`, `seat_anchors.gd`,
   `table_art.gd`), palette and clay materials, HUD/status cards/trade panel, build-window HUD state, lobby seat
   choice up to 6. Then `max_seats` default 6. Screenshots to the user before merge.
7. **Verifier** plays a 6-seat game with 2 humans and 4 bots through the mouse-only UI playtest, restart and rejoin
   in the middle of a build window.

## Acceptance
- 3–4 seat games are unchanged: every existing test passes, and the version-1 and version-2 record fixtures replay
  identically.
- A `Large` board has 30 tiles in rows 3-4-5-6-5-4-3, 2 deserts, 28 chips with no 6/8 neighbours, 11 ports on
  coastal edges, the robber on a desert; 1000 seeds generate without failure and every corner/edge id fits its type.
- Bank 24 per resource and deck 34 for 5–6 seats; 19 and 25 for 3–4.
- Build window: only builds, buys and `EndBuildWindow` are legal in it; trades and card plays are rejected; two seats
  building on the same spot — the second is rejected and the window goes on; reaching the points target in a window
  wins only at the start of that seat's turn; the window ends when every seat left it or its side clock ran out; a
  restart in the middle of a window restores it with fresh side clocks.
- Bots: 2000 games each at 5 and 6 seats with no stall; no seat's win rate deviates more than 5 points from an even
  share; mean game length reported.
- Client: six seats fit at 1280x720 and 1600x900 with every station, status card and the trade partner row readable;
  the new colours pass the design wave's contrast and colour-vision check.
- `tools/check.sh db` green, the Godot suite green, and the verifier's 6-seat playtest without script errors.
