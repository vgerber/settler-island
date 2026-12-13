# Ships and islands

Status: landed on feature/expansions.

User request 2026-12-05, after the expansion research: a seafaring expansion. The sea becomes part of the board,
players build ships to reach other islands, and three hand-made scenario maps of our own use it. Mechanics and numbers
follow the published seafaring expansion rules (ships, the island bonus, hidden sea tiles, the gold-field choice tile, the
pirate, the longest trade route); every name, map, text and piece of art is ours. Names used here: **ships**,
**landfall** (island bonus), **charting** (hidden tiles), **lode** (choice tile), **corsair** (the sea piece),
scenarios **Outer Reefs**, **Misty Reach**, **Scattered Isles**. The
classic expansion's names are never used, in code or text.

Rollout: the engine learns the sea first with no visible change (the classic map has no sea tiles and plays exactly as
today); scenarios become selectable only when the 3D client can draw them.

Builds on two plans: **rule options** (landed: `RuleOptions` in `GameSettings`, `RULES_VERSION` 2) and **five and six
players** (`doc/plans/five-six-players.md`, not landed: `BoardLayout`, shape-driven topology, per-layout bank and deck,
id and bitmask checks, paired turn). This plan starts after five-six wave 1 has merged and extends its `BoardLayout`
instead of adding a parallel board description.

## Rules
- **Terrain kinds.** A tile is land (a resource, or desert), sea, or lode. Sea tiles produce nothing, never hold the
  robber or a number chip, and are part of the board (ids, corners, edges), not client decoration. The classic map
  has no sea tiles; its water stays drawn by the client as today.
- **Islands** are the connected groups of land tiles (lode counts as land). Each scenario marks its start islands;
  setup settlements go only on start islands. A corner is a settlement site only if it touches a revealed land tile.
- **Ships.** Cost 1 wood + 1 sheep; 15 per player. A ship goes on an edge that touches at least one sea tile (coast
  edges may hold a road or a ship, never both). A ship connects to an own settlement, city or ship, never to a road
  directly; roads and ships join only at a corner with an own building. The road-building card places two pieces, each
  a road or a ship.
- **Moving a ship.** Once per turn (for A after the roll; B may also do it on its build turn, see
  `five-six-players.md`), a player may move one own ship at an open end of a route (its outer corner has no own
  building and no other own ship; a ship connecting two own buildings, or with ships on both ends, is closed) to any
  legal ship edge. The published rules do not forbid moving a ship built this turn; we follow the common rule "not a
  ship built this turn" to stop a one-turn dash of many ships, and state it in the lobby rules text. Free; no card.
- **Longest trade route** replaces longest road on scenario maps: one trail of roads and ships, switching between
  them only at own buildings; opponent buildings break it as today. Minimum length 5, worth 2 points
  (`AWARD_POINTS`), taken by a strictly longer route as today.
- **Landfall.** The first own settlement on an island that is not one of the seat's start islands earns that seat
  2 points (a landfall marker), once per island per seat; several seats can each earn it on the same island. Markers
  are public points and are never lost.
- **Lode tile** (published gold field). On its number, each adjacent settlement takes 1 resource of the owner's choice,
  a city 2 (the robber blocks it as usual). Owners choose in a short choice phase after production; every owed seat is
  pending at once; choices are limited by the bank, like normal production shortages (when the bank cannot cover
  every owed seat in every resource, they choose one at a time from the roller on). Lodes are always face up (never
  in the hidden stack), so charting never needs a choice.
- **Corsair** (published pirate; a placed piece on a sea tile, scenario setting): on a 7 the roller moves either the
  robber (to land) or the corsair (to a sea tile that is not uncharted). The corsair blocks building ships on, and
  moving ships from or along, the six edges of its tile. The mover steals one random card from a seat that has a ship
  on an edge of the corsair's tile (none: no steal). The newcomer shelter applies to the steal: a sheltered seat is never
  the victim (the corsair may still block its ships). With the corsair off (Misty Reach) a 7 moves the robber as
  today. It starts on a sea tile fixed in the map.
- **Charting.** Some sea-area tiles start face down (uncharted). They are drawn from a hidden stack (terrain plus,
  for producing land, a number chip from a hidden chip stack), shuffled from the game RNG at game start. When a road
  or ship is built or moved onto an edge touching an uncharted tile, the tile is turned up in id order. The finder
  takes 1 free card of the revealed terrain's resource from the bank (nothing for sea, nothing if the bank is out).
  Nobody sees an uncharted tile's terrain, the stack order or the chip order; only the count left is public. The
  robber and the corsair never go to an uncharted tile.
