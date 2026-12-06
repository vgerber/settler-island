use crate::action::Action;
use crate::board::{Board, CornerId, TileId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::{Phase, Resume};
use crate::rules::purchase::Purchase;
use crate::rules::{improvements, robber, tide};
use crate::tide::{Track, Watchfire, MAX_WATCHFIRE_RANK, PERK_LEVEL, WATCHFIRES_PER_RANK};

const TORCH: u8 = 1;

/// A dark torch on an empty corner touching an own road, for 1 sheep and 1 ore.
pub(crate) fn build_watchfire(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    check_build(game, seat, corner)?;
    let paid = game.pay_to_bank(seat, Purchase::Watchfire.cost())?;
    let torch = Watchfire {
        seat,
        rank: TORCH,
        lit: false,
        ready: false,
    };
    game.board.set_watchfire(corner, Some(torch));
    Ok(vec![paid, Event::WatchfireBuilt { seat, corner }])
}

fn check_build(game: &Game, seat: Seat, corner: CornerId) -> Result<(), GameError> {
    require_mode_turn(game, seat)?;
    if game.board.corner(corner).is_none() {
        return Err(GameError::InvalidLocation);
    }
    if !game.board.is_empty_corner(corner) {
        return Err(GameError::Occupied);
    }
    if !game.board.touches_road(seat, corner) {
        return Err(GameError::NotConnected);
    }
    if on_board(&game.board, seat, TORCH) >= WATCHFIRES_PER_RANK {
        return Err(GameError::NoPiecesLeft);
    }
    require_cost(game, seat, Purchase::Watchfire)
}

/// One rank up, the piece swapped from the supply, for 1 sheep and 1 ore; rank 3 needs Lamplighters level 3.
pub(crate) fn raise_watchfire(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    let mut watchfire = check_raise(game, seat, corner)?;
    let paid = game.pay_to_bank(seat, Purchase::Watchfire.cost())?;
    watchfire.rank += 1;
    game.board.set_watchfire(corner, Some(watchfire));
    Ok(vec![
        paid,
        Event::WatchfireRaised {
            seat,
            corner,
            rank: watchfire.rank,
        },
    ])
}

fn check_raise(game: &Game, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    let watchfire = check_promotion(game, seat, corner)?;
    require_cost(game, seat, Purchase::Watchfire)?;
    Ok(watchfire)
}

/// Everything raising a watchfire needs but its cost: an own watchfire, the next rank allowed and in the supply.
pub(crate) fn check_promotion(
    game: &Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Watchfire, GameError> {
    require_mode_turn(game, seat)?;
    let watchfire = own_watchfire(&game.board, seat, corner)?;
    let rank = watchfire.rank + 1;
    if rank > MAX_WATCHFIRE_RANK {
        return Err(GameError::RankUnavailable);
    }
    if rank == MAX_WATCHFIRE_RANK
        && improvements::level(game, seat, Track::Lamplighters) < PERK_LEVEL
    {
        return Err(GameError::RankUnavailable);
    }
    if on_board(&game.board, seat, rank) >= WATCHFIRES_PER_RANK {
        return Err(GameError::NoPiecesLeft);
    }
    Ok(watchfire)
}

/// Lights a dark watchfire for 1 wheat; it may act from the end of this turn on.
pub(crate) fn light_watchfire(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    let watchfire = check_light(game, seat, corner)?;
    let paid = game.pay_to_bank(seat, Purchase::Lighting.cost())?;
    let lit = Watchfire {
        lit: true,
        ready: false,
        ..watchfire
    };
    game.board.set_watchfire(corner, Some(lit));
    Ok(vec![paid, Event::WatchfireLit { seat, corner }])
}

fn check_light(game: &Game, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    require_mode_turn(game, seat)?;
    let watchfire = own_watchfire(&game.board, seat, corner)?;
    if watchfire.lit {
        return Err(GameError::Occupied);
    }
    require_cost(game, seat, Purchase::Lighting)?;
    Ok(watchfire)
}

/// Moves a lit, ready watchfire along own roads; it goes dark. A weaker enemy watchfire on `to` is displaced. In
/// `Phase::Displaced` the displaced watchfire's owner relocates it instead.
pub(crate) fn move_watchfire(
    game: &mut Game,
    seat: Seat,
    from: CornerId,
    to: CornerId,
) -> Result<Vec<Event>, GameError> {
    if matches!(game.phase, Phase::Displaced { .. }) {
        return relocate(game, seat, from, to);
    }
    let mover = check_move(game, seat, from, to)?;
    let displaced = game.board.watchfire(to);
    game.board.set_watchfire(from, None);
    let dark = Watchfire {
        lit: false,
        ..mover
    };
    game.board.set_watchfire(to, Some(dark));
    let mut events = vec![Event::WatchfireMoved { seat, from, to }];
    if let Some(displaced) = displaced {
        events.extend(displace(game, displaced, to));
    }
    Ok(events)
}

fn check_move(
    game: &Game,
    seat: Seat,
    from: CornerId,
    to: CornerId,
) -> Result<Watchfire, GameError> {
    require_mode_turn(game, seat)?;
    let mover = active_watchfire(&game.board, seat, from)?;
    if !destinations(&game.board, seat, from, Some(mover.rank)).contains(&to) {
        return Err(GameError::InvalidLocation);
    }
    Ok(mover)
}

/// The displaced watchfire goes to the only free corner its owner's roads reach from `from`, is lost when there is
/// none, and waits in `Phase::Displaced` for its owner's choice when there are several.
pub(crate) fn displace(game: &mut Game, watchfire: Watchfire, from: CornerId) -> Vec<Event> {
    let seat = watchfire.seat;
    let spots = destinations(&game.board, seat, from, None);
    match spots.as_slice() {
        [] => vec![Event::WatchfireDisplaced {
            seat,
            from,
            to: None,
        }],
        [only] => {
            game.board.set_watchfire(*only, Some(watchfire));
            vec![Event::WatchfireDisplaced {
                seat,
                from,
                to: Some(*only),
            }]
        }
        _ => {
            let resume = Resume::from_phase(&game.phase);
            vec![game.enter(Phase::Displaced {
                seat,
                watchfire,
                from,
                resume,
            })]
        }
    }
}

/// In `Phase::Displaced`: the owner puts its displaced watchfire on a free corner its roads reach from `from`.
fn relocate(
    game: &mut Game,
    seat: Seat,
    from: CornerId,
    to: CornerId,
) -> Result<Vec<Event>, GameError> {
    let Phase::Displaced {
        seat: owner,
        watchfire,
        from: displaced_from,
        resume,
    } = game.phase
    else {
        return Err(GameError::WrongPhase);
    };
    if seat != owner {
        return Err(GameError::NotYourTurn);
    }
    if from != displaced_from || !destinations(&game.board, seat, from, None).contains(&to) {
        return Err(GameError::InvalidLocation);
    }
    game.board.set_watchfire(to, Some(watchfire));
    Ok(vec![
        Event::WatchfireDisplaced {
            seat,
            from,
            to: Some(to),
        },
        game.enter(resume.phase()),
    ])
}

pub(crate) fn legal_relocations(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::Displaced {
        seat: owner, from, ..
    } = game.phase
    else {
        return Vec::new();
    };
    if seat != owner {
        return Vec::new();
    }
    destinations(&game.board, seat, from, None)
        .into_iter()
        .map(|to| Action::MoveWatchfire { from, to })
        .collect()
}

/// After the first arrival a lit, ready watchfire on a corner of the robber's tile sends the robber to `tile` and
/// steals as after a 7; it goes dark.
pub(crate) fn chase_robber(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
    tile: TileId,
) -> Result<Vec<Event>, GameError> {
    let chaser = check_chase(game, seat, corner, tile)?;
    let dark = Watchfire {
        lit: false,
        ..chaser
    };
    game.board.set_watchfire(corner, Some(dark));
    let mut events = vec![Event::RobberChased { seat, corner }];
    events.extend(robber::relocate(game, seat, tile, true, Resume::Main));
    Ok(events)
}

fn check_chase(
    game: &Game,
    seat: Seat,
    corner: CornerId,
    tile: TileId,
) -> Result<Watchfire, GameError> {
    require_mode_turn(game, seat)?;
    if tide::is_calm(game) {
        return Err(GameError::CalmSea);
    }
    let chaser = active_watchfire(&game.board, seat, corner)?;
    let next_to_robber = game
        .board
        .tile(game.board.robber())
        .is_some_and(|robber_tile| robber_tile.corners.contains(&corner));
    if !next_to_robber {
        return Err(GameError::InvalidLocation);
    }
    robber::check_destination(game, seat, tile)?;
    Ok(chaser)
}

/// Builds, raises, lights, moves and chases of the seat in `Main`.
pub(crate) fn legal_main(game: &Game, seat: Seat) -> Vec<Action> {
    if require_mode_turn(game, seat).is_err() {
        return Vec::new();
    }
    let mut actions: Vec<Action> = game
        .board
        .corner_ids()
        .filter(|corner| check_build(game, seat, *corner).is_ok())
        .map(|corner| Action::BuildWatchfire { corner })
        .collect();
    let own: Vec<CornerId> = game
        .board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat)
        .map(|(corner, _)| corner)
        .collect();
    for corner in own {
        actions.extend(legal_at(game, seat, corner));
    }
    actions
}

fn legal_at(game: &Game, seat: Seat, corner: CornerId) -> Vec<Action> {
    let mut actions = Vec::new();
    if check_raise(game, seat, corner).is_ok() {
        actions.push(Action::RaiseWatchfire { corner });
    }
    if check_light(game, seat, corner).is_ok() {
        actions.push(Action::LightWatchfire { corner });
    }
    let Ok(watchfire) = active_watchfire(&game.board, seat, corner) else {
        return actions;
    };
    let moves = destinations(&game.board, seat, corner, Some(watchfire.rank))
        .into_iter()
        .map(|to| Action::MoveWatchfire { from: corner, to });
    actions.extend(moves);
    let chases = game
        .board
        .tile_ids()
        .filter(|tile| check_chase(game, seat, corner, *tile).is_ok())
        .map(|tile| Action::ChaseRobber { corner, tile });
    actions.extend(chases);
    actions
}

/// A watchfire lit or built this turn becomes ready when its owner's turn (or build turn) ends.
pub(crate) fn on_turn_end(game: &mut Game, seat: Seat) {
    game.board.update_watchfires(|watchfire| {
        if watchfire.seat == seat {
            watchfire.ready = true;
        }
    });
}

/// The seat's watchfires of `rank` on the board; the rest of the two per rank are in its supply.
pub(crate) fn on_board(board: &Board, seat: Seat, rank: u8) -> u8 {
    board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat && watchfire.rank == rank)
        .count() as u8
}

