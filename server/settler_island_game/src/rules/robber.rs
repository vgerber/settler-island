use crate::action::Action;
use crate::board::TileId;
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::phase::{OwedDiscard, Phase, Resume};
use rand::Rng;

use crate::resource::{Cards, Commodity, CommodityCounts, Resource, ResourceCounts};
use crate::rules::{improvements, scoring, tide};

/// Newcomer shelter ends when this round starts; a round is one turn per seat after setup.
const SHELTER_ENDS_IN_ROUND: u32 = 30;
/// Seats with at most this many public points are sheltered.
const SHELTERED_UP_TO_POINTS: u8 = 2;

/// A seat with more cards than this discards half of them on a 7.
pub const DISCARD_ABOVE_CARDS: u32 = 7;

/// Moves the robber to another tile. With `then_steal` and a victim on the tile the turn goes to `Steal`;
/// otherwise the steal is skipped and the turn resumes.
pub(crate) fn move_robber(
    game: &mut Game,
    seat: Seat,
    tile: TileId,
) -> Result<Vec<Event>, GameError> {
    check_move(game, seat, tile)?;
    let Phase::MoveRobber { then_steal, resume } = game.phase else {
        return Err(GameError::WrongPhase);
    };
    Ok(relocate(game, seat, tile, then_steal, resume))
}

/// Puts the robber on a checked `tile`, then `Steal` when `then_steal` finds a victim there, else `resume`.
pub(crate) fn relocate(
    game: &mut Game,
    seat: Seat,
    tile: TileId,
    then_steal: bool,
    resume: Resume,
) -> Vec<Event> {
    game.board.set_robber(tile);
    let next = if then_steal && !victims(game, seat, tile).is_empty() {
        Phase::Steal { tile, resume }
    } else {
        resume.phase()
    };
    vec![Event::RobberMoved { seat, tile }, game.enter(next)]
}

pub(crate) fn legal_moves(game: &Game, seat: Seat) -> Vec<Action> {
    game.board
        .tile_ids()
        .filter(|tile| check_move(game, seat, *tile).is_ok())
        .map(|tile| Action::MoveRobber { tile })
        .collect()
}

/// A rolled 7: seats above their hand limit discard half (rounded down), then the roller moves the robber. Commodities
/// count as hand cards; each wall raises the limit by 2.
pub(crate) fn on_seven(game: &mut Game) -> Vec<Event> {
    let owed: Vec<OwedDiscard> = (0..game.settings.seats)
        .filter_map(|seat| {
            let total = game.cards_of(Holder::Seat(seat)).ok()?.total();
            (total > improvements::discard_limit(game, seat)).then(|| OwedDiscard {
                seat,
                cards: u8::try_from(total / 2).unwrap_or(u8::MAX),
            })
        })
        .collect();
    let phase = if owed.is_empty() {
        after_discards(game)
    } else {
        Phase::Discard { owed }
    };
    vec![game.enter(phase)]
}

/// The robber moves after the 7's discards, except on a calm sea, where the turn goes on.
fn after_discards(game: &Game) -> Phase {
    if tide::is_calm(game) {
        return Phase::Main;
    }
    Phase::MoveRobber {
        then_steal: true,
        resume: Resume::Main,
    }
}

/// Returns exactly the owed number of cards to the bank. Seats discard in any order.
pub(crate) fn discard(game: &mut Game, seat: Seat, cards: Cards) -> Result<Vec<Event>, GameError> {
    let Phase::Discard { owed } = &game.phase else {
        return Err(GameError::WrongPhase);
    };
    let owed_cards = game
        .phase
        .owed_discard(seat)
        .ok_or(GameError::NotYourTurn)?;
    if cards.total() != u32::from(owed_cards) {
        return Err(GameError::InvalidDiscard);
    }
    if !cards.commodities.is_empty() && game.tide.is_none() {
        return Err(GameError::InvalidDiscard);
    }
    let left: Vec<OwedDiscard> = owed
        .iter()
        .filter(|entry| entry.seat != seat)
        .copied()
        .collect();
    game.move_cards(Holder::Seat(seat), Holder::Bank, cards)?;

    let mut events = vec![Event::CardsDiscarded {
        seat,
        resources: cards.resources,
        commodities: cards.commodities,
    }];
    let next = if left.is_empty() {
        after_discards(game)
    } else {
        Phase::Discard { owed: left }
    };
    events.push(game.enter(next));
    Ok(events)
}

