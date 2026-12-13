# Tide and Watchfires

Status: landed on feature/expansions.

User request 2026-12-05, after the expansion research: a city-development and defence mode, "Tide and
Watchfires". Cities yield commodities, commodities raise three city-improvement tracks, an event die draws progress
cards and advances a storm tide, and when the tide arrives the cities are tested against the defenders. Watchfires
(corner pieces with ranks) defend; walls protect hands; the top of a track earns a protected landmark city.

Mechanics and numbers follow the published city-and-knights rules (event die with three hazard and three coloured
faces, a 7-step hazard track, city strength against defender strength, improvement costs 1 to 5, 3 decks of 18
progress cards, hand limit 4, walls, the merchant, 13 points to win). Every name, theme, card text and piece of art is
ours; no published card or product name is used.

Rollout: the rules engine, the random-bot fuzz and the server learn the mode first behind a server config switch, so
nothing changes for players until the 3D table can show it.

## Rules
- **Mode.** `Ruleset::TideAndWatchfires` is chosen when the lobby is created, like the rule options. `Classic` is
  today's game, exactly. The mode keeps the board, setup, roads, settlements, cities, robber, bank trades, player
  trades and longest road; it replaces development cards with progress cards and the largest army with watchfires.
  Default target 13 points.
- **Commodities.** Three commodities, a separate counter from resources, each tied to one track as published:
  **sailcloth** (from sheep, Harbour track), **ironware** (from ore, Lamplighters track), **resin** (from wood,
  Foundry track). A city on a wood, sheep or ore tile yields 1 resource and 1 commodity; on wheat or clay 2 resources;
  a settlement 1 resource. Commodity bank: 12 each for 3–4 seats, 18 for 5–6; a short bank pays as today (nobody gets
  that kind if it cannot pay everyone).
  - Commodities count as hand cards for the 7 (discard above 7 cards, plus 2 per wall) and can be discarded, stolen
    (the steal draws uniformly from resources and commodities) and traded with players.
  - Bank trades: 4 commodities of one kind for 1 resource or 1 commodity; ports do not apply to commodities.
- **Improvement tracks.** Three tracks, levels 0 to 5, each raised with its commodity: **Harbour** (sailcloth),
  **Lamplighters** (ironware), **Foundry** (resin). Raising to level N costs N commodities (1, 2, 3, 4, 5). Raising
  needs at least one city on the board; a seat that lost all cities keeps its levels but cannot raise them.
  - Level 3 perks: **Harbour**: the seat trades commodities 2:1 with the bank. **Lamplighters**: the seat may raise
    watchfires to rank 3. **Foundry**: when a production roll (not a 7) gives the seat no resource at all, it takes
    1 resource of its choice from the bank (it needs at least one building).
- **Landmarks** (top-track reward, a protected city worth 2 points on top of the city): the first seat to reach level
  4 in a track places that track's landmark on one of its cities without a landmark: **Tide Exchange** (Harbour),
  **Lighthouse** (Lamplighters), **Bell Foundry** (Foundry). Another seat takes it only by reaching level 5 while the
  holder is below 5; the new holder chooses the city and the old holder loses the 2 points. A city holds at most one
  landmark. A seat with no free city when it earns a landmark gets it as soon as it has one (the claim is kept). A
  landmark city can never be lost to the tide.
- **Walls** (on own cities, 2 clay, at most 3 per seat): each raises the seat's discard limit by 2 and is lost with its
  city.
- **Event die.** Every roll adds a third die drawn from the game RNG after the two production dice. Faces: three Tide
  faces, and one each of Harbour, Lamplighters, Foundry. A Tide face advances the tide gauge by 1. A track face draws
  progress cards: every seat (in turn order from the roller) whose level in that track is at least 1 and whose level
  plus 1 is at least the red die (the first production die) draws the top card of that track's deck; a seat holding
  4 progress cards does not draw outside its own turn. The threshold (`rules/progress/mod.rs` `draws_on`) was checked
  in wave 3a against the progress-card chart of https://colonist.io/catan-rules/cities-and-knights (read 2026-12-06):
  level 1 draws on a red 1–2, level 2 on 1–3, level 3 on 1–4, level 4 on 1–5, level 5 on every face. The same page
  states the hand limit (4, a fifth allowed in the own turn, discard at its end) and that the point cards do not
  count towards it. It has a seat drawing a fifth card outside its turn discard one; we keep the simpler "no draw at
  4", which leaves the same hand. Order within a roll: event die first (draws, tide and its arrival), then the
  production or the 7.
