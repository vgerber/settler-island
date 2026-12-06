use crate::action::Action;
use crate::board::{TileId, TileKind};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::Phase;
use crate::rules::robber;

/// The corsair to another sea tile, then the steal from `victim`, who must be one of the seats with a ship on the
/// tile's edges (and `None` exactly when there is none, or the move steals nothing).
pub(crate) fn move_corsair(
    game: &mut Game,
    seat: Seat,
    tile: TileId,
    victim: Option<Seat>,
) -> Result<Vec<Event>, GameError> {
    check_move(game, seat, tile)?;
    let Phase::MoveRobber { then_steal, resume } = game.phase else {
        return Err(GameError::WrongPhase);
    };
    let offered = if then_steal {
        victims(game, seat, tile)
    } else {
        Vec::new()
    };
    let valid = match victim {
        Some(victim) => offered.contains(&victim),
        None => offered.is_empty(),
    };
    if !valid {
        return Err(GameError::InvalidVictim);
    }
    game.board.set_corsair(tile);
    let mut events = vec![Event::CorsairMoved { seat, tile, victim }];
    if let Some(victim) = victim {
        events.push(robber::take_random_card(game, seat, victim)?);
    }
    events.push(game.enter(resume.phase()));
    Ok(events)
}

/// Every corsair move with each victim it may rob; nothing on maps without the corsair.
pub(crate) fn legal_moves(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::MoveRobber { then_steal, .. } = game.phase else {
        return Vec::new();
    };
    let tiles = game
        .board
        .tile_ids()
        .filter(|tile| check_move(game, seat, *tile).is_ok());
    tiles
        .flat_map(|tile| {
            let offered = if then_steal {
                victims(game, seat, tile)
            } else {
                Vec::new()
            };
            if offered.is_empty() {
                return vec![Action::MoveCorsair { tile, victim: None }];
            }
            offered
                .into_iter()
                .map(|victim| Action::MoveCorsair {
                    tile,
                    victim: Some(victim),
                })
                .collect()
        })
        .collect()
}

/// The mover's turn in `MoveRobber`, a map with the corsair, and a sea tile other than the corsair's.
fn check_move(game: &Game, seat: Seat, tile: TileId) -> Result<(), GameError> {
    game.require_turn(seat)?;
    if !matches!(game.phase, Phase::MoveRobber { .. }) {
        return Err(GameError::WrongPhase);
    }
    let Some(current) = game.board.corsair() else {
        return Err(GameError::InvalidLocation);
    };
    let is_sea = game
        .board
        .tile(tile)
        .is_some_and(|tile| tile.kind == TileKind::Sea);
    if !is_sea || tile == current {
        return Err(GameError::InvalidLocation);
    }
    Ok(())
}

