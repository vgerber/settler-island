//! Shared support of the per-move checkers: the seeded bot game loop, the problem report, the engine's private state
//! read through serde, and rule computations (trade routes, awards, port rates) written independently of the engine.
#![allow(dead_code)] // Each checker binary uses a different subset of these helpers.

use std::collections::{BTreeMap, BTreeSet};

use settler_island_bot::{bot_seed, create_bot, Bot, Difficulty};
use settler_island_game::{
    replay, Action, Board, BuildingKind, CommodityCounts, CornerId, DevelopmentCard, EdgeId, Event,
    Game, GameSettings, PlayerState, Port, RecordEntry, Resource, ResourceCounts, Seat, TideState,
};

pub const MIN_LONGEST_ROAD: u8 = 5;
pub const AWARD_POINTS: u8 = 2;
pub const MIN_HARBOUR_POINTS: u8 = 3;

/// The engine's private state, read through its serde form.
pub struct Snapshot {
    pub players: Vec<PlayerState>,
    pub bank: ResourceCounts,
    pub deck: Vec<DevelopmentCard>,
    pub tide: Option<TideState>,
    /// Tiles left in the hidden stack of the mist.
    pub uncharted_left: usize,
}

/// The fields of the stored game the checkers read; the board is skipped, it has public accessors.
#[derive(serde::Deserialize)]
struct StoredGame {
    players: Vec<PlayerState>,
    bank: ResourceCounts,
    deck: Vec<DevelopmentCard>,
    #[serde(default)]
    tide: Option<TideState>,
    #[serde(default)]
    uncharted: Vec<serde::de::IgnoredAny>,
}

pub fn snapshot(game: &Game) -> Snapshot {
    let stored = serde_json::to_string(game).expect("game serializes");
    let game: StoredGame = serde_json::from_str(&stored).expect("game deserializes");
    Snapshot {
        players: game.players,
        bank: game.bank,
        deck: game.deck,
        tide: game.tide,
        uncharted_left: game.uncharted.len(),
    }
}

impl Snapshot {
    pub fn commodities(&self, seat: Seat) -> CommodityCounts {
        self.players[usize::from(seat)]
            .city_works
            .as_ref()
            .map_or(CommodityCounts::EMPTY, |works| works.commodities)
    }

    /// Resources and commodities in the seat's hand.
    pub fn hand_total(&self, seat: Seat) -> u32 {
        self.players[usize::from(seat)].hand.total() + self.commodities(seat).total()
    }
}

/// Problems found, each with the game seed and action index, and how often each event kind was seen.
#[derive(Default)]
pub struct Report {
    pub problems: Vec<String>,
    pub actions: u64,
    pub seen: BTreeMap<String, u64>,
}

impl Report {
    pub fn fail(&mut self, context: &str, message: String) {
        if self.problems.len() < 200 {
            self.problems.push(format!("{context}: {message}"));
        }
    }

    fn count_events(&mut self, events: &[Event]) {
        for event in events {
            let name = format!("{event:?}");
            let name = name
                .split([' ', '{'])
                .next()
                .unwrap_or_default()
                .to_string();
            *self.seen.entry(name).or_default() += 1;
        }
    }

    /// Fails the test with every problem; `required` event kinds must have been seen, so a checker that never meets
    /// its area cannot pass silently.
    pub fn assert_clean(self, required: &[&str]) {
        println!("{} actions checked, events {:?}", self.actions, self.seen);
        let missing: Vec<&&str> = required
            .iter()
            .filter(|name| !self.seen.contains_key(**name))
            .collect();
        assert!(missing.is_empty(), "never seen: {missing:?}");
        assert!(
            self.problems.is_empty(),
            "{} problems:\n{}",
            self.problems.len(),
            self.problems.join("\n")
        );
    }
}

/// One accepted action with the game before and after it.
pub struct Step<'a> {
    pub before: &'a Game,
    pub game: &'a Game,
    pub seat: Seat,
    pub action: &'a Action,
    pub events: &'a [Event],
    pub context: &'a str,
}

pub trait MoveCheck {
    /// Runs before the pending `seat` acts, on the game as it stands.
    fn before_move(&mut self, _game: &Game, _seat: Seat, _report: &mut Report, _context: &str) {}

