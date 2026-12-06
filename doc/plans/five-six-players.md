# Five and six players

Status: landed on feature/expansions.

User request 2026-12-05, after the expansion research: games for 5 and 6 players. The turn structure and the supply
numbers follow the published 5–6 player rules (paired players' turns, 24 cards per resource, a 34-card development
deck); board shape text, chip lists, colours and names are ours.

Rollout: the rules engine and bots learn 5–6 seats first, behind the server's seat limit, so nothing changes for
players until the 3D table can show six seats.

## Rules
- **Seats** 3 to 6. 3–4 seats play exactly today's game (board, supplies, turn order, no paired turn).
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
- **Paired turn** (5–6 seats only; our name for the second half is the **build turn**). Each turn has two players:
  the active player A and the partner B, the third seat to A's left (`(A + 3) mod seats`).
  1. A plays a normal turn: roll, production or 7, trade with the bank, ports and players, build, play a development
     card, `EndTurn`.
  2. B then takes a turn without rolling: B may trade with the bank and ports only (no player trades; B cannot be
     offered or accept one), build, buy and play development cards (also one bought earlier), and ends with `EndTurn`.
     B's turn never starts before A's roll, since it follows A's turn.
  3. Both markers pass one seat to the left: the next A is the seat after A, its B again three seats on.
  - **Winning** only happens on the own turn, as A or as B. When A reaches the target, A wins at once and B's turn is
    skipped. B can win during the build turn.
  - **Clocks:** B's turn is a normal turn without the roll and uses the turn clock reduced to `max(30, turn_seconds / 2)`
    (kind `Turn`, one pending seat); with `turn_seconds` 0 there is no clock. A bot or stand-in B ends its turn after
    its builds.
  - **Away partner:** under `BotTakesOver` the stand-in plays the build turn; under `WaitForPlayer` the game does not
    wait for an away partner: the build turn is optional and the game waits for that player's own turn anyway, so the
    server skips it after the bot delay (`EndTurn`, or a stand-in move first when the partner left in the middle of a
    step such as a knight's robber move).
  - **Other modes:** with ships (`ships-and-islands.md`) B may also move a ship, once, under the same rules as A. With
    city development (`tide-and-watchfires.md`) B may also play progress cards, use watchfires, improve cities and
    build walls, but never a card that is only legal before A's roll (none in our deck; the rule is kept for card
    design) and no watchfire or tide step that needs a roll; the event die is rolled only on A's roll.
- **Seat colours** 5 and 6: two new clay colours chosen in the design wave (readable next to Crimson, Cobalt, Rose,
  Plum and every terrain, distinguishable for the common colour-vision deficiencies, with a keyline rule like Plum).

- **Design (wave 5, approved by the user 2026-12-05;** drafts in `~/table-ui-drafts/six-seats/`): layout A, two
  stations on each long side and one at the far end (5 seats drop the far one), side stations 1.25 outside the coast
  at the island centre ±2.6 in depth, turned 15° more toward the camera and scaled 1.15; table mesh scaled 1.25 for
  the large island. Seat colours Jade `#2D9678` and Glacier `#60E4FC` (dark outline), seat shapes star and crescent.
  HUD: compact 62 px status cards at 5–6 seats, the build-turn prompt with a half-length clock bar and
  "End build turn", a brass "builds next" tag on the partner's card during A's turn, trade panel with five partner
  chips and a reason line instead of the partner row on a build turn.

## Interfaces (waves 1 and 2 fix them)
- `settler_island_game`: `MAX_SEATS = 6`. `pub enum BoardSize { Small, Large }` derived from seats
  (`BoardSize::for_seats`), not a separate setting. Board shapes, terrain counts, chips, ports, bank and deck move from
  constants into one `BoardLayout` per size. `topology::build` takes a shape (row lengths) instead of a radius.
  Ids `TileId`/`CornerId`/`EdgeId` widen to `u16` and the longest-road `u128` mask (`scoring.rs`) becomes an `EdgeSet`
  bitset sized from the board: `Large` has 109 edges, but the ships maps need both, so the protocol
  and records change once, here (see `doc/plans/expansions-roadmap.md`).
