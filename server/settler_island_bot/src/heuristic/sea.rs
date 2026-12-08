use std::collections::VecDeque;

use settler_island_game::{Action, Board, CornerId, EdgeId, PlayerView, Seat, TileId, TileKind};

use super::evaluation::{port_point_worth, seat_production, site_value, Production};

/// Two landfall points on top of the settlement's own worth, in the pips a site is scored with.
const LANDFALL_WORTH: f64 = 10.0;
/// The free card for the finder, and the land the mist may hide.
const CHART_WORTH: f64 = 2.0;
/// A site that may turn up in the mist: less than a known one, since half the mist is sea.
const MIST_WORTH: f64 = 8.0;
/// A landfall or mist this valuable is within a few ships: worth going for before the home island is full.
const EXPLORE_PRIORITY: f64 = 3.0;
/// Each further ship on the way to a site cuts its worth.
const SHIP_DECAY: f64 = 0.7;
const SHIP_SEARCH_DEPTH: u32 = 8;
/// A move must pay this much more than leaving the ship where it is.
const MOVE_MARGIN: f64 = 1.5;
/// Per ship, scaled like the robber's pips by the victim's squared points.
const SHIP_BLOCK_WORTH: f64 = 3.0;
const OWN_SHIP_PENALTY: f64 = 60.0;

/// Extra worth of a settlement on an island the seat has not settled and holds no landfall for.
pub(crate) fn landfall_bonus(view: &PlayerView, seat: Seat, corner: CornerId) -> f64 {
    let board = &view.board;
    if !board.has_sea() {
        return 0.0;
    }
    let Some(island) = board.island_at(corner) else {
        return 0.0;
    };
    let held = view
        .players
        .get(usize::from(seat))
        .is_some_and(|player| player.landfalls.contains(&island));
    let settled = board
        .buildings_of(seat)
        .any(|(own, _)| board.island_at(own) == Some(island));
    if held || settled {
        0.0
    } else {
        LANDFALL_WORTH
    }
}

/// What a settlement on `corner` is worth: production, port and landfall.
pub(crate) fn settlement_value(
    view: &PlayerView,
    seat: Seat,
    corner: CornerId,
    existing: &Production,
) -> f64 {
    site_value(&view.board, corner, existing, port_point_worth(view, seat))
        + landfall_bonus(view, seat, corner)
}

/// An edge a ship could sail on, whoever it would belong to.
fn open_water(board: &Board, edge: EdgeId, ignoring: Option<EdgeId>) -> bool {
    let corsair_here = board
        .corsair()
        .is_some_and(|tile| board.edge_tiles(edge).contains(&tile));
    board.edge_touches(edge, TileKind::carries_ships)
        && !corsair_here
        && board.road(edge).is_none()
        && (board.ship(edge).is_none() || Some(edge) == ignoring)
}

fn in_fleet(board: &Board, seat: Seat, corner: CornerId, ignoring: Option<EdgeId>) -> bool {
    board
        .building(corner)
        .is_some_and(|building| building.seat == seat)
        || board.touches_road(seat, corner)
        || board.touches_ship(seat, corner, ignoring)
}

/// Worth of the best free site within a few ships of the edge's outer end, plus the charting bonus. `ignoring` is a
/// ship that counts as lifted, so a standing ship and a possible target are scored on the same footing.
pub(crate) fn ship_value(
    view: &PlayerView,
    seat: Seat,
    edge: EdgeId,
    ignoring: Option<EdgeId>,
) -> f64 {
    let existing = seat_production(&view.board, seat);
    route_value(view, seat, edge, ignoring, |corner| {
        settlement_value(view, seat, corner, &existing)
    })
}

/// Like `ship_value`, but only the landfall and the mist count: what the sea offers that the roads cannot.
fn exploring_value(view: &PlayerView, seat: Seat, edge: EdgeId) -> f64 {
    route_value(view, seat, edge, None, |corner| {
        landfall_bonus(view, seat, corner)
    })
}