- **Storm tide.** The gauge runs from 0 to 7. Until its first arrival the sea is calm: a 7 still forces discards, but
  the robber does not move and nobody steals. When the gauge reaches 7 the tide arrives:
  1. **Strength** = the number of cities on the board, all seats. **Defence** = the sum of the ranks of lit
     watchfires, per seat and in total (an unlit watchfire counts 0).
  2. **Held** (total defence at least the strength): the one seat with the highest defence (above 0) takes a
     **Keeper's mark** (1 point); seats tied for the highest defence each draw one progress card of their choice of
     deck instead. A seat at 0 never counts.
  3. **Breached** (defence below strength): among the seats that own a city that is not a landmark city, the seats with
     the lowest defence must each give up one city of their choice (`Phase::Flooding`, pending seats, `FloodCity {
     corner }`; automatic when only one city qualifies). The city turns back into a settlement and its wall is lost; with
     no settlement piece left, the city is removed and the corner stays empty.
  4. Afterwards every watchfire goes dark, the gauge returns to 0 and the robber is free from now on.
- **Watchfires** (corner pieces; published defenders): supply per seat 2 torches (rank 1), 2 braziers (rank 2), 2 beacons
  (rank 3).
  - Build a torch on an empty corner touching an own road (no distance rule): 1 sheep + 1 ore. Raise by one rank
    (piece swapped from the supply): 1 sheep + 1 ore; rank 3 needs Lamplighters 3. Light: 1 wheat. A watchfire lit or
    built this turn cannot act this turn; a watchfire goes dark when it acts. A torch built is dark.
  - Actions of a lit watchfire: **move** along a path of own roads to an empty corner reachable without passing
    another watchfire, or onto a corner held by a weaker enemy watchfire, which is displaced: its owner moves it to a
    free corner its own roads reach from where it stood (along a path of own roads that passes no other watchfire and
    no rival building), it goes there by itself when only one such corner exists, and it is lost if none exists; **chase the robber** from a corner next to the
    robber's tile to any other tile (steal as after a 7; the newcomer shelter applies).
  - A watchfire occupies its corner (no settlement there) and breaks other seats' roads for the longest road like a
    settlement does.
- **Pedlar** (published merchant): one token, moved onto a land tile next to an own settlement or city by a Harbour
  progress card (the card also moves it away from a rival). While it stands there, its holder trades that tile's
  resource 2:1 with the bank and has 1 point; the next seat to move it takes both.
- **Progress cards** replace development cards: three decks of 18 (54 cards), shuffled at game start with the game
  RNG; a played card goes under its deck. Hidden: a seat sees its own cards; others see only the count. Hand limit 4;
  a seat may hold a fifth during its own turn and discards down to 4 at the end of that turn. Point cards are
  revealed at once and do not count. There is no per-turn play limit; cards are played after the roll (not the
  pre-roll card), a card drawn this turn may be played.

| Deck | Card | # | Effect |
|---|---|---|---|
| Harbour | Market Bell | 4 | Name a resource; every other seat gives you up to 2 of it. |
| Harbour | Cargo Claim | 2 | Name a commodity; every other seat holding it gives you 1. |
| Harbour | Pedlar | 6 | Place or move the Pedlar next to your building. |
| Harbour | Sail Bargain | 2 | This turn, one named resource or commodity trades 2:1 with the bank. |
| Harbour | Guild Factor | 2 | Take 2 random cards from a seat with more public points. |
| Harbour | Harbour Exchange | 2 | Give each other seat holding a commodity 1 resource; each gives you 1 of the commodity it holds most of. |
| Lamplighters | Watch Patrol | 2 | Move the robber and steal 1 card from every seat with a building on that tile. |
| Lamplighters | Sea Charter | 1 | 1 point, revealed when drawn. |
| Lamplighters | Turncoat | 2 | Remove an enemy watchfire; place a free one of the same rank if you have one in supply. |
| Lamplighters | Envoy | 2 | Remove an open-ended road of any seat, or move one of yours. |
| Lamplighters | Whisper | 2 | Displace an enemy watchfire next to one of your roads, as if moving onto it. |
| Lamplighters | Sapper | 2 | Every other seat with at least your public points discards half its hand (rounded down), drawn at random. |
| Lamplighters | Lookout | 3 | Take one random progress card from a seat. |
| Lamplighters | Muster | 2 | Light all your watchfires for free. |
| Lamplighters | Banquet | 2 | Every seat with more public points gives you 2 random cards. |
| Foundry | Set the Dice | 2 | Before your roll, choose both production dice (pre-roll card; the event die still rolls). |
| Foundry | Hoist | 2 | Raise one track by one level for 1 commodity less. |
| Foundry | Stone Mason | 1 | Build a wall for free. |
| Foundry | Swap Chips | 2 | Swap two number chips, neither a 2, 12, 6 or 8. |
| Foundry | Good Harvest | 2 | Take 2 wheat per wheat tile next to your buildings (robber tile excluded). |
| Foundry | Raise the Beams | 2 | Upgrade one of your settlements to a city at once for 2 ore and 1 wheat. |
| Foundry | Deep Seam | 2 | Take 2 ore per ore tile next to your buildings (robber tile excluded). |
| Foundry | Cornerstone | 1 | 1 point, revealed when drawn. |
| Foundry | Road Crew | 2 | Build 2 roads for free. |
| Foundry | Forge Hands | 2 | Promote up to 2 of your watchfires by one rank for free. |

