# Expansions roadmap

User request 2026-12-05: plan the three bigger expansions in parallel, then consolidate. This file orders them, fixes
the shared foundations once, and lists the decisions the user still owns. Details live in the three plans:

| Plan | What it adds | Size |
|---|---|---|
| `five-six-players.md` | 5–6 seats, a larger island, "harbour hour" build window | L |
| `ships-and-islands.md` | Sea in the rules model, ships, islands, hand-made scenario maps, squall, hidden sea | L+ |
| `tide-and-watchfires.md` | Commodities, city tracks, event die, storm tide, watchfires, 36 progress cards | XL |

The small rule options (`rule-options.md`) are done and live.

## Shared foundations (decided here, binding for all three plans)
- **Board shape and ids:** five-six wave 1 introduces `BoardLayout` with shape-driven topology, widens
  `TileId`/`CornerId`/`EdgeId` to `u16` and replaces the `u128` longest-road mask with an `EdgeSet` bitset. The `Large`
  board already needs the bitset; doing the id widening in the same wave changes the protocol and records once instead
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
1. **Five-six waves 1–4** (layouts, ids, `EdgeSet`, build window, server, bots). Foundation for everything else.
2. In parallel with five-six waves 2–4: **design passes** for all three (6-seat table and colours; ship, sea and
   squall look; watchfires, tide track and progress-card faces). Drafts go to the user before any client work.
3. **Five-six waves 6–7** (3D client, verifier) → release with 5–6 seats.
4. **Ships waves 1–4** (terrain kinds and sea, ships and longest trade route, scenario setting and maps, squall and
   lode tiles), then hidden sea last, bots, 3D client, verifier → release with scenarios.
5. **Tide and watchfires** waves in order (mode and commodities, event die and tide and watchfires, progress cards,
   bots, client, verifier) → release with the new ruleset. It can start its rules wave 1 once ships has no rules wave
   in flight; it does not need the ships work, only the five-six foundations.

Rough size: five-six about 7 waves, ships about 8, tide about 9, so roughly 25 agent waves, each about half an hour of
agent time plus review and screenshots.

## Decisions for the user
Five and six players:
1. Two new seat colours (picked in the design pass).
2. The build window as one shared window for all other seats (our "harbour hour") rather than one seat after another.

Ships and islands:
3. Hand-made scenario maps (three to start) instead of generated archipelagos; names Outer Reefs, Misty Reach,
   Scattered Isles.
4. Scenarios for 3–4 seats first; 5–6 seat maps later.
5. Landfall bonus of 1 point; hidden sea tiles never hold a lode (choice) tile.
6. The squall moves one step per round, only blocks ships and never steals; it belongs to the scenario, not a toggle.
7. Points to win per scenario 13 / 13 / 14.

Tide and watchfires:
8. Default target 14 points (the maximum stays 15).
9. A tide test floods only coastal cities, and the robber stays on the desert until the first test.
10. "Last light": every seat may light watchfires once before a test (longer games, fairer tests).
11. Watchfires that act go dark; pushing other players' watchfires away is left out.
12. The coastal trade lane: a lit rank 2–3 watchfire on a coastal corner without a port gives its owner 3:1.
13. The card list (36 cards, our names) and numbers: event die faces, tide peak at 9, track costs 1-2-3-3-4, a hand
    limit of 4 progress cards, at most 2 played per turn.