fn route_value(
    view: &PlayerView,
    seat: Seat,
    edge: EdgeId,
    ignoring: Option<EdgeId>,
    site_worth: impl Fn(CornerId) -> f64,
) -> f64 {
    let board = &view.board;
    let Some(location) = board.edge(edge) else {
        return 0.0;
    };
    let mut starts: Vec<CornerId> = location
        .corners
        .iter()
        .copied()
        .filter(|corner| !in_fleet(board, seat, *corner, ignoring.or(Some(edge))))
        .collect();
    if starts.is_empty() {
        starts = location.corners.to_vec();
    }
    let charting = if view.uncharted_left > 0
        && board.edge_touches(edge, |kind| kind == TileKind::Uncharted)
    {
        CHART_WORTH
    } else {
        0.0
    };
    let sailing = sites_by_sea(view, seat, edge, &starts, ignoring)
        .into_iter()
        .map(|(corner, distance)| {
            let worth = if board.is_settlement_site(corner) {
                site_worth(corner)
            } else {
                MIST_WORTH
            };
            worth * SHIP_DECAY.powi(distance as i32)
        })
        .fold(0.0, f64::max);
    sailing + charting
}

/// A corner on the rim of the mist while tiles are still face down: land may turn up there.
fn mist_corner(view: &PlayerView, corner: CornerId) -> bool {
    let board = &view.board;
    view.uncharted_left > 0
        && board.corner(corner).is_some_and(|location| {
            location
                .tiles
                .iter()
                .filter_map(|tile| board.tile(*tile))
                .any(|tile| tile.kind == TileKind::Uncharted)
        })
}

/// Breadth-first over open water, never through another seat's building; the edge itself counts as sailed.
fn sites_by_sea(
    view: &PlayerView,
    seat: Seat,
    sailed: EdgeId,
    starts: &[CornerId],
    ignoring: Option<EdgeId>,
) -> Vec<(CornerId, u32)> {
    let board = &view.board;
    let mut distance = vec![None; board.corners().len()];
    let mut queue = VecDeque::new();
    for start in starts {
        distance[usize::from(start.0)] = Some(0);
        queue.push_back(*start);
    }
    let mut sites = Vec::new();
    while let Some(corner) = queue.pop_front() {
        let here = distance[usize::from(corner.0)].unwrap_or(0);
        if board.is_settlement_site(corner) || mist_corner(view, corner) {
            sites.push((corner, here));
        }
        let blocked = board
            .building(corner)
            .is_some_and(|building| building.seat != seat);
        let Some(location) = board.corner(corner) else {
            continue;
        };
        if blocked || here >= SHIP_SEARCH_DEPTH {
            continue;
        }
        let onward = location
            .edges
            .iter()
            .filter(|edge| **edge != sailed && open_water(board, **edge, ignoring))
            .filter_map(|edge| board.edge(*edge)?.other_end(corner));
        for next in onward {
            let slot = &mut distance[usize::from(next.0)];
            if slot.is_none() {
                *slot = Some(here + 1);
                queue.push_back(next);
            }
        }
    }
    sites
}

/// Edges where a ship could be laid next: open water at an own building or the open end of an own ship.
fn ship_edges(board: &Board, seat: Seat) -> impl Iterator<Item = EdgeId> + '_ {
    board.edge_ids().filter(move |edge| {
        let Some(location) = board.edge(*edge) else {
            return false;
        };
        open_water(board, *edge, None)
            && location
                .corners
                .iter()
                .any(|corner| match board.building(*corner) {
                    Some(building) => building.seat == seat,
                    None => board.touches_ship(seat, *corner, None),
                })
    })
}

/// A landfall or the mist lies within a few ships of the seat's network.
pub(crate) fn explores(view: &PlayerView, seat: Seat) -> bool {
    let board = &view.board;
    let ships_left = view
        .players
        .get(usize::from(seat))
        .is_some_and(|player| player.ships_left > 0);
    let landfall_ready = board.corner_ids().any(|corner| {
        board.is_settlement_site(corner)
            && (board.touches_road(seat, corner) || board.touches_ship(seat, corner, None))
            && landfall_bonus(view, seat, corner) > 0.0
    });
    board.has_sea()
        && ships_left
        && !landfall_ready
        && ship_edges(board, seat).any(|edge| exploring_value(view, seat, edge) >= EXPLORE_PRIORITY)
}

/// Whether the best next ship leads somewhere worth more than the best next road.
pub(crate) fn ship_beats_road(view: &PlayerView, seat: Seat) -> bool {
    let board = &view.board;
    if !board.has_sea() {
        return false;
    }
    let ship = ship_edges(board, seat)
        .map(|edge| ship_value(view, seat, edge, None))
        .fold(0.0, f64::max);
    let port = port_point_worth(view, seat);
    let road = board
        .edge_ids()
        .filter(|edge| {
            board.road(*edge).is_none()
                && board.ship(*edge).is_none()
                && board.edge_touches(*edge, TileKind::is_land)
        })
        .filter(|edge| {
            board.edge(*edge).is_some_and(|location| {
                location.corners.iter().any(|corner| {
                    board.building(*corner).is_none() && board.touches_road(seat, *corner)
                        || board
                            .building(*corner)
                            .is_some_and(|building| building.seat == seat)
                })
            })
        })
        .map(|edge| super::evaluation::road_value(board, seat, edge, port))
        .fold(0.0, f64::max);
    ship > road
}

