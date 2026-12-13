//! Per-move checker for the expansions: plays seeded bot games on the island maps and under Tide and Watchfires and,
//! after every action, recomputes from the rules what the state must be and compares it with the engine. Three areas:
//! ships and the island maps (placement, moves, charting, landfall, the corsair, lodes, trade routes), the tide
//! (watchfires, walls, floods, landmarks, the harbour master after a flood), and progress cards (each card's effect,
//! the hand limit, point cards and what other seats may see).

mod common;

use std::collections::BTreeSet;

use common::{
    distance_rule_holds, edge_sides, expected_harbour_master, expected_longest_road,
    expected_rates, harbour_master_tied_overtakers, play_checked, port_points, resources,
    road_connects, route_length, ship_connects, snapshot, MoveCheck, Report, Snapshot, Step,
    AWARD_POINTS,
};
use settler_island_bot::Difficulty;
use settler_island_game::{
    Action, Board, BuildingKind, Commodity, CommodityCounts, CornerId, DevelopmentCard, EdgeId,
    Event, Game, GameSettings, IslandId, Phase, PlayerView, ProgressCard, ProgressTarget, Resource,
    ResourceCounts, RuleOptions, Ruleset, Scenario, Seat, TileId, TileKind, Track, Watchfire,
    DISCARD_ABOVE_CARDS, LANDMARK_LEVEL, LANDMARK_POINTS, MAX_TRACK_LEVEL, MAX_WALLS,
    MAX_WATCHFIRE_RANK, PEDLAR_POINTS, PERK_LEVEL, PROGRESS_HAND_LIMIT,
    PROGRESS_HAND_LIMIT_OWN_TURN, TIDE_PEAK, WATCHFIRES_PER_RANK,
};

const ROADS: u8 = 15;
const SHIPS: u8 = 15;
const SETTLEMENTS: u8 = 5;
const CITIES: u8 = 4;
const LANDFALL_POINTS: u8 = 2;
const WALL_DISCARD_BONUS: u32 = 2;
const HARVEST_PER_TILE: u8 = 2;
const FIXED_CHIPS: [u8; 4] = [2, 12, 6, 8];

/// A hand: resources and commodities.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
struct Hand {
    resources: ResourceCounts,
    commodities: CommodityCounts,
}

impl Hand {
    fn of(state: &Snapshot, seat: Seat) -> Hand {
        Hand {
            resources: state.players[usize::from(seat)].hand,
            commodities: state.commodities(seat),
        }
    }

    fn total(&self) -> u32 {
        self.resources.total() + self.commodities.total()
    }

    /// Per kind `self - before`: resources first, then commodities.
    fn delta(&self, before: &Hand) -> [i32; 8] {
        let mut delta = [0; 8];
        for resource in Resource::ALL {
            delta[resource.index()] =
                i32::from(self.resources.get(resource)) - i32::from(before.resources.get(resource));
        }
        for commodity in Commodity::ALL {
            delta[5 + commodity.index()] = i32::from(self.commodities.get(commodity))
                - i32::from(before.commodities.get(commodity));
        }
        delta
    }
}

fn resource_change(counts: ResourceCounts, sign: i32) -> [i32; 8] {
    let mut delta = [0; 8];
    for resource in Resource::ALL {
        delta[resource.index()] = sign * i32::from(counts.get(resource));
    }
    delta
}

fn commodity_change(counts: CommodityCounts, sign: i32) -> [i32; 8] {
    let mut delta = [0; 8];
    for commodity in Commodity::ALL {
        delta[5 + commodity.index()] = sign * i32::from(counts.get(commodity));
    }
    delta
}

fn add(first: [i32; 8], second: [i32; 8]) -> [i32; 8] {
    let mut sum = first;
    for (slot, value) in sum.iter_mut().zip(second) {
        *slot += value;
    }
    sum
}

/// Commodity of a city on a wood, sheep or ore tile under Tide and Watchfires, as the rules name them.
fn commodity_of(resource: Resource) -> Option<Commodity> {
    match resource {
        Resource::Wood => Some(Commodity::Resin),
        Resource::Sheep => Some(Commodity::Sailcloth),
        Resource::Ore => Some(Commodity::Ironware),
        Resource::Clay | Resource::Wheat => None,
    }
}

fn track_commodity(track: Track) -> Commodity {
    match track {
        Track::Harbour => Commodity::Sailcloth,
        Track::Lamplighters => Commodity::Ironware,
        Track::Foundry => Commodity::Resin,
    }
}

fn tile_kind(board: &Board, tile: TileId) -> TileKind {
    board.tile(tile).expect("tile").kind
}

fn is_land(kind: TileKind) -> bool {
    matches!(kind, TileKind::Land | TileKind::Lode)
}

fn carries_ships(kind: TileKind) -> bool {
    matches!(kind, TileKind::Sea | TileKind::Uncharted)
}

/// The six edges around a tile, from the board's topology.
fn edges_around(board: &Board, tile: TileId) -> Vec<EdgeId> {
    board.tile_edges(tile)
}

fn own_building(board: &Board, seat: Seat, corner: CornerId) -> bool {
    board
        .building(corner)
        .is_some_and(|building| building.seat == seat)
}

fn touches_own_road(board: &Board, seat: Seat, corner: CornerId) -> bool {
    board
        .corner(corner)
        .expect("corner")
        .edges
        .iter()
        .any(|edge| board.road(*edge) == Some(seat))
}

fn touches_own_ship(board: &Board, seat: Seat, corner: CornerId, except: Option<EdgeId>) -> bool {
    board
        .corner(corner)
        .expect("corner")
        .edges
        .iter()
        .any(|edge| Some(*edge) != except && board.ship(*edge) == Some(seat))
}

fn empty_corner(board: &Board, corner: CornerId) -> bool {
    board.building(corner).is_none() && board.watchfire(corner).is_none()
}

/// The land tiles connected to `tile` by shared sides, found by walking neighbouring coordinates.
fn island_tiles(board: &Board, tile: TileId) -> BTreeSet<TileId> {
    let mut found = BTreeSet::from([tile]);
    let mut frontier = vec![tile];
    while let Some(current) = frontier.pop() {
        let coordinates = board.tile(current).expect("tile").coordinates;
        for neighbour in coordinates.neighbors() {
            let Some(next) = board.tile_at(neighbour) else {
                continue;
            };
            if is_land(tile_kind(board, next)) && found.insert(next) {
                frontier.push(next);
            }
        }
    }
    found
}

/// The island of a corner, named by its lowest tile id; `None` off land.
fn island_at(board: &Board, corner: CornerId) -> Option<BTreeSet<TileId>> {
    let land = board
        .corner(corner)
        .expect("corner")
        .tiles
        .iter()
        .copied()
        .find(|tile| is_land(tile_kind(board, *tile)))?;
    Some(island_tiles(board, land))
}

fn island_id(island: &BTreeSet<TileId>) -> IslandId {
    IslandId(island.iter().next().expect("island tile").0)
}

fn on_island(board: &Board, island: &BTreeSet<TileId>, corner: CornerId) -> bool {
    board
        .corner(corner)
        .expect("corner")
        .tiles
        .iter()
        .any(|tile| island.contains(tile))
}

fn cities(board: &Board, seat: Seat) -> Vec<CornerId> {
    board
        .buildings_of(seat)
        .filter(|(_, building)| building.kind == BuildingKind::City)
        .map(|(corner, _)| corner)
        .collect()
}

fn landmark_corners(state: &Snapshot) -> Vec<CornerId> {
    state
        .tide
        .as_ref()
        .map(|tide| {
            tide.landmarks
                .iter()
                .flatten()
                .filter_map(|landmark| landmark.corner)
                .collect()
        })
        .unwrap_or_default()
}

/// The seat's cities without a landmark.
fn free_cities(board: &Board, state: &Snapshot, seat: Seat) -> Vec<CornerId> {
    let landmarks = landmark_corners(state);
    cities(board, seat)
        .into_iter()
        .filter(|corner| !landmarks.contains(corner))
        .collect()
}

fn level(state: &Snapshot, seat: Seat, track: Track) -> u8 {
    state.players[usize::from(seat)]
        .city_works
        .as_ref()
        .map_or(0, |works| works.levels[track.index()])
}

fn progress_hand(state: &Snapshot, seat: Seat) -> Vec<ProgressCard> {
    state.players[usize::from(seat)]
        .city_works
        .as_ref()
        .map(|works| works.progress_cards.clone())
        .unwrap_or_default()
}

fn deck(state: &Snapshot, track: Track) -> &[ProgressCard] {
    state
        .tide
        .as_ref()
        .map_or(&[], |tide| &tide.progress_decks[track.index()])
}

fn watchfires_of(board: &Board, seat: Seat) -> Vec<(CornerId, Watchfire)> {
    board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat)
        .collect()
}

fn on_board(board: &Board, seat: Seat, rank: u8) -> u8 {
    watchfires_of(board, seat)
        .iter()
        .filter(|(_, watchfire)| watchfire.rank == rank)
        .count() as u8
}

/// Lit ranks per seat.
fn defence(board: &Board, seats: u8) -> Vec<u8> {
    (0..seats)
        .map(|seat| {
            watchfires_of(board, seat)
                .iter()
                .filter(|(_, watchfire)| watchfire.lit)
                .map(|(_, watchfire)| watchfire.rank)
                .sum()
        })
        .collect()
}

/// The far ends of the seat's roads at `corner`.
fn road_neighbours(board: &Board, seat: Seat, corner: CornerId) -> Vec<CornerId> {
    board
        .corner(corner)
        .expect("corner")
        .edges
        .iter()
        .filter(|edge| board.road(**edge) == Some(seat))
        .filter_map(|edge| board.edge(*edge).expect("edge").other_end(corner))
        .collect()
}

/// Where a lit watchfire of `rank` at `from` may move along own roads: empty corners reached without passing another
/// watchfire or a rival building, and corners of weaker enemy watchfires. `vacated` counts as empty: the board is from
/// before a move whose mover has left that corner.
fn watchfire_destinations(
    board: &Board,
    seat: Seat,
    from: CornerId,
    rank: u8,
    vacated: Option<CornerId>,
) -> BTreeSet<CornerId> {
    let mut seen = BTreeSet::from([from]);
    let mut frontier = vec![from];
    let mut found = BTreeSet::new();
    while let Some(corner) = frontier.pop() {
        for next in road_neighbours(board, seat, corner) {
            if !seen.insert(next) {
                continue;
            }
            let watchfire = board.watchfire(next).filter(|_| Some(next) != vacated);
            if let Some(other) = watchfire {
                if other.seat != seat && other.rank < rank {
                    found.insert(next);
                }
                continue;
            }
            match board.building(next) {
                Some(building) if building.seat == seat => frontier.push(next),
                Some(_) => {}
                None => {
                    found.insert(next);
                    frontier.push(next);
                }
            }
        }
    }
    found
}

/// Where a displaced watchfire of `owner` may go: free corners its roads reach from where it stood. Rank 0 because
/// it displaces nothing in turn.
fn relocation_spots(
    board: &Board,
    owner: Seat,
    from: CornerId,
    vacated: Option<CornerId>,
) -> BTreeSet<CornerId> {
    watchfire_destinations(board, owner, from, 0, vacated)
}

/// A road of `owner` on `edge` is open when one end continues into nothing of the owner's: no own building, ship,
/// watchfire or other road.
fn open_road(board: &Board, edge: EdgeId) -> Option<Seat> {
    let owner = board.road(edge)?;
    let open = board
        .edge(edge)
        .expect("edge")
        .corners
        .iter()
        .any(|corner| {
            !own_building(board, owner, *corner)
                && !touches_own_ship(board, owner, *corner, None)
                && board
                    .watchfire(*corner)
                    .is_none_or(|watchfire| watchfire.seat != owner)
                && !board
                    .corner(*corner)
                    .expect("corner")
                    .edges
                    .iter()
                    .any(|other| *other != edge && board.road(*other) == Some(owner))
        });
    open.then_some(owner)
}

/// A free edge with land on one side.
fn road_site(board: &Board, edge: EdgeId) -> bool {
    let land = edge_sides(board, edge)
        .iter()
        .any(|tile| is_land(tile_kind(board, *tile)));
    land && board.road(edge).is_none() && board.ship(edge).is_none()
}

/// A free edge with sea or mist on one side, away from the corsair.
fn ship_site(board: &Board, edge: EdgeId) -> bool {
    let sides = edge_sides(board, edge);
    let sea = sides
        .iter()
        .any(|tile| carries_ships(tile_kind(board, *tile)));
    let corsair = board.corsair().is_some_and(|tile| sides.contains(&tile));
    sea && !corsair && board.road(edge).is_none() && board.ship(edge).is_none()
}

/// The ship's outer end is open: one end with neither an own building nor another own ship.
fn ship_open(board: &Board, seat: Seat, edge: EdgeId) -> bool {
    board
        .edge(edge)
        .expect("edge")
        .corners
        .iter()
        .any(|corner| {
            !own_building(board, seat, *corner)
                && !touches_own_ship(board, seat, *corner, Some(edge))
        })
}

/// Points from the rules: buildings, awards, landfalls, placed landmarks, Keeper's marks, point cards, the Pedlar.
fn expected_public_points(board: &Board, view: &PlayerView, state: &Snapshot, seat: Seat) -> u8 {
    let buildings: u8 = board
        .buildings_of(seat)
        .map(|(_, building)| match building.kind {
            BuildingKind::Settlement => 1,
            BuildingKind::City => 2,
        })
        .sum();
    let awards = [view.longest_road, view.largest_army, view.harbour_master]
        .iter()
        .filter(|holder| **holder == Some(seat))
        .count() as u8;
    let player = &state.players[usize::from(seat)];
    let mut points =
        buildings + awards * AWARD_POINTS + player.landfalls.len() as u8 * LANDFALL_POINTS;
    if let Some(works) = &player.city_works {
        points += works.keepers_marks + works.point_cards.len() as u8;
    }
    if let Some(tide) = &state.tide {
        let landmarks = tide
            .landmarks
            .iter()
            .flatten()
            .filter(|landmark| landmark.seat == seat && landmark.corner.is_some())
            .count() as u8;
        points += landmarks * LANDMARK_POINTS;
        if tide.pedlar.is_some_and(|pedlar| pedlar.seat == seat) {
            points += PEDLAR_POINTS;
        }
    }
    points
}