The composition matches the published deck by type: 18 per track, two point cards, six Pedlar cards, four resource
takers and two commodity takers, the pre-roll dice card twice, and the same split of robber, theft, road and
promotion effects.

Where the published cards let the giving seat choose, one action cannot wait for several seats' choices, so the engine
picks instead: Harbour Exchange takes the commodity each seat holds most of (the first in commodity order on a tie),
Sapper and Banquet draw the cards at random, and Lookout draws the taken card at random. `doc/state-analysis.md`
lists this as a known limitation.

- **Points:** settlement 1, city 2, landmark +2, Keeper's mark 1, Pedlar 1, Sea Charter and Cornerstone 1, longest
  road 2, harbour master 2 (option). Winning only on the own turn, as today. Target 13.
- **Composition.**
  - *5–6 seats* (`five-six-players.md`): board size, bank and paired turn apply unchanged; the commodity bank grows to
    18. On its build turn B may also play progress cards (not the pre-roll card), build walls and watchfires, raise and
    light watchfires, move or chase with them and raise tracks; the event die is rolled only on A's roll.
  - *Even dice:* the two production dice come from the deck; the event die always comes from the RNG, after them.
  - *Newcomer shelter:* applies to every robber move (7, Watch Patrol, chasing). *Harbour master:* the rule is
    unchanged, but floods can now lower port points: a holder below 3 gives it up, and when several seats tie for the
    lead above the holder, nobody holds it until one seat leads alone (as longest road after a broken road).
  - *Scenario maps:* not combined with the mode yet; `Game::new` rejects a scenario map with this ruleset
    (`InvalidSettings`), so the mode plays on the classic island only.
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
    pedlar `Option<(Seat, TileId)>`, the three hidden progress decks) and `PlayerState.city_works: Option<CityWorks>` (commodities, track
    levels, walls, watchfire supply, progress cards, revealed point cards, Keeper's marks, cards played this turn).
  - Board: `#[serde(default)] walls: Vec<bool>` and `#[serde(default)] watchfires: Vec<Option<Watchfire>>` per corner;
    `Watchfire { seat, rank, lit, ready }` (`ready` false when lit or built this turn). 
  - Actions (wave 1): `RaiseTrack { track }`, `PlaceLandmark { corner }`; `BankTrade`, `OfferTrade` and `Discard` get
    `#[serde(default)]` commodity fields (`give_commodities`, `receive_commodities`, `commodities`). Wave 2:
    `BuildWall`, `BuildWatchfire`, `RaiseWatchfire`, `LightWatchfire { corner }`, `MoveWatchfire { from, to }`,
    `ChaseRobber { corner, tile }`, `FloodCity { corner }`. Wave 3:
    `PlayProgress { card: ProgressCard, targets: Vec<ProgressTarget> }`, where a `ProgressTarget` is one of `Seat`,
    `Resource`, `Commodity`, `Track`, `Tile`, `Corner` (also a watchfire), `Edge` or `Die`, listed in the order the
    card's effect names them (none for Muster, `[Commodity]` for Cargo Claim, `[Corner, Corner]` for Turncoat, `[Die,
    Die]` for Set the Dice); `DiscardProgress { card }` in `Phase::DiscardProgress` (the own turn ended above 4) and
    `ChooseProgressDeck { track }` in `Phase::ChooseProgressDeck { owed, total }` (a held tide's tied seats, then the
    roll resolves). Road Crew and Watch Patrol reuse the `RoadBuilding` and `MoveRobber` phases.
  - Wave 3a framework: `rules/progress/mod.rs` checks turn, phase (the pre-roll card in `Roll`, the rest in `Main`,
    the partner's build turn included) and the hand, takes the card out of the hand, calls the deck module and puts
    the card under its deck, recorded in `CityWorks.played_this_turn` (`PlayedProgress { card, targets }`, cleared at
    turn end, for effects that last the turn). Each of `progress/harbour.rs`, `lamplighters.rs`, `foundry.rs` has
    `play(game, seat, card, targets) -> Result<Vec<Event>, GameError>` (validate first; an `Err` leaves the game
    unchanged; `CardNotImplemented` until the effect lands) and `legal_targets(game, seat, card) ->
    Vec<Vec<ProgressTarget>>` (empty while the card cannot be played; `legal_actions` offers only these). Proof cards
    in 3a: Cargo Claim, Muster, Deep Seam. `Event::CardsTaken { seat, from: Option<Seat>, resources, commodities }`
    reports cards an effect moves (`from: None` is the bank).
  - Phases: `PlaceLandmark { seat, track, resume }`, `Flooding { owed: Vec<Seat>, total: u8 }` (`total` = the
    production roll still to resolve). `pending_seats` returns the listed seats. Production resolves after the tide
    through one helper in `turn.rs`.
  - Events: `EventDieRolled { face }`, `TideRose { gauge }`, `TideArrived { strength, defence: Vec<u8>, held }`,
    `KeepersMarkTaken`, `CityFlooded`, `WallLost`, `AqueductDrawn`, `PedlarMoved`, `TrackRaised`, `LandmarkChanged`, `ProgressCardDrawn { seat,
    card: Option<ProgressCard> }` (redacted in `Event::visible_to` like `DevelopmentCardBought`),
    `ProgressCardPlayed`, and watchfire/wall events. Commodity amounts travel in `ResourcesProduced` as an optional
    `commodities` field.
  - One module per rule area: `rules/commodities.rs` (production, trade, discard), `rules/improvements.rs` (tracks,
    landmarks, walls), `rules/tide.rs` (event die, gauge, arrival, flooding), `rules/watchfires.rs`,
    `rules/progress/{mod,harbour,lamplighters,foundry}.rs`. `game.rs` only dispatches; `Classic` never reaches them.
  - Determinism: in `Classic` no new RNG call is made (decks are shuffled and the event die rolled only in the mode),
    so every old record replays bit for bit. `RULES_VERSION` becomes the next number after the five-six plan's 3
    (4); older records replay unchanged.
  - Views: `PlayerView.tide: Option<TideView>` (gauge, peak 7, calm, landmarks, pedlar, strength now, defence now);
    `PublicPlayerView` gets `city_works: Option<PublicCityWorks>` (commodity count, levels, walls, Keeper's marks,
    progress card count, revealed points); `OwnView` gets `commodities`, `progress_cards`, `commodity_rates`. The deck
    order and other seats' cards never reach a view or event.
- Protocol: `CreateLobby` gets `#[serde(default)] ruleset: Option<Ruleset>`, `LobbyInfo` gets `ruleset`; game types
  reused as `RuleOptions` is. Regenerate the GDScript client in the same commit as each protocol change.