- `Game.turn` gets `partner_turn: bool` (`#[serde(default)]`, false in 3–4 seats); `Game::partner_of(active)` returns
  `(active + 3) mod seats`. `Phase::Main` is reused: on the build turn `legal_actions` omits `Roll` and player trades
  (`OfferTrade`, `AcceptTrade`); everything else of `Main` stays. `EndTurn` on A's turn opens B's turn (event
  `PartnerTurnStarted { seat }`), on B's turn it advances to the next A (`TurnEnded`). `pending_seats` is the one seat
  to act, as today. Victory is checked for the seat whose turn it is.
- `ClockKind` gets no new kind: B's turn uses `Turn` with the reduced length.
- Server: a config value `max_seats` (default 6) caps lobby creation; tests and bot games use 6.
- Protocol: `MIN_SEATS`/`MAX_SEATS` stay re-exported; regenerate the GDScript client with each protocol change.
- Records: `RULES_VERSION` 3; version 1 and 2 records (all 3–4 seats) replay unchanged.

## Waves
1. **Board layouts and supplies** (rules engine, most capable model): `BoardLayout`, shape-driven topology, `Large`
   board, per-size bank and deck, `MAX_SEATS = 6`, `u16` ids and `EdgeSet`. Bot games at 5 and 6 seats via the harness
   (no paired turn yet: plain turn order).
2. **Paired turn** (rules engine and protocol, most capable model): partner turn flag, `Roll` and player trades
   hidden on the build turn, events, win-on-own-turn (A wins, B skipped), regenerated client. Edge-case tests listed under Acceptance.
3. **Server** (most capable model; concurrency): the reduced turn clock for B, away/stand-in bots on a build turn,
   restart in the middle of a build turn, `max_seats` config.
4. **Bots** (Sonnet): heuristic plays the build turn (no roll, bank and port trades only);
   benchmark 2000 games each at 5 and 6 seats.
5. **Design pass** (design agent, read-only drafts, then the user decides): 6-seat table layout (where the stations
   sit, table size, camera fit, opponent scale), the two seat colours, HUD with six status cards, trade panel partner
   row, the build-turn state ("Your build turn" plus the clock, and a marker on the partner seat during A's turn). Drafts in `~/table-ui-drafts/six-seats/`.
6. **3D client** (one agent per area, file-disjoint): table and seat stations (`board_art.gd`, `seat_anchors.gd`,
   `table_art.gd`), palette and clay materials, HUD/status cards/trade panel, build-turn HUD state, lobby seat
   choice up to 6. Then `max_seats` default 6. Screenshots to the user before merge.
7. **Verifier** plays a 6-seat game with 2 humans and 4 bots through the mouse-only UI playtest, restart and rejoin
   in the middle of a build turn.

## Acceptance
- 3–4 seat games are unchanged: every existing test passes, and the version-1 and version-2 record fixtures replay
  identically.
- A `Large` board has 30 tiles in rows 3-4-5-6-5-4-3, 2 deserts, 28 chips with no 6/8 neighbours, 11 ports on
  coastal edges, the robber on a desert; 1000 seeds generate without failure and every corner/edge id fits its type.
- Bank 24 per resource and deck 34 for 5–6 seats; 19 and 25 for 3–4.
- Paired turn: B is `(A + 3) mod seats`; B cannot roll and cannot offer or accept player trades but can bank and port
  trade, build, buy and play development cards (also one bought earlier); markers pass one seat left after B's
  `EndTurn`; A reaching the target wins at once and B's turn is skipped; B reaching the target on its turn wins; a
  seat that reaches the target on someone else's turn does not win until its own turn; B's turn clock is
  `max(30, turn_seconds / 2)`; a restart in the middle of a build turn restores it with a fresh clock.
- Bots: 2000 games each at 5 and 6 seats with no stall; no seat's win rate deviates more than 5 points from an even
  share; mean game length reported.
- Client: six seats fit at 1280x720 and 1600x900 with every station, status card and the trade partner row readable;
  the new colours pass the design wave's contrast and colour-vision check.
- `tools/check.sh db` green, the Godot suite green, and the verifier's 6-seat playtest without script errors.