fn public_points(view: &PlayerView, seat: Seat) -> u8 {
    view.players[usize::from(seat)].points
}

/// The cards each seat is owed by a roll of `total`: 1 per settlement, 2 per city (1 and a commodity on wood, sheep
/// and ore under the tide), nothing from the robber's tile, the lode (chosen later) or the sea; a kind the bank cannot
/// pay to everyone is paid to nobody, unless only one seat is owed it.
fn expected_production(
    board: &Board,
    tide_mode: bool,
    bank: ResourceCounts,
    commodity_bank: CommodityCounts,
    total: u8,
    seats: u8,
) -> Vec<Hand> {
    let mut owed = vec![Hand::default(); usize::from(seats)];
    for tile_id in board.tile_ids() {
        let tile = board.tile(tile_id).expect("tile");
        if tile_id == board.robber() || tile.kind != TileKind::Land || tile.number != Some(total) {
            continue;
        }
        let Some(resource) = tile.resource else {
            continue;
        };
        for corner in tile.corners {
            let Some(building) = board.building(corner) else {
                continue;
            };
            let hand = &mut owed[usize::from(building.seat)];
            let commodity = commodity_of(resource).filter(|_| tide_mode);
            let amount = match (building.kind, commodity) {
                (BuildingKind::Settlement, _) => 1,
                (BuildingKind::City, None) => 2,
                (BuildingKind::City, Some(commodity)) => {
                    hand.commodities
                        .set(commodity, hand.commodities.get(commodity) + 1);
                    1
                }
            };
            hand.resources
                .set(resource, hand.resources.get(resource) + amount);
        }
    }
    let mut paid = vec![Hand::default(); usize::from(seats)];
    for resource in Resource::ALL {
        let wanted: u32 = owed
            .iter()
            .map(|hand| u32::from(hand.resources.get(resource)))
            .sum();
        let receivers = owed
            .iter()
            .filter(|hand| hand.resources.get(resource) > 0)
            .count();
        if wanted > u32::from(bank.get(resource)) && receivers > 1 {
            continue;
        }
        for (hand, payment) in owed.iter().zip(paid.iter_mut()) {
            payment.resources.set(
                resource,
                hand.resources.get(resource).min(bank.get(resource)),
            );
        }
    }
    for commodity in Commodity::ALL {
        let wanted: u32 = owed
            .iter()
            .map(|hand| u32::from(hand.commodities.get(commodity)))
            .sum();
        let receivers = owed
            .iter()
            .filter(|hand| hand.commodities.get(commodity) > 0)
            .count();
        if wanted > u32::from(commodity_bank.get(commodity)) && receivers > 1 {
            continue;
        }
        for (hand, payment) in owed.iter().zip(paid.iter_mut()) {
            payment.commodities.set(
                commodity,
                hand.commodities
                    .get(commodity)
                    .min(commodity_bank.get(commodity)),
            );
        }
    }
    paid
}

/// Cards owed at the rolled lodes: a settlement 1, a city 2, the robber's lode pays nothing.
fn lode_owed(board: &Board, total: u8, seats: u8) -> Vec<u8> {
    let mut owed = vec![0u8; usize::from(seats)];
    for tile_id in board.tile_ids() {
        let tile = board.tile(tile_id).expect("tile");
        if tile_id == board.robber() || tile.kind != TileKind::Lode || tile.number != Some(total) {
            continue;
        }
        for corner in tile.corners {
            if let Some(building) = board.building(corner) {
                owed[usize::from(building.seat)] += match building.kind {
                    BuildingKind::Settlement => 1,
                    BuildingKind::City => 2,
                };
            }
        }
    }
    owed
}

fn events_of<'a, T>(events: &'a [Event], pick: impl Fn(&'a Event) -> Option<T>) -> Vec<T> {
    events.iter().filter_map(pick).collect()
}

/// The checker's own memory across actions.
struct Checker {
    seats: u8,
    goal: u8,
    tide_mode: bool,
    resource_total: u8,
    /// Each commodity's bank at the start: 12, or 18 at 5–6 seats.
    commodity_total: u8,
    starting_ships: u8,
    /// Corners of each seat's setup settlements.
    setup_corners: Vec<Vec<CornerId>>,
    ships_built_this_turn: Vec<EdgeId>,
    ship_moved_this_turn: bool,
    /// Corners whose watchfire the current seat built or lit this turn; such a watchfire may not act.
    watchfires_new_this_turn: BTreeSet<CornerId>,
    bargains_this_turn: Vec<ProgressTarget>,
    /// Every this many actions the acting seat's offers are applied on a copy and must be accepted.
    offer_probe_every: u32,
    actions_seen: u32,
    last_snapshot: Option<Snapshot>,
    route_lengths: Vec<u8>,
}

impl Checker {
    fn new(settings: &GameSettings, offer_probe_every: u32) -> Checker {
        let game = Game::new(settings.clone()).expect("settings");
        let view = game.view(None);
        Checker {
            seats: settings.seats,
            goal: settings.points_to_win,
            tide_mode: settings.ruleset == Ruleset::TideAndWatchfires,
            resource_total: view.bank.get(Resource::Wood),
            commodity_total: view
                .tide
                .as_ref()
                .map_or(0, |tide| tide.commodity_bank.get(Commodity::Resin)),
            starting_ships: if game.board().has_sea() { SHIPS } else { 0 },
            setup_corners: vec![Vec::new(); usize::from(settings.seats)],
            ships_built_this_turn: Vec::new(),
            ship_moved_this_turn: false,
            watchfires_new_this_turn: BTreeSet::new(),
            bargains_this_turn: Vec::new(),
            offer_probe_every,
            actions_seen: 0,
            last_snapshot: None,
            route_lengths: Vec::new(),
        }
    }
}

impl MoveCheck for Checker {
    fn before_move(&mut self, game: &Game, seat: Seat, report: &mut Report, context: &str) {
        self.actions_seen += 1;
        if self.offer_probe_every == 0 || !self.actions_seen.is_multiple_of(self.offer_probe_every)
        {
            return;
        }
        for action in game.legal_actions(seat) {
            let mut probe = game.clone();
            if let Err(error) = probe.apply(seat, action.clone()) {
                report.fail(
                    context,
                    format!("offered {action:?} to {seat} rejected: {error:?}"),
                );
            }
        }
        probe_ship_and_road_sites(game, seat, report, context);
    }

    fn after_move(&mut self, step: &Step, report: &mut Report) {
        // The state after one step is the state before the next, so each state is read once.
        let old = self
            .last_snapshot
            .take()
            .unwrap_or_else(|| snapshot(step.before));
        let new = snapshot(step.game);
        let check = StepCheck {
            step,
            old: &old,
            new: &new,
            seats: self.seats,
            old_view: step.before.view(None),
            new_view: step.game.view(None),
            seat_views: std::cell::OnceCell::new(),
        };
        self.check_action(&check, report);
        check.check_charting(report);
        check.check_roll(self, report);
        check.check_visibility(report);
        self.check_state(&check, report);
        // Routes change only with the board.
        if self.route_lengths.is_empty() || step.before.board() != step.game.board() {
            self.route_lengths = (0..self.seats)
                .map(|seat| route_length(step.game.board(), seat))
                .collect();
        }
        check.check_awards(report, &self.route_lengths);
        self.track_turn(step);
        self.last_snapshot = Some(new);
    }
}

/// Applies every road, ship and settlement the acting seat could try in `Main` on a copy; the engine must accept
/// exactly those the rules allow.
fn probe_ship_and_road_sites(game: &Game, seat: Seat, report: &mut Report, context: &str) {
    if game.phase() != &Phase::Main || game.current_seat() != seat {
        return;
    }
    let state = snapshot(game);
    let board = game.board();
    let player = &state.players[usize::from(seat)];
    let hand = player.hand;
    for edge in board.edge_ids() {
        let ship_legal = ship_site(board, edge)
            && ship_connects(board, seat, edge, None)
            && player.ships_left > 0
            && hand.contains(&resources(0, 1, 1, 0, 0));
        let road_legal = road_site(board, edge)
            && road_connects(board, seat, edge, None)
            && player.roads_left > 0
            && hand.contains(&resources(1, 1, 0, 0, 0));
        for (action, legal) in [
            (Action::BuildShip { edge }, ship_legal),
            (Action::BuildRoad { edge }, road_legal),
        ] {
            let accepted = game.clone().apply(seat, action.clone()).is_ok();
            if accepted != legal {
                report.fail(
                    context,
                    format!("{action:?} accepted {accepted}, legal {legal}"),
                );
            }
        }
    }
    for corner in board.corner_ids() {
        let touches_land = board
            .corner(corner)
            .expect("corner")
            .tiles
            .iter()
            .any(|tile| is_land(tile_kind(board, *tile)));
        let legal = touches_land
            && empty_corner(board, corner)
            && distance_rule_holds(board, corner)
            && (touches_own_road(board, seat, corner)
                || touches_own_ship(board, seat, corner, None))
            && player.settlements_left > 0
            && hand.contains(&resources(1, 1, 1, 1, 0));
        let action = Action::BuildSettlement { corner };
        let accepted = game.clone().apply(seat, action.clone()).is_ok();
        if accepted != legal {
            report.fail(
                context,
                format!("{action:?} accepted {accepted}, legal {legal}"),
            );
        }
    }
}

struct StepCheck<'a> {
    step: &'a Step<'a>,
    old: &'a Snapshot,
    new: &'a Snapshot,
    seats: u8,
    /// Spectator views before and after the step.
    old_view: PlayerView,
    new_view: PlayerView,
    /// Each seat's view after the step, made on first use.
    seat_views: std::cell::OnceCell<Vec<PlayerView>>,
}

impl StepCheck<'_> {
    fn seat_views(&self) -> &[PlayerView] {
        self.seat_views.get_or_init(|| {
            (0..self.seats)
                .map(|seat| self.step.game.view(Some(seat)))
                .collect()
        })
    }

    fn fail(&self, report: &mut Report, message: String) {
        report.fail(self.step.context, message);
    }

    fn before(&self) -> &Board {
        self.step.before.board()
    }

    fn after(&self) -> &Board {
        self.step.game.board()
    }

    fn hand_before(&self, seat: Seat) -> Hand {
        Hand::of(self.old, seat)
    }

    fn hand_after(&self, seat: Seat) -> Hand {
        Hand::of(self.new, seat)
    }

    /// Cards the step's charting paid the seat.
    fn harvests(&self, seat: Seat) -> [i32; 8] {
        let mut delta = [0; 8];
        for event in self.step.events {
            if let Event::TileCharted {
                finder,
                harvest: Some(resource),
                ..
            } = event
            {
                if *finder == seat {
                    delta[resource.index()] += 1;
                }
            }
        }
        delta
    }

    /// The seat's hand must have changed by exactly `expected`.
    fn expect_hand_change(&self, report: &mut Report, seat: Seat, expected: [i32; 8], what: &str) {
        let actual = self.hand_after(seat).delta(&self.hand_before(seat));
        if actual != expected {
            self.fail(
                report,
                format!("{what}: seat {seat} hand changed by {actual:?}, expected {expected:?}"),
            );
        }
    }

    fn require(&self, report: &mut Report, condition: bool, message: impl FnOnce() -> String) {
        if !condition {
            self.fail(report, message());
        }
    }
}

impl Checker {
    fn track_turn(&mut self, step: &Step) {
        for event in step.events {
            match event {
                Event::TurnStarted { .. } | Event::PartnerTurnStarted { .. } => {
                    self.ships_built_this_turn.clear();
                    self.ship_moved_this_turn = false;
                    self.watchfires_new_this_turn.clear();
                    self.bargains_this_turn.clear();
                }
                Event::ShipBuilt { edge, .. } => self.ships_built_this_turn.push(*edge),
                Event::WatchfireBuilt { corner, .. } | Event::WatchfireLit { corner, .. } => {
                    self.watchfires_new_this_turn.insert(*corner);
                }
                _ => {}
            }
        }
        match step.action {
            Action::MoveShip { .. } => self.ship_moved_this_turn = true,
            Action::PlayProgress {
                card: ProgressCard::SailBargain,
                targets,
            } => self.bargains_this_turn.extend(targets.iter().copied()),
            _ => {}
        }
    }