/// The best bought or free ship among the legal actions, with its worth.
pub(crate) fn best_ship_build(
    view: &PlayerView,
    seat: Seat,
    legal: &[Action],
) -> Option<(Action, f64)> {
    legal
        .iter()
        .filter_map(|action| match action {
            Action::BuildShip { edge } => Some((action, ship_value(view, seat, *edge, None))),
            _ => None,
        })
        .filter(|(_, value)| *value > 0.0)
        .max_by(|first, second| first.1.total_cmp(&second.1))
        .map(|(action, value)| (action.clone(), value))
}

/// The free move that gains the most over leaving the ship in place, if it gains enough.
pub(crate) fn ship_move(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    let mut staying: Vec<(EdgeId, f64)> = Vec::new();
    let mut best: Option<(&Action, f64)> = None;
    for action in legal {
        let Action::MoveShip { from, to } = action else {
            continue;
        };
        let stay = match staying.iter().find(|(edge, _)| edge == from) {
            Some((_, value)) => *value,
            None => {
                let value = ship_value(view, seat, *from, Some(*from));
                staying.push((*from, value));
                value
            }
        };
        let gain = ship_value(view, seat, *to, Some(*from)) - stay;
        if gain > MOVE_MARGIN && best.is_none_or(|(_, top)| gain > top) {
            best = Some((action, gain));
        }
    }
    best.map(|(action, _)| action.clone())
}

/// Ships on the corsair's tile are blocked; the leader's count most, own ones are a cost, and the robbed card is a bonus.
pub(crate) fn corsair_value(
    view: &PlayerView,
    seat: Seat,
    tile: TileId,
    victim: Option<Seat>,
) -> f64 {
    let board = &view.board;
    let points_weight = |owner: Seat| {
        let points = view
            .players
            .get(usize::from(owner))
            .map_or(0.0, |player| f64::from(player.points) + 1.0);
        points * points
    };
    let blocked: f64 = board
        .tile_edges(tile)
        .into_iter()
        .filter_map(|edge| board.ship(edge))
        .map(|owner| {
            if owner == seat {
                -OWN_SHIP_PENALTY
            } else {
                SHIP_BLOCK_WORTH * points_weight(owner)
            }
        })
        .sum();
    blocked + victim.map_or(0.0, points_weight)
}

#[cfg(test)]
mod tests {
    use std::collections::VecDeque;

    use serde_json::{json, Value};
    use settler_island_game::{
        Action, Board, CornerId, EdgeId, Game, GameSettings, Phase, PlayerView, Resume,
        RuleOptions, Ruleset, Scenario, Seat, TileKind,
    };

    use crate::heuristic::HeuristicBot;
    use crate::Bot;

    /// Beyond this many ships a target is worth too little to move for.
    const CLEAR_STEPS: u32 = 4;

    fn after_setup(scenario: Scenario, seed: u64) -> Game {
        let mut game = Game::new(GameSettings {
            seats: 3,
            points_to_win: 13,
            seed,
            rules: RuleOptions::default(),
            scenario,
            ruleset: Ruleset::Classic,
        })
        .unwrap();
        let mut bots: Vec<HeuristicBot> = (0..3).map(|_| HeuristicBot::new()).collect();
        while *game.phase() != Phase::Roll {
            let seat = game.current_seat();
            let action =
                bots[usize::from(seat)].choose(&game.view(Some(seat)), &game.legal_actions(seat));
            game.apply(seat, action).unwrap();
        }
        game
    }

    /// The game with `edit` applied to its serialized state: the only way to stage a position.
    fn edited(game: &Game, edit: impl FnOnce(&mut Value)) -> Game {
        let mut state = serde_json::to_value(game).unwrap();
        edit(&mut state);
        serde_json::from_value(state).unwrap()
    }

    fn main_with_hand(game: &Game, hand: [u8; 5]) -> Game {
        let seat = usize::from(game.current_seat());
        edited(game, |state| {
            state["phase"] = serde_json::to_value(Phase::Main).unwrap();
            state["players"][seat]["hand"] = json!(hand);
        })
    }

