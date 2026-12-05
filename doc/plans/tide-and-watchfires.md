# Tide and Watchfires

User request 2026-12-05, after the expansion research: a city-development and coastal-defence mode of our own,
"Tide and Watchfires". Cities yield commodities, commodities raise three city-improvement tracks, an event die draws
progress cards and raises a storm tide around the island, and when the tide peaks the coastal cities are tested.
Watchfires (corner pieces with ranks) defend the coast; walls protect cities; the top of a track earns a landmark.

The mechanics are generic (commodities, tracks, an event die, a periodic threat, defender pieces); every name, number,
card and text here is our own. Nothing is copied from a published expansion's card list.

Rollout: the rules engine, the random-bot fuzz and the server learn the mode first behind a server config switch, so
nothing changes for players until the 3D table can show it.

## Rules
- **Mode.** `Ruleset::TideAndWatchfires` is chosen when the lobby is created, like the rule options. `Classic` is
  today's game, exactly. The mode keeps the board, setup, roads, settlements, cities, robber, bank trades, player
  trades and longest road; it replaces development cards with progress cards and the largest army with watchfires.
  Default target 14 points.
- **Commodities.** Three commodities, a separate counter from resources: **resin** (from wood), **sailcloth** (from
  sheep), **ironware** (from ore). A city on a wood, sheep or ore tile yields 1 resource and 1 commodity; on wheat or
  clay 2 resources; a settlement 1 resource. Commodity bank: 14 each for 3–4 seats, 18 for 5–6; a short bank pays as
  today (nobody gets that kind if it cannot pay everyone).
  - Commodities count as hand cards for the 7 (discard above 7 cards, plus 2 per wall) and can be discarded, stolen
    (the steal draws uniformly from resources and commodities) and traded with players.
  - Bank trades: 4 commodities of one kind for 1 resource or 1 commodity; ports do not apply to commodities.
- **Improvement tracks.** Three tracks, levels 0 to 5, each raised with its commodity: **Harbour** (sailcloth),
  **Lamplighters** (resin), **Foundry** (ironware). Raising to level n costs 1, 2, 3, 3, 4 commodities (n = 1..5).
  Raising needs at least one city on the board; a seat that lost all cities keeps its levels but cannot raise them.
  - Level 3 perks: **Harbour, open quay**: the seat trades 3:1 for every resource and 3:1 for commodities (a better
    port still wins). **Lamplighters, beacon keepers**: the seat may raise watchfires to rank 3. **Foundry, master
    masons**: walls cost 1 clay instead of 2 and the wall limit becomes 4.
- **Landmarks** (our top-track reward, worth 2 points on top of the city): the first seat to reach level 4 in a track
  places that track's landmark on one of its cities without a landmark: **Tide Exchange** (Harbour), **Lighthouse**
  (Lamplighters), **Bell Foundry** (Foundry). Another seat takes it only by reaching level 5 while the holder is
  below 5; the new holder chooses the city. A city holds at most one landmark. A seat with no free city when it
  earns a landmark gets it as soon as it has one (the claim is kept). A landmark city is never flooded.
- **Walls** (on own cities, 2 clay, at most 3 per seat): each raises the seat's discard limit by 2. A flooded city
  with a wall loses the wall and stays a city.
- **Event die.** Every roll adds a third die drawn from the game RNG after the two production dice. Faces: Tide,
  Tide, Gale, Harbour, Lamplighters, Foundry. Tide raises the tide gauge by 1, Gale by 2 (capped at the peak). A track
  face draws progress cards: every seat (in turn order from the roller) whose level in that track is at least the
  first production die draws the top card of that track's deck, unless it already holds 4 progress cards.
  Order within a roll: event die first (draws, tide), then the tide test if the gauge reached the peak, then the
  production or the 7.
- **Storm tide.** The gauge runs from 0 to the peak at 9. Until the first tide test the sea is calm: a 7 still forces
  discards, but the robber stays on the desert.
  1. **Last light** (`Phase::LastLight`): every seat is pending once and may light its watchfires (paying as usual)
     before leaving with `EndLastLight`; side clocks apply.
  2. **Test.** Tide strength = number of cities on coastal corners (all seats; a coastal corner touches fewer than 3
     land tiles). Defence = sum of the ranks of lit watchfires on coastal corners, per seat and in total.
  3. **Held** (total defence ≥ strength): if one seat has the highest defence (above 0) it takes a **Keeper's
     mark** (1 point); tied seats each draw a progress card from their highest track's deck (ties go Harbour,
     Lamplighters, Foundry).
  4. **Breached** (defence < strength): the seats with the lowest defence that own a coastal city without a landmark
     or breakwater must each give up one (`Phase::Flooding`, pending seats, `FloodCity { corner }`). The city turns
     back into a settlement; with a wall, the wall is lost instead; with no settlement piece left, the city is
     removed and the corner stays empty.
  5. Afterwards every watchfire goes dark, breakwaters end, the gauge returns to 0 and the robber is free.