    fn check_action(&mut self, check: &StepCheck, report: &mut Report) {
        let step = check.step;
        let seat = step.seat;
        let before = check.before();
        let free_piece = matches!(step.before.phase(), Phase::RoadBuilding { .. });
        let paid = |price: ResourceCounts| {
            let price = if free_piece {
                ResourceCounts::EMPTY
            } else {
                price
            };
            add(resource_change(price, -1), check.harvests(seat))
        };
        match step.action {
            Action::PlaceSettlement { corner } => {
                self.setup_corners[usize::from(seat)].push(*corner);
                let island = island_at(before, *corner);
                check.require(
                    report,
                    island
                        .as_ref()
                        .is_some_and(|island| before.is_start_island(island_id(island))),
                    || format!("setup settlement at {corner:?} off the start islands"),
                );
                check.require(report, distance_rule_holds(before, *corner), || {
                    format!("setup settlement at {corner:?} breaks the distance rule")
                });
            }
            Action::PlaceRoad { edge } => {
                check.require(report, road_site(before, *edge), || {
                    format!("setup road on {edge:?} off land")
                });
            }
            Action::BuildRoad { edge } => {
                check.require(report, road_site(before, *edge), || {
                    format!("road on {edge:?}: no free land edge")
                });
                check.require(report, road_connects(before, seat, *edge, None), || {
                    format!("road on {edge:?} not connected (or past a rival piece)")
                });
                check.expect_hand_change(report, seat, paid(resources(1, 1, 0, 0, 0)), "road");
            }
            Action::BuildShip { edge } => {
                check.require(report, ship_site(before, *edge), || {
                    format!("ship on {edge:?}: no free sea edge away from the corsair")
                });
                check.require(report, ship_connects(before, seat, *edge, None), || {
                    format!("ship on {edge:?} not connected to an own building or ship")
                });
                check.require(
                    report,
                    check.old.players[usize::from(seat)].ships_left > 0,
                    || "ship built with none left".into(),
                );
                check.expect_hand_change(report, seat, paid(resources(0, 1, 1, 0, 0)), "ship");
            }
            Action::MoveShip { from, to } => self.check_ship_move(check, report, *from, *to),
            Action::BuildSettlement { corner } => self.check_settlement(check, report, *corner),
            Action::BuildCity { corner } => {
                check.require(
                    report,
                    before.building(*corner).is_some_and(|building| {
                        building.seat == seat && building.kind == BuildingKind::Settlement
                    }),
                    || format!("city at {corner:?} not on an own settlement"),
                );
                check.expect_hand_change(report, seat, paid(resources(0, 0, 0, 2, 3)), "city");
            }
            Action::MoveCorsair { tile, victim } => check.check_corsair(report, *tile, *victim),
            Action::MoveRobber { tile } => {
                check.require(
                    report,
                    is_land(tile_kind(before, *tile)) && *tile != before.robber(),
                    || {
                        format!(
                            "robber to {tile:?}, a {:?} tile or its own",
                            tile_kind(before, *tile)
                        )
                    },
                );
            }
            Action::ChooseLode { resources: chosen } => {
                let Phase::ChooseLode { owed } = step.before.phase() else {
                    check.fail(report, "lode choice outside ChooseLode".into());
                    return;
                };
                let owed = owed
                    .iter()
                    .find(|entry| entry.seat == seat)
                    .map_or(0, |entry| entry.cards);
                let expected = u32::from(owed).min(check.old.bank.total());
                check.require(report, chosen.total() == expected, || {
                    format!(
                        "lode choice of {} cards, owed {owed} with bank {}",
                        chosen.total(),
                        check.old.bank.total()
                    )
                });
                check.expect_hand_change(report, seat, resource_change(*chosen, 1), "lode");
            }
            Action::Discard {
                resources: thrown,
                commodities,
            } => {
                let owed = step.before.phase().owed_discard(seat);
                let total = thrown.total() + commodities.total();
                check.require(report, owed.map(u32::from) == Some(total), || {
                    format!("discard of {total} cards, owed {owed:?}")
                });
                check.require(report, total == check.hand_before(seat).total() / 2, || {
                    format!(
                        "discard of {total} from a hand of {}",
                        check.hand_before(seat).total()
                    )
                });
                let expected = add(
                    resource_change(*thrown, -1),
                    commodity_change(*commodities, -1),
                );
                check.expect_hand_change(report, seat, expected, "discard");
            }
            Action::RaiseTrack { track } => check.check_track_raise(report, *track, 0),
            Action::PlaceLandmark { corner } => check.check_place_landmark(report, *corner),
            Action::BuildWall { corner } => {
                check.check_wall(report, *corner);
                check.expect_hand_change(report, seat, paid(resources(2, 0, 0, 0, 0)), "wall");
            }
            Action::BuildWatchfire { corner } => {
                check.require(
                    report,
                    empty_corner(before, *corner) && touches_own_road(before, seat, *corner),
                    || format!("watchfire at {corner:?}: not an empty corner at an own road"),
                );
                check.require(
                    report,
                    on_board(before, seat, 1) < WATCHFIRES_PER_RANK,
                    || "third torch".into(),
                );
                let built = check.after().watchfire(*corner);
                check.require(
                    report,
                    built
                        == Some(Watchfire {
                            seat,
                            rank: 1,
                            lit: false,
                            ready: false,
                        }),
                    || format!("built watchfire is {built:?}"),
                );
                check.expect_hand_change(report, seat, paid(resources(0, 0, 1, 0, 1)), "watchfire");
            }
            Action::RaiseWatchfire { corner } => {
                check.check_promotion(report, *corner);
                check.expect_hand_change(
                    report,
                    seat,
                    paid(resources(0, 0, 1, 0, 1)),
                    "raise watchfire",
                );
            }
            Action::LightWatchfire { corner } => {
                let watchfire = before.watchfire(*corner);
                check.require(
                    report,
                    watchfire.is_some_and(|fire| fire.seat == seat && !fire.lit),
                    || format!("lit {watchfire:?}"),
                );
                let lit = check.after().watchfire(*corner);
                check.require(
                    report,
                    lit.is_some_and(|fire| fire.lit && !fire.ready),
                    || format!("after lighting {lit:?}"),
                );
                check.expect_hand_change(report, seat, paid(resources(0, 0, 0, 1, 0)), "light");
            }
            Action::MoveWatchfire { from, to } => {
                self.check_watchfire_move(check, report, *from, *to)
            }
            Action::ChaseRobber { corner, tile } => self.check_chase(check, report, *corner, *tile),
            Action::FloodCity { corner } => check.check_flood_choice(report, *corner),
            Action::PlayProgress { card, targets } => {
                self.check_progress(check, report, *card, targets)
            }
            Action::DiscardProgress { card } => check.check_progress_discard(report, *card),
            Action::ChooseProgressDeck { track } => check.check_deck_choice(report, *track),
            Action::BankTrade { give, .. } => self.check_bank_rates(check, report, *give),
            _ => {}
        }
    }

    fn check_ship_move(&self, check: &StepCheck, report: &mut Report, from: EdgeId, to: EdgeId) {
        let seat = check.step.seat;
        let before = check.before();
        check.require(report, before.ship(from) == Some(seat), || {
            format!("moved {from:?}, not an own ship")
        });
        check.require(report, !self.ship_moved_this_turn, || {
            "second ship move in a turn".into()
        });
        check.require(report, !self.ships_built_this_turn.contains(&from), || {
            format!("ship {from:?} built this turn moved")
        });
        let near_corsair = before
            .corsair()
            .is_some_and(|tile| edge_sides(before, from).contains(&tile));
        check.require(report, !near_corsair, || {
            format!("ship {from:?} moved away from the corsair's tile")
        });
        check.require(report, ship_open(before, seat, from), || {
            format!("closed ship {from:?} moved")
        });
        check.require(report, from != to && ship_site(before, to), || {
            format!("ship moved to {to:?}, no free sea edge")
        });
        check.require(report, ship_connects(before, seat, to, Some(from)), || {
            format!("ship moved to {to:?}, not connected without itself")
        });
        let after = check.after();
        let stranded = check
            .step
            .events
            .iter()
            .any(|event| matches!(event, Event::ShipStranded { edge, .. } if *edge == to));
        check.require(
            report,
            after.ship(from).is_none() && (after.ship(to) == Some(seat) || stranded),
            || {
                format!(
                    "after the move ship at from {:?}, at to {:?}",
                    after.ship(from),
                    after.ship(to)
                )
            },
        );
        check.expect_hand_change(report, seat, check.harvests(seat), "ship move");
    }

    /// A settlement on land at an own road or ship; the first own building on an island that is not a start island of
    /// the seat earns its landfall.
    fn check_settlement(&self, check: &StepCheck, report: &mut Report, corner: CornerId) {
        let seat = check.step.seat;
        let before = check.before();
        let Some(island) = island_at(before, corner) else {
            check.fail(report, format!("settlement at {corner:?} off land"));
            return;
        };
        check.require(
            report,
            empty_corner(before, corner) && distance_rule_holds(before, corner),
            || format!("settlement at {corner:?}: occupied or too close"),
        );
        check.require(
            report,
            touches_own_road(before, seat, corner) || touches_own_ship(before, seat, corner, None),
            || format!("settlement at {corner:?} at no own road or ship"),
        );
        let settled = before
            .buildings_of(seat)
            .any(|(other, _)| on_island(before, &island, other));
        let start_island = self.setup_corners[usize::from(seat)]
            .iter()
            .any(|start| on_island(before, &island, *start));
        let id = island_id(&island);
        let earned_before = check.old.players[usize::from(seat)].landfalls.contains(&id);
        let expected = !settled && !start_island && !earned_before;
        let earned: Vec<IslandId> = events_of(check.step.events, |event| match event {
            Event::LandfallEarned {
                seat: earner,
                island,
            } if *earner == seat => Some(*island),
            _ => None,
        });
        let expected_events = if expected { vec![id] } else { Vec::new() };
        check.require(report, earned == expected_events, || {
            format!("settlement at {corner:?} on island {id:?}: landfalls {earned:?}, expected {expected_events:?} (settled {settled}, start {start_island})")
        });
        let landfalls = &check.new.players[usize::from(seat)].landfalls;
        let unique: BTreeSet<&IslandId> = landfalls.iter().collect();
        check.require(report, unique.len() == landfalls.len(), || {
            format!("landfall twice: {landfalls:?}")
        });
        check.expect_hand_change(
            report,
            seat,
            add(
                resource_change(resources(1, 1, 1, 1, 0), -1),
                check.harvests(seat),
            ),
            "settlement",
        );
    }

    fn check_watchfire_move(
        &self,
        check: &StepCheck,
        report: &mut Report,
        from: CornerId,
        to: CornerId,
    ) {
        let seat = check.step.seat;
        let before = check.before();
        let after = check.after();
        if let Phase::Displaced {
            seat: owner,
            watchfire,
            from: displaced_from,
            ..
        } = check.step.before.phase()
        {
            check.require(report, *owner == seat && *displaced_from == from, || {
                format!(
                    "relocation by {seat} from {from:?} in {:?}",
                    check.step.before.phase()
                )
            });
            let spots = relocation_spots(before, seat, from, None);
            check.require(report, spots.contains(&to), || {
                format!("displaced watchfire relocated to {to:?}, reachable {spots:?}")
            });
            check.require(report, after.watchfire(to) == Some(*watchfire), || {
                format!(
                    "relocated watchfire is {:?}, was {watchfire:?}",
                    after.watchfire(to)
                )
            });
            return;
        }
        let Some(mover) = before.watchfire(from).filter(|fire| fire.seat == seat) else {
            check.fail(report, format!("moved {from:?}, not an own watchfire"));
            return;
        };
        check.require(
            report,
            mover.lit && !self.watchfires_new_this_turn.contains(&from),
            || format!("watchfire at {from:?} acted unlit or lit/built this turn ({mover:?})"),
        );
        let destinations = watchfire_destinations(before, seat, from, mover.rank, None);
        check.require(report, destinations.contains(&to), || {
            format!("watchfire moved {from:?} to {to:?}, reachable {destinations:?}")
        });
        check.require(
            report,
            after.watchfire(to)
                == Some(Watchfire {
                    lit: false,
                    ..mover
                })
                && after.watchfire(from).is_none(),
            || {
                format!(
                    "after the move: at from {:?}, at to {:?}",
                    after.watchfire(from),
                    after.watchfire(to)
                )
            },
        );
        if let Some(enemy) = before.watchfire(to) {
            check.check_displacement(report, enemy, to, Some(from));
        }
    }

    fn check_chase(&self, check: &StepCheck, report: &mut Report, corner: CornerId, tile: TileId) {
        let seat = check.step.seat;
        let before = check.before();
        let calm = check
            .old
            .tide
            .as_ref()
            .is_some_and(|tide| tide.arrivals == 0);
        check.require(report, !calm, || "robber chased on a calm sea".into());
        let chaser = before.watchfire(corner);
        check.require(
            report,
            chaser.is_some_and(|fire| fire.seat == seat && fire.lit)
                && !self.watchfires_new_this_turn.contains(&corner),
            || format!("chase by {chaser:?} at {corner:?}"),
        );
        let robber = before.robber();
        check.require(
            report,
            before.tile(robber).expect("tile").corners.contains(&corner),
            || format!("chase from {corner:?}, not at the robber's tile"),
        );
        check.require(
            report,
            is_land(tile_kind(before, tile)) && tile != robber,
            || format!("robber chased to {tile:?}"),
        );
        let after = check.after();
        check.require(report, after.robber() == tile, || {
            "robber not moved by the chase".into()
        });
        check.require(
            report,
            after.watchfire(corner).is_some_and(|fire| !fire.lit),
            || "chasing watchfire still lit".into(),
        );
    }

    /// Bank rates: ports, the Pedlar's resource and this turn's Sail Bargains give 2:1.
    fn check_bank_rates(&self, check: &StepCheck, report: &mut Report, give: ResourceCounts) {
        let seat = check.step.seat;
        let mut rates = expected_rates(check.before(), seat);
        let pedlar = check
            .old
            .tide
            .as_ref()
            .and_then(|tide| tide.pedlar)
            .filter(|pedlar| pedlar.seat == seat);
        let pedlar_resource =
            pedlar.and_then(|pedlar| check.before().tile(pedlar.tile).expect("tile").resource);
        let bargains = self
            .bargains_this_turn
            .iter()
            .filter_map(|target| match target {
                ProgressTarget::Resource { resource } => Some(*resource),
                _ => None,
            });
        for resource in bargains.chain(pedlar_resource) {
            rates.set(resource, rates.get(resource).min(2));
        }
        let offered = check
            .step
            .before
            .view(Some(seat))
            .own
            .expect("own")
            .bank_rates;
        check.require(report, offered == rates, || {
            format!("bank rates {offered:?}, expected {rates:?}")
        });
        for resource in Resource::ALL {
            check.require(
                report,
                give.get(resource).is_multiple_of(rates.get(resource)),
                || {
                    format!(
                        "gave {} {resource:?} at rate {}",
                        give.get(resource),
                        rates.get(resource)
                    )
                },
            );
        }
    }