    fn after_move(&mut self, step: &Step, report: &mut Report);
}

/// Plays one seeded bot game to its end or `max_actions`, calling `check` around every action. Every 37 actions the
/// game takes a JSON round trip (a restart), and at the end the record must replay to the same state.
pub fn play_checked(
    settings: &GameSettings,
    difficulty: Difficulty,
    max_actions: u32,
    check: &mut impl MoveCheck,
    report: &mut Report,
) -> Game {
    let mut game = Game::new(settings.clone()).expect("settings");
    let start = game.clone();
    let seed = settings.seed;
    let label = format!(
        "seats {} seed {seed} {:?} {:?} {difficulty:?} {:?}",
        settings.seats, settings.scenario, settings.ruleset, settings.rules
    );
    let mut entries: Vec<RecordEntry> = Vec::new();
    let mut bots: Vec<Box<dyn Bot>> = (0..settings.seats)
        .map(|seat| create_bot(difficulty, bot_seed(seed, usize::from(seat))))
        .collect();
    for index in 0..max_actions {
        let context = format!("{label} action {index}");
        let pending = game.pending_seats();
        if pending.is_empty() {
            break;
        }
        // Rotate through the pending seats so every discard and trade answer order is exercised.
        let seat = pending[index as usize % pending.len()];
        check.before_move(&game, seat, report, &context);
        let legal = game.legal_actions(seat);
        if legal.is_empty() {
            report.fail(&context, format!("pending seat {seat} has no action"));
            break;
        }
        let view = game.view(Some(seat));
        let action = bots[usize::from(seat)].choose(&view, &legal);
        let before = game.clone();
        let events = match game.apply(seat, action.clone()) {
            Ok(events) => events,
            Err(error) => {
                report.fail(
                    &context,
                    format!("bot action {action:?} rejected: {error:?}"),
                );
                break;
            }
        };
        report.actions += 1;
        report.count_events(&events);
        let step = Step {
            before: &before,
            game: &game,
            seat,
            action: &action,
            events: &events,
            context: &context,
        };
        check.after_move(&step, report);
        entries.push(RecordEntry {
            index: entries.len() as u32,
            seat,
            action: Some(action),
            events,
        });
        if index % 37 == 0 {
            let stored = serde_json::to_string(&game).expect("serialize");
            let restored: Game = serde_json::from_str(&stored).expect("deserialize");
            if restored != game {
                report.fail(&context, "game changed in a JSON round trip".into());
            }
            game = restored;
        }
    }
    match replay(start, &entries) {
        Ok(replayed) if replayed == game => {}
        Ok(_) => report.fail(&label, "replay ends in another state".into()),
        Err(error) => report.fail(&label, format!("replay failed: {error}")),
    }
    game
}

/// What `after` holds more of than `before`, kind by kind.
pub fn gained(after: ResourceCounts, before: ResourceCounts) -> ResourceCounts {
    let mut counts = ResourceCounts::EMPTY;
    for resource in Resource::ALL {
        counts.set(
            resource,
            after.get(resource).saturating_sub(before.get(resource)),
        );
    }
    counts
}

/// Order: clay, wood, sheep, wheat, ore.
pub fn resources(clay: u8, wood: u8, sheep: u8, wheat: u8, ore: u8) -> ResourceCounts {
    ResourceCounts::EMPTY
        .with(Resource::Clay, clay)
        .with(Resource::Wood, wood)
        .with(Resource::Sheep, sheep)
        .with(Resource::Wheat, wheat)
        .with(Resource::Ore, ore)
}

/// The published price of a bought piece.
pub fn cost(action: &Action) -> Option<ResourceCounts> {
    match action {
        Action::BuildRoad { .. } => Some(resources(1, 1, 0, 0, 0)),
        Action::BuildShip { .. } => Some(resources(0, 1, 1, 0, 0)),
        Action::BuildSettlement { .. } => Some(resources(1, 1, 1, 1, 0)),
        Action::BuildCity { .. } => Some(resources(0, 0, 0, 2, 3)),
        Action::BuyDevelopmentCard => Some(resources(0, 0, 1, 1, 1)),
        Action::BuildWall { .. } => Some(resources(2, 0, 0, 0, 0)),
        Action::BuildWatchfire { .. } | Action::RaiseWatchfire { .. } => {
            Some(resources(0, 0, 1, 0, 1))
        }
        Action::LightWatchfire { .. } => Some(resources(0, 0, 0, 1, 0)),
        _ => None,
    }
}

