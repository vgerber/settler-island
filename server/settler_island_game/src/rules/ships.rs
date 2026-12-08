use crate::action::Action;
use crate::board::{Board, CornerId, EdgeId, TileKind};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::rules::purchase::Purchase;

pub(crate) fn build_ship(
    game: &mut Game,
    seat: Seat,
    edge: EdgeId,
) -> Result<Vec<Event>, GameError> {
    check_ship(game, seat, edge)?;
    let mut events = vec![game.pay_to_bank(seat, Purchase::Ship.cost())?];
    events.push(place_ship(game, seat, edge));
    Ok(events)
}

/// Free: the ship leaves `from` and lands on `to` in one step.
pub(crate) fn move_ship(
    game: &mut Game,
    seat: Seat,
    from: EdgeId,
    to: EdgeId,
) -> Result<Vec<Event>, GameError> {
    check_move(game, seat, from, to)?;
    game.player_mut(seat)?.ship_moved_this_turn = true;
    game.board.set_ship(from, None);
    game.board.set_ship(to, Some(seat));
    Ok(vec![Event::ShipMoved { seat, from, to }])
}

/// Puts a ship down and takes it from the supply; callers have validated the edge.
pub(crate) fn place_ship(game: &mut Game, seat: Seat, edge: EdgeId) -> Event {
    let player = game.player_mut(seat);
    debug_assert!(player.is_ok(), "ship placed for unknown seat {seat}");
    if let Ok(player) = player {
        player.ships_left -= 1;
        player.ships_built_this_turn.push(edge);
    }
    game.board.set_ship(edge, Some(seat));
    Event::ShipBuilt { seat, edge }
}

/// Ships to build, then ship moves, in `Phase::Main`.
pub(crate) fn legal_main(game: &Game, seat: Seat) -> Vec<Action> {
    if !game.board.has_sea() {
        return Vec::new();
    }
    let builds = game
        .board
        .edge_ids()
        .filter(|edge| check_ship(game, seat, *edge).is_ok())
        .map(|edge| Action::BuildShip { edge });
    let movable = game
        .board
        .edge_ids()
        .filter(|from| check_movable(game, seat, *from).is_ok());
    let moves = movable.flat_map(|from| {
        game.board
            .edge_ids()
            .filter(move |to| check_move(game, seat, from, *to).is_ok())
            .map(move |to| Action::MoveShip { from, to })
    });
    builds.chain(moves).collect()
}

/// The move allowance and the ships built this turn reset when the seat's turn ends.
pub(crate) fn on_turn_end(game: &mut Game, seat: Seat) -> Result<(), GameError> {
    let player = game.player_mut(seat)?;
    player.ship_moved_this_turn = false;
    player.ships_built_this_turn.clear();
    Ok(())
}

/// Free sea edge, connected to an own building or ship, and a ship left in the supply; bought and free ships share it.
pub(crate) fn check_ship_placement(game: &Game, seat: Seat, edge: EdgeId) -> Result<(), GameError> {
    check_ship_site(&game.board, edge)?;
    if !connects(&game.board, seat, edge, None) {
        return Err(GameError::NotConnected);
    }
    if game.player(seat)?.ships_left == 0 {
        return Err(GameError::NoPiecesLeft);
    }
    Ok(())
}

fn check_ship(game: &Game, seat: Seat, edge: EdgeId) -> Result<(), GameError> {
    game.require_main_turn(seat)?;
    check_ship_placement(game, seat, edge)?;
    if !game.player(seat)?.hand.contains(&Purchase::Ship.cost()) {
        return Err(GameError::NotEnoughResources);
    }
    Ok(())
}

/// An existing edge with sea or mist on at least one side, not blocked by the corsair, holding neither a road nor a ship.
fn check_ship_site(board: &Board, edge: EdgeId) -> Result<(), GameError> {
    if board.edge(edge).is_none() || !board.edge_touches(edge, TileKind::carries_ships) {
        return Err(GameError::InvalidLocation);
    }
    if blocked_by_corsair(board, edge) {
        return Err(GameError::InvalidLocation);
    }
    if board.road(edge).is_some() || board.ship(edge).is_some() {
        return Err(GameError::Occupied);
    }
    Ok(())
}