    fn with_ships(game: &Game, ships: &[(EdgeId, Seat)]) -> Game {
        edited(game, |state| {
            let mut slots = vec![Value::Null; game.board().edges().len()];
            for (edge, seat) in ships {
                slots[usize::from(edge.0)] = json!(seat);
            }
            state["board"]["ships"] = Value::Array(slots);
        })
    }

    fn free_sea_edge(board: &Board, edge: EdgeId) -> bool {
        let corsair_here = board
            .corsair()
            .is_some_and(|tile| board.edge_tiles(edge).contains(&tile));
        board.edge_touches(edge, TileKind::carries_ships)
            && !corsair_here
            && board.ship(edge).is_none()
            && board.road(edge).is_none()
    }

    /// Ship edges from the corners to a free site on an island the seat has not settled; `None` when out of reach.
    fn steps_to_new_island(view: &PlayerView, seat: Seat, from: &[CornerId]) -> Option<u32> {
        let board = &view.board;
        let landfalls = &view.players[usize::from(seat)].landfalls;
        let settled = |corner: CornerId| {
            board
                .buildings_of(seat)
                .any(|(own, _)| board.island_at(own) == board.island_at(corner))
        };
        let mut distance = vec![None; board.corners().len()];
        let mut queue: VecDeque<CornerId> = from.iter().copied().collect();
        for corner in from {
            distance[usize::from(corner.0)] = Some(0);
        }
        while let Some(corner) = queue.pop_front() {
            let here = distance[usize::from(corner.0)]?;
            let island = board.island_at(corner);
            let new_island =
                island.is_some_and(|island| !landfalls.contains(&island)) && !settled(corner);
            if new_island && board.is_settlement_site(corner) {
                return Some(here);
            }
            let walled = board
                .building(corner)
                .is_some_and(|building| building.seat != seat);
            if walled {
                continue;
            }
            for edge in &board.corner(corner)?.edges {
                let next = board.edge(*edge)?.other_end(corner)?;
                let slot = &mut distance[usize::from(next.0)];
                if free_sea_edge(board, *edge) && slot.is_none() {
                    *slot = Some(here + 1);
                    queue.push_back(next);
                }
            }
        }
        None
    }

    fn own_corners(view: &PlayerView, seat: Seat) -> Vec<CornerId> {
        view.board
            .buildings_of(seat)
            .map(|(corner, _)| corner)
            .collect()
    }

    /// Every free home site is taken by another seat, so only the sea leads on.
    fn without_home_sites(game: &Game) -> Game {
        let board = game.board();
        let rival = (game.current_seat() + 1) % 3;
        let taken: Vec<usize> = board
            .corner_ids()
            .filter(|corner| {
                board.is_settlement_site(*corner) && board.touches_start_island(*corner)
            })
            .map(|corner| usize::from(corner.0))
            .collect();
        edited(game, |state| {
            for corner in taken {
                state["board"]["buildings"][corner] = json!({"seat": rival, "kind": "Settlement"});
            }
        })
    }

    fn ship_corners(view: &PlayerView, seat: Seat) -> Vec<CornerId> {
        view.board
            .corner_ids()
            .filter(|corner| view.board.touches_ship(seat, *corner, None))
            .collect()
    }

    #[test]
    fn builds_a_ship_toward_an_unearned_island_when_the_start_island_is_full() {
        let (mut checked, mut closer) = (0, 0);
        for seed in 0..20 {
            let setup = after_setup(Scenario::OuterReefs, seed);
            let game = without_home_sites(&main_with_hand(&setup, [0, 2, 2, 0, 0]));
            let seat = game.current_seat();
            let view = game.view(Some(seat));
            let legal = game.legal_actions(seat);
            let before = steps_to_new_island(&view, seat, &own_corners(&view, seat));
            let Some(before) = before.filter(|_| {
                legal
                    .iter()
                    .any(|action| matches!(action, Action::BuildShip { .. }))
            }) else {
                continue;
            };

            let chosen = HeuristicBot::new().choose(&view, &legal);

            assert!(
                matches!(chosen, Action::BuildShip { .. }),
                "seed {seed}: {chosen:?}"
            );
            let mut after_game = game.clone();
            after_game.apply(seat, chosen).unwrap();
            let after_view = after_game.view(Some(seat));
            let own_after: Vec<CornerId> = own_corners(&after_view, seat)
                .into_iter()
                .chain(ship_corners(&after_view, seat))
                .collect();
            let after = steps_to_new_island(&after_view, seat, &own_after);
            // The bot may prefer a better site that is as far away, never one that is farther.
            assert!(
                after.is_some_and(|steps| steps <= before),
                "seed {seed}: {after:?} vs {before}"
            );
            closer += usize::from(after.is_some_and(|steps| steps < before));
            checked += 1;
        }
        assert!(checked >= 3, "only {checked} seeds had a coastal start");
        assert!(closer * 4 >= checked * 3, "closer in {closer} of {checked}");
    }