/// Takes one random card from the victim; the roller or knight player is `game.current`.
pub(crate) fn steal(game: &mut Game, seat: Seat, victim: Seat) -> Result<Vec<Event>, GameError> {
    game.require_turn(seat)?;
    let Phase::Steal { tile, resume } = game.phase else {
        return Err(GameError::WrongPhase);
    };
    if !victims(game, seat, tile).contains(&victim) {
        return Err(GameError::InvalidVictim);
    }
    Ok(vec![
        take_random_card(game, seat, victim)?,
        game.enter(resume.phase()),
    ])
}

/// Moves one random card of the victim's hand, resources first and then commodities, to the thief; the robber's and
/// the corsair's steal.
pub(crate) fn take_random_card(
    game: &mut Game,
    thief: Seat,
    victim: Seat,
) -> Result<Event, GameError> {
    let hand = game.cards_of(Holder::Seat(victim))?;
    if hand.total() == 0 {
        return Err(GameError::InvalidVictim);
    }
    let mut pick = game.rng.random_range(0..hand.total());
    let mut counted = |count: u8| {
        if pick < u32::from(count) {
            return true;
        }
        pick -= u32::from(count);
        false
    };
    let resource = Resource::ALL
        .into_iter()
        .find(|resource| counted(hand.resources.get(*resource)));
    let commodity = Commodity::ALL
        .into_iter()
        .find(|commodity| resource.is_none() && counted(hand.commodities.get(*commodity)));
    let card = match (resource, commodity) {
        (Some(resource), _) => {
            Cards::new(ResourceCounts::single(resource, 1), CommodityCounts::EMPTY)
        }
        (None, Some(commodity)) => {
            Cards::new(ResourceCounts::EMPTY, CommodityCounts::single(commodity, 1))
        }
        (None, None) => return Err(GameError::InvalidVictim),
    };
    game.move_cards(Holder::Seat(victim), Holder::Seat(thief), card)?;
    Ok(Event::ResourceStolen {
        thief,
        victim,
        resource,
        commodity,
    })
}

/// Every exact-count sub-multiset of the hand, commodities included.
pub(crate) fn legal_discards(game: &Game, seat: Seat) -> Vec<Action> {
    let Some(cards) = game.phase.owed_discard(seat) else {
        return Vec::new();
    };
    let Ok(hand) = game.cards_of(Holder::Seat(seat)) else {
        return Vec::new();
    };
    let from_commodities = cards.min(u8::try_from(hand.commodities.total()).unwrap_or(u8::MAX));
    (0..=from_commodities)
        .flat_map(|commodity_count| {
            let commodities = hand.commodities.selections(commodity_count);
            hand.resources
                .selections(cards - commodity_count)
                .into_iter()
                .flat_map(move |resources| {
                    commodities
                        .clone()
                        .into_iter()
                        .map(move |commodities| Action::Discard {
                            resources,
                            commodities,
                        })
                })
        })
        .collect()
}

pub(crate) fn legal_steals(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::Steal { tile, .. } = game.phase else {
        return Vec::new();
    };
    victims(game, seat, tile)
        .into_iter()
        .map(|victim| Action::Steal { victim })
        .collect()
}

/// Other seats with a building on the tile and at least one card, in seat order.
pub(crate) fn victims(game: &Game, thief: Seat, tile: TileId) -> Vec<Seat> {
    let Some(tile) = game.board.tile(tile) else {
        return Vec::new();
    };
    let mut seats: Vec<Seat> = tile
        .corners
        .iter()
        .filter_map(|corner| game.board.building(*corner))
        .map(|building| building.seat)
        .filter(|seat| *seat != thief)
        .filter(|seat| !is_sheltered(game, *seat))
        .filter(|seat| {
            game.cards_of(Holder::Seat(*seat))
                .is_ok_and(|hand| hand.total() > 0)
        })
        .collect();
    seats.sort_unstable();
    seats.dedup();
    seats
}

fn check_move(game: &Game, seat: Seat, tile: TileId) -> Result<(), GameError> {
    game.require_turn(seat)?;
    if !matches!(game.phase, Phase::MoveRobber { .. }) {
        return Err(GameError::WrongPhase);
    }
    check_destination(game, seat, tile)
}

/// Another land tile, not blocked by the newcomer shelter unless every tile is.
pub(crate) fn check_destination(game: &Game, seat: Seat, tile: TileId) -> Result<(), GameError> {
    if !is_robber_site(game, tile) || tile == game.board.robber() {
        return Err(GameError::InvalidLocation);
    }
    if is_blocked_by_shelter(game, seat, tile) && has_open_tile(game, seat) {
        return Err(GameError::InvalidLocation);
    }
    Ok(())
}

/// When every other tile is blocked the shelter is ignored, so the robber always has a move.
fn has_open_tile(game: &Game, mover: Seat) -> bool {
    game.board
        .tile_ids()
        .filter(|tile| is_robber_site(game, *tile) && *tile != game.board.robber())
        .any(|tile| !is_blocked_by_shelter(game, mover, tile))
}