- Server: `ruleset` through `connection.rs`, `NewLobby`, the lobby actor and both stores (JSONB, no migration); a
  config value `tide_mode_enabled` (default false) rejects the mode until wave 6 ships. `Flooding` is a
  multi-seat pending phase with side clocks; away seats and stand-in bots pick the first eligible city.
- Bots: the random bot needs nothing but `legal_actions`; `play_game` takes the settings unchanged.

## Waves
1. **Mode, commodities, tracks** (rules engine, protocol and server plumbing; most capable model; shared files:
   `game.rs`, `action.rs`, protocol, generated client): `Ruleset` through settings, record, view, lobby, stores;
   commodity production, bank, trades, discards, steals; tracks (cost N for level N), the Harbour and Foundry level-3
   perks, landmarks.
   Random-bot fuzz from here on: 2000 seeded random-bot games in the mode, at 3, 4 (and 5, 6 once that plan's
   wave 1 merged), no panic, no stall.
2. **Event die, tide, watchfires, walls** (most capable model: new multi-seat phase, roll ordering, server clocks;
   `rules/tide.rs`, `rules/watchfires.rs`, `turn.rs`, `robber.rs`, `scoring.rs` blocks, server lobby actor).
   Lamplighters perk; calm sea until the first arrival; redo the wave-1 fuzz.