/// Other seats with a ship on one of the tile's edges and at least one card, in seat order; the newcomer shelter
/// spares its seats as it does from the robber's steal.
fn victims(game: &Game, thief: Seat, tile: TileId) -> Vec<Seat> {
    let mut seats: Vec<Seat> = game
        .board
        .tile_edges(tile)
        .into_iter()
        .filter_map(|edge| game.board.ship(edge))
        .filter(|seat| *seat != thief)
        .filter(|seat| !robber::is_sheltered(game, *seat))
        .filter(|seat| {
            game.player(*seat)
                .is_ok_and(|player| player.hand.total() > 0)
        })
        .collect();
    seats.sort_unstable();
    seats.dedup();
    seats
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::board::{CornerId, EdgeId, Scenario};
    use crate::game::{DevelopmentCard, GameSettings, RuleOptions, Ruleset};
    use crate::phase::Resume;
    use crate::resource::{Resource, ResourceCounts};
    use crate::rules::purchase::Purchase;
    use crate::rules::test_support::{coast_corner, give, outer_reefs_main, put_settlement};

    fn move_robber_phase(resume: Resume) -> Phase {
        Phase::MoveRobber {
            then_steal: true,
            resume,
        }
    }

    fn sea_tiles(game: &Game) -> Vec<TileId> {
        game.board
            .tile_ids()
            .filter(|tile| game.board.tile(*tile).unwrap().kind == TileKind::Sea)
            .collect()
    }

    fn corsair_moves(game: &Game, seat: Seat) -> Vec<Action> {
        game.legal_actions(seat)
            .into_iter()
            .filter(|action| matches!(action, Action::MoveCorsair { .. }))
            .collect()
    }

    /// A sea tile away from the corsair and from `avoid`.
    fn far_sea(game: &Game, avoid: &[TileId]) -> TileId {
        sea_tiles(game)
            .into_iter()
            .find(|tile| Some(*tile) != game.board.corsair() && !avoid.contains(tile))
            .unwrap()
    }

    #[test]
    fn a_seven_lets_the_mover_choose_the_robber_or_the_corsair() {
        let mut game = outer_reefs_main(4, 2);
        let start = game.board.corsair().unwrap();
        let robber = game.board.robber();
        robber::on_seven(&mut game, 0);
        assert_eq!(game.phase, move_robber_phase(Resume::Main));

        let expected: Vec<Action> = sea_tiles(&game)
            .into_iter()
            .filter(|tile| *tile != start)
            .map(|tile| Action::MoveCorsair { tile, victim: None })
            .collect();
        assert_eq!(expected.len(), 70);
        assert_eq!(corsair_moves(&game, 0), expected);
        assert!(game
            .legal_actions(0)
            .iter()
            .any(|action| matches!(action, Action::MoveRobber { .. })));

        let land = game
            .board
            .tile_ids()
            .find(|tile| game.board.tile(*tile).unwrap().kind.is_land())
            .unwrap();
        for tile in [start, land] {
            assert_eq!(
                game.clone()
                    .apply(0, Action::MoveCorsair { tile, victim: None }),
                Err(GameError::InvalidLocation)
            );
        }
        let target = far_sea(&game, &[]);
        let events = game
            .apply(
                0,
                Action::MoveCorsair {
                    tile: target,
                    victim: None,
                },
            )
            .unwrap();
        assert_eq!(
            events,
            vec![
                Event::CorsairMoved {
                    seat: 0,
                    tile: target,
                    victim: None
                },
                Event::PhaseChanged { phase: Phase::Main },
            ]
        );
        assert_eq!(game.board.corsair(), Some(target));
        assert_eq!(game.board.robber(), robber);
    }

    #[test]
    fn a_knight_before_the_roll_may_move_the_corsair_and_returns_to_the_roll() {
        let mut game = outer_reefs_main(4, 2);
        game.phase = Phase::Roll;
        game.players[0]
            .development_cards
            .push(DevelopmentCard::Knight);
        game.apply(0, Action::PlayKnight).unwrap();
        let moves = corsair_moves(&game, 0);
        assert_eq!(moves.len(), 70);

        game.apply(0, moves[0].clone()).unwrap();
        assert_eq!(game.phase, Phase::Roll);
    }

    #[test]
    fn maps_without_the_corsair_move_only_the_robber() {
        for scenario in [Scenario::Classic, Scenario::MistyReach] {
            let mut game = Game::new(GameSettings {
                seats: 4,
                points_to_win: 10,
                seed: 4,
                rules: RuleOptions::default(),
                scenario,
                ruleset: Ruleset::Classic,
            })
            .unwrap();
            assert_eq!(game.board.corsair(), None, "{scenario:?}");
            game.phase = move_robber_phase(Resume::Main);
            assert_eq!(corsair_moves(&game, 0), Vec::new(), "{scenario:?}");
            let sea = sea_tiles(&game).into_iter().next().unwrap_or(TileId(0));
            assert_eq!(
                game.apply(
                    0,
                    Action::MoveCorsair {
                        tile: sea,
                        victim: None
                    }
                ),
                Err(GameError::InvalidLocation),
                "{scenario:?}"
            );
        }
    }

    /// Seat 0's settlement on a coast corner with its land tile and two sea tiles, and the three edges there: between
    /// the two sea tiles, between land and the first sea tile, between land and the second sea tile.
    struct Coast {
        first_sea: TileId,
        between_seas: EdgeId,
        land_first: EdgeId,
        land_second: EdgeId,
    }

    fn coast(game: &mut Game) -> Coast {
        let corner: CornerId = coast_corner(game);
        put_settlement(game, 0, corner);
        let board = &game.board;
        let edges = board.corner(corner).unwrap().edges.clone();
        let is_sea = |tile: &TileId| board.tile(*tile).unwrap().kind == TileKind::Sea;
        let between_seas = *edges
            .iter()
            .find(|edge| board.edge_tiles(**edge).iter().all(is_sea))
            .unwrap();
        let first_sea = board.edge_tiles(between_seas)[0];
        let land_first = *edges
            .iter()
            .find(|edge| **edge != between_seas && board.edge_tiles(**edge).contains(&first_sea))
            .unwrap();
        let land_second = *edges
            .iter()
            .find(|edge| **edge != between_seas && **edge != land_first)
            .unwrap();
        Coast {
            first_sea,
            between_seas,
            land_first,
            land_second,
        }
    }

    #[test]
    fn the_corsair_blocks_building_ships_on_its_edges_but_not_roads() {
        let mut game = outer_reefs_main(4, 5);
        let coast = coast(&mut game);
        game.board.set_corsair(coast.first_sea);
        for _ in 0..3 {
            give(&mut game, 0, Purchase::Ship.cost());
        }
        give(&mut game, 0, Purchase::Road.cost());

        for edge in [coast.between_seas, coast.land_first] {
            assert_eq!(
                game.clone().apply(0, Action::BuildShip { edge }),
                Err(GameError::InvalidLocation)
            );
            assert!(!game.legal_actions(0).contains(&Action::BuildShip { edge }));
        }
        game.clone()
            .apply(
                0,
                Action::BuildShip {
                    edge: coast.land_second,
                },
            )
            .unwrap();
        game.clone()
            .apply(
                0,
                Action::BuildRoad {
                    edge: coast.land_first,
                },
            )
            .unwrap();

        let away = far_sea(&game, &[coast.first_sea]);
        game.board.set_corsair(away);
        game.apply(
            0,
            Action::BuildShip {
                edge: coast.between_seas,
            },
        )
        .unwrap();
    }

    #[test]
    fn the_corsair_blocks_moving_a_ship_from_or_onto_its_edges() {
        let mut game = outer_reefs_main(4, 5);
        let coast = coast(&mut game);
        let away = far_sea(&game, &[coast.first_sea]);
        game.board.set_corsair(away);
        game.board.set_ship(coast.between_seas, Some(0));
        let from_blocked = Action::MoveShip {
            from: coast.between_seas,
            to: coast.land_second,
        };
        game.clone().apply(0, from_blocked.clone()).unwrap();

        game.board.set_corsair(coast.first_sea);
        assert_eq!(
            game.clone().apply(0, from_blocked),
            Err(GameError::ShipNotMovable)
        );

        game.board.set_ship(coast.between_seas, None);
        game.board.set_ship(coast.land_second, Some(0));
        let onto_blocked = Action::MoveShip {
            from: coast.land_second,
            to: coast.land_first,
        };
        assert_eq!(
            game.clone().apply(0, onto_blocked.clone()),
            Err(GameError::InvalidLocation)
        );
        assert!(!game.legal_actions(0).contains(&onto_blocked));
        game.board.set_corsair(away);
        game.apply(0, onto_blocked).unwrap();
    }

    /// The corsair moves to a sea tile with a ship of seat 1 on one edge; seat 2 has a ship elsewhere, seat 3 a
    /// settlement on the tile's corner; all three hold cards.
    fn robbery(rules: RuleOptions) -> (Game, TileId) {
        let mut game = outer_reefs_main(4, 6);
        game.settings.rules = rules;
        let target = far_sea(&game, &[]);
        let edges = game.board.tile_edges(target);
        assert_eq!(edges.len(), 6);
        game.board.set_ship(edges[0], Some(1));
        let elsewhere = game
            .board
            .edge_ids()
            .find(|edge| {
                !game.board.edge_tiles(*edge).contains(&target)
                    && game.board.edge_touches(*edge, |kind| kind == TileKind::Sea)
            })
            .unwrap();
        game.board.set_ship(elsewhere, Some(2));
        let corner = game.board.tile(target).unwrap().corners[3];
        put_settlement(&mut game, 3, corner);
        for seat in 1..=3 {
            give(&mut game, seat, ResourceCounts::single(Resource::Ore, 2));
        }
        game.phase = move_robber_phase(Resume::Main);
        (game, target)
    }

    #[test]
    fn the_corsair_robs_only_a_seat_with_a_ship_on_its_tile() {
        let (mut game, target) = robbery(RuleOptions::default());
        let offered: Vec<Action> = corsair_moves(&game, 0)
            .into_iter()
            .filter(|action| matches!(action, Action::MoveCorsair { tile, .. } if *tile == target))
            .collect();
        assert_eq!(
            offered,
            vec![Action::MoveCorsair {
                tile: target,
                victim: Some(1)
            }]
        );
        for victim in [None, Some(0), Some(2), Some(3)] {
            assert_eq!(
                game.clone().apply(
                    0,
                    Action::MoveCorsair {
                        tile: target,
                        victim
                    }
                ),
                Err(GameError::InvalidVictim),
                "{victim:?}"
            );
        }

        let events = game
            .apply(
                0,
                Action::MoveCorsair {
                    tile: target,
                    victim: Some(1),
                },
            )
            .unwrap();
        assert_eq!(
            events[1],
            Event::ResourceStolen {
                thief: 0,
                victim: 1,
                resource: Some(Resource::Ore),
                commodity: None,
            }
        );
        assert_eq!(
            game.players[0].hand,
            ResourceCounts::single(Resource::Ore, 1)
        );
        assert_eq!(
            game.players[1].hand,
            ResourceCounts::single(Resource::Ore, 1)
        );
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn a_ship_owner_without_cards_or_sheltered_is_not_robbed() {
        let (mut game, target) = robbery(RuleOptions::default());
        let ore = game.players[1].hand;
        game.players[1].hand = ResourceCounts::default();
        game.bank.deposit(&ore);
        let empty_handed = Action::MoveCorsair {
            tile: target,
            victim: None,
        };
        assert!(corsair_moves(&game, 0).contains(&empty_handed));

        let (game, _) = robbery(RuleOptions {
            newcomer_shelter: true,
            ..RuleOptions::default()
        });
        assert!(corsair_moves(&game, 0).contains(&empty_handed));
        game.clone().apply(0, empty_handed).unwrap();
    }
}
