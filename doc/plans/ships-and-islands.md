# Ships and islands

User request 2026-12-05, after the expansion research: a seafaring expansion of our own. The sea becomes part of the
board, players build ships to reach other islands, and three hand-made scenario maps of our own use it. Mechanics are
generic (sea routes, island bonus, hidden tiles, a resource-choice tile, a moving sea hazard); every name, map, text and
piece of art is ours. Names used here: **ships**, **landfall** (island bonus), **charting** (hidden tiles), **lode**
(choice tile), **squall** (moving hazard), scenarios **Outer Reefs**, **Misty Reach**, **Scattered Isles**. The
classic expansion's names are never used, in code or text.

Rollout: the engine learns the sea first with no visible change (the classic map has no sea tiles and plays exactly as
today); scenarios become selectable only when the 3D client can draw them.

Builds on two plans: **rule options** (landed: `RuleOptions` in `GameSettings`, `RULES_VERSION` 2) and **five and six
players** (`doc/plans/five-six-players.md`, not landed: `BoardLayout`, shape-driven topology, per-layout bank and deck,
id and bitmask checks, build window). This plan starts after five-six wave 1 has merged and extends its `BoardLayout`
instead of adding a parallel board description.

## Rules
- **Terrain kinds.** A tile is land (a resource, or desert), sea, or lode. Sea tiles produce nothing, never hold the
  robber or a number chip, and are part of the board (ids, corners, edges), not client decoration. The classic map
  has no sea tiles; its water stays drawn by the client as today.
- **Islands** are the connected groups of land tiles (lode counts as land). Each scenario marks its start islands;
  setup settlements go only on start islands. A corner is a settlement site only if it touches a revealed land tile.
- **Ships.** Cost 1 wood + 1 sheep; 15 per player. A ship goes on an edge that touches at least one sea tile (coast
  edges may hold a road or a ship, never both). A ship connects to an own building or an own ship; roads and ships
  join only at a corner with an own building. The road-building card places two pieces, each a road or a ship.
  Ships may be built in the five-six build window; moving is not.
- **Moving a ship.** Once per turn, after the roll, a player may move one own ship that sits at an open end of a ship
  line (its outer corner has no own building and no other own ship) and was not built this turn, to any legal ship
  edge. A ship between two own buildings, or with ships on both ends, is closed and cannot move. Free; no card.
- **Longest trade route** replaces longest road on scenario maps: one trail of roads and ships, switching between
  them only at own buildings; opponent buildings break it as today. Same award, same `AWARD_POINTS`.
- **Landfall.** The first own settlement on an island that is not one of the seat's start islands earns that seat
  1 point (a landfall marker), once per island per seat; several seats can each earn it on the same island. Markers
  are public points and are never lost.
- **Lode tile.** On its number, each adjacent settlement takes 1 resource of the owner's choice, a city 2 (the
  robber blocks it as usual). Owners choose in a short choice phase after production; every owed seat is pending at
  once; choices are limited by the bank, like normal production shortages. Lodes are always face up (never in the
  hidden stack), so charting never needs a choice.
- **Squall** (scenario setting, not a separate option): a hazard on a sea tile following a fixed loop of sea tiles
  that the board generation draws from the seed and that is public from the start. It moves one step along the loop
  when the first seat's turn starts each round (after setup). Ships cannot be built on or moved to or from the six
  edges of the squall's tile. It never steals and needs no player choice, so bots read it from the view. Chosen over a
  placed sea raider: no new choice on a 7, no target-picking for bots, and the path is readable on the table.
- **Charting.** Some sea-area tiles start face down (uncharted). They are drawn from a hidden stack (terrain plus,
  for producing land, a number chip from a hidden chip stack), shuffled from the game RNG at game start. When a road
  or ship is built or moved onto an edge touching an uncharted tile, the tile is turned up in id order. If it is
  producing land, the finder takes 1 card of its resource from the bank (first harvest; none if the bank is out).
  Nobody sees an uncharted tile's terrain, the stack order or the chip order; only the count left is public. The
  robber and the squall never go to an uncharted tile.