    fn check_state(&self, check: &StepCheck, report: &mut Report) {
        let game = check.step.game;
        let board = check.after();
        let state = check.new;
        for resource in Resource::ALL {
            let held: u32 = state
                .players
                .iter()
                .map(|player| u32::from(player.hand.get(resource)))
                .sum();
            let total = held + u32::from(state.bank.get(resource));
            check.require(report, total == u32::from(self.resource_total), || {
                format!("{resource:?}: {total} in play")
            });
        }
        if let Some(tide) = &state.tide {
            for commodity in Commodity::ALL {
                let held: u32 = (0..self.seats)
                    .map(|seat| u32::from(state.commodities(seat).get(commodity)))
                    .sum();
                let total = held + u32::from(tide.commodity_bank.get(commodity));
                check.require(report, total == u32::from(self.commodity_total), || {
                    format!("{commodity:?}: {total} in play")
                });
            }
            check.check_progress_cards(report);
        }
        for seat in 0..self.seats {
            self.check_seat(check, report, seat);
        }
        for edge in board.edge_ids() {
            check.require(
                report,
                board.road(edge).is_none() || board.ship(edge).is_none(),
                || format!("road and ship on {edge:?}"),
            );
            let sides = edge_sides(board, edge);
            if board.ship(edge).is_some() {
                check.require(
                    report,
                    sides
                        .iter()
                        .any(|tile| carries_ships(tile_kind(board, *tile))),
                    || format!("ship on {edge:?} with no sea beside it"),
                );
            }
        }
        for (corner, watchfire) in board.watchfires() {
            check.require(report, board.building(corner).is_none(), || {
                format!("watchfire {watchfire:?} on a building at {corner:?}")
            });
            check.require(
                report,
                (1..=MAX_WATCHFIRE_RANK).contains(&watchfire.rank),
                || format!("watchfire rank {}", watchfire.rank),
            );
            if watchfire.rank == MAX_WATCHFIRE_RANK {
                check.require(
                    report,
                    level(state, watchfire.seat, Track::Lamplighters) >= PERK_LEVEL,
                    || {
                        format!(
                            "beacon of seat {} without Lamplighters {PERK_LEVEL}",
                            watchfire.seat
                        )
                    },
                );
            }
        }
        for corner in board.corner_ids() {
            if board.wall(corner) {
                check.require(
                    report,
                    board
                        .building(corner)
                        .is_some_and(|building| building.kind == BuildingKind::City),
                    || format!("wall at {corner:?} without a city"),
                );
            }
        }
        check.check_landmarks(report);
        check.check_calm(report);
        check.check_uncharted_hidden(report);
        if let Some(winner) = game.winner() {
            check.require(report, winner == game.current_seat(), || {
                format!("seat {winner} won off its turn")
            });
        }
    }

    fn check_seat(&self, check: &StepCheck, report: &mut Report, seat: Seat) {
        let game = check.step.game;
        let board = check.after();
        let state = check.new;
        let player = &state.players[usize::from(seat)];
        let count =
            |filter: &dyn Fn(EdgeId) -> bool| board.edge_ids().filter(|edge| filter(*edge)).count();
        let roads = count(&|edge| board.road(edge) == Some(seat));
        let ships = count(&|edge| board.ship(edge) == Some(seat));
        let kinds = |kind: BuildingKind| {
            board
                .buildings_of(seat)
                .filter(|(_, building)| building.kind == kind)
                .count()
        };
        let pieces = [
            (roads + usize::from(player.roads_left), ROADS),
            (ships + usize::from(player.ships_left), self.starting_ships),
            (
                kinds(BuildingKind::Settlement) + usize::from(player.settlements_left),
                SETTLEMENTS,
            ),
            (
                kinds(BuildingKind::City) + usize::from(player.cities_left),
                CITIES,
            ),
        ];
        for (index, (held, supply)) in pieces.into_iter().enumerate() {
            check.require(report, held == usize::from(supply), || {
                format!("seat {seat} piece kind {index}: {held} on board and in supply, expected {supply}")
            });
        }
        for rank in 1..=MAX_WATCHFIRE_RANK {
            check.require(
                report,
                on_board(board, seat, rank) <= WATCHFIRES_PER_RANK,
                || format!("seat {seat}: too many watchfires of rank {rank}"),
            );
        }
        let walls = cities(board, seat)
            .iter()
            .filter(|corner| board.wall(**corner))
            .count() as u8;
        check.require(report, walls <= MAX_WALLS, || {
            format!("seat {seat}: {walls} walls")
        });
        let hand = progress_hand(state, seat).len();
        let limit = if seat == game.current_seat() {
            PROGRESS_HAND_LIMIT_OWN_TURN
        } else {
            PROGRESS_HAND_LIMIT
        };
        check.require(report, hand <= limit, || {
            format!("seat {seat} holds {hand} progress cards (limit {limit})")
        });
        check.require(
            report,
            progress_hand(state, seat)
                .iter()
                .all(|card| !card.is_point()),
            || format!("seat {seat} holds a point card in its hand"),
        );
        let public = expected_public_points(board, &check.new_view, state, seat);
        let view = &check.new_view;
        check.require(
            report,
            view.players[usize::from(seat)].points == public,
            || {
                format!(
                    "seat {seat} public points {}, expected {public}",
                    view.players[usize::from(seat)].points
                )
            },
        );
        let hidden = player
            .development_cards
            .iter()
            .chain(&player.new_development_cards)
            .filter(|card| **card == DevelopmentCard::VictoryPoint)
            .count() as u8;
        let total = public + hidden;
        let in_setup = matches!(
            game.phase(),
            Phase::SetupSettlement { .. } | Phase::SetupRoad { .. }
        );
        if total >= self.goal && seat == game.current_seat() && !in_setup && !game.is_partner_turn()
        {
            check.require(report, game.winner() == Some(seat), || {
                format!("current seat {seat} at {total} points did not win")
            });
        }
        if game.winner() == Some(seat) {
            check.require(report, total >= self.goal, || {
                format!("seat {seat} won with {total}")
            });
        }
    }

    fn check_progress(
        &self,
        check: &StepCheck,
        report: &mut Report,
        card: ProgressCard,
        targets: &[ProgressTarget],
    ) {
        let seat = check.step.seat;
        let phase = check.step.before.phase();
        let wanted_phase = if card == ProgressCard::SetTheDice {
            Phase::Roll
        } else {
            Phase::Main
        };
        check.require(
            report,
            *phase == wanted_phase && check.step.before.current_seat() == seat,
            || format!("{card:?} played in {phase:?}"),
        );
        check.require(
            report,
            progress_hand(check.old, seat).contains(&card),
            || format!("{card:?} played without holding it"),
        );
        check.check_played_card_under_deck(report, card);
        match (card, targets) {
            (ProgressCard::MarketBell, [ProgressTarget::Resource { resource }]) => {
                check.check_market_bell(report, *resource)
            }
            (ProgressCard::CargoClaim, [ProgressTarget::Commodity { commodity }]) => {
                check.check_cargo_claim(report, *commodity)
            }
            (ProgressCard::Pedlar, [ProgressTarget::Tile { tile }]) => {
                check.check_pedlar(report, *tile)
            }
            (ProgressCard::SailBargain, [_]) => {
                check.expect_unchanged_hands(report, "Sail Bargain")
            }
            (ProgressCard::GuildFactor, [ProgressTarget::Seat { seat: victim }]) => {
                check.check_guild_factor(report, *victim)
            }
            (ProgressCard::HarbourExchange, offered) => {
                check.check_harbour_exchange(report, offered)
            }
            (ProgressCard::WatchPatrol, [ProgressTarget::Tile { tile }]) => {
                check.check_watch_patrol(report, *tile)
            }
            (ProgressCard::Turncoat, [ProgressTarget::Corner { corner }]) => {
                check.check_turncoat(report, *corner, None)
            }
            (
                ProgressCard::Turncoat,
                [ProgressTarget::Corner { corner }, ProgressTarget::Corner { corner: placed }],
            ) => check.check_turncoat(report, *corner, Some(*placed)),
            (ProgressCard::Envoy, [ProgressTarget::Edge { edge }]) => {
                check.check_envoy_removal(report, *edge)
            }
            (
                ProgressCard::Envoy,
                [ProgressTarget::Edge { edge }, ProgressTarget::Edge { edge: to }],
            ) => check.check_envoy_move(report, *edge, *to),
            (ProgressCard::Whisper, [ProgressTarget::Corner { corner }]) => {
                check.check_whisper(report, *corner)
            }
            (ProgressCard::Sapper, []) => check.check_sapper(report),
            (ProgressCard::Lookout, [ProgressTarget::Seat { seat: target }]) => {
                check.check_lookout(report, *target)
            }
            (ProgressCard::Muster, []) => check.check_muster(report),
            (ProgressCard::Banquet, []) => check.check_banquet(report),
            (
                ProgressCard::SetTheDice,
                [ProgressTarget::Die { value: first }, ProgressTarget::Die { value: second }],
            ) => {
                let rolled = events_of(check.step.events, |event| match event {
                    Event::DiceRolled { first, second, .. } => Some((*first, *second)),
                    _ => None,
                });
                check.require(report, rolled == vec![(*first, *second)], || {
                    format!("set dice {first},{second} rolled {rolled:?}")
                });
            }
            (ProgressCard::Hoist, [ProgressTarget::Track { track }]) => {
                check.check_track_raise(report, *track, 1)
            }
            (ProgressCard::StoneMason, [ProgressTarget::Corner { corner }]) => {
                check.check_wall(report, *corner);
                check.expect_unchanged_hands(report, "Stone Mason");
            }
            (
                ProgressCard::SwapChips,
                [ProgressTarget::Tile { tile: first }, ProgressTarget::Tile { tile: second }],
            ) => check.check_swap_chips(report, *first, *second),
            (ProgressCard::GoodHarvest, []) => check.check_harvest(report, Resource::Wheat),
            (ProgressCard::DeepSeam, []) => check.check_harvest(report, Resource::Ore),
            (ProgressCard::RaiseTheBeams, [ProgressTarget::Corner { corner }]) => {
                check.check_beams(report, *corner)
            }
            (ProgressCard::RoadCrew, []) => {
                let phase = check.step.game.phase();
                check.require(
                    report,
                    matches!(phase, Phase::RoadBuilding { roads_left: 2, .. }),
                    || format!("Road Crew went to {phase:?}"),
                );
            }
            (ProgressCard::ForgeHands, corners) => check.check_forge_hands(report, corners),
            _ => check.fail(
                report,
                format!("{card:?} accepted with targets {targets:?}"),
            ),
        }
    }
}