- **Scenarios** (3–4 seats in this plan; 5–6 layouts are a follow-up, rejected with `InvalidSettings` until then).
  Each is a hand-made cell map of our own; terrain and chips are shuffled from the seed within each island's own pool,
  ports are fixed in the map. Target points are set per map as listed (the lobby may change it within today's limits):
  - **Outer Reefs** (13): one start island of about 16 tiles in a sea frame, four small outer islets (2–4 tiles each),
    one lode on an islet. Teaches ships and landfall. Corsair on.
  - **Misty Reach** (13): a start island and a misty sea area of about 12 uncharted tiles (mixed land and sea), one
    lode visible at the edge of the mist. Corsair off (the mist is the hazard).
  - **Scattered Isles** (14): three or four mid-size islands, seats start on two of them (two seats each), no single
    island large enough to win alone; two lodes. Corsair on.
  Fixed maps rather than seeded archipelago generation: they are balanced by hand, readable, testable as data, and
  need no fairness search; a generator can come later behind a scenario value of its own.

## Interfaces (waves 1 and 2 fix them)
- **Needs from five-six wave 1:** `BoardLayout` as data, `topology::build` from a shape, per-layout bank, deck and
  pieces, and its id and bitmask check. This plan generalises the shape from row lengths to a cell map
  (`Vec<LayoutCell>` with coordinates and a cell kind: land pool, sea, lode, uncharted, start island flag), with row
  lengths kept as the constructor for the classic `Small` and `Large` shapes so their ids do not change. Needs from
  the paired turn: B may also move a ship on its build turn.
- `settler_island_game`, board:
  - `Tile` gets `#[serde(default)] kind: TileKind` with `TileKind { Land, Sea, Lode, Uncharted }` (default `Land`;
    `resource: None` with `Land` is still the desert). `Uncharted` appears only in views and in record headers, never
    in the game's own board. Old records and snapshots (no `kind`) load as all land.
  - `Corner.tiles` documents "tiles touching, land or sea"; rules that mean land filter by kind (production, robber,
    settlement sites, setup, `scoring.rs` port and island checks).
  - Ids: `TileId`, `CornerId`, `EdgeId` widen to `u16` (Scattered Isles with its sea frame passes 255 edges); JSON is
    unchanged, so old records parse. If five-six already widened them, nothing to do.
  - Longest route: an `EdgeSet` bitset sized from the board replaces the `u128` mask in `scoring.rs` (unless five-six
    did it), used for roads and ships.
  - `Board` gets `ships: Vec<Option<Seat>>`, `islands: Vec<IslandId>` per tile (computed at generation),
    `corsair: Option<TileId>`.
  - `Board::visible_to(viewer) -> Board` masks uncharted tiles (kind `Uncharted`, `resource`/`number` `None`);
    `PlayerView.board` and the record header use it.
- `settler_island_game`, game and rules:
  - `GameSettings` and `RecordSettings` get `#[serde(default)] scenario: Scenario`, `Scenario { Classic,
    OuterReefs, MistyReach, ScatteredIsles }`, default `Classic`. The scenario picks the layout family; the seat count
    still picks the size (`BoardSize::for_seats`) inside it. It is not a `RuleOptions` flag: options are toggles that
    layer on any map (all three work on scenario maps; harbour master counts port corners as today), a scenario is
    the map plus the rules that need sea (ships, landfall, corsair, charting, lode). Scenario maps are not combined
    with the Tide and Watchfires ruleset: `Game::new` rejects that pair with `InvalidSettings` (a known limitation).
  - `PlayerState`: `ships_left: u8`, `landfalls: Vec<IslandId>`, `ship_moved_this_turn: bool`; ships built this turn
    tracked so they cannot move. `PublicPlayerView` gets `ships_left` and `landfalls`.
  - `Game` gets `#[serde(default)] uncharted: Vec<HiddenTile>` and `uncharted_chips: Vec<u8>` (hidden from every view
    and event, like `dice_deck`); `PlayerView` gets `uncharted_left: u8`.
  - Actions: `BuildShip { edge }`, `MoveShip { from, to }`, `ChooseLode { resources: ResourceCounts }`, `MoveCorsair { tile, victim: Option<Seat> }` (legal next to
    `MoveRobber` in the same phase when the board has a corsair); `RoadBuilding`
    accepts `PlaceShip { edge }` next to `PlaceRoad`.
  - Phase `ChooseLode { owed: Vec<OwedLode> }` (all owed seats pending, then `Main`).
  - Events: `ShipBuilt`, `ShipMoved`, `LandfallEarned { seat, island }`, `LodeChosen { seat, resources }`,
    `CorsairMoved { tile, victim: Option<Seat> }`, `TileCharted { tile, kind, resource, number, finder, harvest: Option<Resource> }`,
    `LongestRoadChanged` keeps its name and now covers routes. New rule code lives in new modules `rules/ships.rs`,
    `rules/islands.rs`, `rules/corsair.rs`, `rules/charting.rs`; `game.rs` only dispatches.
- Protocol: `CreateLobby` gets `#[serde(default)] scenario: Option<Scenario>`; `LobbyInfo` gets `scenario`. Regenerate
  the GDScript client in the same commit. Server: carry it like `rules` (connection, `NewLobby`, lobby actor, both
  stores; `games.settings` JSONB already holds `GameSettings`, no migration). A server config `scenarios_enabled`
  (default false) rejects non-classic lobbies until wave 8 ships.
- Records: `RULES_VERSION` = next after five-six (4 if five-six took 3); every older record replays unchanged.
  Uncharted terrain is never in a record header; `TileCharted` events carry it, so replay needs no seed.

## Waves
1. **Sea foundations** (rules engine, most capable model; shared: `board.rs`, `game.rs`, `topology.rs`,
   `generator.rs`): `TileKind`, cell-map layouts, islands, `u16` ids, `EdgeSet`, land filtering in production,
   robber, setup, settlement sites. The Outer Reefs layout as the first real data (not selectable). Golden test: the
   classic board for a set of seeds is byte-identical to before.
2. **Ships** (rules engine and protocol, most capable model): build, move, connection rules, road-building card,
   longest route, landfall, the partner-turn ship move, actions, events, regenerated client. `rules/ships.rs`, `rules/islands.rs`,
   `scoring.rs`.
3. **Scenario setting and maps** (Sonnet; shared: protocol, `connection.rs`, lobby, stores — one agent): `Scenario`
   through settings, record, protocol, lobby, stores, `scenarios_enabled`; Misty Reach and Scattered Isles map data
   (uncharted cells drawn as visible sea until wave 5). Landed: the maps in `board/layout.rs` mark mist cells `?`
   (parsed as sea; wave 5 turns them into uncharted cells and adds the hidden stack's pool), and have no corsair start
   tile yet (wave 4 adds one to Outer Reefs and Scattered Isles). Misty Reach: the 19-tile classic hexagon, 12 mist
   cells, a one-tile lode islet. Scattered Isles: start islands of 10 (one desert each), two lode islands of 6. A
   scenario at 5–6 seats is refused with `InvalidSeatCount` at lobby creation, `InvalidSettings` in `Game::new`;
   `SETTLER_SCENARIOS` (default false) refuses map lobbies with `ScenariosDisabled`.
4. **Corsair and lode** (two agents in sequence; corsair most capable model since it changes the 7 flow in
   `robber.rs`; lode most capable model since it adds a phase and an action in shared files). Landed (`RULES_VERSION`
   6): `rules/corsair.rs` and `rules/lode.rs`. The corsair starts at `BoardLayout.corsair` (Outer Reefs: the channel
   tile at q 1, r 1; Scattered Isles: the central strait at q 0, r 0; Misty Reach and classic: none). `MoveRobber`
   lists `MoveCorsair { tile, victim }` next to the robber moves after a 7 and a knight; the victim is chosen in the
   same action (event `CorsairMoved`, then `ResourceStolen`). Newcomer shelter: a sheltered seat is never the corsair's
   victim, but the corsair may still go next to its ships, since it never touches production (what the shelter
   protects on land). Lode: `Phase::ChooseLode { owed }` after production, owed seats in seat order from the roller;
   all are pending together while the bank holds at least the total owed of every resource, otherwise one at a time
   in that order, each taking its count capped at what the bank holds; an empty bank ends the phase. The server's
   side clock (and stand-in) covers lode choices like discards. Random bots win 200 of 200 games on each map (ignored
   release benchmark in `settler_island_bot/tests/random_games.rs`).
5. **Charting** (rules engine, most capable model; hidden information): hidden stacks, charting on build and move,
   first harvest, `Board::visible_to`, record header masking, leak tests across view, events, records and
   `legal_actions`. Landed (`RULES_VERSION` 7): `rules/charting.rs`. Mist cells are `TileKind::Uncharted` tiles in the
   game's own board (no terrain, no chip), so views and the record header need no masking and `Board::visible_to` was
   not added; `Game.uncharted` (Misty Reach: 2 wood, 1 sheep, 2 wheat, 1 clay, 2 ore, 4 sea) and `uncharted_chips`
   (8 chips) are shuffled after the deck and drawn from the end. After every action each uncharted tile with a road or
   ship on an edge turns up in id order (`TileCharted`), so builds, moves, free and setup pieces all chart. Ships may
   sail along the mist (`TileKind::carries_ships`). Replay still starts from the seed, like every record. A ship whose
   edge has no sea left on either side once the mist charts as land (a lode or land coast, or two mist tiles) goes back
   to its owner's supply (`ShipStranded`), since a ship needs sea on one side; placement stays open along the mist.
6. **Bots** (Sonnet): heuristic builds ships toward free coasts and unearned landfalls, moves open ships it no longer
   needs, values charting early, chooses lode resources by its plan, uses the corsair to block rivals' ships and steal. Benchmark 2000
   games per scenario.
7. **Design pass** (design agent, read-only drafts, then the user decides): low-poly clay ship per seat colour, sea
   tiles as board tiles next to the outer decorative water, uncharted tile look (mist slab), the corsair piece, lode tile, landfall marker, ship move interaction (pick ship, then target edges), scenario picker in
   the create-lobby form. Drafts in `.build/drafts/ships/`.
8. **3D client** (one agent per area, file-disjoint): sea and uncharted tiles in `board_scene.gd` / `water_art.gd`
   (water decoration skips cells that are sea tiles), ship model and picking, corsair and lode art, charting reveal
   animation, HUD (ships left, landfalls, lode choice dialog), lobby scenario picker. Then `scenarios_enabled` true.
   Screenshots to the user before merge.
9. **Verifier** plays each scenario with 1 human and 2 bots through the mouse-only UI playtest, with a restart and
   rejoin in the middle of Misty Reach.

## Acceptance
- Classic games are unchanged: every existing test passes, version 1 to current record fixtures replay identically,
  and the classic board for 100 fixed seeds is identical to the pre-plan board (ids included).
- Each scenario generates for 1000 seeds without failure; every id fits `u16`; tile, sea, lode and uncharted counts
  match the map data; no 6/8 neighbours within the dealt chips; the robber starts on a desert; setup only offers
  start-island corners.
- Ships: a ship not connected to an own ship or building is rejected; road-to-ship without an own building on the
  corner is rejected; a closed ship and a ship built this turn cannot move; a second move in one turn is rejected;
  longest route counts a road-ship chain through an own settlement, needs length 5 and gives 2 points, and breaks at an
  opponent's building.
- Landfall: the first settlement on a new island gives +2 public points once per island per seat; a second seat gets
  its own; start islands give nothing.
- Lode: a settlement takes 1 chosen resource, a city 2; the robber blocks it; with a short bank the choice is limited;
  two owed seats are pending together and `Main` resumes after both chose.
- Corsair: on a 7 the roller may move the robber or the corsair, never onto an uncharted tile; building a ship on, or
  moving a ship from or along, its tile's edges is rejected; the mover steals only from a seat with a ship there.
- Charting: no `PlayerView`, event, record header, `LobbyInfo` or `legal_actions` result reveals an uncharted tile's
  terrain, number or the stack order before it is charted (tested for every seat and a spectator); charting gives the
  finder exactly one free card of the revealed land and nothing for sea; the same seed and actions reveal the same tiles;
  a record of a Misty Reach game replays without the seed.
- A server restart in the middle of a scenario game (with ships, corsair position and uncharted stack) restores it.
- Bots: 2000 games per scenario with no stall; no seat's win rate deviates more than 5 points from an even share; mean
  game length and share of games with a landfall reported.
- Client: every scenario fits at 1280x720 and 1600x900; ships, the corsair and uncharted tiles are readable; the ship
  move works mouse-only.
- `tools/check.sh db` green, the Godot suite green, and the verifier's playtest of all three scenarios without script
  errors.