- **Scenarios** (3–4 seats in this plan; 5–6 layouts are a follow-up, rejected with `InvalidSettings` until then).
  Each is a hand-made cell map of our own; terrain and chips are shuffled from the seed within each island's own pool,
  ports are fixed in the map. Suggested target points (the lobby may change it within today's limits):
  - **Outer Reefs** (13): one start island of about 16 tiles in a sea frame, four small outer islets (2–4 tiles each),
    one lode on an islet. Teaches ships and landfall. Squall on.
  - **Misty Reach** (13): a start island and a misty sea area of about 12 uncharted tiles (mixed land and sea), one
    lode visible at the edge of the mist. Squall off (the mist is the hazard).
  - **Scattered Isles** (14): three or four mid-size islands, seats start on two of them (two seats each), no single
    island large enough to win alone; two lodes. Squall on.
  Fixed maps rather than seeded archipelago generation: they are balanced by hand, readable, testable as data, and
  need no fairness search; a generator can come later behind a scenario value of its own.

## Interfaces (waves 1 and 2 fix them)
- **Needs from five-six wave 1:** `BoardLayout` as data, `topology::build` from a shape, per-layout bank, deck and
  pieces, and its id and bitmask check. This plan generalises the shape from row lengths to a cell map
  (`Vec<LayoutCell>` with coordinates and a cell kind: land pool, sea, lode, uncharted, start island flag), with row
  lengths kept as the constructor for the classic `Small` and `Large` shapes so their ids do not change. Needs from
  the build window: ships count as a build there.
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
    `squall: Option<Squall { tile: TileId, path: Vec<TileId>, step: u16 }>`.
  - `Board::visible_to(viewer) -> Board` masks uncharted tiles (kind `Uncharted`, `resource`/`number` `None`);
    `PlayerView.board` and the record header use it.
- `settler_island_game`, game and rules:
  - `GameSettings` and `RecordSettings` get `#[serde(default)] scenario: Scenario`, `Scenario { Classic,
    OuterReefs, MistyReach, ScatteredIsles }`, default `Classic`. The scenario picks the layout family; the seat count
    still picks the size (`BoardSize::for_seats`) inside it. It is not a `RuleOptions` flag: options are toggles that
    layer on any map (all three work on scenario maps; harbour master counts port corners as today), a scenario is
    the map plus the rules that need sea (ships, landfall, squall, charting, lode).
  - `PlayerState`: `ships_left: u8`, `landfalls: Vec<IslandId>`, `ship_moved_this_turn: bool`; ships built this turn
    tracked so they cannot move. `PublicPlayerView` gets `ships_left` and `landfalls`.
  - `Game` gets `#[serde(default)] uncharted: Vec<HiddenTile>` and `uncharted_chips: Vec<u8>` (hidden from every view
    and event, like `dice_deck`); `PlayerView` gets `uncharted_left: u8`.
  - Actions: `BuildShip { edge }`, `MoveShip { from, to }`, `ChooseLode { resources: ResourceCounts }`; `RoadBuilding`
    accepts `PlaceShip { edge }` next to `PlaceRoad`.
  - Phase `ChooseLode { owed: Vec<OwedLode> }` (all owed seats pending, then `Main`).
  - Events: `ShipBuilt`, `ShipMoved`, `LandfallEarned { seat, island }`, `LodeChosen { seat, resources }`,
    `SquallMoved { tile }`, `TileCharted { tile, kind, resource, number, finder, harvest: Option<Resource> }`,
    `LongestRoadChanged` keeps its name and now covers routes. New rule code lives in new modules `rules/ships.rs`,
    `rules/islands.rs`, `rules/squall.rs`, `rules/charting.rs`; `game.rs` only dispatches.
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
   longest route, landfall, build window, actions, events, regenerated client. `rules/ships.rs`, `rules/islands.rs`,
   `scoring.rs`.
3. **Scenario setting and maps** (Sonnet; shared: protocol, `connection.rs`, lobby, stores — one agent): `Scenario`
   through settings, record, protocol, lobby, stores, `scenarios_enabled`; Misty Reach and Scattered Isles map data
   (uncharted cells drawn as visible sea until wave 5).
4. **Squall and lode** (two agents in sequence; squall Sonnet in `rules/squall.rs` and `turn.rs`; lode most capable
   model since it adds a phase and an action in shared files).
5. **Charting** (rules engine, most capable model; hidden information): hidden stacks, charting on build and move,
   first harvest, `Board::visible_to`, record header masking, leak tests across view, events, records and
   `legal_actions`.
6. **Bots** (Sonnet): heuristic builds ships toward free coasts and unearned landfalls, moves open ships it no longer
   needs, values charting early, chooses lode resources by its plan, avoids the squall's next tiles. Benchmark 2000
   games per scenario.
7. **Design pass** (design agent, read-only drafts, then the user decides): low-poly clay ship per seat colour, sea
   tiles as board tiles next to the outer decorative water, uncharted tile look (mist slab), the squall and its
   visible path, lode tile, landfall marker, ship move interaction (pick ship, then target edges), scenario picker in
   the create-lobby form. Drafts in `~/table-ui-drafts/ships/`.
8. **3D client** (one agent per area, file-disjoint): sea and uncharted tiles in `board_scene.gd` / `water_art.gd`
   (water decoration skips cells that are sea tiles), ship model and picking, squall and lode art, charting reveal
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
  longest route counts a road-building-ship chain through an own settlement and breaks at an opponent's building.
- Landfall: the first settlement on a new island gives +1 public point once per island per seat; a second seat gets
  its own; start islands give nothing.
- Lode: a settlement takes 1 chosen resource, a city 2; the robber blocks it; with a short bank the choice is limited;
  two owed seats are pending together and `Main` resumes after both chose.
- Squall: the path is public and fixed by the seed; it moves exactly once per round; building or moving a ship on its
  edges is rejected.
- Charting: no `PlayerView`, event, record header, `LobbyInfo` or `legal_actions` result reveals an uncharted tile's
  terrain, number or the stack order before it is charted (tested for every seat and a spectator); charting gives the
  finder exactly one card of the revealed land and nothing for sea; the same seed and actions reveal the same tiles;
  a record of a Misty Reach game replays without the seed.
- A server restart in the middle of a scenario game (with ships, squall position and uncharted stack) restores it.
- Bots: 2000 games per scenario with no stall; no seat's win rate deviates more than 5 points from an even share; mean
  game length and share of games with a landfall reported.
- Client: every scenario fits at 1280x720 and 1600x900; ships, squall path and uncharted tiles are readable; the ship
  move works mouse-only.
- `tools/check.sh db` green, the Godot suite green, and the verifier's playtest of all three scenarios without script
  errors.