impl StepCheck<'_> {
    fn expect_unchanged_hands(&self, report: &mut Report, what: &str) {
        for seat in 0..self.seats {
            self.expect_hand_change(report, seat, [0; 8], what);
        }
    }

    /// A played card goes under its deck.
    fn check_played_card_under_deck(&self, report: &mut Report, card: ProgressCard) {
        let track = card.deck();
        let drawn = events_of(self.step.events, |event| match event {
            Event::ProgressCardDrawn { track: from, .. } if *from == track => Some(()),
            _ => None,
        })
        .len();
        let before = deck(self.old, track).len();
        let after = deck(self.new, track);
        if drawn > before {
            return;
        }
        self.require(
            report,
            after.len() == before + 1 - drawn && after.first() == Some(&card),
            || {
                format!(
                    "{card:?} not under its deck: {} cards before, {after:?} after",
                    before
                )
            },
        );
    }

    fn check_market_bell(&self, report: &mut Report, resource: Resource) {
        let seat = self.step.seat;
        let mut taken = 0;
        for other in (0..self.seats).filter(|other| *other != seat) {
            let give = self.hand_before(other).resources.get(resource).min(2);
            taken += give;
            self.expect_hand_change(
                report,
                other,
                resource_change(ResourceCounts::single(resource, give), -1),
                "Market Bell",
            );
        }
        self.expect_hand_change(
            report,
            seat,
            resource_change(ResourceCounts::single(resource, taken), 1),
            "Market Bell",
        );
    }

    fn check_cargo_claim(&self, report: &mut Report, commodity: Commodity) {
        let seat = self.step.seat;
        let mut taken = 0;
        for other in (0..self.seats).filter(|other| *other != seat) {
            let give = self.hand_before(other).commodities.get(commodity).min(1);
            taken += give;
            self.expect_hand_change(
                report,
                other,
                commodity_change(CommodityCounts::single(commodity, give), -1),
                "Cargo Claim",
            );
        }
        self.expect_hand_change(
            report,
            seat,
            commodity_change(CommodityCounts::single(commodity, taken), 1),
            "Cargo Claim",
        );
    }

    fn check_pedlar(&self, report: &mut Report, tile: TileId) {
        let seat = self.step.seat;
        let before = self.before();
        let data = before.tile(tile).expect("tile");
        let next_to_own = data
            .corners
            .iter()
            .any(|corner| own_building(before, seat, *corner));
        self.require(
            report,
            is_land(data.kind) && data.resource.is_some() && next_to_own,
            || format!("Pedlar to {tile:?}, not a resource tile at an own building"),
        );
        let pedlar = self.new.tide.as_ref().and_then(|tide| tide.pedlar);
        self.require(
            report,
            pedlar.is_some_and(|pedlar| pedlar.seat == seat && pedlar.tile == tile),
            || format!("Pedlar is {pedlar:?}"),
        );
        let was = self.old.tide.as_ref().and_then(|tide| tide.pedlar);
        self.require(
            report,
            was.is_none_or(|was| was.seat != seat || was.tile != tile),
            || "Pedlar stayed".into(),
        );
        self.expect_unchanged_hands(report, "Pedlar");
    }

    /// Cards that moved from `giver` to `taker`, kind by kind, must match.
    fn expect_transfer(
        &self,
        report: &mut Report,
        giver: Seat,
        count: u32,
        what: &str,
    ) -> [i32; 8] {
        let lost = self.hand_after(giver).delta(&self.hand_before(giver));
        let total: i32 = lost.iter().sum();
        self.require(
            report,
            lost.iter().all(|value| *value <= 0) && total == -(count as i32),
            || format!("{what}: seat {giver} lost {lost:?}, expected {count} cards"),
        );
        lost.map(|value| -value)
    }

    fn check_guild_factor(&self, report: &mut Report, victim: Seat) {
        let seat = self.step.seat;
        self.require(
            report,
            victim != seat
                && public_points(&self.old_view, victim) > public_points(&self.old_view, seat),
            || format!("Guild Factor on seat {victim} without more public points"),
        );
        let count = self.hand_before(victim).total().min(2);
        self.require(report, count > 0, || "Guild Factor on an empty hand".into());
        let moved = self.expect_transfer(report, victim, count, "Guild Factor");
        self.expect_hand_change(report, seat, moved, "Guild Factor");
    }

    fn check_harbour_exchange(&self, report: &mut Report, offered: &[ProgressTarget]) {
        let seat = self.step.seat;
        let partners: Vec<Seat> = (1..self.seats)
            .map(|offset| (seat + offset) % self.seats)
            .filter(|other| self.hand_before(*other).commodities.total() > 0)
            .collect();
        self.require(
            report,
            !partners.is_empty() && partners.len() == offered.len(),
            || {
                format!(
                    "Harbour Exchange with {} resources for partners {partners:?}",
                    offered.len()
                )
            },
        );
        let mut own = [0; 8];
        for (partner, target) in partners.iter().zip(offered) {
            let ProgressTarget::Resource { resource } = target else {
                self.fail(report, format!("Harbour Exchange target {target:?}"));
                return;
            };
            let held = self.hand_before(*partner).commodities;
            // The partner gives the commodity it holds most of, the first in order on a tie.
            let most = Commodity::ALL
                .into_iter()
                .fold(Commodity::Resin, |best, commodity| {
                    if held.get(commodity) > held.get(best) {
                        commodity
                    } else {
                        best
                    }
                });
            let given = resource_change(ResourceCounts::single(*resource, 1), 1);
            let returned = commodity_change(CommodityCounts::single(most, 1), -1);
            self.expect_hand_change(report, *partner, add(given, returned), "Harbour Exchange");
            own = add(
                own,
                add(given.map(|value| -value), returned.map(|value| -value)),
            );
        }
        self.expect_hand_change(report, seat, own, "Harbour Exchange");
    }

    fn check_watch_patrol(&self, report: &mut Report, tile: TileId) {
        let seat = self.step.seat;
        let before = self.before();
        let calm = self
            .old
            .tide
            .as_ref()
            .is_some_and(|tide| tide.arrivals == 0);
        self.require(report, !calm, || "Watch Patrol on a calm sea".into());
        self.require(
            report,
            is_land(tile_kind(before, tile)) && tile != before.robber(),
            || format!("Watch Patrol to {tile:?}"),
        );
        self.require(report, self.after().robber() == tile, || {
            "Watch Patrol left the robber".into()
        });
        let shelter = self.old_view.rules.newcomer_shelter;
        let mut victims: Vec<Seat> = before
            .tile(tile)
            .expect("tile")
            .corners
            .iter()
            .filter_map(|corner| before.building(*corner))
            .map(|building| building.seat)
            .filter(|other| *other != seat && self.hand_before(*other).total() > 0)
            .collect();
        victims.sort_unstable();
        victims.dedup();
        let mut stolen = 0;
        for other in (0..self.seats).filter(|other| *other != seat) {
            let lost = self.hand_before(other).total() - self.hand_after(other).total();
            stolen += lost;
            let expected = u32::from(victims.contains(&other));
            // The newcomer shelter may spare a victim.
            self.require(report, lost == expected || (shelter && lost == 0), || {
                format!("Watch Patrol: seat {other} lost {lost}, expected {expected}")
            });
        }
        let won = self.hand_after(seat).total() - self.hand_before(seat).total();
        self.require(report, won == stolen, || {
            format!("Watch Patrol: took {won} of {stolen}")
        });
    }

    /// Spots for the Turncoat's own piece of `rank`: empty corners (or the taken one) at own roads, when the supply has
    /// the piece and a beacon is allowed.
    fn turncoat_spots(&self, taken: CornerId, rank: u8) -> Vec<CornerId> {
        let seat = self.step.seat;
        let before = self.before();
        let supply = on_board(before, seat, rank) < WATCHFIRES_PER_RANK;
        let allowed =
            rank < MAX_WATCHFIRE_RANK || level(self.old, seat, Track::Lamplighters) >= PERK_LEVEL;
        if !supply || !allowed {
            return Vec::new();
        }
        before
            .corner_ids()
            .filter(|corner| *corner == taken || empty_corner(before, *corner))
            .filter(|corner| touches_own_road(before, seat, *corner))
            .collect()
    }

    fn check_turncoat(&self, report: &mut Report, taken: CornerId, placed: Option<CornerId>) {
        let seat = self.step.seat;
        let Some(enemy) = self
            .before()
            .watchfire(taken)
            .filter(|fire| fire.seat != seat)
        else {
            self.fail(report, format!("Turncoat on {taken:?}, no enemy watchfire"));
            return;
        };
        let spots = self.turncoat_spots(taken, enemy.rank);
        match placed {
            None => self.require(report, spots.is_empty(), || {
                format!("Turncoat placed nothing though {spots:?} are free")
            }),
            Some(corner) => {
                self.require(report, spots.contains(&corner), || {
                    format!("Turncoat placed at {corner:?}, spots {spots:?}")
                });
                let piece = self.after().watchfire(corner);
                self.require(
                    report,
                    piece
                        == Some(Watchfire {
                            seat,
                            rank: enemy.rank,
                            lit: false,
                            ready: false,
                        }),
                    || format!("Turncoat's piece is {piece:?}"),
                );
            }
        }
        if placed != Some(taken) {
            self.require(report, self.after().watchfire(taken).is_none(), || {
                "Turncoat left the enemy watchfire".into()
            });
        }
    }

    fn check_envoy_removal(&self, report: &mut Report, edge: EdgeId) {
        let owner = open_road(self.before(), edge);
        self.require(report, owner.is_some(), || {
            format!("Envoy removed {edge:?}, not an open road")
        });
        self.require(report, self.after().road(edge).is_none(), || {
            "Envoy left the road".into()
        });
    }

    fn check_envoy_move(&self, report: &mut Report, from: EdgeId, to: EdgeId) {
        let seat = self.step.seat;
        let before = self.before();
        self.require(report, open_road(before, from) == Some(seat), || {
            format!("Envoy moved {from:?}, not an own open road")
        });
        self.require(
            report,
            road_site(before, to) && road_connects(before, seat, to, Some(from)),
            || format!("Envoy moved a road to {to:?}, not a connected free land edge"),
        );
        let after = self.after();
        self.require(
            report,
            after.road(from).is_none() && after.road(to) == Some(seat),
            || "Envoy move not on the board".into(),
        );
    }

    fn check_whisper(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let before = self.before();
        let enemy = before.watchfire(corner).filter(|fire| fire.seat != seat);
        self.require(
            report,
            enemy.is_some() && touches_own_road(before, seat, corner),
            || format!("Whisper on {corner:?}: {enemy:?}"),
        );
        self.require(report, self.after().watchfire(corner).is_none(), || {
            "Whisper left the watchfire".into()
        });
        if let Some(enemy) = enemy {
            self.check_displacement(report, enemy, corner, None);
        }
    }

    /// A displaced watchfire goes to the only free corner its owner's roads reach from `from`, waits for its owner's
    /// choice among several, or is lost without one. `vacated` is the corner a moving watchfire left.
    fn check_displacement(
        &self,
        report: &mut Report,
        enemy: Watchfire,
        from: CornerId,
        vacated: Option<CornerId>,
    ) {
        let landed = events_of(self.step.events, |event| match event {
            Event::WatchfireDisplaced {
                seat,
                from: displaced,
                to,
            } if *seat == enemy.seat && *displaced == from => Some(*to),
            _ => None,
        });
        let spots = relocation_spots(self.before(), enemy.seat, from, vacated);
        if let Phase::Displaced {
            seat, watchfire, ..
        } = self.step.game.phase()
        {
            self.require(
                report,
                *seat == enemy.seat && *watchfire == enemy && landed.is_empty() && spots.len() > 1,
                || {
                    format!(
                        "displaced {enemy:?} waits as {:?}, reachable {spots:?}",
                        self.step.game.phase()
                    )
                },
            );
            return;
        }
        match landed.as_slice() {
            [Some(to)] => {
                self.require(
                    report,
                    spots.len() == 1
                        && spots.contains(to)
                        && self.after().watchfire(*to) == Some(enemy),
                    || {
                        format!(
                            "displaced {enemy:?} landed at {to:?} as {:?}, reachable {spots:?}",
                            self.after().watchfire(*to)
                        )
                    },
                );
            }
            [None] => self.require(report, spots.is_empty(), || {
                format!("displaced {enemy:?} lost, reachable {spots:?}")
            }),
            _ => self.fail(
                report,
                format!("displacement of {enemy:?} reported as {landed:?}"),
            ),
        }
    }

    fn check_sapper(&self, report: &mut Report) {
        let seat = self.step.seat;
        let points = public_points(&self.old_view, seat);
        for other in (0..self.seats).filter(|other| *other != seat) {
            let hit = public_points(&self.old_view, other) >= points;
            let expected = if hit {
                self.hand_before(other).total() / 2
            } else {
                0
            };
            self.expect_transfer(report, other, expected, "Sapper");
        }
        self.expect_hand_change(report, seat, [0; 8], "Sapper");
    }

    fn check_lookout(&self, report: &mut Report, target: Seat) {
        let seat = self.step.seat;
        let before = progress_hand(self.old, target);
        let after = progress_hand(self.new, target);
        self.require(
            report,
            target != seat && before.len() == after.len() + 1,
            || {
                format!(
                    "Lookout on {target}: {} cards before, {} after",
                    before.len(),
                    after.len()
                )
            },
        );
        let mut left = before.clone();
        for card in &after {
            if let Some(position) = left.iter().position(|held| held == card) {
                left.remove(position);
            }
        }
        let mut own = progress_hand(self.old, seat);
        if let Some(position) = own.iter().position(|card| *card == ProgressCard::Lookout) {
            own.remove(position);
        }
        own.extend(left);
        let mut expected = own;
        let mut actual = progress_hand(self.new, seat);
        expected.sort_by_key(|card| format!("{card:?}"));
        actual.sort_by_key(|card| format!("{card:?}"));
        self.require(report, expected == actual, || {
            format!("Lookout hand {actual:?}, expected {expected:?}")
        });
    }

    fn check_muster(&self, report: &mut Report) {
        let seat = self.step.seat;
        for (corner, before) in watchfires_of(self.before(), seat) {
            let after = self.after().watchfire(corner);
            let expected = if before.lit {
                before
            } else {
                Watchfire {
                    lit: true,
                    ready: false,
                    ..before
                }
            };
            self.require(report, after == Some(expected), || {
                format!("Muster left {after:?} at {corner:?}")
            });
        }
    }

    fn check_banquet(&self, report: &mut Report) {
        let seat = self.step.seat;
        let points = public_points(&self.old_view, seat);
        let mut own = [0; 8];
        for other in (0..self.seats).filter(|other| *other != seat) {
            let gives = public_points(&self.old_view, other) > points;
            let count = if gives {
                self.hand_before(other).total().min(2)
            } else {
                0
            };
            own = add(own, self.expect_transfer(report, other, count, "Banquet"));
        }
        self.expect_hand_change(report, seat, own, "Banquet");
    }

    fn check_swap_chips(&self, report: &mut Report, first: TileId, second: TileId) {
        let number = |board: &Board, tile: TileId| board.tile(tile).expect("tile").number;
        let (a, b) = (number(self.before(), first), number(self.before(), second));
        let movable = |value: Option<u8>| value.is_some_and(|value| !FIXED_CHIPS.contains(&value));
        self.require(report, movable(a) && movable(b) && a != b, || {
            format!("swapped chips {a:?} and {b:?}")
        });
        self.require(
            report,
            number(self.after(), first) == b && number(self.after(), second) == a,
            || "chips not swapped".into(),
        );
    }

    fn check_harvest(&self, report: &mut Report, resource: Resource) {
        let seat = self.step.seat;
        let before = self.before();
        let tiles = before
            .tile_ids()
            .filter(|tile| *tile != before.robber())
            .filter(|tile| {
                let data = before.tile(*tile).expect("tile");
                data.resource == Some(resource)
                    && data
                        .corners
                        .iter()
                        .any(|corner| own_building(before, seat, *corner))
            })
            .count() as u8;
        let amount = (tiles * HARVEST_PER_TILE).min(self.old.bank.get(resource));
        self.expect_hand_change(
            report,
            seat,
            resource_change(ResourceCounts::single(resource, amount), 1),
            "harvest card",
        );
    }

    fn check_beams(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let before = self.before().building(corner);
        self.require(
            report,
            before.is_some_and(|building| {
                building.seat == seat && building.kind == BuildingKind::Settlement
            }),
            || format!("Raise the Beams on {before:?}"),
        );
        let after = self.after().building(corner);
        self.require(
            report,
            after.is_some_and(|building| building.kind == BuildingKind::City),
            || "no city raised".into(),
        );
        self.expect_hand_change(
            report,
            seat,
            resource_change(resources(0, 0, 0, 1, 2), -1),
            "Raise the Beams",
        );
    }

    fn check_forge_hands(&self, report: &mut Report, corners: &[ProgressTarget]) {
        let seat = self.step.seat;
        let corners: Vec<CornerId> = corners
            .iter()
            .filter_map(|target| match target {
                ProgressTarget::Corner { corner } => Some(*corner),
                _ => None,
            })
            .collect();
        let distinct: BTreeSet<&CornerId> = corners.iter().collect();
        self.require(
            report,
            (1..=2).contains(&corners.len()) && distinct.len() == corners.len(),
            || format!("Forge Hands on {corners:?}"),
        );
        let mut ranks: Vec<u8> = (1..=MAX_WATCHFIRE_RANK)
            .map(|rank| on_board(self.before(), seat, rank))
            .collect();
        for corner in &corners {
            let before = self.before().watchfire(*corner);
            let Some(before) = before.filter(|fire| fire.seat == seat) else {
                self.fail(
                    report,
                    format!("Forge Hands on {corner:?}, not an own watchfire"),
                );
                continue;
            };
            let rank = before.rank + 1;
            let allowed = rank < MAX_WATCHFIRE_RANK
                || (rank == MAX_WATCHFIRE_RANK
                    && level(self.old, seat, Track::Lamplighters) >= PERK_LEVEL);
            let supply = ranks
                .get(usize::from(rank) - 1)
                .is_some_and(|count| *count < WATCHFIRES_PER_RANK);
            self.require(report, allowed && supply, || {
                format!("Forge Hands raised {before:?} beyond the rules")
            });
            if let Some(count) = ranks.get_mut(usize::from(rank) - 1) {
                *count += 1;
            }
            ranks[usize::from(before.rank) - 1] -= 1;
            let after = self.after().watchfire(*corner);
            self.require(report, after == Some(Watchfire { rank, ..before }), || {
                format!("Forge Hands left {after:?}")
            });
        }
    }

    fn check_wall(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let before = self.before();
        let city = cities(before, seat).contains(&corner);
        let walls = cities(before, seat)
            .iter()
            .filter(|city| before.wall(**city))
            .count() as u8;
        self.require(
            report,
            city && !before.wall(corner) && walls < MAX_WALLS,
            || format!("wall at {corner:?}: own city {city}, walls {walls}"),
        );
        self.require(report, self.after().wall(corner), || "wall missing".into());
    }

    fn check_promotion(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let Some(before) = self
            .before()
            .watchfire(corner)
            .filter(|fire| fire.seat == seat)
        else {
            self.fail(report, format!("raised {corner:?}, not an own watchfire"));
            return;
        };
        let rank = before.rank + 1;
        let allowed = rank < MAX_WATCHFIRE_RANK
            || (rank == MAX_WATCHFIRE_RANK
                && level(self.old, seat, Track::Lamplighters) >= PERK_LEVEL);
        self.require(
            report,
            allowed && on_board(self.before(), seat, rank) < WATCHFIRES_PER_RANK,
            || format!("watchfire raised to rank {rank} beyond the rules"),
        );
        let after = self.after().watchfire(corner);
        self.require(report, after == Some(Watchfire { rank, ..before }), || {
            format!("raised watchfire is {after:?}")
        });
    }

    /// Level N costs N of the track's commodity (less the Hoist's one), needs a city; level 4 first, or level 5 over a
    /// holder below 5, takes the landmark.
    fn check_track_raise(&self, report: &mut Report, track: Track, discount: u8) {
        let seat = self.step.seat;
        let old_level = level(self.old, seat, track);
        let new_level = level(self.new, seat, track);
        self.require(
            report,
            old_level < MAX_TRACK_LEVEL && new_level == old_level + 1,
            || format!("{track:?} from {old_level} to {new_level}"),
        );
        self.require(report, !cities(self.before(), seat).is_empty(), || {
            format!("{track:?} raised without a city")
        });
        let cost = (old_level + 1).saturating_sub(discount);
        let expected = commodity_change(CommodityCounts::single(track_commodity(track), cost), -1);
        self.expect_hand_change(report, seat, expected, "track raise");
        let holder = |state: &Snapshot| {
            state
                .tide
                .as_ref()
                .and_then(|tide| tide.landmarks[track.index()])
                .map(|landmark| landmark.seat)
        };
        let (was, is) = (holder(self.old), holder(self.new));
        let expected = match was {
            None if new_level >= LANDMARK_LEVEL => Some(seat),
            Some(other)
                if other != seat
                    && new_level == MAX_TRACK_LEVEL
                    && level(self.old, other, track) < MAX_TRACK_LEVEL =>
            {
                Some(seat)
            }
            other => other,
        };
        self.require(report, is == expected, || {
            format!("{track:?} landmark held by {is:?}, expected {expected:?} (was {was:?})")
        });
    }

    fn check_place_landmark(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let Phase::PlaceLandmark {
            seat: chooser,
            track,
            ..
        } = self.step.before.phase()
        else {
            self.fail(report, "landmark placed outside PlaceLandmark".into());
            return;
        };
        self.require(
            report,
            *chooser == seat && free_cities(self.before(), self.old, seat).contains(&corner),
            || format!("landmark at {corner:?} by {seat}, not a free own city"),
        );
        let landmark = self
            .new
            .tide
            .as_ref()
            .and_then(|tide| tide.landmarks[track.index()]);
        self.require(
            report,
            landmark
                .is_some_and(|landmark| landmark.seat == seat && landmark.corner == Some(corner)),
            || format!("{track:?} landmark is {landmark:?}"),
        );
    }

    /// Landmarks stand on cities of their holder, one per city, held by a seat at level 4 or more; a held landmark
    /// waits without a city only while its holder has no free city (or is choosing one).
    fn check_landmarks(&self, report: &mut Report) {
        let Some(tide) = &self.new.tide else {
            return;
        };
        let board = self.after();
        let corners = landmark_corners(self.new);
        let distinct: BTreeSet<&CornerId> = corners.iter().collect();
        self.require(report, distinct.len() == corners.len(), || {
            format!("two landmarks on one city: {corners:?}")
        });
        for track in Track::ALL {
            let Some(landmark) = tide.landmarks[track.index()] else {
                continue;
            };
            self.require(
                report,
                level(self.new, landmark.seat, track) >= LANDMARK_LEVEL,
                || {
                    format!(
                        "{track:?} landmark of seat {} below level {LANDMARK_LEVEL}",
                        landmark.seat
                    )
                },
            );
            match landmark.corner {
                Some(corner) => self.require(
                    report,
                    cities(board, landmark.seat).contains(&corner),
                    || {
                        format!(
                            "{track:?} landmark at {corner:?} on {:?}",
                            board.building(corner)
                        )
                    },
                ),
                None => {
                    let choosing = matches!(self.step.game.phase(), Phase::PlaceLandmark { track: choosing, .. } if *choosing == track);
                    let free = free_cities(board, self.new, landmark.seat);
                    self.require(report, choosing || free.is_empty(), || {
                        format!(
                            "{track:?} landmark waits though seat {} has free cities {free:?}",
                            landmark.seat
                        )
                    });
                }
            }
        }
    }

    /// Before the first arrival the robber never leaves its tile.
    fn check_calm(&self, report: &mut Report) {
        let calm = self
            .old
            .tide
            .as_ref()
            .is_some_and(|tide| tide.arrivals == 0)
            && self
                .new
                .tide
                .as_ref()
                .is_some_and(|tide| tide.arrivals == 0);
        if !calm {
            return;
        }
        self.require(
            report,
            self.before().robber() == self.after().robber(),
            || "robber moved on a calm sea".into(),
        );
        let phase = self.step.game.phase();
        self.require(
            report,
            !matches!(phase, Phase::MoveRobber { .. } | Phase::Steal { .. }),
            || format!("{phase:?} on a calm sea"),
        );
    }

    /// Mist tiles show nothing of what they hold, in the game and in every view.
    fn check_uncharted_hidden(&self, report: &mut Report) {
        let game = self.step.game;
        let any_mist = game
            .board()
            .tile_ids()
            .any(|tile| tile_kind(game.board(), tile) == TileKind::Uncharted);
        if !any_mist {
            return;
        }
        let mut boards = vec![game.board(), &self.new_view.board];
        boards.extend(self.seat_views().iter().map(|view| &view.board));
        for board in boards {
            for tile in board.tile_ids() {
                let data = board.tile(tile).expect("tile");
                if data.kind == TileKind::Uncharted {
                    self.require(
                        report,
                        data.resource.is_none() && data.number.is_none(),
                        || format!("mist tile {tile:?} shows {data:?}"),
                    );
                }
            }
        }
        let left = self.new_view.uncharted_left as usize;
        self.require(report, left == self.new.uncharted_left, || {
            format!(
                "view says {left} mist tiles left, stack holds {}",
                self.new.uncharted_left
            )
        });
    }

    fn check_corsair(&self, report: &mut Report, tile: TileId, victim: Option<Seat>) {
        let seat = self.step.seat;
        let before = self.before();
        self.require(
            report,
            tile_kind(before, tile) == TileKind::Sea && Some(tile) != before.corsair(),
            || format!("corsair to {tile:?}, a {:?} tile", tile_kind(before, tile)),
        );
        self.require(report, self.after().corsair() == Some(tile), || {
            "corsair did not move".into()
        });
        let then_steal = matches!(
            self.step.before.phase(),
            Phase::MoveRobber {
                then_steal: true,
                ..
            }
        );
        let mut victims: Vec<Seat> = edges_around(before, tile)
            .into_iter()
            .filter_map(|edge| before.ship(edge))
            .filter(|other| *other != seat && self.hand_before(*other).total() > 0)
            .collect();
        victims.sort_unstable();
        victims.dedup();
        let shelter = self.old_view.rules.newcomer_shelter;
        match victim {
            Some(victim) => self.require(report, then_steal && victims.contains(&victim), || {
                format!("corsair robbed {victim}, victims {victims:?}")
            }),
            None => self.require(report, !then_steal || victims.is_empty() || shelter, || {
                format!("corsair robbed nobody, victims {victims:?}")
            }),
        }
        for other in 0..self.seats {
            let lost = i64::from(self.hand_before(other).total())
                - i64::from(self.hand_after(other).total());
            let expected = match victim {
                Some(robbed) if robbed == other => 1,
                Some(_) if other == seat => -1,
                _ => 0,
            };
            self.require(report, lost == expected, || {
                format!("corsair: seat {other} lost {lost}, expected {expected}")
            });
        }
    }

    /// After every action each mist tile with a road or ship on an edge is charted, in id order, for the actor; a
    /// resource tile pays the finder one card while the bank has one, and a ship left without sea goes home.
    fn check_charting(&self, report: &mut Report) {
        let before = self.before();
        let after = self.after();
        let reached: Vec<TileId> = before
            .tile_ids()
            .filter(|tile| tile_kind(before, *tile) == TileKind::Uncharted)
            .filter(|tile| {
                edges_around(after, *tile)
                    .iter()
                    .any(|edge| after.road(*edge).is_some() || after.ship(*edge).is_some())
            })
            .collect();
        let charted: Vec<&Event> = events_of(self.step.events, |event| {
            matches!(event, Event::TileCharted { .. }).then_some(event)
        });
        let tiles: Vec<TileId> = events_of(self.step.events, |event| match event {
            Event::TileCharted { tile, .. } => Some(*tile),
            _ => None,
        });
        let in_order = tiles.windows(2).all(|pair| pair[0] < pair[1]);
        let were_mist = tiles
            .iter()
            .all(|tile| tile_kind(before, *tile) == TileKind::Uncharted);
        // A ship stranded by an earlier chart of the same action may have left a later charted tile.
        let all_reached = reached.iter().all(|tile| tiles.contains(tile));
        self.require(report, in_order && were_mist && all_reached, || {
            format!("charted {tiles:?}, reached {reached:?}")
        });
        for event in charted {
            let Event::TileCharted {
                tile,
                kind,
                resource,
                number,
                finder,
                harvest,
            } = *event
            else {
                continue;
            };
            let data = after.tile(tile).expect("tile");
            self.require(report, data.kind == kind && data.resource == resource && data.number == number, || {
                format!("charted {tile:?} as {kind:?} {resource:?} {number:?}, board shows {data:?}")
            });
            self.require(
                report,
                matches!(kind, TileKind::Land | TileKind::Sea),
                || format!("mist turned into {kind:?}"),
            );
            self.require(
                report,
                (kind == TileKind::Land && resource.is_some()) == number.is_some(),
                || format!("charted {tile:?}: number {number:?} for {resource:?}"),
            );
            self.require(report, finder == self.step.seat, || {
                format!("finder {finder}, actor {}", self.step.seat)
            });
            // An unpaid harvest needs an empty bank: nothing later in the action pays the bank.
            let paid_right = match (resource, harvest) {
                (Some(resource), Some(harvest)) => resource == harvest,
                (Some(resource), None) => self.new.bank.get(resource) == 0,
                (None, harvest) => harvest.is_none(),
            };
            self.require(report, paid_right, || {
                format!("charted {resource:?} paid {harvest:?}")
            });
        }
        for tile in before
            .tile_ids()
            .filter(|tile| tile_kind(after, *tile) == TileKind::Uncharted)
        {
            let touched = edges_around(after, tile)
                .iter()
                .any(|edge| after.road(*edge).is_some() || after.ship(*edge).is_some());
            self.require(report, !touched, || {
                format!("mist tile {tile:?} has a piece beside it but stays uncharted")
            });
        }
        let expected_left = self.old.uncharted_left.saturating_sub(tiles.len());
        self.require(report, self.new.uncharted_left == expected_left, || {
            format!(
                "{} charted, stack {} to {}",
                tiles.len(),
                self.old.uncharted_left,
                self.new.uncharted_left
            )
        });
    }

    /// The step's roll: the event die (draws, the tide), then production or the 7, with what follows.
    fn check_roll(&self, checker: &Checker, report: &mut Report) {
        let rolled = events_of(self.step.events, |event| match event {
            Event::DiceRolled { first, second, .. } => Some((*first, *second)),
            _ => None,
        });
        let resumed_total = match (self.step.action, self.step.before.phase()) {
            (Action::FloodCity { .. }, Phase::Flooding { total, .. })
            | (Action::ChooseProgressDeck { .. }, Phase::ChooseProgressDeck { total, .. }) => {
                Some(*total)
            }
            _ => None,
        };
        let total = match (rolled.as_slice(), resumed_total) {
            ([(first, second)], _) => {
                self.check_event_die(checker, report, *first, first + second);
                first + second
            }
            ([], Some(total)) => total,
            _ => return,
        };
        let waiting = matches!(
            self.step.game.phase(),
            Phase::Flooding { .. } | Phase::ChooseProgressDeck { .. }
        );
        if waiting {
            let produced = self
                .step
                .events
                .iter()
                .any(|event| matches!(event, Event::ResourcesProduced { .. }));
            self.require(report, !produced, || {
                "production before the tide's choices".into()
            });
            return;
        }
        if total == 7 {
            self.check_seven(report);
        } else {
            self.check_production(checker, report, total);
        }
    }

    fn check_production(&self, checker: &Checker, report: &mut Report, total: u8) {
        let commodity_bank = self
            .old
            .tide
            .as_ref()
            .map_or(CommodityCounts::EMPTY, |tide| tide.commodity_bank);
        // Floods in this step resolve before production, so the board after the step is the one that produces.
        let expected = expected_production(
            self.after(),
            checker.tide_mode,
            self.old.bank,
            commodity_bank,
            total,
            self.seats,
        );
        let mut paid_resources = vec![false; usize::from(self.seats)];
        for seat in 0..self.seats {
            let paid = events_of(self.step.events, |event| match event {
                Event::ResourcesProduced {
                    seat: paid,
                    resources,
                    commodities,
                } if *paid == seat => Some(Hand {
                    resources: *resources,
                    commodities: *commodities,
                }),
                _ => None,
            });
            let paid = paid.first().copied().unwrap_or_default();
            paid_resources[usize::from(seat)] = !paid.resources.is_empty();
            let wanted = expected[usize::from(seat)];
            self.require(report, paid == wanted, || {
                format!("roll {total}: seat {seat} paid {paid:?}, expected {wanted:?}")
            });
            let change = add(
                resource_change(wanted.resources, 1),
                commodity_change(wanted.commodities, 1),
            );
            self.expect_hand_change(report, seat, change, "production");
        }
        let mut owed = lode_owed(self.after(), total, self.seats);
        for seat in 0..self.seats {
            let foundry = level(self.new, seat, Track::Foundry) >= PERK_LEVEL;
            let builds = self.after().buildings_of(seat).next().is_some();
            if foundry && builds && !paid_resources[usize::from(seat)] {
                owed[usize::from(seat)] += 1;
            }
        }
        let current = self.step.game.current_seat();
        let order: Vec<(Seat, u8)> = (0..self.seats)
            .map(|offset| (current + offset) % self.seats)
            .map(|seat| (seat, owed[usize::from(seat)]))
            .filter(|(_, cards)| *cards > 0)
            .collect();
        let phase = self.step.game.phase();
        let bank_after = self.new.bank;
        match phase {
            Phase::ChooseLode { owed } => {
                let actual: Vec<(Seat, u8)> =
                    owed.iter().map(|entry| (entry.seat, entry.cards)).collect();
                self.require(report, actual == order, || {
                    format!("lode owed {actual:?}, expected {order:?}")
                });
            }
            Phase::Main | Phase::Finished { .. } => {
                self.require(report, order.is_empty() || bank_after.is_empty(), || {
                    format!("roll {total} went to {phase:?}, lode owed {order:?}")
                })
            }
            other => self.fail(report, format!("roll {total} went to {other:?}")),
        }
    }

    fn check_seven(&self, report: &mut Report) {
        let board = self.after();
        let expected: Vec<(Seat, u8)> = (0..self.seats)
            .filter_map(|seat| {
                let walls = cities(board, seat)
                    .iter()
                    .filter(|city| board.wall(**city))
                    .count() as u32;
                let held = self.hand_before(seat).total();
                (held > DISCARD_ABOVE_CARDS + WALL_DISCARD_BONUS * walls)
                    .then_some((seat, (held / 2) as u8))
            })
            .collect();
        let phase = self.step.game.phase();
        let calm = self
            .new
            .tide
            .as_ref()
            .is_some_and(|tide| tide.arrivals == 0);
        match phase {
            Phase::Discard { owed } => {
                let actual: Vec<(Seat, u8)> =
                    owed.iter().map(|entry| (entry.seat, entry.cards)).collect();
                self.require(report, actual == expected, || {
                    format!("seven discards {actual:?}, expected {expected:?}")
                });
            }
            Phase::Main => self.require(report, expected.is_empty() && calm, || {
                format!("seven went to Main, discards {expected:?}, calm {calm}")
            }),
            Phase::MoveRobber { .. } => self.require(report, expected.is_empty() && !calm, || {
                format!("seven moved the robber, discards {expected:?}, calm {calm}")
            }),
            Phase::Finished { .. } => {}
            other => self.fail(report, format!("seven went to {other:?}")),
        }
    }

    /// The event die: a track face draws for each seat whose level passes the red die, from the roller on; a tide face
    /// raises the gauge, and at the peak the tide tests the cities.
    fn check_event_die(&self, checker: &Checker, report: &mut Report, red: u8, total: u8) {
        let faces = events_of(self.step.events, |event| match event {
            Event::EventDieRolled { face, .. } => Some(*face),
            _ => None,
        });
        if !checker.tide_mode {
            self.require(report, faces.is_empty(), || {
                "event die in a classic game".into()
            });
            return;
        }
        let [face] = faces.as_slice() else {
            self.fail(report, format!("event dice {faces:?}"));
            return;
        };
        match face.track() {
            Some(track) => self.check_track_draws(report, track, red),
            None => self.check_tide(report, total),
        }
    }

    fn check_track_draws(&self, report: &mut Report, track: Track, red: u8) {
        let current = self.step.before.current_seat();
        let mut deck_left: Vec<ProgressCard> = deck(self.old, track).to_vec();
        let mut expected = Vec::new();
        for seat in (0..self.seats).map(|offset| (current + offset) % self.seats) {
            let level = level(self.old, seat, track);
            if level == 0 || red > level + 1 {
                continue;
            }
            let limit = if seat == current {
                PROGRESS_HAND_LIMIT_OWN_TURN
            } else {
                PROGRESS_HAND_LIMIT
            };
            if progress_hand(self.old, seat).len() >= limit {
                continue;
            }
            let Some(card) = deck_left.pop() else {
                continue;
            };
            expected.push((seat, track, Some(card)));
        }
        let drawn = events_of(self.step.events, |event| match event {
            Event::ProgressCardDrawn { seat, track, card } => Some((*seat, *track, *card)),
            _ => None,
        });
        self.require(report, drawn == expected, || {
            format!("{track:?} face with red {red}: drew {drawn:?}, expected {expected:?}")
        });
    }

    fn check_tide(&self, report: &mut Report, total: u8) {
        let Some(old_tide) = &self.old.tide else {
            return;
        };
        let gauge = old_tide.gauge + 1;
        let rose = events_of(self.step.events, |event| match event {
            Event::TideRose { gauge } => Some(*gauge),
            _ => None,
        });
        self.require(report, rose == vec![gauge], || {
            format!("tide rose {rose:?}, expected to {gauge}")
        });
        let arrived = events_of(self.step.events, |event| match event {
            Event::TideArrived {
                strength,
                defence,
                held,
            } => Some((*strength, defence.clone(), *held)),
            _ => None,
        });
        if gauge < TIDE_PEAK {
            self.require(report, arrived.is_empty(), || {
                "tide arrived below its peak".into()
            });
            return;
        }
        let before = self.before();
        let strength: u8 = (0..self.seats)
            .map(|seat| cities(before, seat).len() as u8)
            .sum();
        let defence = defence(before, self.seats);
        let held = defence.iter().map(|rank| u32::from(*rank)).sum::<u32>() >= u32::from(strength);
        self.require(report, arrived == vec![(strength, defence.clone(), held)], || {
            format!("tide arrived as {arrived:?}, expected strength {strength} defence {defence:?} held {held}")
        });
        let new_tide = self.new.tide.as_ref().expect("tide");
        self.require(
            report,
            new_tide.gauge == 0 && new_tide.arrivals == old_tide.arrivals + 1,
            || {
                format!(
                    "after the arrival gauge {} arrivals {}",
                    new_tide.gauge, new_tide.arrivals
                )
            },
        );
        let lit: Vec<CornerId> = self
            .after()
            .watchfires()
            .filter(|(_, fire)| fire.lit)
            .map(|(corner, _)| corner)
            .collect();
        self.require(report, lit.is_empty(), || {
            format!("watchfires still lit after the tide: {lit:?}")
        });
        if held {
            self.check_held_tide(report, &defence);
        } else {
            self.check_breach(report, &defence, total);
        }
    }

    fn check_held_tide(&self, report: &mut Report, defence: &[u8]) {
        let top = defence.iter().copied().max().unwrap_or(0);
        let leaders: Vec<Seat> = (0..self.seats)
            .filter(|seat| top > 0 && defence[usize::from(*seat)] == top)
            .collect();
        let marks = events_of(self.step.events, |event| match event {
            Event::KeepersMarkTaken { seat } => Some(*seat),
            _ => None,
        });
        let expected_marks = if leaders.len() == 1 {
            leaders.clone()
        } else {
            Vec::new()
        };
        self.require(report, marks == expected_marks, || {
            format!("Keeper's marks {marks:?}, leaders {leaders:?}")
        });
        if leaders.len() < 2 {
            return;
        }
        let current = self.step.before.current_seat();
        let any_deck = Track::ALL
            .iter()
            .any(|track| !deck(self.old, *track).is_empty());
        let drawers: Vec<Seat> = (0..self.seats)
            .map(|offset| (current + offset) % self.seats)
            .filter(|seat| leaders.contains(seat))
            .filter(|seat| {
                let limit = if *seat == current {
                    PROGRESS_HAND_LIMIT_OWN_TURN
                } else {
                    PROGRESS_HAND_LIMIT
                };
                progress_hand(self.old, *seat).len() < limit
            })
            .filter(|_| any_deck)
            .collect();
        let phase = self.step.game.phase();
        match phase {
            Phase::ChooseProgressDeck { owed, .. } => {
                self.require(report, *owed == drawers, || {
                    format!("deck choices {owed:?}, expected {drawers:?}")
                })
            }
            _ => self.require(report, drawers.is_empty(), || {
                format!("tied keepers {drawers:?} choose nothing ({phase:?})")
            }),
        }
    }

    fn check_breach(&self, report: &mut Report, defence: &[u8], total: u8) {
        let before = self.before();
        let current = self.step.before.current_seat();
        let exposed: Vec<(Seat, Vec<CornerId>)> = (0..self.seats)
            .map(|offset| (current + offset) % self.seats)
            .map(|seat| (seat, free_cities(before, self.old, seat)))
            .filter(|(_, cities)| !cities.is_empty())
            .collect();
        let Some(lowest) = exposed
            .iter()
            .map(|(seat, _)| defence[usize::from(*seat)])
            .min()
        else {
            return;
        };
        let mut automatic = Vec::new();
        let mut choosing = Vec::new();
        for (seat, cities) in exposed
            .into_iter()
            .filter(|(seat, _)| defence[usize::from(*seat)] == lowest)
        {
            match cities.as_slice() {
                [only] => automatic.push((seat, *only)),
                _ => choosing.push(seat),
            }
        }
        let flooded = events_of(self.step.events, |event| match event {
            Event::CityFlooded { seat, corner, .. } => Some((*seat, *corner)),
            _ => None,
        });
        self.require(report, flooded == automatic, || {
            format!("tide flooded {flooded:?}, expected {automatic:?}")
        });
        for (seat, corner) in &automatic {
            self.check_flood(report, *seat, *corner);
        }
        let phase = self.step.game.phase();
        match phase {
            Phase::Flooding {
                owed,
                total: waiting,
            } => self.require(report, *owed == choosing && *waiting == total, || {
                format!("flooding {owed:?} for {waiting}, expected {choosing:?} for {total}")
            }),
            _ => self.require(report, choosing.is_empty(), || {
                format!("seats {choosing:?} owe a city but phase is {phase:?}")
            }),
        }
    }

    /// The city turns back into a settlement, or is removed when no settlement piece is left; its wall goes with it.
    fn check_flood(&self, report: &mut Report, seat: Seat, corner: CornerId) {
        let removed = self.old.players[usize::from(seat)].settlements_left == 0;
        let after = self.after().building(corner);
        let expected = (!removed).then_some(BuildingKind::Settlement);
        self.require(
            report,
            after.map(|building| building.kind) == expected
                && after.is_none_or(|building| building.seat == seat),
            || format!("flooded city at {corner:?} is {after:?}, expected {expected:?}"),
        );
        self.require(report, !self.after().wall(corner), || {
            format!("wall survived the flood at {corner:?}")
        });
    }

    fn check_flood_choice(&self, report: &mut Report, corner: CornerId) {
        let seat = self.step.seat;
        let Phase::Flooding { owed, .. } = self.step.before.phase() else {
            self.fail(report, "city flooded outside Flooding".into());
            return;
        };
        self.require(
            report,
            owed.contains(&seat) && free_cities(self.before(), self.old, seat).contains(&corner),
            || format!("seat {seat} flooded {corner:?}, owed {owed:?}"),
        );
        self.check_flood(report, seat, corner);
        let left: Vec<Seat> = owed
            .iter()
            .copied()
            .filter(|other| *other != seat)
            .collect();
        if let Phase::Flooding { owed: still, .. } = self.step.game.phase() {
            self.require(report, *still == left, || {
                format!("still flooding {still:?}, expected {left:?}")
            });
        } else {
            self.require(report, left.is_empty(), || {
                format!("flooding ended with {left:?} owing")
            });
        }
    }

    fn check_progress_discard(&self, report: &mut Report, card: ProgressCard) {
        let seat = self.step.seat;
        let before = progress_hand(self.old, seat);
        self.require(
            report,
            *self.step.before.phase() == Phase::DiscardProgress
                && before.contains(&card)
                && before.len() > PROGRESS_HAND_LIMIT,
            || {
                format!(
                    "discarded {card:?} from {before:?} in {:?}",
                    self.step.before.phase()
                )
            },
        );
        let after = progress_hand(self.new, seat);
        self.require(report, after.len() + 1 == before.len(), || {
            format!("discard left {after:?}")
        });
        let deck_after = deck(self.new, card.deck());
        self.require(report, deck_after.first() == Some(&card), || {
            format!("{card:?} not under its deck")
        });
        let ended = self
            .step
            .events
            .iter()
            .any(|event| matches!(event, Event::TurnEnded { .. }));
        self.require(
            report,
            ended == (after.len() <= PROGRESS_HAND_LIMIT),
            || format!("turn ended {ended} with {} cards", after.len()),
        );
    }

    fn check_deck_choice(&self, report: &mut Report, track: Track) {
        let seat = self.step.seat;
        let Phase::ChooseProgressDeck { owed, .. } = self.step.before.phase() else {
            self.fail(report, "deck chosen outside ChooseProgressDeck".into());
            return;
        };
        self.require(report, owed.contains(&seat), || {
            format!("seat {seat} chose a deck, owed {owed:?}")
        });
        let top = deck(self.old, track).last().copied();
        let drawn = events_of(self.step.events, |event| match event {
            Event::ProgressCardDrawn {
                seat: drawer,
                track: from,
                card,
            } if *drawer == seat && *from == track => *card,
            _ => None,
        });
        self.require(
            report,
            top.is_some() && drawn == vec![top.expect("top")],
            || format!("drew {drawn:?}, deck top {top:?}"),
        );
    }

    /// Cards are conserved: every kind of the 54 is in a deck, a hand or among the revealed point cards, and each deck
    /// holds only its own track's cards.
    fn check_progress_cards(&self, report: &mut Report) {
        let mut counts = std::collections::BTreeMap::new();
        for track in Track::ALL {
            for card in deck(self.new, track) {
                self.require(report, card.deck() == track, || {
                    format!("{card:?} in the {track:?} deck")
                });
                *counts.entry(format!("{card:?}")).or_insert(0u8) += 1;
            }
        }
        for seat in 0..self.seats {
            let works = self.new.players[usize::from(seat)]
                .city_works
                .as_ref()
                .expect("works");
            for card in works.progress_cards.iter().chain(&works.point_cards) {
                *counts.entry(format!("{card:?}")).or_insert(0u8) += 1;
            }
        }
        for (card, copies) in ProgressCard::COMPOSITION {
            let found = counts.get(&format!("{card:?}")).copied().unwrap_or(0);
            self.require(report, found == copies, || {
                format!("{found} of {copies} {card:?} in play")
            });
        }
    }

    /// What other seats and spectators see of every event and view: no other seat's progress cards, no card taken
    /// from or given by a third seat, no stolen card.
    fn check_visibility(&self, report: &mut Report) {
        let viewers: Vec<Option<Seat>> = (0..self.seats).map(Some).chain([None]).collect();
        for event in self.step.events {
            for viewer in &viewers {
                self.check_event_seen(report, event, *viewer);
            }
        }
        let Some(tide) = &self.new.tide else {
            return;
        };
        let seat_views = self.seat_views();
        for viewer in &viewers {
            let view = viewer.map_or(&self.new_view, |seat| &seat_views[usize::from(seat)]);
            for seat in 0..self.seats {
                let works = self.new.players[usize::from(seat)]
                    .city_works
                    .as_ref()
                    .expect("works");
                let public = view.players[usize::from(seat)]
                    .city_works
                    .as_ref()
                    .expect("public works");
                self.require(
                    report,
                    usize::from(public.progress_card_count) == works.progress_cards.len()
                        && public.point_cards == works.point_cards,
                    || format!("seat {seat}'s public cards {public:?} for {viewer:?}"),
                );
            }
            let own = view.own.as_ref();
            match viewer {
                Some(seat) => {
                    let cards = own.and_then(|own| own.progress_cards.clone());
                    self.require(
                        report,
                        cards == Some(progress_hand(self.new, *seat)),
                        || format!("seat {seat} sees its hand as {cards:?}"),
                    );
                }
                None => self.require(report, own.is_none(), || {
                    "a spectator has an own view".into()
                }),
            }
            let decks = view.tide.as_ref().map(|tide| tide.progress_decks_left);
            let lengths = Track::ALL.map(|track| tide.progress_decks[track.index()].len() as u8);
            self.require(report, decks == Some(lengths), || {
                format!("deck sizes {decks:?}, expected {lengths:?}")
            });
        }
    }

    fn check_event_seen(&self, report: &mut Report, event: &Event, viewer: Option<Seat>) {
        let seen = event.visible_to(viewer);
        let involved = |seats: &[Seat]| viewer.is_some_and(|viewer| seats.contains(&viewer));
        let leak = match &seen {
            Event::ProgressCardDrawn {
                seat,
                card: Some(card),
                ..
            } => !involved(&[*seat]) && !card.is_point(),
            Event::ProgressCardDiscarded {
                seat,
                card: Some(_),
                ..
            } => !involved(&[*seat]),
            Event::CardsTaken {
                seat,
                from: Some(giver),
                resources,
                commodities,
            } => !involved(&[*seat, *giver]) && (!resources.is_empty() || !commodities.is_empty()),
            Event::ResourceStolen {
                thief,
                victim,
                resource,
                commodity,
            } => !involved(&[*thief, *victim]) && (resource.is_some() || commodity.is_some()),
            Event::DevelopmentCardBought {
                seat,
                card: Some(_),
            } => !involved(&[*seat]),
            _ => false,
        };
        self.require(report, !leak, || format!("{viewer:?} sees {seen:?}"));
        let redacted_too_much = match (event, &seen) {
            (
                Event::ProgressCardDrawn {
                    seat,
                    card: Some(_),
                    ..
                },
                Event::ProgressCardDrawn { card: None, .. },
            ) => involved(&[*seat]),
            (
                Event::CardsTaken {
                    seat,
                    from: Some(giver),
                    ..
                },
                hidden,
            ) => involved(&[*seat, *giver]) && hidden != event,
            _ => false,
        };
        self.require(report, !redacted_too_much, || {
            format!("{viewer:?} is denied its own {event:?}")
        });
    }

    fn check_awards(&self, report: &mut Report, lengths: &[u8]) {
        let board = self.after();
        let old_view = &self.old_view;
        let view = &self.new_view;
        let longest = expected_longest_road(old_view.longest_road, lengths);
        self.require(report, longest == view.longest_road, || {
            format!(
                "longest route {:?}, expected {longest:?} (lengths {lengths:?}, was {:?})",
                view.longest_road, old_view.longest_road
            )
        });
        if !view.rules.harbour_master {
            return;
        }
        let ports: Vec<u8> = (0..self.seats)
            .map(|seat| port_points(board, seat))
            .collect();
        let harbour = expected_harbour_master(old_view.harbour_master, &ports);
        self.require(report, harbour == view.harbour_master, || {
            format!(
                "harbour master {:?}, expected {harbour:?} (ports {ports:?})",
                view.harbour_master
            )
        });
    }
}