/// The edge is one of the six around the corsair's tile.
fn blocked_by_corsair(board: &Board, edge: EdgeId) -> bool {
    board
        .corsair()
        .is_some_and(|tile| board.edge_tiles(edge).contains(&tile))
}

/// One end of `edge` holds an own building, or an own ship other than `moving` with no rival building or watchfire
/// between.
fn connects(board: &Board, seat: Seat, edge: EdgeId, moving: Option<EdgeId>) -> bool {
    let Some(location) = board.edge(edge) else {
        return false;
    };
    location
        .corners
        .iter()
        .any(|corner| ship_continues_from(board, seat, *corner, moving))
}

/// Roads do not count: a road and a ship meet only at an own building.
fn ship_continues_from(
    board: &Board,
    seat: Seat,
    corner: CornerId,
    moving: Option<EdgeId>,
) -> bool {
    if let Some(building) = board.building(corner) {
        return building.seat == seat;
    }
    if board.blocks_route(seat, corner) {
        return false;
    }
    board.touches_ship(seat, corner, moving)
}

/// An own ship, not built this turn, at an open end of its route, and no ship moved yet this turn.
fn check_movable(game: &Game, seat: Seat, from: EdgeId) -> Result<(), GameError> {
    game.require_main_turn(seat)?;
    let board = &game.board;
    if board.ship(from) != Some(seat) {
        return Err(GameError::InvalidLocation);
    }
    let player = game.player(seat)?;
    if player.ship_moved_this_turn || player.ships_built_this_turn.contains(&from) {
        return Err(GameError::ShipNotMovable);
    }
    if blocked_by_corsair(board, from) || !is_open_end(board, seat, from) {
        return Err(GameError::ShipNotMovable);
    }
    Ok(())
}

/// One end of the ship has neither an own building nor another own ship.
fn is_open_end(board: &Board, seat: Seat, ship: EdgeId) -> bool {
    let Some(location) = board.edge(ship) else {
        return false;
    };
    location.corners.iter().any(|corner| {
        let own_building = board
            .building(*corner)
            .is_some_and(|building| building.seat == seat);
        !own_building && !board.touches_ship(seat, *corner, Some(ship))
    })
}