/// The robber stands only on land, never on sea.
fn is_robber_site(game: &Game, tile: TileId) -> bool {
    game.board
        .tile(tile)
        .is_some_and(|tile| tile.kind.is_land())
}

/// Newcomer shelter: the option is on, the game is before round 30 and the seat has 2 points or fewer.
pub(crate) fn is_sheltered(game: &Game, seat: Seat) -> bool {
    let round = (game.turn_number.saturating_sub(1)) / u32::from(game.settings.seats) + 1;
    game.settings.rules.newcomer_shelter
        && round < SHELTER_ENDS_IN_ROUND
        && scoring::public_points(game, seat) <= SHELTERED_UP_TO_POINTS
}

/// A tile with a building of a sheltered seat other than the mover.
fn is_blocked_by_shelter(game: &Game, mover: Seat, tile: TileId) -> bool {
    let Some(tile) = game.board.tile(tile) else {
        return false;
    };
    tile.corners
        .iter()
        .filter_map(|corner| game.board.building(*corner))
        .any(|building| building.seat != mover && is_sheltered(game, building.seat))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::board::{CornerId, TileKind};
    use crate::rules::test_support::{
        give, main_phase_game, new_game, outer_reefs_game, put_settlement,
    };

    fn hand(game: &Game, seat: Seat) -> ResourceCounts {
        game.player(seat).unwrap().hand
    }

    fn total_cards(game: &Game) -> u32 {
        game.bank.total() + game.players.iter().map(|p| p.hand.total()).sum::<u32>()
    }

    fn cards(counts: [u8; 5]) -> ResourceCounts {
        ResourceCounts::new(counts)
    }

    /// Main-phase game in `MoveRobber`; seats 1, 2 and the mover 0 have settlements on the returned tile.
    /// Hands are empty.
    fn robber_game(seed: u64) -> (Game, TileId) {
        let mut game = main_phase_game(4, seed);
        let tile = game
            .board
            .tile_ids()
            .find(|tile| *tile != game.board.robber())
            .unwrap();
        let corners = game.board.tile(tile).unwrap().corners;
        put_settlement(&mut game, 1, corners[0]);
        put_settlement(&mut game, 2, corners[2]);
        put_settlement(&mut game, 0, corners[4]);
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        (game, tile)
    }

    #[test]
    fn the_robber_moves_only_onto_land() {
        let mut game = outer_reefs_game(3, 2);
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        let land: Vec<Action> = game
            .board
            .tile_ids()
            .filter(|tile| game.board.tile(*tile).unwrap().kind.is_land())
            .filter(|tile| *tile != game.board.robber())
            .map(|tile| Action::MoveRobber { tile })
            .collect();
        let sea = game
            .board
            .tile_ids()
            .find(|tile| game.board.tile(*tile).unwrap().kind == TileKind::Sea)
            .unwrap();

        let robber_moves: Vec<Action> = game
            .legal_actions(0)
            .into_iter()
            .filter(|action| matches!(action, Action::MoveRobber { .. }))
            .collect();
        assert_eq!(land.len(), 27);
        assert_eq!(robber_moves, land);
        assert_eq!(
            game.apply(0, Action::MoveRobber { tile: sea }),
            Err(GameError::InvalidLocation)
        );
    }

    #[test]
    fn robber_must_leave_its_tile() {
        let mut game = main_phase_game(4, 12);
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        let seat = game.current;
        let start = game.board.robber();

        let before = game.clone();
        assert_eq!(
            game.apply(seat, Action::MoveRobber { tile: start }),
            Err(GameError::InvalidLocation)
        );
        assert_eq!(
            game.apply(seat, Action::MoveRobber { tile: TileId(19) }),
            Err(GameError::InvalidLocation)
        );
        assert_eq!(game, before);

        let target = TileId((start.0 + 1) % 19);
        let events = game
            .apply(seat, Action::MoveRobber { tile: target })
            .unwrap();
        assert_eq!(events[0], Event::RobberMoved { seat, tile: target });
        assert_eq!(game.board.robber(), target);
    }

    #[test]
    fn seven_with_at_most_seven_cards_skips_the_discard() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 1, cards([2, 2, 1, 1, 1]));
        give(&mut game, 2, cards([1, 0, 0, 0, 0]));

        on_seven(&mut game);

        assert_eq!(
            game.phase,
            Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main
            }
        );
        assert_eq!(game.pending_seats(), vec![0]);
    }

    #[test]
    fn eight_or_more_cards_discard_half_rounded_down() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 0, cards([2, 2, 2, 2, 0])); // 8 -> 4
        give(&mut game, 1, cards([3, 3, 3, 0, 0])); // 9 -> 4
        give(&mut game, 2, cards([4, 4, 2, 1, 1])); // 12 -> 6
        give(&mut game, 3, cards([2, 2, 2, 1, 0])); // 7 -> nothing

        let events = on_seven(&mut game);

        assert_eq!(
            game.phase,
            Phase::Discard {
                owed: vec![
                    OwedDiscard { seat: 0, cards: 4 },
                    OwedDiscard { seat: 1, cards: 4 },
                    OwedDiscard { seat: 2, cards: 6 },
                ]
            }
        );
        assert_eq!(events.len(), 1);
        assert_eq!(game.pending_seats(), vec![0, 1, 2]);
        assert!(game.legal_actions(3).is_empty());
    }

    #[test]
    fn seats_discard_in_any_order_then_the_robber_moves() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 1, cards([3, 3, 2, 0, 0])); // 8 -> 4
        give(&mut game, 2, cards([4, 0, 0, 0, 4])); // 8 -> 4
        on_seven(&mut game);

        let events = game
            .apply(
                2,
                Action::Discard {
                    resources: cards([2, 0, 0, 0, 2]),
                    commodities: CommodityCounts::EMPTY,
                },
            )
            .unwrap();
        assert_eq!(
            events[0],
            Event::CardsDiscarded {
                seat: 2,
                resources: cards([2, 0, 0, 0, 2]),
                commodities: CommodityCounts::EMPTY,
            }
        );
        assert_eq!(hand(&game, 2), cards([2, 0, 0, 0, 2]));
        assert_eq!(game.bank.get(Resource::Ore), 19 - 4 + 2);
        assert_eq!(
            game.phase,
            Phase::Discard {
                owed: vec![OwedDiscard { seat: 1, cards: 4 }]
            }
        );
        assert_eq!(game.pending_seats(), vec![1]);

        game.apply(
            1,
            Action::Discard {
                resources: cards([1, 1, 2, 0, 0]),
                commodities: CommodityCounts::EMPTY,
            },
        )
        .unwrap();
        assert_eq!(
            game.phase,
            Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main
            }
        );
        assert_eq!(game.pending_seats(), vec![0]);
        assert_eq!(total_cards(&game), 95);
    }

    #[test]
    fn invalid_discards_are_rejected_and_change_nothing() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 1, cards([3, 3, 2, 0, 0])); // owes 4
        give(&mut game, 2, cards([1, 0, 0, 0, 0]));
        on_seven(&mut game);
        let before = game.clone();

        let attempts = [
            (1, cards([1, 1, 1, 0, 0]), GameError::InvalidDiscard), // too few
            (1, cards([2, 2, 1, 0, 0]), GameError::InvalidDiscard), // too many
            (1, ResourceCounts::default(), GameError::InvalidDiscard),
            (1, cards([0, 0, 0, 4, 0]), GameError::NotEnoughResources), // not in hand
            (1, cards([4, 0, 0, 0, 0]), GameError::NotEnoughResources), // only 3 clay
            (2, cards([1, 0, 0, 0, 0]), GameError::NotYourTurn),        // owes nothing
            (0, ResourceCounts::default(), GameError::NotYourTurn),
            (9, ResourceCounts::default(), GameError::NotYourTurn),
        ];
        for (seat, resources, error) in attempts {
            assert_eq!(
                game.apply(
                    seat,
                    Action::Discard {
                        resources,
                        commodities: CommodityCounts::EMPTY,
                    }
                ),
                Err(error),
                "seat {seat} {resources:?}"
            );
            assert_eq!(game, before);
        }
    }

    #[test]
    fn discard_outside_the_discard_phase_is_wrong_phase() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 0, cards([1, 0, 0, 0, 0]));
        assert_eq!(
            game.apply(
                0,
                Action::Discard {
                    resources: cards([1, 0, 0, 0, 0]),
                    commodities: CommodityCounts::EMPTY,
                }
            ),
            Err(GameError::WrongPhase)
        );
    }

    #[test]
    fn legal_discards_are_every_exact_multiset_and_all_accepted() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 1, cards([3, 3, 2, 0, 0])); // owes 4
        on_seven(&mut game);

        let legal = game.legal_actions(1);

        let mut expected = 0;
        for clay in 0..=3u8 {
            for wood in 0..=3u8 {
                for sheep in 0..=2u8 {
                    if clay + wood + sheep == 4 {
                        expected += 1;
                    }
                }
            }
        }
        assert_eq!(legal.len(), expected);
        let distinct: std::collections::BTreeSet<String> =
            legal.iter().map(|action| format!("{action:?}")).collect();
        assert_eq!(distinct.len(), legal.len());
        for action in legal {
            game.clone().apply(1, action).unwrap();
        }
        assert!(game.legal_actions(0).is_empty());
    }

    #[test]
    fn large_hands_enumerate_exact_counts() {
        let mut game = main_phase_game(4, 1);
        give(&mut game, 1, cards([5, 5, 5, 5, 0]));
        on_seven(&mut game);

        let legal = game.legal_actions(1);

        assert!(legal.len() > 100);
        assert!(legal.iter().all(|action| matches!(
            action,
            Action::Discard { resources, .. } if resources.total() == 10
        )));
    }

    #[test]
    fn moving_next_to_cardholding_victims_goes_to_steal() {
        let (mut game, tile) = robber_game(3);
        give(&mut game, 1, cards([0, 0, 0, 0, 1]));
        give(&mut game, 0, cards([1, 0, 0, 0, 0]));

        let events = game.apply(0, Action::MoveRobber { tile }).unwrap();

        assert_eq!(
            game.phase,
            Phase::Steal {
                tile,
                resume: Resume::Main
            }
        );
        assert_eq!(
            events.last(),
            Some(&Event::PhaseChanged {
                phase: Phase::Steal {
                    tile,
                    resume: Resume::Main
                }
            })
        );
        // Seat 2 has no cards and seat 0 is the mover: only seat 1 is offered.
        assert_eq!(game.legal_actions(0), vec![Action::Steal { victim: 1 }]);
    }

    #[test]
    fn a_victim_with_two_buildings_on_the_tile_is_offered_once() {
        let (mut game, tile) = robber_game(3);
        let corners = game.board.tile(tile).unwrap().corners;
        put_settlement(&mut game, 1, corners[3]);
        give(&mut game, 1, cards([1, 0, 0, 0, 0]));

        game.apply(0, Action::MoveRobber { tile }).unwrap();

        assert_eq!(game.legal_actions(0), vec![Action::Steal { victim: 1 }]);
    }

    #[test]
    fn no_victim_skips_the_steal() {
        // Seats 1 and 2 are next to the tile but empty-handed; the mover has cards.
        let (mut game, tile) = robber_game(3);
        give(&mut game, 0, cards([2, 0, 0, 0, 0]));
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        assert_eq!(game.phase, Phase::Main);

        // A tile without any building skips too, although a card holder exists elsewhere.
        let (mut game, _) = robber_game(3);
        give(&mut game, 1, cards([1, 0, 0, 0, 0]));
        let lonely = game
            .board
            .tile_ids()
            .find(|candidate| {
                *candidate != game.board.robber()
                    && game
                        .board
                        .tile(*candidate)
                        .unwrap()
                        .corners
                        .iter()
                        .all(|corner| game.board.building(*corner).is_none())
            })
            .unwrap();
        game.apply(0, Action::MoveRobber { tile: lonely }).unwrap();
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn knight_before_the_roll_returns_to_the_roll() {
        let (mut game, tile) = robber_game(3);
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Roll,
        };
        give(&mut game, 1, cards([0, 0, 0, 0, 1]));
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        let victim = game.legal_actions(0)[0].clone();
        game.apply(0, victim).unwrap();
        assert_eq!(game.phase, Phase::Roll);

        let (mut game, tile) = robber_game(3);
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Roll,
        };
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        assert_eq!(game.phase, Phase::Roll);
    }

    #[test]
    fn without_then_steal_the_turn_continues() {
        let (mut game, tile) = robber_game(3);
        give(&mut game, 1, cards([0, 0, 0, 0, 1]));
        game.phase = Phase::MoveRobber {
            then_steal: false,
            resume: Resume::Main,
        };

        game.apply(0, Action::MoveRobber { tile }).unwrap();

        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn steal_takes_one_card_and_only_from_offered_victims() {
        let (mut game, tile) = robber_game(3);
        give(&mut game, 1, cards([0, 0, 0, 0, 3]));
        give(&mut game, 2, cards([1, 0, 0, 0, 0]));
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        assert_eq!(
            game.legal_actions(0),
            vec![Action::Steal { victim: 1 }, Action::Steal { victim: 2 }]
        );
        let before = game.clone();

        for victim in [0, 3, 9] {
            assert_eq!(
                game.apply(0, Action::Steal { victim }),
                Err(GameError::InvalidVictim)
            );
        }
        assert_eq!(
            game.apply(1, Action::Steal { victim: 2 }),
            Err(GameError::NotYourTurn)
        );
        assert_eq!(game, before);

        let events = game.apply(0, Action::Steal { victim: 1 }).unwrap();

        assert_eq!(
            events[0],
            Event::ResourceStolen {
                thief: 0,
                victim: 1,
                resource: Some(Resource::Ore),
                commodity: None,
            }
        );
        assert_eq!(hand(&game, 1), cards([0, 0, 0, 0, 2]));
        assert_eq!(hand(&game, 0), cards([0, 0, 0, 0, 1]));
        assert_eq!(hand(&game, 2), cards([1, 0, 0, 0, 0]));
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(total_cards(&game), 95);
        assert_eq!(
            events[0].visible_to(Some(3)),
            Event::ResourceStolen {
                thief: 0,
                victim: 1,
                resource: None,
                commodity: None,
            }
        );
    }

    #[test]
    fn steal_outside_the_steal_phase_is_wrong_phase() {
        let (mut game, _) = robber_game(3);
        give(&mut game, 1, cards([0, 0, 0, 0, 1]));
        assert_eq!(
            game.apply(0, Action::Steal { victim: 1 }),
            Err(GameError::WrongPhase)
        );
        game.phase = Phase::Main;
        assert_eq!(
            game.apply(0, Action::Steal { victim: 1 }),
            Err(GameError::WrongPhase)
        );
    }

    #[test]
    fn stolen_card_is_random_but_seeded() {
        let steal_with = |seed: u64| {
            let (mut game, tile) = robber_game(3);
            game.rng = rand::SeedableRng::seed_from_u64(seed);
            give(&mut game, 1, cards([1, 1, 1, 1, 1]));
            game.apply(0, Action::MoveRobber { tile }).unwrap();
            let events = game.apply(0, Action::Steal { victim: 1 }).unwrap();
            events[0].clone()
        };

        let kinds: std::collections::BTreeSet<String> = (0..40)
            .map(|seed| format!("{:?}", steal_with(seed)))
            .collect();
        assert!(kinds.len() >= 4, "{kinds:?}");
        assert_eq!(steal_with(7), steal_with(7));
    }

    #[test]
    fn a_seven_plays_through_discard_move_and_steal() {
        let (mut game, tile) = robber_game(5);
        give(&mut game, 1, cards([2, 2, 2, 2, 0])); // owes 4
        game.phase = Phase::Roll;

        let events = on_seven(&mut game);
        assert!(matches!(
            events[0],
            Event::PhaseChanged {
                phase: Phase::Discard { .. }
            }
        ));
        game.apply(
            1,
            Action::Discard {
                resources: cards([1, 1, 1, 1, 0]),
                commodities: CommodityCounts::EMPTY,
            },
        )
        .unwrap();
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        assert_eq!(game.legal_actions(0), vec![Action::Steal { victim: 1 }]);
        game.apply(0, Action::Steal { victim: 1 }).unwrap();

        assert_eq!(game.phase, Phase::Main);
        assert_eq!(hand(&game, 1).total(), 3);
        assert_eq!(hand(&game, 0).total(), 1);
    }

    fn shelter_game(seed: u64) -> Game {
        let mut game = main_phase_game(4, seed);
        game.settings.rules.newcomer_shelter = true;
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        game
    }

    /// A tile other than the robber's where `seat` has a building and nobody else does.
    fn tile_of(game: &Game, seat: Seat) -> TileId {
        game.board
            .tile_ids()
            .filter(|tile| *tile != game.board.robber())
            .find(|tile| {
                let corners = game.board.tile(*tile).unwrap().corners;
                let owners: Vec<Seat> = corners
                    .iter()
                    .filter_map(|corner| game.board.building(*corner))
                    .map(|building| building.seat)
                    .collect();
                owners.contains(&seat) && owners.iter().all(|owner| *owner == seat)
            })
            .unwrap()
    }

    fn can_move_to(game: &Game, tile: TileId) -> bool {
        let mover = game.current;
        let offered = game
            .legal_actions(mover)
            .contains(&Action::MoveRobber { tile });
        assert_eq!(offered, check_move(game, mover, tile).is_ok());
        offered
    }

    #[test]
    fn sheltered_seat_blocks_its_tiles() {
        let mut game = shelter_game(3);
        let tile = tile_of(&game, 1);
        assert_eq!(scoring::public_points(&game, 1), 2);
        assert!(!can_move_to(&game, tile));
        assert_eq!(
            game.clone().apply(0, Action::MoveRobber { tile }),
            Err(GameError::InvalidLocation)
        );

        game.settings.rules.newcomer_shelter = false;
        assert!(can_move_to(&game, tile));
    }

    #[test]
    fn sheltered_mover_may_use_a_tile_with_only_its_own_buildings() {
        let game = shelter_game(3);
        let tile = tile_of(&game, 0);
        assert_eq!(scoring::public_points(&game, 0), 2);
        assert!(can_move_to(&game, tile));
    }

    #[test]
    fn three_points_end_the_shelter() {
        let mut game = shelter_game(3);
        let tile = tile_of(&game, 1);
        let free = game
            .board
            .corner_ids()
            .find(|corner| game.board.building(*corner).is_none())
            .unwrap();
        put_settlement(&mut game, 1, free);
        assert_eq!(scoring::public_points(&game, 1), 3);
        assert!(can_move_to(&game, tile));
    }

    #[test]
    fn shelter_ends_with_round_30() {
        let mut game = shelter_game(3);
        let tile = tile_of(&game, 1);
        game.turn_number = 29 * 4; // last turn of round 29
        assert!(!can_move_to(&game, tile));
        game.turn_number = 29 * 4 + 1;
        assert!(can_move_to(&game, tile));
    }

    #[test]
    fn sheltered_seat_is_not_offered_as_victim() {
        let mut game = shelter_game(3);
        let tile = tile_of(&game, 1);
        give(&mut game, 1, cards([1, 0, 0, 0, 0]));
        game.phase = Phase::Steal {
            tile,
            resume: Resume::Main,
        };
        assert!(legal_steals(&game, 0).is_empty());
        assert_eq!(
            game.apply(0, Action::Steal { victim: 1 }),
            Err(GameError::InvalidVictim)
        );

        game.settings.rules.newcomer_shelter = false;
        assert_eq!(legal_steals(&game, 0), vec![Action::Steal { victim: 1 }]);
    }

    /// Corners (at most `budget`) that touch every tile in `required` and none in `forbidden`.
    fn cover_corners(
        game: &Game,
        required: &[TileId],
        forbidden: &[TileId],
        budget: usize,
    ) -> Option<Vec<CornerId>> {
        let Some(first) = required.first() else {
            return Some(Vec::new());
        };
        if budget == 0 {
            return None;
        }
        for corner in game.board.corner_ids() {
            let touching = &game.board.corner(corner).unwrap().tiles;
            if !touching.contains(first) || touching.iter().any(|tile| forbidden.contains(tile)) {
                continue;
            }
            let rest: Vec<TileId> = required
                .iter()
                .copied()
                .filter(|tile| !touching.contains(tile))
                .collect();
            if let Some(mut corners) = cover_corners(game, &rest, forbidden, budget - 1) {
                corners.push(corner);
                return Some(corners);
            }
        }
        None
    }

    /// Seats 1 to 3 (two settlements each, so sheltered) touch every tile except `open` and the robber's;
    /// seat 0 moves.
    fn all_blocked_game(open: &[TileId], robber: TileId) -> Game {
        let mut game = new_game(4, 5);
        game.settings.rules.newcomer_shelter = true;
        game.board.set_robber(robber);
        let required: Vec<TileId> = game
            .board
            .tile_ids()
            .filter(|tile| *tile != robber && !open.contains(tile))
            .collect();
        let corners = cover_corners(&game, &required, open, 6).expect("a cover with six corners");
        for (index, corner) in corners.into_iter().enumerate() {
            put_settlement(&mut game, 1 + (index / 2) as Seat, corner);
        }
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        game.current = 0;
        game
    }

    fn desert(game: &Game) -> TileId {
        game.board
            .tile_ids()
            .find(|tile| game.board.tile(*tile).unwrap().resource.is_none())
            .unwrap()
    }

    #[test]
    fn when_every_building_tile_is_blocked_the_desert_stays_open() {
        let probe = new_game(4, 5);
        let desert = desert(&probe);
        let robber = probe.board.tile_ids().find(|tile| *tile != desert).unwrap();
        let game = all_blocked_game(&[desert], robber);
        assert_eq!(
            legal_moves(&game, 0),
            vec![Action::MoveRobber { tile: desert }]
        );
    }

    #[test]
    fn when_every_tile_is_blocked_the_shelter_is_ignored() {
        let probe = new_game(4, 5);
        let centre = probe
            .board
            .tile_ids()
            .find(|tile| {
                let at = probe.board.tile(*tile).unwrap().coordinates;
                at.q == 0 && at.r == 0
            })
            .unwrap();
        // Six corners on the ring 1 / ring 2 boundary touch all 18 outer tiles exactly once.
        let game = all_blocked_game(&[], centre);
        assert_eq!(legal_moves(&game, 0).len(), 18);
    }

    /// A Tide and Watchfires game in `MoveRobber` for seat 0 with a settlement of seat 1 on the returned tile; seat 1
    /// holds `resources` and `commodities`, taken from the banks.
    fn tide_robber_game(resources: ResourceCounts, commodities: CommodityCounts) -> (Game, TileId) {
        let mut game = crate::rules::test_support::tide_main(4, 6);
        let tile = game
            .board
            .tile_ids()
            .find(|tile| *tile != game.board.robber() && is_robber_site(&game, *tile))
            .unwrap();
        let corner = game.board.tile(tile).unwrap().corners[0];
        put_settlement(&mut game, 1, corner);
        give(&mut game, 1, resources);
        let tide = game.tide.as_mut().unwrap();
        tide.commodity_bank.try_remove(&commodities).unwrap();
        game.players[1].city_works.as_mut().unwrap().commodities = commodities;
        game.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        (game, tile)
    }

    fn commodities_of(game: &Game, seat: Seat) -> CommodityCounts {
        game.players[usize::from(seat)]
            .city_works
            .as_ref()
            .unwrap()
            .commodities
    }

    #[test]
    fn commodities_count_for_the_seven_and_can_be_discarded() {
        let (mut game, _) =
            tide_robber_game(cards([2, 1, 1, 1, 0]), CommodityCounts::new([1, 2, 1]));
        on_seven(&mut game);
        assert_eq!(game.phase.owed_discard(1), Some(4));
        let legal = game.legal_actions(1);
        let all_commodities = Action::Discard {
            resources: ResourceCounts::EMPTY,
            commodities: CommodityCounts::new([1, 2, 1]),
        };
        assert!(legal.contains(&all_commodities));
        // Every listed discard is distinct, exact and accepted: 5 + 4 cards in 8 kinds, choose 4.
        let mut distinct = legal.clone();
        distinct.dedup();
        assert_eq!(distinct.len(), legal.len());
        for action in &legal {
            assert!(game.clone().apply(1, action.clone()).is_ok(), "{action:?}");
        }
        let too_few = Action::Discard {
            resources: cards([1, 0, 0, 0, 0]),
            commodities: CommodityCounts::new([0, 2, 0]),
        };
        assert_eq!(
            game.clone().apply(1, too_few),
            Err(GameError::InvalidDiscard)
        );

        let mixed = Action::Discard {
            resources: cards([2, 0, 0, 0, 0]),
            commodities: CommodityCounts::new([0, 2, 0]),
        };
        let events = game.apply(1, mixed).unwrap();
        assert_eq!(
            events[0],
            Event::CardsDiscarded {
                seat: 1,
                resources: cards([2, 0, 0, 0, 0]),
                commodities: CommodityCounts::new([0, 2, 0]),
            }
        );
        assert_eq!(commodities_of(&game, 1), CommodityCounts::new([1, 0, 1]));
        let bank = game.tide.as_ref().unwrap().commodity_bank;
        assert_eq!(bank, CommodityCounts::new([11, 12, 11]));
    }

    #[test]
    fn seven_cards_of_which_some_are_commodities_owe_nothing() {
        let (mut game, _) =
            tide_robber_game(cards([2, 1, 1, 0, 0]), CommodityCounts::new([1, 1, 1]));
        on_seven(&mut game);
        assert_eq!(game.phase.owed_discard(1), None);
    }

    #[test]
    fn a_steal_draws_from_resources_and_commodities_alike_and_hides_the_card_from_others() {
        let (game, tile) =
            tide_robber_game(cards([0, 0, 0, 0, 1]), CommodityCounts::new([0, 3, 0]));
        let mut stolen = [0; 2];
        for seed in 0..200 {
            let mut game = game.clone();
            game.rng = rand::SeedableRng::seed_from_u64(seed);
            game.apply(0, Action::MoveRobber { tile }).unwrap();
            let events = game.apply(0, Action::Steal { victim: 1 }).unwrap();
            match events[0] {
                Event::ResourceStolen {
                    resource: Some(Resource::Ore),
                    commodity: None,
                    ..
                } => stolen[0] += 1,
                Event::ResourceStolen {
                    resource: None,
                    commodity: Some(Commodity::Sailcloth),
                    ..
                } => {
                    stolen[1] += 1;
                    assert_eq!(
                        commodities_of(&game, 0),
                        CommodityCounts::single(Commodity::Sailcloth, 1)
                    );
                    let hidden = events[0].visible_to(Some(2));
                    assert!(matches!(
                        hidden,
                        Event::ResourceStolen {
                            resource: None,
                            commodity: None,
                            ..
                        }
                    ));
                }
                ref other => panic!("{other:?}"),
            }
        }
        // One card in four is the ore.
        assert!((30..70).contains(&stolen[0]), "{stolen:?}");
    }

    #[test]
    fn a_seat_holding_only_commodities_can_be_robbed() {
        let (mut game, tile) =
            tide_robber_game(ResourceCounts::EMPTY, CommodityCounts::new([1, 0, 0]));
        game.apply(0, Action::MoveRobber { tile }).unwrap();
        assert_eq!(game.legal_actions(0), vec![Action::Steal { victim: 1 }]);
    }
}