fn ship_settings(seats: u8, seed: u64) -> GameSettings {
    let scenarios = [
        Scenario::OuterReefs,
        Scenario::MistyReach,
        Scenario::ScatteredIsles,
    ];
    let scenario = scenarios[(seed % 3) as usize];
    GameSettings {
        seats,
        points_to_win: scenario.points_to_win(),
        seed,
        rules: rule_options(seed),
        scenario,
        ruleset: Ruleset::Classic,
    }
}

fn tide_settings(seats: u8, seed: u64) -> GameSettings {
    let ruleset = Ruleset::TideAndWatchfires;
    GameSettings {
        seats,
        points_to_win: ruleset.default_points_to_win(),
        seed,
        rules: rule_options(seed),
        scenario: Scenario::Classic,
        ruleset,
    }
}

/// Every other seed plays with every option on: the shelter changes steals, the harbour master meets the floods.
fn rule_options(seed: u64) -> RuleOptions {
    let on = seed % 2 == 1;
    RuleOptions {
        newcomer_shelter: on,
        even_dice: on,
        harbour_master: on,
    }
}

/// One game to check: seed, seats and bot difficulty.
type GamePick = (u64, u8, Difficulty);

fn run(
    settings: fn(u8, u64) -> GameSettings,
    games: &[GamePick],
    offer_probe_every: u32,
) -> Report {
    let mut report = Report::default();
    for (seed, seats, difficulty) in games {
        let settings = settings(*seats, *seed);
        let limit = if *difficulty == Difficulty::Random {
            4000
        } else {
            2000
        };
        let mut checker = Checker::new(&settings, offer_probe_every);
        play_checked(&settings, *difficulty, limit, &mut checker, &mut report);
    }
    report
}

