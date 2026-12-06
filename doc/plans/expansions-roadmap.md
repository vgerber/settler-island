# Expansions roadmap

Status: landed on feature/expansions.

User request 2026-12-05: plan the three bigger expansions in parallel, then consolidate. This file orders them, fixes
the shared foundations once, and lists the decisions the user still owns. Details live in the three plans:

| Plan | What it adds | Size |
|---|---|---|
| `five-six-players.md` | 5–6 seats, a larger island, paired players' turns | L |
| `ships-and-islands.md` | Sea in the rules model, ships, islands, hand-made scenario maps, corsair, hidden sea | L+ |
| `tide-and-watchfires.md` | Commodities, city tracks, event die, storm tide, watchfires, 54 progress cards | XL |

The small rule options (`rule-options.md`) are done and live.

## Shared foundations (decided here, binding for all three plans)
- **Board shape and ids:** five-six wave 1 introduces `BoardLayout` with shape-driven topology, widens
  `TileId`/`CornerId`/`EdgeId` to `u16` and replaces the `u128` longest-road mask with an `EdgeSet` bitset. The ships
  maps need both (`Large` itself has only 109 edges); doing them in the same wave changes the protocol and records once instead
  of twice. The ships plan builds its sea cell maps on this layout and adds no second id change.
- **Game settings axes** (all `#[serde(default)]`, all through settings, record, view, protocol, lobby and both
  stores like `RuleOptions`):
  - seat count → board size (`BoardLayout`), never chosen separately;
  - `scenario: Scenario` (ships plan; `Classic` = today's generated island);
  - `ruleset: Ruleset` (tide plan; `Classic` = today's rules);
  - `rules: RuleOptions` (toggles that work on every map and ruleset).
  Until a combination is designed and tested, a non-classic scenario together with a non-classic ruleset is rejected
  with `InvalidSettings`, and scenarios stay 3–4 seats.
- **Record versions:** each plan raises `RULES_VERSION` by one when its first rules wave merges, in merge order (the
  numbers in the plans are placeholders). Every older record must still replay unchanged; each plan adds its fixture.
- **Gating:** new modes stay hidden behind server config (`max_seats`, `scenarios_enabled`, a ruleset switch) until
  their 3D client wave ships, so main stays deployable at every step.
- **Shared files** (protocol types, `game.rs`, `action.rs`, `phase.rs`, the generated client, `lobby.rs`): one rules or
  protocol wave at a time across all three plans. Design passes, bots and client waves on separate files may run in
  parallel with a rules wave of another plan.

## Order
1. **Five-six waves 1–4** (layouts, ids, `EdgeSet`, paired turn, server, bots). Foundation for everything else.
2. In parallel with five-six waves 2–4: **design passes** for all three (6-seat table and colours; ship, sea and
   corsair look; watchfires, tide track and progress-card faces). Drafts go to the user before any client work.
3. **Five-six waves 6–7** (3D client, verifier) → release with 5–6 seats.
4. **Ships waves 1–4** (terrain kinds and sea, ships and longest trade route, scenario setting and maps, corsair and
   lode tiles), then hidden sea last, bots, 3D client, verifier → release with scenarios.
5. **Tide and watchfires** waves in order (mode and commodities, event die and tide and watchfires, progress cards,
   bots, client, verifier) → release with the new ruleset. It can start its rules wave 1 once ships has no rules wave
   in flight; it does not need the ships work, only the five-six foundations.

Rough size: five-six about 7 waves, ships about 8, tide about 9, so roughly 25 agent waves, each about half an hour of
agent time plus review and screenshots.

## Decisions
Settled by the published rules and adopted (no question left): paired players' turns for 5–6 seats (partner is the third
seat to the left, bank and port trades only, win on the own turn); ships, ship moves, landfall 2 points, gold-field
lode, the corsair as a placed sea piece, charting with a free card, longest trade route (minimum 5, 2 points);
the 7-step tide with an event die of 3 hazard and 3 track faces, strength = all cities, defenders as watchfires,
improvement costs 1 to 5, 3 decks of 18, hand limit 4, walls, the Pedlar, 13 points to win. Points per scenario map
are set in the ships plan (13 / 13 / 14).

Decided 2026-12-05 (the user asked for sane defaults):
1. Names and theme stay as planned: Outer Reefs, Misty Reach, Scattered Isles; corsair, pedlar, watchfires,
   landmarks; the tide and watchfire theme. They can be renamed later without rule changes.
2. The design pass proposes the two new seat colours and picks the best-scoring pair (distinct from the four seat
   colours and every terrain, colour-vision safe); the user sees it with the design drafts.
3. Scenarios for 3–4 seats first; 5–6 seat maps later.
4. The filled gaps stand: commodity bank 18 per kind at 5–6 seats, no ship moved in the turn it was built, and the
   red-die draw table is checked against the published table before wave 3.
