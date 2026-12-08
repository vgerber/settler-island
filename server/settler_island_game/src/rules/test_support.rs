use rand::SeedableRng;
use rand_chacha::ChaCha8Rng;

use crate::board::{
    self, Board, BoardLayout, Building, BuildingKind, CornerId, EdgeId, LandPool, Ports, Scenario,
    Shape, Terrain, TileId, TileKind, OUTER_REEFS,
};
use crate::game::{starting_ships, Game, GameSettings, RuleOptions, Ruleset, Seat};
use crate::phase::Phase;
use crate::progress::ProgressCard;
use crate::resource::{CommodityCounts, Resource, ResourceCounts};
use crate::tide::Watchfire;

/// An all-wood island of rows 5 to 8 with 155 edges, wider than any real layout, so edge ids pass 127.
const WIDE_LAYOUT: BoardLayout = BoardLayout {
    shape: Shape::Rows(&[5, 6, 7, 8, 7, 6, 5]),
    pools: &[LandPool {
        start: true,
        terrain: &[(Terrain::Resource(Resource::Wood), 44)],
        chips: &[5; 44],
    }],
    ports: Ports::Shuffled {
        generic: 4,
        extra_specific: 0,
    },
    bank_per_resource: 19,
    deck: &[],
    corsair: None,
    hidden: board::NO_MIST,
};

pub(crate) fn wide_board(seed: u64) -> Board {
    board::generate(&WIDE_LAYOUT, &mut ChaCha8Rng::seed_from_u64(seed))
}

/// A fresh game whose board is Outer Reefs, generated from `seed`.
pub(crate) fn outer_reefs_game(seats: u8, seed: u64) -> Game {
    let mut game = new_game(seats, seed);
    game.board = board::generate(&OUTER_REEFS, &mut ChaCha8Rng::seed_from_u64(seed));
    let ships = starting_ships(&game.board);
    for player in &mut game.players {
        player.ships_left = ships;
    }
    game
}

/// Outer Reefs with no pieces, in `Main` for seat 0 and every hand empty.
pub(crate) fn outer_reefs_main(seats: u8, seed: u64) -> Game {
    let mut game = outer_reefs_game(seats, seed);
    game.phase = Phase::Main;
    game
}

pub(crate) fn put_ship(game: &mut Game, seat: Seat, first: CornerId, second: CornerId) {
    let edge = edge_between(game, first, second);
    game.board.set_ship(edge, Some(seat));
}