/// Every seed in `seeds` at every seat count with both bots.
fn many(seeds: std::ops::Range<u64>, seat_counts: &[u8]) -> Vec<GamePick> {
    let mut games = Vec::new();
    for seed in seeds {
        for seats in seat_counts {
            games.push((seed, *seats, Difficulty::Heuristic));
            games.push((seed, *seats, Difficulty::Random));
        }
    }
    games
}

const SHIP_EVENTS: [&str; 8] = [
    "ShipBuilt",
    "ShipMoved",
    "ShipStranded",
    "TileCharted",
    "LandfallEarned",
    "CorsairMoved",
    "LodeChosen",
    "LongestRoadChanged",
];
const TIDE_EVENTS: [&str; 9] = [
    "TideArrived",
    "CityFlooded",
    "WatchfireBuilt",
    "WatchfireMoved",
    "WatchfireDisplaced",
    "RobberChased",
    "WallBuilt",
    "TrackRaised",
    "LandmarkChanged",
];
const PROGRESS_EVENTS: [&str; 5] = [
    "ProgressCardDrawn",
    "ProgressCardPlayed",
    "ProgressCardDiscarded",
    "CardsTaken",
    "PedlarMoved",
];
/// Offers and build sites are probed on a copy every this many actions in the gate.
const GATE_PROBE_EVERY: u32 = 20;