/// A movable ship and a different free sea edge that connects without the ship being moved.
fn check_move(game: &Game, seat: Seat, from: EdgeId, to: EdgeId) -> Result<(), GameError> {
    check_movable(game, seat, from)?;
    if to == from {
        return Err(GameError::InvalidLocation);
    }
    check_ship_site(&game.board, to)?;
    if !connects(&game.board, seat, to, Some(from)) {
        return Err(GameError::NotConnected);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use rand::{Rng, SeedableRng};
    use rand_chacha::ChaCha8Rng;

    use super::*;
    use crate::phase::{Phase, Resume};
    use crate::resource::ResourceCounts;
    use crate::rules::test_support::{
        coast_corner, edge_between, give, land_edge, main_phase_game, outer_reefs_game,
        outer_reefs_main, put_road, put_settlement, put_ship, put_watchfire, sea_edge, walk,
    };

    /// Outer Reefs with a seat 0 settlement on a coast corner and a path of `length` sea edges out from it.
    fn harbour(length: usize) -> (Game, Vec<CornerId>) {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        put_settlement(&mut game, 0, start);
        let route = walk(&game, start, length, &[], sea_edge(&game));
        (game, route)
    }

    fn edges_of(game: &Game, corners: &[CornerId]) -> Vec<EdgeId> {
        corners
            .windows(2)
            .map(|pair| edge_between(game, pair[0], pair[1]))
            .collect()
    }

    fn moves_of(game: &Game, seat: Seat) -> Vec<(EdgeId, EdgeId)> {
        game.legal_actions(seat)
            .into_iter()
            .filter_map(|action| match action {
                Action::MoveShip { from, to } => Some((from, to)),
                _ => None,
            })
            .collect()
    }

    fn total_cards(game: &Game) -> u32 {
        game.bank.total()
            + game
                .players
                .iter()
                .map(|player| player.hand.total())
                .sum::<u32>()
    }

    #[test]
    fn a_ship_needs_a_sea_edge_and_an_own_building_or_ship_to_connect_to() {
        let (mut game, route) = harbour(2);
        let [first, second] = edges_of(&game, &route)[..] else {
            panic!("two edges");
        };
        give(&mut game, 0, Purchase::Ship.cost());
        give(&mut game, 0, Purchase::Ship.cost());
        let inland = game
            .board
            .edge_ids()
            .find(|edge| !sea_edge(&game)(*edge))
            .unwrap();

        assert_eq!(
            game.clone().apply(0, Action::BuildShip { edge: second }),
            Err(GameError::NotConnected)
        );
        assert_eq!(
            game.clone().apply(0, Action::BuildShip { edge: inland }),
            Err(GameError::InvalidLocation)
        );
        assert_eq!(
            game.clone().apply(1, Action::BuildShip { edge: first }),
            Err(GameError::NotYourTurn)
        );
        let events = game.apply(0, Action::BuildShip { edge: first }).unwrap();
        assert!(events.contains(&Event::ResourcesPaid {
            seat: 0,
            resources: Purchase::Ship.cost()
        }));
        assert!(events.contains(&Event::ShipBuilt {
            seat: 0,
            edge: first
        }));
        game.apply(0, Action::BuildShip { edge: second }).unwrap();

        assert_eq!(game.board.ship(second), Some(0));
        assert_eq!(game.players[0].hand, ResourceCounts::default());
        assert_eq!(game.view(None).players[0].ships_left, 13);
    }

    /// Two sea edges `start - next - onward` with land at `start` and `next`, so a watchfire may stand on `next`.
    fn coastal_sea_path(game: &Game) -> [CornerId; 3] {
        let board = &game.board;
        let sea_steps = |from: CornerId| -> Vec<CornerId> {
            board
                .corner(from)
                .unwrap()
                .edges
                .iter()
                .filter(|edge| sea_edge(game)(**edge))
                .filter_map(|edge| board.edge(*edge).unwrap().other_end(from))
                .collect()
        };
        for start in board
            .corner_ids()
            .filter(|corner| board.touches_land(*corner))
        {
            for next in sea_steps(start)
                .into_iter()
                .filter(|corner| board.touches_land(*corner))
            {
                if let Some(onward) = sea_steps(next).into_iter().find(|corner| *corner != start) {
                    return [start, next, onward];
                }
            }
        }
        panic!("no coastal sea path");
    }

    #[test]
    fn an_enemy_watchfire_on_the_coast_blocks_building_a_ship_past_it() {
        let mut game = outer_reefs_main(3, 5);
        let [start, next, onward] = coastal_sea_path(&game);
        let onward = edge_between(&game, next, onward);
        put_settlement(&mut game, 0, start);
        put_ship(&mut game, 0, start, next);
        give(&mut game, 0, Purchase::Ship.cost());
        let build = Action::BuildShip { edge: onward };
        assert!(game.clone().apply(0, build.clone()).is_ok());

        put_watchfire(&mut game, 1, next, 1, false);

        assert_eq!(game.apply(0, build), Err(GameError::NotConnected));
    }

    #[test]
    fn a_road_and_a_ship_meet_only_at_an_own_building() {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        let inland = walk(&game, start, 2, &[], land_edge(&game));
        put_road(&mut game, 0, inland[0], inland[1]);
        put_road(&mut game, 0, inland[1], inland[2]);
        put_settlement(&mut game, 0, inland[2]);
        let road_edge = edge_between(&game, start, inland[1]);
        let edges_at_start = game.board.corner(start).unwrap().edges.clone();
        let open_sea = edges_at_start
            .iter()
            .copied()
            .find(|edge| !land_edge(&game)(*edge))
            .unwrap();
        let other_coast = edges_at_start
            .iter()
            .copied()
            .find(|edge| *edge != open_sea && *edge != road_edge)
            .unwrap();
        for _ in 0..3 {
            give(&mut game, 0, Purchase::Ship.cost());
        }
        give(&mut game, 0, Purchase::Road.cost());

        assert_eq!(
            game.clone().apply(0, Action::BuildShip { edge: open_sea }),
            Err(GameError::NotConnected)
        );
        put_settlement(&mut game, 0, start);
        game.apply(0, Action::BuildShip { edge: open_sea }).unwrap();
        game.apply(0, Action::BuildShip { edge: other_coast })
            .unwrap();
        assert_eq!(
            game.clone().apply(0, Action::BuildShip { edge: road_edge }),
            Err(GameError::Occupied)
        );
        assert_eq!(
            game.clone()
                .apply(0, Action::BuildRoad { edge: other_coast }),
            Err(GameError::Occupied)
        );

        let far = game
            .board
            .edge(other_coast)
            .unwrap()
            .other_end(start)
            .unwrap();
        let road_from_ship_end = game
            .board
            .corner(far)
            .unwrap()
            .edges
            .iter()
            .copied()
            .find(|edge| *edge != other_coast && land_edge(&game)(*edge))
            .unwrap();
        assert_eq!(
            game.apply(
                0,
                Action::BuildRoad {
                    edge: road_from_ship_end
                }
            ),
            Err(GameError::NotConnected)
        );
    }

    #[test]
    fn a_classic_board_offers_no_ship_actions() {
        let mut game = main_phase_game(4, 3);
        give(&mut game, 0, ResourceCounts::new([4, 4, 4, 4, 4]));

        assert_eq!(game.players[0].ships_left, 0);
        assert!(!game
            .legal_actions(0)
            .iter()
            .any(|action| matches!(action, Action::BuildShip { .. } | Action::MoveShip { .. })));
        for edge in game.board.edge_ids() {
            assert_eq!(
                game.clone().apply(0, Action::BuildShip { edge }),
                Err(GameError::InvalidLocation)
            );
        }
    }

    #[test]
    fn only_a_ship_at_an_open_end_moves_and_only_once_per_turn() {
        let (mut game, route) = harbour(3);
        for pair in route.windows(2) {
            put_ship(&mut game, 0, pair[0], pair[1]);
        }
        let [first, second, third] = edges_of(&game, &route)[..] else {
            panic!("three edges");
        };
        let moves = moves_of(&game, 0);
        assert!(!moves.is_empty());
        assert!(moves.iter().all(|(from, _)| *from == third), "{moves:?}");
        let target = moves[0].1;

        for closed in [first, second] {
            assert_eq!(
                game.clone().apply(
                    0,
                    Action::MoveShip {
                        from: closed,
                        to: target
                    }
                ),
                Err(GameError::ShipNotMovable)
            );
        }
        let events = game
            .apply(
                0,
                Action::MoveShip {
                    from: third,
                    to: target,
                },
            )
            .unwrap();
        assert_eq!(
            events,
            vec![Event::ShipMoved {
                seat: 0,
                from: third,
                to: target
            }]
        );
        assert_eq!(
            (game.board.ship(third), game.board.ship(target)),
            (None, Some(0))
        );

        assert!(moves_of(&game, 0).is_empty());
        assert_eq!(
            game.apply(
                0,
                Action::MoveShip {
                    from: target,
                    to: third
                }
            ),
            Err(GameError::ShipNotMovable)
        );
    }

    #[test]
    fn a_ship_between_two_own_buildings_is_closed() {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        let far = walk(&game, start, 1, &[], land_edge(&game))[1];
        put_settlement(&mut game, 0, start);
        put_ship(&mut game, 0, start, far);
        let ship = edge_between(&game, start, far);
        assert!(moves_of(&game, 0).iter().any(|(from, _)| *from == ship));

        put_settlement(&mut game, 0, far);
        assert!(moves_of(&game, 0).is_empty());
        let target = game
            .board
            .edge_ids()
            .find(|edge| *edge != ship && sea_edge(&game)(*edge))
            .unwrap();
        assert_eq!(
            game.apply(
                0,
                Action::MoveShip {
                    from: ship,
                    to: target
                }
            ),
            Err(GameError::ShipNotMovable)
        );
    }

    #[test]
    fn a_ship_built_this_turn_moves_from_the_next_turn_on() {
        let (mut game, route) = harbour(1);
        let ship = edge_between(&game, route[0], route[1]);
        give(&mut game, 0, Purchase::Ship.cost());
        game.apply(0, Action::BuildShip { edge: ship }).unwrap();
        let target = game
            .board
            .corner(route[0])
            .unwrap()
            .edges
            .iter()
            .copied()
            .find(|edge| *edge != ship && sea_edge(&game)(*edge))
            .unwrap();
        let moving = Action::MoveShip {
            from: ship,
            to: target,
        };

        assert!(moves_of(&game, 0).is_empty());
        assert_eq!(
            game.clone().apply(0, moving.clone()),
            Err(GameError::ShipNotMovable)
        );
        game.apply(0, Action::EndTurn).unwrap();
        game.current = 0;
        game.phase = Phase::Main;
        assert!(game.legal_actions(0).contains(&moving));
        assert!(game.apply(0, moving).is_ok());
    }

    #[test]
    fn the_partner_may_move_a_ship_on_its_build_turn() {
        let mut game = outer_reefs_main(5, 5);
        let start = coast_corner(&game);
        let route = walk(&game, start, 1, &[], sea_edge(&game));
        put_settlement(&mut game, 3, start);
        put_ship(&mut game, 3, route[0], route[1]);
        game.apply(0, Action::EndTurn).unwrap();
        assert_eq!((game.current, game.partner_turn), (3, true));

        let (from, to) = moves_of(&game, 3)[0];
        assert!(game.apply(3, Action::MoveShip { from, to }).is_ok());
        assert!(moves_of(&game, 3).is_empty());
    }

    #[test]
    fn the_road_building_card_places_ships_too() {
        let (mut game, route) = harbour(2);
        let [first, second] = edges_of(&game, &route)[..] else {
            panic!("two edges");
        };
        game.phase = Phase::RoadBuilding {
            roads_left: 2,
            resume: Resume::Main,
        };
        assert!(game
            .legal_actions(0)
            .contains(&Action::BuildShip { edge: first }));

        let events = game.apply(0, Action::BuildShip { edge: first }).unwrap();
        assert!(!events
            .iter()
            .any(|event| matches!(event, Event::ResourcesPaid { .. })));
        assert_eq!(
            game.phase,
            Phase::RoadBuilding {
                roads_left: 1,
                resume: Resume::Main
            }
        );
        game.apply(0, Action::BuildShip { edge: second }).unwrap();
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.players[0].ships_left, 13);
    }

    #[test]
    fn random_legal_play_on_a_sea_map_never_fails() {
        let mut ship_events = 0;
        for seed in 0..12 {
            let mut game = outer_reefs_game(4, seed);
            let mut rng = ChaCha8Rng::seed_from_u64(seed);
            let cards = total_cards(&game);
            for _ in 0..3000 {
                let Some(seat) = game.pending_seats().first().copied() else {
                    break;
                };
                let legal = game.legal_actions(seat);
                assert!(!legal.is_empty(), "no legal action in {:?}", game.phase);
                let action = legal[rng.random_range(0..legal.len())].clone();
                let events = game
                    .apply(seat, action.clone())
                    .unwrap_or_else(|error| panic!("{action:?} rejected: {error:?}"));
                ship_events += events
                    .iter()
                    .filter(|event| {
                        matches!(event, Event::ShipBuilt { .. } | Event::ShipMoved { .. })
                    })
                    .count();
                assert_eq!(total_cards(&game), cards);
            }
        }
        assert!(ship_events > 0);
    }
}