    #[test]
    fn moves_an_open_ship_that_points_away_from_the_islands() {
        let mut checked = 0;
        for seed in 0..100 {
            let setup = after_setup(Scenario::OuterReefs, seed);
            let base = without_home_sites(&main_with_hand(&setup, [0; 5]));
            let seat = base.current_seat();
            let view = base.view(Some(seat));
            let board = &view.board;
            let options: Vec<(EdgeId, Option<u32>)> = own_corners(&view, seat)
                .into_iter()
                .flat_map(|corner| {
                    board
                        .corner(corner)
                        .unwrap()
                        .edges
                        .iter()
                        .copied()
                        .map(move |edge| (corner, edge))
                })
                .filter(|(_, edge)| free_sea_edge(board, *edge))
                .map(|(corner, edge)| {
                    let far = board.edge(edge).unwrap().other_end(corner).unwrap();
                    (edge, steps_to_new_island(&view, seat, &[far]))
                })
                .collect();
            let best = options.iter().filter_map(|(_, steps)| *steps).min();
            let worst = options.iter().find(|(_, steps)| {
                steps.is_none_or(|steps| best.is_some_and(|best| steps >= best + 2))
            });
            let (Some(best), Some((worst_edge, _))) =
                (best.filter(|steps| *steps <= CLEAR_STEPS), worst)
            else {
                continue;
            };
            let best_edge = options
                .iter()
                .find(|(_, steps)| *steps == Some(best))
                .unwrap()
                .0;

            let game = with_ships(&base, &[(*worst_edge, seat)]);
            let wrong =
                HeuristicBot::new().choose(&game.view(Some(seat)), &game.legal_actions(seat));
            let game_right = with_ships(&base, &[(best_edge, seat)]);
            let right = HeuristicBot::new().choose(
                &game_right.view(Some(seat)),
                &game_right.legal_actions(seat),
            );

            assert!(
                matches!(wrong, Action::MoveShip { from, .. } if from == *worst_edge),
                "seed {seed}: {wrong:?}"
            );
            assert!(
                !matches!(right, Action::MoveShip { .. }),
                "seed {seed}: {right:?}"
            );
            checked += 1;
        }
        assert!(checked >= 3, "only {checked} seeds could stage the ships");
    }

    /// Seat 2 leads and holds a ship on an edge of the corsair's new tile; the others have no buildings left to rob.
    #[test]
    fn corsair_replaces_a_robber_without_a_target() {
        let setup = after_setup(Scenario::OuterReefs, 1);
        let board = setup.board();
        let ship = board
            .edge_ids()
            .find(|edge| free_sea_edge(board, *edge) && board.edge_tiles(*edge).len() == 2)
            .unwrap();
        let corners = board.corners().len();
        let staged = with_ships(&setup, &[(ship, 2)]);
        let staged = edited(&staged, |state| {
            state["phase"] = serde_json::to_value(Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main,
            })
            .unwrap();
            state["players"][2]["hand"] = json!([1, 1, 0, 0, 0]);
            for corner in 0..corners {
                let building = &state["board"]["buildings"][corner];
                if !building.is_null() && building["seat"] != json!(0) {
                    state["board"]["buildings"][corner] = Value::Null;
                }
            }
        });
        let mut view = staged.view(Some(0));
        view.players[2].points = 8;
        let legal = staged.legal_actions(0);

        let chosen = HeuristicBot::new().choose(&view, &legal);

        let Action::MoveCorsair { tile, victim } = chosen else {
            panic!("{chosen:?}");
        };
        assert_eq!(victim, Some(2));
        assert!(view.board.edge_tiles(ship).contains(&tile));
    }

    #[test]
    fn robber_stays_the_pick_when_it_has_a_good_target_and_no_ship_is_in_reach() {
        let setup = after_setup(Scenario::OuterReefs, 1);
        let staged = edited(&setup, |state| {
            state["phase"] = serde_json::to_value(Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main,
            })
            .unwrap();
        });
        let view = staged.view(Some(0));

        let chosen = HeuristicBot::new().choose(&view, &staged.legal_actions(0));

        assert!(matches!(chosen, Action::MoveRobber { .. }), "{chosen:?}");
    }
}