3. **Progress cards.** 3a framework (most capable model): decks of 18, draws on track faces, hand limit 4 (5 in the own turn), `PlayProgress`,
   targets, hidden view, redacted events. 3b–3d after 3a merges, one Sonnet agent per deck, file-disjoint
   (`rules/progress/harbour.rs`, `lamplighters.rs`, `foundry.rs`), each card with an edge-case test; the Pedlar token lives in 3b.
4. **Bots.** 4a goal model (most capable model): the fixed-priority chain in `heuristic.rs` cannot weigh tracks
   against defence, so the heuristic bot gets a small goal model in `settler_island_bot/src/heuristic/` (score
   candidate goals: expand, city, track level, defence need from gauge and strength, landmark race; then pick the
   action that advances the best goal) while `Classic` play stays as today. 4b (Sonnet): benchmarks and tuning.
5. **Design pass** (design agent, read-only drafts, then the user decides): commodity icons and colours next to the
   five resources, the three track boards, landmark and wall pieces, torch/brazier/beacon in clay, the Pedlar token, the
   tide gauge (7 steps) around the board edge and the rising-water look, the event die, progress-card faces per deck
   (54), the Flooding HUD state and the build-turn state with the mode. Drafts in `.build/drafts/tide/`.
6. **3D client and HUD** (Sonnet, one agent per area, file-disjoint): pieces and tide on the table, HUD (commodities,
   tracks, cards in hand, Flooding, landmark choice, Pedlar), trade and discard panels with commodities, create
   lobby mode choice. Then `tide_mode_enabled` default true. Screenshots to the user before merge.
7. **Verifier** plays a 4-seat game (2 humans, 2 bots) through the mouse-only UI playtest to a tide arrival with both a
   held and a breached outcome, a restart in the middle of Flooding, and one 6-seat game if the five-six plan
   landed.

## Acceptance
- `Classic` is unchanged: every existing test passes, every committed record fixture replays identically, and a
  `Classic` game makes exactly as many RNG calls as before (a seeded game's event list equals the pre-plan one).
- A stored game or record without `ruleset` loads as `Classic`; the mode survives a server restart (Postgres test).
- Production: a city on wood, sheep and ore yields 1 resource + 1 commodity, on wheat or clay 2 resources; a short
  commodity bank (12 each, 18 at 5–6 seats) pays nobody of that kind. The 7 counts commodities and adds 2 per wall to the limit.
- Tracks: level N costs N commodities (1 to 5); raising without a city is rejected; level 3 perks take effect (Harbour
  commodities 2:1 in `bank_rates`, Foundry aqueduct on an empty production roll, rank 3 allowed); level 4 first takes the landmark, a tie at 4 does not
  move it, level 5 while the holder is below 5 does.
- Event die: over 60 000 seeded rolls each face appears 1/6 ± 1 point (Tide 1/2 in total); a track face draws exactly
  for the seats whose level passes the red-die check; with even dice on, the production dice still
  follow the deck exactly.
- Tide: the arrival fires exactly when the gauge reaches 7, before production; the robber stays on the desert and no 7
  steals until then; strength counts all cities; held with a unique top defence above 0 gives a Keeper's mark, a tie
  gives each tied seat a card; breached makes each lowest-defence seat with a non-landmark city give one up, skips
  landmark cities, loses the wall with the city, removes the city when no settlement piece is left; afterwards all
  watchfires are dark, the gauge is 0 and the robber is free.
- Watchfires: a torch needs an own road; at most 2 of each rank; rank 3 needs Lamplighters 3; a watchfire lit or built
  this turn cannot act; moving needs a path of own roads and cannot pass another watchfire; a stronger watchfire
  displaces a weaker enemy one (the owner relocates it to a free corner its roads reach from there, or loses it); chasing needs an adjacent robber; acting darkens
  the watchfire; a watchfire breaks an opponent's longest road.
- Walls: 2 clay, at most 3, +2 discard limit each, lost with the city.
- Pedlar: placed only next to the holder's building; 2:1 for that tile's resource; 1 point moves with it.
- Progress cards: 54 cards (18 per deck, 2 point cards); no view or event shows another seat's cards or any deck
  order (property test over 500 random games); the hand limit 4 holds outside the own turn and is restored at its
  end, with no per-turn play limit; each card has an edge-case test.
- Bots: 2000 heuristic games each at 4 and 6 seats in the mode with no stall; no seat's win rate deviates more than
  5 points from an even share; a mode game ends within 1.6 times the `Classic` mean turn count; the heuristic bot
  beats the random bot in at least 95 % of 1v3 games.
- `tools/check.sh db` green, the Godot suite green, and the verifier's playtest without script errors.