#[test]
fn every_move_of_a_few_ship_games_follows_the_rules() {
    // Picked for coverage: Misty Reach charts and strands ships, Scattered Isles has lodes and the corsair, the random
    // bot moves many ships.
    let games = [
        (4, 4, Difficulty::Heuristic),
        (5, 4, Difficulty::Heuristic),
        (3, 4, Difficulty::Heuristic),
        (8, 3, Difficulty::Random),
    ];
    run(ship_settings, &games, GATE_PROBE_EVERY).assert_clean(&SHIP_EVENTS);
}

#[test]
fn every_move_of_a_few_tide_games_follows_the_rules() {
    // Floods, landmarks and walls with the heuristic bot; watchfire moves, displacements and chases with the random
    // one; seed 1 floods the harbour master below its minimum.
    let games = [
        (6, 4, Difficulty::Heuristic),
        (3, 3, Difficulty::Random),
        (1, 4, Difficulty::Heuristic),
    ];
    run(tide_settings, &games, GATE_PROBE_EVERY).assert_clean(&TIDE_EVENTS);
}

#[test]
fn every_move_of_a_few_progress_card_games_follows_the_rules() {
    // Over 200 cards played, hand-limit discards and Pedlar moves.
    let games = [(6, 4, Difficulty::Random)];
    run(tide_settings, &games, GATE_PROBE_EVERY).assert_clean(&PROGRESS_EVENTS);
}

/// Run with `cargo test --release -p settler_island_bot --test expansion_move_checker -- --ignored --nocapture`.
#[test]
#[ignore = "fuzz, minutes in release: per-move check of many expansion games"]
fn every_move_of_many_expansion_games_follows_the_rules() {
    run(ship_settings, &many(0..60, &[3, 4]), 0).assert_clean(&SHIP_EVENTS);
    run(tide_settings, &many(0..60, &[3, 4]), 0).assert_clean(&TIDE_EVENTS);
    run(tide_settings, &many(0..10, &[5, 6]), 0).assert_clean(&PROGRESS_EVENTS);
    run(ship_settings, &many(0..10, &[3, 4]), 1).assert_clean(&SHIP_EVENTS);
    run(tide_settings, &many(0..10, &[3, 4]), 1).assert_clean(&TIDE_EVENTS);
}

/// Finds steps where the harbour master is overtaken by several tied seats at once.
#[derive(Default)]
struct TiedOvertakes {
    found: usize,
    still_held: Vec<String>,
}

impl MoveCheck for TiedOvertakes {
    fn after_move(&mut self, step: &Step, _report: &mut Report) {
        let holder = step.before.view(None).harbour_master;
        let board = step.game.board();
        let ports: Vec<u8> = (0..step.game.view(None).players.len() as Seat)
            .map(|seat| port_points(board, seat))
            .collect();
        let tied = harbour_master_tied_overtakers(holder, &ports);
        if tied.is_empty() {
            return;
        }
        self.found += 1;
        let now = step.game.view(None).harbour_master;
        if now.is_some() {
            self.still_held.push(format!(
                "{}: holder {holder:?} overtaken by tied {tied:?} (ports {ports:?}), award went to {now:?}",
                step.context
            ));
        }
    }
}

#[test]
fn a_harbour_master_overtaken_by_tied_seats_goes_to_nobody() {
    // Seed 53 at 4 seats: a flood leaves the holder at 3 port points while seats 0 and 1 hold 4 each.
    let settings = tide_settings(4, 53);
    let mut finder = TiedOvertakes::default();
    play_checked(
        &settings,
        Difficulty::Heuristic,
        2000,
        &mut finder,
        &mut Report::default(),
    );
    assert!(
        finder.found > 0,
        "the seed no longer reaches a tied overtake"
    );
    assert!(
        finder.still_held.is_empty(),
        "{}",
        finder.still_held.join("\n")
    );
}