- **Watchfires** (corner pieces): supply per seat 3 torches (rank 1), 2 braziers (rank 2), 1 beacon (rank 3).
  - Build a torch on an empty corner touching an own road (no distance rule): 1 wood + 1 sheep. Raise by one rank
    (piece swapped from the supply): 1 sheep + 1 ore; rank 3 needs Lamplighters 3. Light: 1 wheat. A watchfire lit or
    built this turn cannot act this turn; each watchfire acts at most once per turn and goes dark when it acts.
  - Actions of a lit watchfire: **move** along a path of own roads to an empty corner; **chase the robber** from an
    adjacent tile to any other tile (steal as after a 7; the newcomer shelter applies).
  - **Signal lane:** a lit watchfire of rank 2 or 3 on a coastal corner without a port gives its owner 3:1 bank trades
    for every resource (passive, ends when it goes dark or moves away). It never counts as a port for the harbour
    master.
  - A watchfire occupies its corner (no settlement there) and breaks other seats' roads for the longest road like a
    settlement does.
- **Progress cards** replace development cards: three decks of 12, shuffled at game start with the game RNG; a played
  card goes under its deck. Hidden: a seat sees its own cards; others see only the count. At most 4 in hand; point
  cards are revealed at once and do not count. At most 2 played per turn, after the roll, never in a build window;
  a card drawn this turn may be played.

| Deck | Card | # | Effect |
|---|---|---|---|
| Harbour | Tidewater Broker | 2 | This turn, trade one named resource with the bank 2:1. |
| Harbour | Sail Bargain | 2 | This turn, bank trades of commodities are 2:1. |
| Harbour | Market Bell | 2 | Name a resource; every other seat holding it gives you 1. |
| Harbour | Cargo Claim | 2 | Name a commodity; every other seat holding it gives you 1. |
| Harbour | Salvage | 2 | Take 2 resources of your choice from the bank. |
| Harbour | Moonlit Swap | 1 | Take 1 random card from a seat with more public points, then give it 1 resource of your choice. |
| Harbour | Sea Charter | 1 | 1 point, revealed when drawn. |
| Lamplighters | Kindling | 2 | Light up to 2 of your watchfires for free. |
| Lamplighters | Night Drill | 2 | Raise one watchfire one rank for free (rank 3 still needs Lamplighters 3). |
| Lamplighters | Ember Post | 2 | Build a torch for free. |
| Lamplighters | Watch Patrol | 2 | Move the robber and steal, as after a 7 (free from the calm sea). |
| Lamplighters | Ebb Call | 1 | Lower the tide gauge by 2 (not below 0). |
| Lamplighters | Signal Relay | 1 | Move one lit watchfire along your roads; it stays lit and may still act. |
| Lamplighters | Breakwater | 1 | One coastal city of yours cannot be flooded at the next tide test. |
| Lamplighters | Keeper's Vigil | 1 | Your defence counts 2 more at the next tide test. |
| Foundry | Road Crew | 2 | Build 2 roads for free. |
| Foundry | Stone Mason | 2 | Build a wall for free. |
| Foundry | Smelter | 2 | Take 1 commodity of your choice from the bank per city you own, at most 2. |
| Foundry | Good Harvest | 2 | One tile next to your building produces once, for you only (robber tiles excluded). |
| Foundry | Raise the Beams | 1 | Your next city this turn costs 2 ore and 1 wheat less. |
| Foundry | Apprentice | 1 | Raise one track by one level for 1 commodity less. |
| Foundry | Dredger | 1 | Return the robber to the desert; nobody is stolen from. |
| Foundry | Cornerstone | 1 | 1 point, revealed when drawn. |

- **Points:** settlement 1, city 2, landmark +2, Keeper's mark 1, Sea Charter and Cornerstone 1, longest road 2,
  harbour master 2 (option). Winning only on the own turn, as today.
- **Composition.**
  - *5–6 seats* (`five-six-players.md`): board size, bank and build window apply unchanged; the commodity bank grows
    to 18. In the build window seats may also build walls and torches, raise and light watchfires and raise tracks;
    no watchfire actions, no progress cards. Last light and flooding interrupt nothing: they only happen on a roll.
  - *Even dice:* the two production dice come from the deck; the event die always comes from the RNG, after them.
  - *Newcomer shelter:* applies to every robber move (7, Watch Patrol, chasing). *Harbour master:* unchanged.
  - The rule options stay independent switches; the mode is not an option, because it replaces whole subsystems
    (deck, award, phases, default target).