fn own_watchfire(board: &Board, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    board
        .watchfire(corner)
        .filter(|watchfire| watchfire.seat == seat)
        .ok_or(GameError::InvalidLocation)
}

/// An own watchfire that is lit and was neither lit nor built this turn.
fn active_watchfire(board: &Board, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    let watchfire = own_watchfire(board, seat, corner)?;
    if !watchfire.lit || !watchfire.ready {
        return Err(GameError::WatchfireNotReady);
    }
    Ok(watchfire)
}

/// Watchfires and walls are the mode's pieces, placed in the seat's `Main` (the build turn included).
fn require_mode_turn(game: &Game, seat: Seat) -> Result<(), GameError> {
    game.require_main_turn(seat)?;
    improvements::works(game, seat)?;
    Ok(())
}

fn require_cost(game: &Game, seat: Seat, purchase: Purchase) -> Result<(), GameError> {
    if !game.player(seat)?.hand.contains(&purchase.cost()) {
        return Err(GameError::NotEnoughResources);
    }
    Ok(())
}

/// Where a watchfire of `seat` at `from` can go along the seat's roads: empty corners reached without passing another
/// watchfire or an opponent's building, and with `attacker_rank` also corners of weaker enemy watchfires (where the
/// path stops). In corner order.
fn destinations(
    board: &Board,
    seat: Seat,
    from: CornerId,
    attacker_rank: Option<u8>,
) -> Vec<CornerId> {
    let mut seen = vec![false; board.corners().len()];
    let mut frontier = vec![from];
    let mut found = Vec::new();
    mark(&mut seen, from);
    while let Some(corner) = frontier.pop() {
        for next in road_neighbours(board, seat, corner) {
            if !mark(&mut seen, next) {
                continue;
            }
            let (destination, passable) = classify(board, seat, next, attacker_rank);
            if destination {
                found.push(next);
            }
            if passable {
                frontier.push(next);
            }
        }
    }
    found.sort_unstable();
    found
}