/// An opponent's building or watchfire on the corner ends the seat's roads and ships there.
pub fn blocks(board: &Board, seat: Seat, corner: CornerId) -> bool {
    let rival_building = board
        .building(corner)
        .is_some_and(|building| building.seat != seat);
    let rival_watchfire = board
        .watchfire(corner)
        .is_some_and(|watchfire| watchfire.seat != seat);
    rival_building || rival_watchfire
}

fn own_building(board: &Board, seat: Seat, corner: CornerId) -> bool {
    board
        .building(corner)
        .is_some_and(|building| building.seat == seat)
}

/// The tiles on both sides of an edge, from the corners' tile lists.
pub fn edge_sides(board: &Board, edge: EdgeId) -> Vec<settler_island_game::TileId> {
    let [first, second] = board.edge(edge).expect("edge").corners;
    let second_tiles = &board.corner(second).expect("corner").tiles;
    board
        .corner(first)
        .expect("corner")
        .tiles
        .iter()
        .copied()
        .filter(|tile| second_tiles.contains(tile))
        .collect()
}

/// Whether a road on `edge` joins the seat's network: an end with an own building, or an end without a rival building
/// or watchfire that holds another own road. Ships never count: roads and ships meet only at own buildings.
pub fn road_connects(board: &Board, seat: Seat, edge: EdgeId, except: Option<EdgeId>) -> bool {
    board
        .edge(edge)
        .expect("edge")
        .corners
        .iter()
        .any(|corner| {
            if own_building(board, seat, *corner) {
                return true;
            }
            if blocks(board, seat, *corner) {
                return false;
            }
            board
                .corner(*corner)
                .expect("corner")
                .edges
                .iter()
                .any(|other| {
                    *other != edge && Some(*other) != except && board.road(*other) == Some(seat)
                })
        })
}

/// The same for a ship: an own building, or an own ship (not `moving`) at an unblocked end.
pub fn ship_connects(board: &Board, seat: Seat, edge: EdgeId, moving: Option<EdgeId>) -> bool {
    board
        .edge(edge)
        .expect("edge")
        .corners
        .iter()
        .any(|corner| {
            if own_building(board, seat, *corner) {
                return true;
            }
            if blocks(board, seat, *corner) {
                return false;
            }
            board
                .corner(*corner)
                .expect("corner")
                .edges
                .iter()
                .any(|other| {
                    *other != edge && Some(*other) != moving && board.ship(*other) == Some(seat)
                })
        })
}