pub(crate) fn new_game(seats: u8, seed: u64) -> Game {
    Game::new(GameSettings {
        seats,
        points_to_win: 10,
        seed,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap()
}

/// A fresh Tide and Watchfires game with no pieces, in `Main` for seat 0 and every hand empty.
pub(crate) fn tide_main(seats: u8, seed: u64) -> Game {
    let mut game = Game::new(GameSettings {
        seats,
        points_to_win: 13,
        seed,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::TideAndWatchfires,
    })
    .unwrap();
    game.phase = Phase::Main;
    game
}

/// Puts a city of `seat` on the first free settlement site and returns its corner.
pub(crate) fn put_city(game: &mut Game, seat: Seat) -> CornerId {
    let corner = game
        .board
        .corner_ids()
        .find(|corner| game.board.is_settlement_site(*corner))
        .unwrap();
    let building = Building {
        seat,
        kind: BuildingKind::City,
    };
    game.board.set_building(corner, building);
    corner
}

/// A watchfire of `seat` that may act if `lit`.
pub(crate) fn put_watchfire(game: &mut Game, seat: Seat, corner: CornerId, rank: u8, lit: bool) {
    let watchfire = Watchfire {
        seat,
        rank,
        lit,
        ready: true,
    };
    game.board.set_watchfire(corner, Some(watchfire));
}

/// Roads of `seat` along `path`, one per consecutive pair of corners.
pub(crate) fn put_roads(game: &mut Game, seat: Seat, path: &[CornerId]) {
    for pair in path.windows(2) {
        put_road(game, seat, pair[0], pair[1]);
    }
}

/// Plays the setup by always taking the first legal action; ends in `Roll` for seat 0.
pub(crate) fn after_setup(seats: u8, seed: u64) -> Game {
    let mut game = new_game(seats, seed);
    while game.phase != Phase::Roll {
        let seat = game.current;
        let action = game.legal_actions(seat)[0].clone();
        game.apply(seat, action).unwrap();
    }
    game
}

/// After setup, in `Main` for seat 0, with every hand returned to the bank.
pub(crate) fn main_phase_game(seats: u8, seed: u64) -> Game {
    let mut game = after_setup(seats, seed);
    for player in &mut game.players {
        game.bank.deposit(&player.hand);
        player.hand = ResourceCounts::default();
    }
    game.phase = Phase::Main;
    game
}

/// Moves `resources` from the bank to the seat's hand, keeping the total at 95.
pub(crate) fn give(game: &mut Game, seat: Seat, resources: ResourceCounts) {
    game.bank.try_remove(&resources).unwrap();
    game.players[usize::from(seat)].hand.deposit(&resources);
}

/// Moves one `card` from its deck into the seat's progress hand, keeping 54 cards in play.
pub(crate) fn give_progress(game: &mut Game, seat: Seat, card: ProgressCard) {
    let deck = game.tide.as_mut().unwrap().deck_mut(card.deck());
    let position = deck.iter().position(|held| *held == card).unwrap();
    deck.remove(position);
    let works = game.players[usize::from(seat)].city_works.as_mut().unwrap();
    works.progress_cards.push(card);
}

pub(crate) fn put_road(game: &mut Game, seat: Seat, first: CornerId, second: CornerId) {
    let edge = edge_between(game, first, second);
    game.board.set_road(edge, seat);
}

pub(crate) fn put_settlement(game: &mut Game, seat: Seat, corner: CornerId) {
    let building = Building {
        seat,
        kind: BuildingKind::Settlement,
    };
    game.board.set_building(corner, building);
}

pub(crate) fn edge_between(game: &Game, first: CornerId, second: CornerId) -> EdgeId {
    game.board
        .edge_ids()
        .find(|edge| {
            let corners = game.board.edge(*edge).unwrap().corners;
            corners.contains(&first) && corners.contains(&second)
        })
        .unwrap()
}

pub(crate) fn tile_with_number(game: &Game, number: u8) -> (TileId, Resource) {
    game.board
        .tile_ids()
        .find_map(|id| {
            let tile = game.board.tile(id).unwrap();
            (tile.number == Some(number)).then(|| (id, tile.resource.unwrap()))
        })
        .unwrap()
}

/// A simple path of `length` edges from `start`, each passing `edge_ok`, stepping to the lowest corner not yet used or
/// avoided.
pub(crate) fn walk(
    game: &Game,
    start: CornerId,
    length: usize,
    avoid: &[CornerId],
    edge_ok: impl Fn(EdgeId) -> bool,
) -> Vec<CornerId> {
    let mut path = vec![start];
    for _ in 0..length {
        let last = *path.last().unwrap();
        let location = game.board.corner(last).unwrap();
        let next = location
            .edges
            .iter()
            .copied()
            .filter(|edge| edge_ok(*edge))
            .filter_map(|edge| game.board.edge(edge).unwrap().other_end(last))
            .filter(|corner| !path.contains(corner) && !avoid.contains(corner))
            .min();
        path.push(next.unwrap());
    }
    path
}

/// An edge with sea on at least one side.
pub(crate) fn sea_edge(game: &Game) -> impl Fn(EdgeId) -> bool + '_ {
    |edge| game.board.edge_touches(edge, |kind| kind == TileKind::Sea)
}

/// An edge with land on at least one side.
pub(crate) fn land_edge(game: &Game) -> impl Fn(EdgeId) -> bool + '_ {
    |edge| game.board.edge_touches(edge, TileKind::is_land)
}

/// The lowest start-island corner with one land and two sea tiles, so one of its edges has sea on both sides.
pub(crate) fn coast_corner(game: &Game) -> CornerId {
    let board = &game.board;
    board
        .corner_ids()
        .find(|corner| {
            let location = board.corner(*corner).unwrap();
            let sea_tiles = location
                .tiles
                .iter()
                .filter(|tile| board.tile(**tile).unwrap().kind == TileKind::Sea)
                .count();
            board.touches_start_island(*corner) && location.tiles.len() == 3 && sea_tiles == 2
        })
        .unwrap()
}

/// Moves `commodities` from the commodity bank to the seat (Tide and Watchfires), keeping every count in play.
pub(crate) fn give_commodities(game: &mut Game, seat: Seat, commodities: CommodityCounts) {
    let tide = game.tide.as_mut().unwrap();
    tide.commodity_bank.try_remove(&commodities).unwrap();
    let works = game.players[usize::from(seat)].city_works.as_mut().unwrap();
    works.commodities.deposit(&commodities);
}