## Interfaces (waves 1 and 2 fix them)
- `settler_island_game`:
  - `pub enum Ruleset { #[default] Classic, TideAndWatchfires }`; `GameSettings` and `RecordSettings` get
    `#[serde(default)] ruleset: Ruleset`; `PlayerView` gets `ruleset`. `Ruleset::default_points_to_win()`.
  - `resource.rs`: `enum Commodity { Resin, Sailcloth, Ironware }`, `CommodityCounts([u8; 3])` with the same methods
    as `ResourceCounts`, and `Commodity::from_resource`. `ResourceCounts([u8; 5])` stays as it is.
  - `enum Track { Harbour, Lamplighters, Foundry }`. All mode state hangs off two optional fields so `Classic` games
    serialise as before: `Game.tide: Option<TideState>` (gauge, calm, landmarks `[Option<(Seat, CornerId)>; 3]`,
    breakwaters, the three hidden progress decks) and `PlayerState.city_works: Option<CityWorks>` (commodities, track
    levels, walls, watchfire supply, progress cards, revealed point cards, Keeper's marks, cards played this turn).
  - Board: `#[serde(default)] walls: Vec<bool>` and `#[serde(default)] watchfires: Vec<Option<Watchfire>>` per corner;
    `Watchfire { seat, rank, lit, ready }` (`ready` false when lit or built this turn). Coastal test from
    `Corner::tiles.len() < 3`.
  - Actions (wave 1): `RaiseTrack { track }`, `PlaceLandmark { corner }`; `BankTrade`, `OfferTrade` and `Discard` get
    `#[serde(default)]` commodity fields (`give_commodities`, `receive_commodities`, `commodities`). Wave 2:
    `BuildWall`, `BuildWatchfire`, `RaiseWatchfire`, `LightWatchfire { corner }`, `MoveWatchfire { from, to }`,
    `ChaseRobber { corner, tile }`, `EndLastLight`, `FloodCity { corner }`. Wave 3:
    `PlayProgress { card: ProgressCard, target: ProgressTarget }`, where `ProgressTarget` is `None`, `Resource`,
    `Resources`, `Commodity`, `Tile`, `Corner`, `Track` or `SeatAndResource`; Road Crew and Watch Patrol reuse the
    `RoadBuilding` and `MoveRobber` phases.
  - Phases: `PlaceLandmark { seat, track, resume }`, `LastLight { pending: Vec<Seat>, total: u8 }`,
    `Flooding { owed: Vec<Seat>, total: u8 }` (`total` = the production roll still to resolve). `pending_seats`
    returns the listed seats. Production resolves after the tide through one helper in `turn.rs`.
  - Events: `EventDieRolled { face }`, `TideRose { gauge }`, `TideTested { strength, defence: Vec<u8>, held }`,
    `KeepersMarkTaken`, `CityFlooded`, `WallLost`, `TrackRaised`, `LandmarkChanged`, `ProgressCardDrawn { seat,
    card: Option<ProgressCard> }` (redacted in `Event::visible_to` like `DevelopmentCardBought`),
    `ProgressCardPlayed`, and watchfire/wall events. Commodity amounts travel in `ResourcesProduced` as an optional
    `commodities` field.
  - One module per rule area: `rules/commodities.rs` (production, trade, discard), `rules/improvements.rs` (tracks,
    landmarks, walls), `rules/tide.rs` (event die, gauge, last light, test, flooding), `rules/watchfires.rs`,
    `rules/progress/{mod,harbour,lamplighters,foundry}.rs`. `game.rs` only dispatches; `Classic` never reaches them.
  - Determinism: in `Classic` no new RNG call is made (decks are shuffled and the event die rolled only in the mode),
    so every old record replays bit for bit. `RULES_VERSION` becomes the next number after the five-six plan's 3
    (4); older records replay unchanged.
  - Views: `PlayerView.tide: Option<TideView>` (gauge, peak, calm, landmarks, strength now, defence now);
    `PublicPlayerView` gets `city_works: Option<PublicCityWorks>` (commodity count, levels, walls, Keeper's marks,
    progress card count, revealed points); `OwnView` gets `commodities`, `progress_cards`, `commodity_rates`. The deck
    order and other seats' cards never reach a view or event.
- Protocol: `CreateLobby` gets `#[serde(default)] ruleset: Option<Ruleset>`, `LobbyInfo` gets `ruleset`; game types
  reused as `RuleOptions` is. Regenerate the GDScript client in the same commit as each protocol change.
- Server: `ruleset` through `connection.rs`, `NewLobby`, the lobby actor and both stores (JSONB, no migration); a
  config value `tide_mode_enabled` (default false) rejects the mode until wave 6 ships. `LastLight` and `Flooding` are
  multi-seat pending phases with side clocks; away seats and stand-in bots end them like the build window.
- Bots: the random bot needs nothing but `legal_actions`; `play_game` takes the settings unchanged.

## Waves
1. **Mode, commodities, tracks** (rules engine, protocol and server plumbing; most capable model; shared files:
   `game.rs`, `action.rs`, protocol, generated client): `Ruleset` through settings, record, view, lobby, stores;
   commodity production, bank, trades, discards, steals; tracks, level-3 perks of Harbour and Foundry, landmarks.
   Random-bot fuzz from here on: 2000 seeded random-bot games in the mode, at 3, 4 (and 5, 6 once that plan's
   wave 1 merged), no panic, no stall.
2. **Event die, tide, watchfires, walls** (most capable model: new multi-seat phases, roll ordering, server clocks;
   `rules/tide.rs`, `rules/watchfires.rs`, `turn.rs`, `robber.rs`, `scoring.rs` blocks, server lobby actor).
   Lamplighters perk; calm sea; redo the wave-1 fuzz.
3. **Progress cards.** 3a framework (most capable model): decks, draws on track faces, hand limit, `PlayProgress`,
   targets, hidden view, redacted events. 3b–3d after 3a merges, one Sonnet agent per deck, file-disjoint
   (`rules/progress/harbour.rs`, `lamplighters.rs`, `foundry.rs`), each card with an edge-case test.
4. **Bots.** 4a goal model (most capable model): the fixed-priority chain in `heuristic.rs` cannot weigh tracks
   against defence, so the heuristic bot gets a small goal model in `settler_island_bot/src/heuristic/` (score
   candidate goals: expand, city, track level, defence need from gauge and strength, landmark race; then pick the
   action that advances the best goal) while `Classic` play stays as today. 4b (Sonnet): benchmarks and tuning.
5. **Design pass** (design agent, read-only drafts, then the user decides): commodity icons and colours next to the
   five resources, the three track boards, landmark and wall pieces, torch/brazier/beacon in clay, the tide gauge
   around the board edge and the rising-water look, the event die, progress-card faces per deck, the Last light and
   Flooding HUD states. Drafts in `~/table-ui-drafts/tide/`.
6. **3D client and HUD** (Sonnet, one agent per area, file-disjoint): pieces and tide on the table, HUD (commodities,
   tracks, cards in hand, Last light, Flooding, landmark choice), trade and discard panels with commodities, create
   lobby mode choice. Then `tide_mode_enabled` default true. Screenshots to the user before merge.
7. **Verifier** plays a 4-seat game (2 humans, 2 bots) through the mouse-only UI playtest to a tide test with both a
   held and a breached outcome, a restart in the middle of Last light, and one 6-seat game if the five-six plan
   landed.

## Acceptance
- `Classic` is unchanged: every existing test passes, every committed record fixture replays identically, and a
  `Classic` game makes exactly as many RNG calls as before (a seeded game's event list equals the pre-plan one).
- A stored game or record without `ruleset` loads as `Classic`; the mode survives a server restart (Postgres test).
- Production: a city on wood, sheep and ore yields 1 resource + 1 commodity, on wheat or clay 2 resources; a short
  commodity bank pays nobody of that kind. The 7 counts commodities and adds 2 per wall to the limit.
- Tracks: costs 1, 2, 3, 3, 4; raising without a city is rejected; level 3 perks take effect (open quay 3:1 rates in
  `bank_rates`, wall cost 1 clay and limit 4, rank 3 allowed); level 4 first takes the landmark, a tie at 4 does not
  move it, level 5 while the holder is below 5 does.
- Event die: over 60 000 seeded rolls each face appears 1/6 ± 1 point; with even dice on, the production dice still
  follow the deck exactly.
- Tide: the test fires exactly when the gauge reaches 9, after Last light, before production; calm sea keeps the robber
  on the desert until then; strength counts only coastal cities; held with a unique top defender gives a Keeper's
  mark, a tie gives cards; breached floods one city per lowest seat, skips landmark and breakwater cities, takes the
  wall first, removes the city when no settlement piece is left; afterwards all watchfires are dark and the gauge 0.
- Watchfires: a torch needs an own road; rank 3 needs Lamplighters 3; a watchfire lit this turn cannot act; moving
  needs a path of own roads; chasing needs an adjacent robber; a watchfire breaks an opponent's longest road; a
  rank 2+ lit watchfire on a coastal corner without a port gives 3:1 and does not count for the harbour master.
- Progress cards: 36 cards (12 per deck, 2 point cards); no view or event shows another seat's cards or any deck
  order (property test over 500 random games); the hand limit and the 2-per-turn limit hold; each card has an
  edge-case test.
- Bots: 2000 heuristic games each at 4 and 6 seats in the mode with no stall; no seat's win rate deviates more than
  5 points from an even share; a mode game ends within 1.6 times the `Classic` mean turn count; the heuristic bot
  beats the random bot in at least 95 % of 1v3 games.
- `tools/check.sh db` green, the Godot suite green, and the verifier's playtest without script errors.