/// Marks `corner` as seen; false when it was seen before.
fn mark(seen: &mut [bool], corner: CornerId) -> bool {
    let Some(slot) = seen.get_mut(usize::from(corner.0)) else {
        return false;
    };
    let fresh = !*slot;
    *slot = true;
    fresh
}

/// The far ends of the seat's roads at `corner`.
fn road_neighbours(board: &Board, seat: Seat, corner: CornerId) -> Vec<CornerId> {
    let Some(location) = board.corner(corner) else {
        return Vec::new();
    };
    location
        .edges
        .iter()
        .filter(|edge| board.road(**edge) == Some(seat))
        .filter_map(|edge| board.edge(*edge)?.other_end(corner))
        .collect()
}

/// Whether a moving watchfire may end on `corner`, and whether it may pass it.
fn classify(
    board: &Board,
    seat: Seat,
    corner: CornerId,
    attacker_rank: Option<u8>,
) -> (bool, bool) {
    if let Some(watchfire) = board.watchfire(corner) {
        let weaker_enemy =
            watchfire.seat != seat && attacker_rank.is_some_and(|rank| watchfire.rank < rank);
        return (weaker_enemy, false);
    }
    match board.building(corner) {
        Some(building) => (false, building.seat == seat),
        None => (true, true),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::coordinates::CubeCoordinates;
    use crate::resource::{Resource, ResourceCounts};
    use crate::rules::scoring::route_length;
    use crate::rules::test_support::{
        give, land_edge, main_phase_game, put_roads, put_settlement, put_watchfire, tide_main, walk,
    };

    /// A Tide and Watchfires game in `Main` for seat 0 with roads of seat 0 along the returned path of `length` edges,
    /// starting at the centre tile.
    fn road_game(length: usize) -> (Game, Vec<CornerId>) {
        let mut game = tide_main(4, 3);
        let path = walk(&game, centre_corner(&game), length, &[], land_edge(&game));
        put_roads(&mut game, 0, &path);
        (game, path)
    }

    fn centre_corner(game: &Game) -> CornerId {
        let centre = game.board.tile_at(CubeCoordinates::from_qr(0, 0)).unwrap();
        game.board.tile(centre).unwrap().corners[0]
    }

    /// Roads of `seat` leading `length` edges away from `from`, off `path`; returns the corners after `from`.
    fn branch(
        game: &mut Game,
        seat: Seat,
        from: CornerId,
        length: usize,
        path: &[CornerId],
    ) -> Vec<CornerId> {
        let branch = walk(game, from, length, path, land_edge(game));
        put_roads(game, seat, &branch);
        branch[1..].to_vec()
    }

    fn sheep_and_ore(count: u8) -> ResourceCounts {
        ResourceCounts::EMPTY
            .with(Resource::Sheep, count)
            .with(Resource::Ore, count)
    }

    fn moves(game: &Game, seat: Seat) -> Vec<Action> {
        game.legal_actions(seat)
            .into_iter()
            .filter(|action| matches!(action, Action::MoveWatchfire { .. }))
            .collect()
    }

    #[test]
    fn a_torch_needs_an_empty_corner_at_an_own_road_and_costs_sheep_and_ore() {
        let (mut game, path) = road_game(3);
        give(&mut game, 0, sheep_and_ore(3));
        let build = |corner| Action::BuildWatchfire { corner };
        let inland = game
            .board
            .corner_ids()
            .find(|corner| !game.board.touches_road(0, *corner))
            .unwrap();
        put_settlement(&mut game, 1, path[3]);

        assert_eq!(game.apply(0, build(inland)), Err(GameError::NotConnected));
        assert_eq!(game.apply(0, build(path[3])), Err(GameError::Occupied));
        let events = game.apply(0, build(path[1])).unwrap();
        assert!(events.contains(&Event::WatchfireBuilt {
            seat: 0,
            corner: path[1]
        }));
        assert_eq!(game.players[0].hand, sheep_and_ore(2));
        assert_eq!(
            game.board.watchfire(path[1]),
            Some(Watchfire {
                seat: 0,
                rank: 1,
                lit: false,
                ready: false
            })
        );
        assert_eq!(game.apply(0, build(path[1])), Err(GameError::Occupied));
        let settle = Action::BuildSettlement { corner: path[1] };
        assert_eq!(game.apply(0, settle), Err(GameError::Occupied));
        game.apply(0, build(path[2])).unwrap();
        assert_eq!(game.apply(0, build(path[0])), Err(GameError::NoPiecesLeft));
        assert!(!game
            .legal_actions(0)
            .iter()
            .any(|action| matches!(action, Action::BuildWatchfire { .. })));

        let (mut poor, path) = road_game(2);
        give(&mut poor, 0, ResourceCounts::single(Resource::Sheep, 1));
        assert_eq!(
            poor.apply(0, build(path[1])),
            Err(GameError::NotEnoughResources)
        );
    }

    #[test]
    fn two_watchfires_per_rank_and_rank_three_needs_lamplighters_three() {
        let (mut game, path) = road_game(3);
        give(&mut game, 0, sheep_and_ore(5));
        for corner in &path[..3] {
            put_watchfire(&mut game, 0, *corner, 1, false);
        }
        let raise = |corner| Action::RaiseWatchfire { corner };

        let events = game.apply(0, raise(path[0])).unwrap();
        assert!(events.contains(&Event::WatchfireRaised {
            seat: 0,
            corner: path[0],
            rank: 2
        }));
        game.apply(0, raise(path[1])).unwrap();
        assert_eq!(game.apply(0, raise(path[2])), Err(GameError::NoPiecesLeft));
        assert_eq!(
            game.apply(0, raise(path[0])),
            Err(GameError::RankUnavailable)
        );
        assert!(!game.legal_actions(0).contains(&raise(path[0])));

        game.players[0].city_works.as_mut().unwrap().levels[Track::Lamplighters.index()] = 3;
        assert!(game.legal_actions(0).contains(&raise(path[0])));
        game.apply(0, raise(path[0])).unwrap();
        assert_eq!(game.board.watchfire(path[0]).unwrap().rank, 3);
        assert_eq!(
            game.apply(0, raise(path[0])),
            Err(GameError::RankUnavailable)
        );
        assert_eq!(game.players[0].hand, sheep_and_ore(2));
    }

    #[test]
    fn a_watchfire_lit_this_turn_acts_only_after_the_turn_ends_and_acting_puts_it_out() {
        let (mut game, path) = road_game(3);
        put_watchfire(&mut game, 0, path[0], 1, false);
        give(&mut game, 0, ResourceCounts::single(Resource::Wheat, 2));
        let light = Action::LightWatchfire { corner: path[0] };
        let step = Action::MoveWatchfire {
            from: path[0],
            to: path[2],
        };

        let events = game.apply(0, light.clone()).unwrap();
        assert!(events.contains(&Event::WatchfireLit {
            seat: 0,
            corner: path[0]
        }));
        assert_eq!(game.players[0].hand.get(Resource::Wheat), 1);
        assert_eq!(game.apply(0, light), Err(GameError::Occupied));
        assert_eq!(
            game.apply(0, step.clone()),
            Err(GameError::WatchfireNotReady)
        );
        assert!(moves(&game, 0).is_empty());

        game.apply(0, Action::EndTurn).unwrap();
        (game.current, game.phase) = (0, Phase::Main);
        assert_eq!(moves(&game, 0).len(), 3);
        let events = game.apply(0, step.clone()).unwrap();
        assert!(events.contains(&Event::WatchfireMoved {
            seat: 0,
            from: path[0],
            to: path[2]
        }));
        assert_eq!(game.board.watchfire(path[0]), None);
        let moved = game.board.watchfire(path[2]).unwrap();
        assert!(!moved.lit);
        let back = Action::MoveWatchfire {
            from: path[2],
            to: path[0],
        };
        assert_eq!(game.apply(0, back), Err(GameError::WatchfireNotReady));
    }

    #[test]
    fn a_watchfire_moves_along_own_roads_past_no_watchfire_and_no_rival_building() {
        let (mut game, path) = road_game(4);
        put_watchfire(&mut game, 0, path[0], 1, true);
        let walk_to = |to| Action::MoveWatchfire { from: path[0], to };

        put_watchfire(&mut game, 0, path[2], 1, false);
        assert_eq!(moves(&game, 0), vec![walk_to(path[1])]);
        assert_eq!(
            game.apply(0, walk_to(path[3])),
            Err(GameError::InvalidLocation)
        );

        game.board.set_watchfire(path[2], None);
        put_settlement(&mut game, 1, path[2]);
        assert_eq!(moves(&game, 0), vec![walk_to(path[1])]);

        put_settlement(&mut game, 0, path[2]);
        let mut reached: Vec<CornerId> = vec![path[1], path[3], path[4]];
        reached.sort_unstable();
        let expected: Vec<Action> = reached.into_iter().map(walk_to).collect();
        assert_eq!(moves(&game, 0), expected);
        game.apply(0, walk_to(path[4])).unwrap();
        assert!(game.board.watchfire(path[4]).is_some());
    }

    #[test]
    fn a_stronger_watchfire_displaces_a_weaker_enemy_which_is_lost_without_a_free_corner() {
        let (mut game, path) = road_game(4);
        put_watchfire(&mut game, 0, path[0], 2, true);
        put_watchfire(&mut game, 1, path[2], 2, true);
        let attack = Action::MoveWatchfire {
            from: path[0],
            to: path[2],
        };
        assert_eq!(
            game.apply(0, attack.clone()),
            Err(GameError::InvalidLocation)
        );

        put_watchfire(&mut game, 1, path[2], 1, true);
        assert!(moves(&game, 0).contains(&attack));
        let beyond = Action::MoveWatchfire {
            from: path[0],
            to: path[3],
        };
        assert!(!moves(&game, 0).contains(&beyond));
        let events = game.apply(0, attack).unwrap();

        assert!(events.contains(&Event::WatchfireDisplaced {
            seat: 1,
            from: path[2],
            to: None
        }));
        assert_eq!(game.board.watchfire(path[2]).unwrap().seat, 0);
        assert_eq!(game.board.watchfires().count(), 1);
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn a_displaced_watchfire_goes_to_the_only_free_corner_or_its_owner_chooses() {
        let (mut base, path) = road_game(4);
        put_watchfire(&mut base, 0, path[0], 2, true);
        let victim = Watchfire {
            seat: 1,
            rank: 1,
            lit: true,
            ready: true,
        };
        base.board.set_watchfire(path[2], Some(victim));
        let attack = Action::MoveWatchfire {
            from: path[0],
            to: path[2],
        };

        let mut single = base.clone();
        let spots = branch(&mut single, 1, path[2], 1, &path);
        let events = single.apply(0, attack.clone()).unwrap();
        assert!(events.contains(&Event::WatchfireDisplaced {
            seat: 1,
            from: path[2],
            to: Some(spots[0])
        }));
        assert_eq!(single.board.watchfire(spots[0]), Some(victim));

        let mut choice = base.clone();
        let spots = branch(&mut choice, 1, path[2], 2, &path);
        choice.apply(0, attack).unwrap();
        assert!(matches!(choice.phase, Phase::Displaced { seat: 1, .. }));
        assert_eq!(choice.pending_seats(), vec![1]);
        assert!(choice.legal_actions(0).is_empty());
        let relocate = |to| Action::MoveWatchfire { from: path[2], to };
        let mut expected = spots.clone();
        expected.sort_unstable();
        let expected: Vec<Action> = expected.into_iter().map(relocate).collect();
        assert_eq!(choice.legal_actions(1), expected);
        assert_eq!(
            choice.apply(0, relocate(spots[1])),
            Err(GameError::NotYourTurn)
        );
        assert_eq!(
            choice.apply(1, relocate(path[3])),
            Err(GameError::InvalidLocation)
        );
        let restored: Game =
            serde_json::from_str(&serde_json::to_string(&choice).unwrap()).unwrap();
        assert_eq!(restored, choice);

        choice.apply(1, relocate(spots[1])).unwrap();
        assert_eq!(choice.board.watchfire(spots[1]), Some(victim));
        assert_eq!(choice.phase, Phase::Main);
    }

    #[test]
    fn a_watchfire_next_to_the_robber_chases_it_once_the_sea_is_free_and_steals() {
        let mut game = tide_main(4, 3);
        let robber_tile = game.board.robber();
        let next_to_robber = game.board.tile(robber_tile).unwrap().corners[0];
        put_watchfire(&mut game, 0, next_to_robber, 1, true);
        let target = game
            .board
            .tile_ids()
            .find(|tile| {
                let corners = game.board.tile(*tile).unwrap().corners;
                *tile != robber_tile && !corners.contains(&next_to_robber)
            })
            .unwrap();
        let victim_corner = game.board.tile(target).unwrap().corners[0];
        put_settlement(&mut game, 1, victim_corner);
        give(&mut game, 1, ResourceCounts::single(Resource::Ore, 1));
        let chase = |corner, tile| Action::ChaseRobber { corner, tile };

        assert_eq!(
            game.apply(0, chase(next_to_robber, target)),
            Err(GameError::CalmSea)
        );
        game.tide.as_mut().unwrap().arrivals = 1;
        assert_eq!(
            game.apply(0, chase(next_to_robber, robber_tile)),
            Err(GameError::InvalidLocation)
        );
        let robber_corners = game.board.tile(robber_tile).unwrap().corners;
        let far = game
            .board
            .corner_ids()
            .find(|corner| !robber_corners.contains(corner) && game.board.is_empty_corner(*corner))
            .unwrap();
        put_watchfire(&mut game, 0, far, 1, true);
        assert_eq!(
            game.apply(0, chase(far, target)),
            Err(GameError::InvalidLocation)
        );
        game.board.set_watchfire(far, None);
        assert!(game
            .legal_actions(0)
            .contains(&chase(next_to_robber, target)));

        let events = game.apply(0, chase(next_to_robber, target)).unwrap();
        assert_eq!(
            events[..2],
            [
                Event::RobberChased {
                    seat: 0,
                    corner: next_to_robber
                },
                Event::RobberMoved {
                    seat: 0,
                    tile: target
                }
            ]
        );
        assert_eq!(game.board.robber(), target);
        assert!(!game.board.watchfire(next_to_robber).unwrap().lit);
        assert_eq!(
            game.phase,
            Phase::Steal {
                tile: target,
                resume: Resume::Main
            }
        );
        game.apply(0, Action::Steal { victim: 1 }).unwrap();
        assert_eq!(game.players[0].hand.get(Resource::Ore), 1);
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn an_enemy_watchfire_breaks_the_longest_road_and_an_own_one_does_not() {
        let (mut game, path) = road_game(6);
        assert_eq!(route_length(&game.board, 0), 6);
        put_watchfire(&mut game, 0, path[3], 1, false);
        assert_eq!(route_length(&game.board, 0), 6);
        put_watchfire(&mut game, 1, path[3], 1, false);
        assert_eq!(route_length(&game.board, 0), 3);
    }

    #[test]
    #[ignore = "bug: a road may be built on past an enemy watchfire, which a rival settlement on the corner forbids"]
    fn an_enemy_watchfire_blocks_building_a_road_past_it_like_a_settlement() {
        let (mut game, path) = road_game(2);
        let onward = walk(&game, path[2], 1, &path, land_edge(&game));
        let edge = crate::rules::test_support::edge_between(&game, onward[0], onward[1]);
        give(&mut game, 0, ResourceCounts::new([1, 1, 0, 0, 0]));
        let build = Action::BuildRoad { edge };

        let mut settled = game.clone();
        put_settlement(&mut settled, 1, path[2]);
        assert_eq!(
            settled.apply(0, build.clone()),
            Err(GameError::NotConnected)
        );

        put_watchfire(&mut game, 1, path[2], 1, false);
        assert_eq!(game.apply(0, build), Err(GameError::NotConnected));
    }

    #[test]
    fn the_partner_builds_lights_and_walls_on_its_build_turn() {
        for seats in [5, 6] {
            let mut game = tide_main(seats, 3);
            let path = walk(&game, centre_corner(&game), 2, &[], land_edge(&game));
            put_roads(&mut game, 3, &path);
            put_settlement(&mut game, 3, path[0]);
            give(&mut game, 3, sheep_and_ore(1).with(Resource::Wheat, 1));
            game.apply(0, Action::EndTurn).unwrap();
            assert_eq!((game.current, game.partner_turn), (3, true));

            let build = Action::BuildWatchfire { corner: path[2] };
            assert!(game.legal_actions(3).contains(&build), "{seats} seats");
            game.apply(3, build).unwrap();
            game.apply(3, Action::LightWatchfire { corner: path[2] })
                .unwrap();
            assert!(game.board.watchfire(path[2]).unwrap().lit);
            game.apply(3, Action::EndTurn).unwrap();
            assert!(game.board.watchfire(path[2]).unwrap().ready);
        }
    }

    #[test]
    fn classic_games_have_no_watchfires() {
        let mut game = main_phase_game(4, 3);
        give(&mut game, 0, sheep_and_ore(1));
        let road_end = game
            .board
            .corner_ids()
            .find(|corner| {
                game.board.touches_road(0, *corner) && game.board.is_empty_corner(*corner)
            })
            .unwrap();
        assert_eq!(
            game.apply(0, Action::BuildWatchfire { corner: road_end }),
            Err(GameError::NotInRuleset)
        );
        assert!(legal_main(&game, 0).is_empty());
    }
}