pub fn distance_rule_holds(board: &Board, corner: CornerId) -> bool {
    board.building(corner).is_none()
        && board
            .corner(corner)
            .expect("corner")
            .neighbors
            .iter()
            .all(|neighbor| board.building(*neighbor).is_none())
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Piece {
    Road,
    Ship,
}

fn piece(board: &Board, seat: Seat, edge: EdgeId) -> Option<Piece> {
    if board.road(edge) == Some(seat) {
        return Some(Piece::Road);
    }
    (board.ship(edge) == Some(seat)).then_some(Piece::Ship)
}

/// Longest trail of the seat's roads and ships: each piece once, switching between roads and ships only at an own
/// building, ending at a corner with a rival building or watchfire.
pub fn route_length(board: &Board, seat: Seat) -> u8 {
    let pieces: Vec<EdgeId> = board
        .edge_ids()
        .filter(|edge| piece(board, seat, *edge).is_some())
        .collect();
    let mut best = 0;
    for start in &pieces {
        let kind = piece(board, seat, *start).expect("piece");
        // A longest trail has an end piece, so walking from each piece towards either corner finds it.
        for to in board.edge(*start).expect("edge").corners {
            let mut used = BTreeSet::from([*start]);
            best = best.max(trail(board, seat, to, kind, &mut used));
        }
    }
    best
}

fn trail(
    board: &Board,
    seat: Seat,
    corner: CornerId,
    arrived: Piece,
    used: &mut BTreeSet<EdgeId>,
) -> u8 {
    let here = used.len() as u8;
    if blocks(board, seat, corner) {
        return here;
    }
    let switches = own_building(board, seat, corner);
    let mut best = here;
    for edge in &board.corner(corner).expect("corner").edges {
        let Some(kind) = piece(board, seat, *edge) else {
            continue;
        };
        if used.contains(edge) || (!switches && kind != arrived) {
            continue;
        }
        let next = board
            .edge(*edge)
            .expect("edge")
            .other_end(corner)
            .expect("end");
        used.insert(*edge);
        best = best.max(trail(board, seat, next, kind, used));
        used.remove(edge);
    }
    best
}

/// The holder keeps the award while tied for the lead; otherwise the unique leader with at least the minimum takes it.
pub fn expected_longest_road(holder: Option<Seat>, lengths: &[u8]) -> Option<Seat> {
    let longest = lengths.iter().copied().max().unwrap_or(0);
    if longest < MIN_LONGEST_ROAD {
        return None;
    }
    let leaders: Vec<Seat> = (0..lengths.len() as Seat)
        .filter(|seat| lengths[usize::from(*seat)] == longest)
        .collect();
    if holder.is_some_and(|seat| leaders.contains(&seat)) {
        return holder;
    }
    (leaders.len() == 1).then(|| leaders[0])
}

/// The holder keeps the award unless another seat has strictly more; a newcomer needs `minimum`.
pub fn expected_award_kept(holder: Option<Seat>, counts: &[u8], minimum: u8) -> Option<Seat> {
    let most = counts.iter().copied().max().unwrap_or(0);
    if most < minimum || holder.is_some_and(|seat| counts[usize::from(seat)] == most) {
        return holder;
    }
    let leaders: Vec<Seat> = (0..counts.len() as Seat)
        .filter(|seat| counts[usize::from(*seat)] == most)
        .collect();
    (leaders.len() == 1).then(|| leaders[0]).or(holder)
}

/// Harbour master: like `expected_award_kept`, but a holder whose port points fell below the minimum (a flooded city)
/// gives the award up first.
pub fn expected_harbour_master(holder: Option<Seat>, ports: &[u8]) -> Option<Seat> {
    let holder = holder.filter(|seat| ports[usize::from(*seat)] >= MIN_HARBOUR_POINTS);
    expected_award_kept(holder, ports, MIN_HARBOUR_POINTS)
}

/// The seats tied for the most port points above a holder that still has the minimum: after a flood several seats can
/// overtake the holder at once, and the rules do not say who takes the award then.
pub fn harbour_master_tied_overtakers(holder: Option<Seat>, ports: &[u8]) -> Vec<Seat> {
    let Some(holder) = holder.filter(|seat| ports[usize::from(*seat)] >= MIN_HARBOUR_POINTS) else {
        return Vec::new();
    };
    let most = ports.iter().copied().max().unwrap_or(0);
    let leaders: Vec<Seat> = (0..ports.len() as Seat)
        .filter(|seat| ports[usize::from(*seat)] == most)
        .collect();
    if most <= ports[usize::from(holder)] || leaders.len() < 2 {
        return Vec::new();
    }
    leaders
}

/// A settlement on a port corner counts 1, a city 2.
pub fn port_points(board: &Board, seat: Seat) -> u8 {
    board
        .buildings_of(seat)
        .filter(|(corner, _)| board.corner(*corner).expect("corner").port.is_some())
        .map(|(_, building)| match building.kind {
            BuildingKind::Settlement => 1,
            BuildingKind::City => 2,
        })
        .sum()
}

/// Bank rates from the seat's port buildings: 4:1, 3:1 at a generic port, 2:1 at a port of the resource.
pub fn expected_rates(board: &Board, seat: Seat) -> ResourceCounts {
    let mut rates = ResourceCounts::new([4; 5]);
    for (corner, _) in board.buildings_of(seat) {
        match board.corner(corner).expect("corner").port {
            Some(Port::Generic) => {
                for resource in Resource::ALL {
                    rates.set(resource, rates.get(resource).min(3));
                }
            }
            Some(Port::Specific(resource)) => rates.set(resource, 2),
            None => {}
        }
    }
    rates
}
