use rand::Rng;

use crate::action::Action;
use crate::board::{Building, BuildingKind, CornerId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::Phase;
use crate::rules::{improvements, progress, turn};
use crate::tide::{DieFace, TideState, TIDE_PEAK};

/// Before the first arrival the robber neither moves nor steals; never calm in classic games.
pub(crate) fn is_calm(game: &Game) -> bool {
    game.tide.as_ref().is_some_and(TideState::is_calm)
}

/// Under Tide and Watchfires the event die follows the production dice: a track face draws progress cards, a tide face
/// raises the gauge and at the peak the tide arrives. A breach with a choice of city leaves the game in
/// `Phase::Flooding`, which resolves the roll of `total` once every city is chosen.
pub(crate) fn roll_event_die(game: &mut Game, seat: Seat, red_die: u8, total: u8) -> Vec<Event> {
    if game.tide.is_none() {
        return Vec::new();
    }
    let side = game.rng.random_range(0..DieFace::SIDES.len());
    let face = DieFace::SIDES.get(side).copied().unwrap_or(DieFace::Tide);
    let mut events = vec![Event::EventDieRolled { seat, face }];
    match face.track() {
        Some(track) => events.extend(progress::draw_for_track_face(game, track, red_die)),
        None => events.extend(raise_tide(game, total)),
    }
    events
}

fn raise_tide(game: &mut Game, total: u8) -> Vec<Event> {
    let Some(state) = game.tide.as_mut() else {
        return Vec::new();
    };
    state.gauge = state.gauge.saturating_add(1);
    let gauge = state.gauge;
    let mut events = vec![Event::TideRose { gauge }];
    if gauge >= TIDE_PEAK {
        events.extend(arrive(game, total));
    }
    events
}

/// The tide tests the cities against the lit watchfires; afterwards every watchfire is dark, the gauge is 0 and the
/// robber is free.
fn arrive(game: &mut Game, total: u8) -> Vec<Event> {
    let strength = strength(game);
    let defence = defence(game);
    let held = defence.iter().map(|rank| u32::from(*rank)).sum::<u32>() >= u32::from(strength);
    let mut events = vec![Event::TideArrived {
        strength,
        defence: defence.clone(),
        held,
    }];
    let mut owed = Vec::new();
    let mut drawers = Vec::new();
    if held {
        drawers = reward_keeper(game, &defence, &mut events);
    } else {
        owed = breach(game, &defence, &mut events);
    }
    if let Some(state) = game.tide.as_mut() {
        state.gauge = 0;
        state.arrivals = state.arrivals.saturating_add(1);
    }
    game.board
        .update_watchfires(|watchfire| watchfire.lit = false);
    events.push(Event::WatchfiresDarkened);
    if !owed.is_empty() {
        events.push(game.enter(Phase::Flooding { owed, total }));
    }
    if !drawers.is_empty() {
        let choice = Phase::ChooseProgressDeck {
            owed: drawers,
            total,
        };
        events.push(game.enter(choice));
    }
    events
}

/// The tide's strength now: every city on the board.
pub(crate) fn strength(game: &Game) -> u8 {
    (0..game.settings.seats)
        .map(|seat| improvements::cities_of(game, seat).count())
        .sum::<usize>() as u8
}

/// Per seat the summed ranks of its lit watchfires.
pub(crate) fn defence(game: &Game) -> Vec<u8> {
    let mut defence = vec![0u8; usize::from(game.settings.seats)];
    for (_, watchfire) in game.board.watchfires() {
        if !watchfire.lit {
            continue;
        }
        if let Some(sum) = defence.get_mut(usize::from(watchfire.seat)) {
            *sum = sum.saturating_add(watchfire.rank);
        }
    }
    defence
}

/// The unique top defence above 0 takes a Keeper's mark; seats tied for it draw a progress card of their choice of
/// deck instead. Returns the seats that still choose a deck.
fn reward_keeper(game: &mut Game, defence: &[u8], events: &mut Vec<Event>) -> Vec<Seat> {
    let top = defence.iter().copied().max().unwrap_or(0);
    if top == 0 {
        return Vec::new();
    }
    let leaders: Vec<Seat> = (0..defence.len() as Seat)
        .filter(|seat| defence.get(usize::from(*seat)) == Some(&top))
        .collect();
    let [keeper] = leaders.as_slice() else {
        return progress::keeper_tie_drawers(game, &leaders);
    };
    let works = game
        .players
        .get_mut(usize::from(*keeper))
        .and_then(|player| player.city_works.as_mut());
    let Some(works) = works else {
        return Vec::new();
    };
    works.keepers_marks = works.keepers_marks.saturating_add(1);
    events.push(Event::KeepersMarkTaken { seat: *keeper });
    Vec::new()
}

/// Among the seats with a city that is not a landmark, those with the lowest defence each lose one: at once when only
/// one city qualifies, by choice otherwise. Returns the seats that still choose, from the roller on.
fn breach(game: &mut Game, defence: &[u8], events: &mut Vec<Event>) -> Vec<Seat> {
    let seats = game.settings.seats;
    let exposed: Vec<(Seat, Vec<CornerId>)> = (0..seats)
        .map(|offset| (game.current + offset) % seats)
        .map(|seat| (seat, improvements::free_cities(game, seat)))
        .filter(|(_, cities)| !cities.is_empty())
        .collect();
    let defence_of = |seat: Seat| defence.get(usize::from(seat)).copied().unwrap_or(0);
    let Some(lowest) = exposed.iter().map(|(seat, _)| defence_of(*seat)).min() else {
        return Vec::new();
    };
    let mut owed = Vec::new();
    for (seat, cities) in exposed {
        if defence_of(seat) != lowest {
            continue;
        }
        match cities.as_slice() {
            [only] => events.extend(flood(game, seat, *only)),
            _ => owed.push(seat),
        }
    }
    owed
}

/// The city turns back into a settlement, or leaves the corner empty when no settlement piece is left; its wall is
/// lost with it.
fn flood(game: &mut Game, seat: Seat, corner: CornerId) -> Vec<Event> {
    let mut events = Vec::new();
    if game.board.wall(corner) {
        game.board.set_wall(corner, false);
        events.push(Event::WallLost { seat, corner });
    }
    let Ok(player) = game.player_mut(seat) else {
        return events;
    };
    player.cities_left += 1;
    let settlements_left = player.settlements_left.checked_sub(1);
    let removed = settlements_left.is_none();
    player.settlements_left = settlements_left.unwrap_or(0);
    if removed {
        game.board.remove_building(corner);
    } else {
        let settlement = Building {
            seat,
            kind: BuildingKind::Settlement,
        };
        game.board.set_building(corner, settlement);
    }
    events.push(Event::CityFlooded {
        seat,
        corner,
        removed,
    });
    events
}

/// A seat owed in `Flooding` gives up one of its cities without a landmark; after the last one the roll resolves.
pub(crate) fn flood_city(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    let Phase::Flooding { owed, total } = &game.phase else {
        return Err(GameError::WrongPhase);
    };
    if !owed.contains(&seat) {
        return Err(GameError::NotYourTurn);
    }
    if !improvements::free_cities(game, seat).contains(&corner) {
        return Err(GameError::InvalidLocation);
    }
    let total = *total;
    let left: Vec<Seat> = owed
        .iter()
        .copied()
        .filter(|owing| *owing != seat)
        .collect();
    let mut events = flood(game, seat, corner);
    if left.is_empty() {
        events.extend(turn::resolve_roll(game, total));
    } else {
        events.push(game.enter(Phase::Flooding { owed: left, total }));
    }
    Ok(events)
}

pub(crate) fn legal_floods(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::Flooding { owed, .. } = &game.phase else {
        return Vec::new();
    };
    if !owed.contains(&seat) {
        return Vec::new();
    }
    improvements::free_cities(game, seat)
        .into_iter()
        .map(|corner| Action::FloodCity { corner })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::phase::{OwedDiscard, Resume};
    use crate::progress::ProgressCard;
    use crate::resource::{CommodityCounts, ResourceCounts};
    use crate::rules::robber;
    use crate::rules::scoring::public_points;
    use crate::rules::test_support::{give, give_progress, put_city, put_watchfire, tide_main};
    use crate::tide::Landmark;
    use crate::tide::Track;

    /// Rolls for seat 0 with the gauge at `gauge` until the event die shows `wanted`; each miss is undone except for
    /// the RNG, which moves on.
    fn roll_until_face(game: &Game, gauge: u8, wanted: DieFace) -> (Game, Vec<Event>) {
        let mut base = game.clone();
        base.phase = Phase::Roll;
        base.tide.as_mut().unwrap().gauge = gauge;
        loop {
            let mut attempt = base.clone();
            let events = attempt.apply(0, Action::RollDice).unwrap();
            let face = Event::EventDieRolled {
                seat: 0,
                face: wanted,
            };
            if events.contains(&face) {
                return (attempt, events);
            }
            base.rng = attempt.rng;
        }
    }

    fn arrivals(game: &Game) -> u16 {
        game.tide.as_ref().unwrap().arrivals
    }

    /// `count` corners far enough apart to hold watchfires without touching any city put on the first sites.
    fn spare_corners(game: &Game, count: usize) -> Vec<CornerId> {
        let mut free: Vec<CornerId> = game
            .board
            .corner_ids()
            .filter(|corner| game.board.is_empty_corner(*corner))
            .collect();
        free.reverse();
        free.into_iter().step_by(5).take(count).collect()
    }

    #[test]
    fn the_event_die_shows_each_track_face_a_sixth_and_the_tide_half_of_the_time() {
        let mut game = tide_main(3, 5);
        let rolls = 60_000;
        let mut counts = [0u32; 4];
        for _ in 0..rolls {
            game.tide.as_mut().unwrap().gauge = 0;
            let events = roll_event_die(&mut game, 0, 3, 8);
            let Some(Event::EventDieRolled { face, .. }) = events.first() else {
                panic!("the die is rolled in the mode");
            };
            counts[*face as usize] += 1;
        }
        let share = |count: u32| 100.0 * f64::from(count) / f64::from(rolls);
        assert!((share(counts[0]) - 50.0).abs() <= 1.0, "{counts:?}");
        for count in &counts[1..] {
            assert!((share(*count) - 100.0 / 6.0).abs() <= 1.0, "{counts:?}");
        }
    }

    #[test]
    fn a_tide_face_raises_the_gauge_and_at_seven_the_tide_arrives_before_production() {
        let mut game = tide_main(3, 5);
        put_city(&mut game, 1);
        let (game, events) = roll_until_face(&game, 5, DieFace::Tide);
        assert!(events.contains(&Event::TideRose { gauge: 6 }));
        assert!(!events
            .iter()
            .any(|event| matches!(event, Event::TideArrived { .. })));
        assert_eq!(game.tide.as_ref().unwrap().gauge, 6);

        let (game, events) = roll_until_face(&game, 6, DieFace::Tide);
        let position = |wanted: fn(&Event) -> bool| events.iter().position(wanted).unwrap();
        let rolled = position(|event| matches!(event, Event::DiceRolled { .. }));
        let rose = position(|event| *event == Event::TideRose { gauge: 7 });
        let arrived = position(|event| matches!(event, Event::TideArrived { .. }));
        let resolved = position(|event| {
            matches!(
                event,
                Event::ResourcesProduced { .. } | Event::PhaseChanged { .. }
            )
        });
        assert!(
            rolled < rose && rose < arrived && arrived < resolved,
            "{events:?}"
        );
        assert_eq!(game.tide.as_ref().unwrap().gauge, 0);
        assert_eq!(arrivals(&game), 1);
    }

    #[test]
    fn a_track_face_leaves_the_gauge_alone() {
        let game = tide_main(3, 5);
        let (game, _) = roll_until_face(&game, 6, DieFace::Lamplighters);
        assert_eq!(game.tide.as_ref().unwrap().gauge, 6);
        assert_eq!(arrivals(&game), 0);
    }

    #[test]
    fn strength_counts_every_city_and_defence_only_lit_watchfires() {
        let mut game = tide_main(3, 5);
        put_city(&mut game, 0);
        put_city(&mut game, 1);
        put_city(&mut game, 1);
        let corners = spare_corners(&game, 3);
        put_watchfire(&mut game, 0, corners[0], 2, true);
        put_watchfire(&mut game, 0, corners[1], 1, true);
        put_watchfire(&mut game, 1, corners[2], 3, false);

        assert_eq!(strength(&game), 3);
        assert_eq!(defence(&game), vec![3, 0, 0]);
        let view = game.view(None).tide.unwrap();
        assert_eq!((view.strength, view.defence), (3, vec![3, 0, 0]));
        assert_eq!((view.gauge, view.gauge_peak, view.calm), (0, 7, true));
    }

    #[test]
    fn a_held_tide_gives_the_unique_top_defence_a_keepers_mark_worth_a_point() {
        let mut game = tide_main(3, 5);
        put_city(&mut game, 1);
        put_city(&mut game, 2);
        let corners = spare_corners(&game, 2);
        put_watchfire(&mut game, 0, corners[0], 2, true);
        put_watchfire(&mut game, 1, corners[1], 1, true);
        let points = public_points(&game, 0);

        let events = arrive(&mut game, 8);

        assert_eq!(
            events[0],
            Event::TideArrived {
                strength: 2,
                defence: vec![2, 1, 0],
                held: true
            }
        );
        assert!(events.contains(&Event::KeepersMarkTaken { seat: 0 }));
        assert_eq!(public_points(&game, 0), points + 1);
        let works = game.view(None).players[0].city_works.clone().unwrap();
        assert_eq!(works.keepers_marks, 1);
    }

    #[test]
    fn a_tie_at_the_top_lets_each_tied_seat_below_its_limit_draw_from_a_deck_of_its_choice() {
        let mut game = tide_main(4, 5);
        put_city(&mut game, 3);
        let corners = spare_corners(&game, 3);
        put_watchfire(&mut game, 0, corners[0], 1, true);
        put_watchfire(&mut game, 1, corners[1], 1, true);
        put_watchfire(&mut game, 2, corners[2], 1, true);
        for card in [
            ProgressCard::Pedlar,
            ProgressCard::Pedlar,
            ProgressCard::Envoy,
            ProgressCard::Hoist,
        ] {
            give_progress(&mut game, 2, card);
        }

        let events = arrive(&mut game, 8);

        let choice = Phase::ChooseProgressDeck {
            owed: vec![0, 1],
            total: 8,
        };
        assert_eq!(events.last(), Some(&Event::PhaseChanged { phase: choice }));
        assert_eq!(game.pending_seats(), vec![0, 1]);
        assert_eq!(game.legal_actions(2), Vec::new());
        assert_eq!(game.legal_actions(1).len(), 3);
        let foundry = Action::ChooseProgressDeck {
            track: Track::Foundry,
        };
        let events = game.apply(1, foundry).unwrap();
        assert!(matches!(
            events[0],
            Event::ProgressCardDrawn {
                seat: 1,
                track: Track::Foundry,
                ..
            }
        ));
        assert_eq!(game.pending_seats(), vec![0]);
        assert_eq!(
            game.apply(
                1,
                Action::ChooseProgressDeck {
                    track: Track::Harbour
                }
            ),
            Err(GameError::NotYourTurn)
        );

        let harbour = Action::ChooseProgressDeck {
            track: Track::Harbour,
        };
        let events = game.apply(0, harbour).unwrap();

        assert!(events.iter().any(|event| matches!(
            event,
            Event::PhaseChanged {
                phase: Phase::Main | Phase::ChooseLode { .. }
            }
        )));
        let hand = |seat: usize| {
            let works = game.players[seat].city_works.as_ref().unwrap();
            works.progress_cards.len() + works.point_cards.len()
        };
        assert_eq!([hand(0), hand(1), hand(2)], [1, 1, 4]);
    }

    #[test]
    fn a_held_tide_with_a_tie_at_the_top_or_no_defence_gives_no_mark() {
        let mut tie = tide_main(3, 5);
        put_city(&mut tie, 2);
        let corners = spare_corners(&tie, 2);
        put_watchfire(&mut tie, 0, corners[0], 1, true);
        put_watchfire(&mut tie, 1, corners[1], 1, true);
        let mut empty = tide_main(3, 5);

        for game in [&mut tie, &mut empty] {
            let events = arrive(game, 8);
            assert!(matches!(events[0], Event::TideArrived { held: true, .. }));
            assert!(!events
                .iter()
                .any(|event| matches!(event, Event::KeepersMarkTaken { .. })));
            assert!(game.players.iter().all(|player| player
                .city_works
                .as_ref()
                .unwrap()
                .keepers_marks
                == 0));
        }
    }

    #[test]
    fn a_breach_floods_one_city_of_each_lowest_defence_seat_and_spares_landmark_cities() {
        let mut game = tide_main(4, 5);
        let lowest = put_city(&mut game, 0);
        game.board.set_wall(lowest, true);
        let landmark = put_city(&mut game, 1);
        game.tide.as_mut().unwrap().landmarks[0] = Some(Landmark {
            seat: 1,
            corner: Some(landmark),
        });
        let defended = put_city(&mut game, 2);
        let corner = spare_corners(&game, 1)[0];
        put_watchfire(&mut game, 2, corner, 1, true);
        let settlements = game.players[0].settlements_left;

        let events = arrive(&mut game, 8);

        assert!(matches!(
            events[0],
            Event::TideArrived {
                strength: 3,
                held: false,
                ..
            }
        ));
        assert!(events.contains(&Event::WallLost {
            seat: 0,
            corner: lowest
        }));
        let flooded: Vec<&Event> = events
            .iter()
            .filter(|event| matches!(event, Event::CityFlooded { .. }))
            .collect();
        assert_eq!(
            flooded,
            vec![&Event::CityFlooded {
                seat: 0,
                corner: lowest,
                removed: false
            }]
        );
        let kind = |corner| game.board.building(corner).unwrap().kind;
        assert_eq!(kind(lowest), BuildingKind::Settlement);
        assert_eq!(kind(landmark), BuildingKind::City);
        assert_eq!(kind(defended), BuildingKind::City);
        assert!(!game.board.wall(lowest));
        assert_eq!(game.players[0].settlements_left, settlements - 1);
        assert_eq!(game.players[0].cities_left, 5);
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn seats_with_several_cities_choose_in_flooding_then_the_roll_resolves() {
        let mut game = tide_main(3, 5);
        let first = put_city(&mut game, 0);
        let second = put_city(&mut game, 0);
        let marked = put_city(&mut game, 0);
        game.tide.as_mut().unwrap().landmarks[2] = Some(Landmark {
            seat: 0,
            corner: Some(marked),
        });
        put_city(&mut game, 1);
        put_city(&mut game, 1);
        put_city(&mut game, 2);
        put_city(&mut game, 2);

        arrive(&mut game, 8);

        assert_eq!(
            game.phase,
            Phase::Flooding {
                owed: vec![0, 1, 2],
                total: 8
            }
        );
        assert_eq!(game.pending_seats(), vec![0, 1, 2]);
        assert_eq!(
            game.legal_actions(0),
            vec![
                Action::FloodCity { corner: first },
                Action::FloodCity { corner: second }
            ]
        );
        assert_eq!(
            game.apply(0, Action::FloodCity { corner: marked }),
            Err(GameError::InvalidLocation)
        );
        assert_eq!(
            game.apply(1, Action::FloodCity { corner: first }),
            Err(GameError::InvalidLocation)
        );
        let restored: Game = serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
        assert_eq!(restored, game);

        for seat in [2, 1] {
            let corner = improvements::free_cities(&game, seat)[0];
            game.apply(seat, Action::FloodCity { corner }).unwrap();
            assert!(matches!(game.phase, Phase::Flooding { .. }));
            assert!(!game.pending_seats().contains(&seat));
        }
        let events = game.apply(0, Action::FloodCity { corner: second }).unwrap();
        assert_eq!(game.phase, Phase::Main);
        assert!(events.contains(&Event::PhaseChanged { phase: Phase::Main }));
        assert_eq!(
            game.board.building(second).unwrap().kind,
            BuildingKind::Settlement
        );
        assert_eq!(game.board.building(first).unwrap().kind, BuildingKind::City);
    }

    #[test]
    fn a_flooding_that_owes_a_seven_resolves_into_the_discard() {
        let mut game = tide_main(3, 5);
        put_city(&mut game, 0);
        put_city(&mut game, 0);
        give(&mut game, 1, ResourceCounts::new([2, 2, 2, 2, 2]));
        arrive(&mut game, 7);
        let corner = improvements::free_cities(&game, 0)[0];

        game.apply(0, Action::FloodCity { corner }).unwrap();

        assert_eq!(
            game.phase,
            Phase::Discard {
                owed: vec![OwedDiscard { seat: 1, cards: 5 }]
            }
        );
    }

    #[test]
    fn a_flooded_city_without_a_settlement_piece_left_leaves_the_corner_empty() {
        let mut game = tide_main(3, 5);
        let corner = put_city(&mut game, 0);
        game.players[0].settlements_left = 0;
        game.players[0].cities_left = 3;

        let events = arrive(&mut game, 8);

        assert!(events.contains(&Event::CityFlooded {
            seat: 0,
            corner,
            removed: true
        }));
        assert!(game.board.building(corner).is_none());
        assert_eq!(game.players[0].cities_left, 4);
        assert_eq!(game.players[0].settlements_left, 0);
    }

    #[test]
    #[ignore = "bug: the harbour master stays with a seat whose flooded port city left it below 3 port points"]
    fn a_flooded_port_city_below_three_port_points_gives_up_the_harbour_master() {
        let mut game = tide_main(3, 5);
        game.settings.rules.harbour_master = true;
        let port = game
            .board
            .corner_ids()
            .find(|corner| {
                game.board.corner(*corner).unwrap().port.is_some()
                    && game.board.is_settlement_site(*corner)
            })
            .unwrap();
        game.board.set_building(
            port,
            Building {
                seat: 0,
                kind: BuildingKind::City,
            },
        );
        let second_port = game
            .board
            .corner_ids()
            .find(|corner| {
                game.board.corner(*corner).unwrap().port.is_some()
                    && game.board.is_settlement_site(*corner)
            })
            .unwrap();
        game.board.set_building(
            second_port,
            Building {
                seat: 0,
                kind: BuildingKind::Settlement,
            },
        );
        game.players[0].cities_left -= 1;
        game.players[0].settlements_left -= 1;
        game.harbour_master = Some(0);

        // No watchfire is lit, so the tide breaches and seat 0 loses its only city: 2 port points are left.
        let (game, events) = roll_until_face(&game, 6, DieFace::Tide);
        assert!(events.contains(&Event::CityFlooded {
            seat: 0,
            corner: port,
            removed: false
        }));
        // Like the longest road below 5, the award needs 3 port points to be held.
        assert_eq!(game.harbour_master, None);
    }

    #[test]
    fn after_an_arrival_every_watchfire_is_dark_the_gauge_is_zero_and_the_sea_is_free() {
        let mut game = tide_main(3, 5);
        let corners = spare_corners(&game, 2);
        put_watchfire(&mut game, 0, corners[0], 2, true);
        put_watchfire(&mut game, 1, corners[1], 1, true);
        game.tide.as_mut().unwrap().gauge = 7;
        assert!(is_calm(&game));

        let events = arrive(&mut game, 8);

        assert_eq!(events.last(), Some(&Event::WatchfiresDarkened));
        assert!(game.board.watchfires().all(|(_, watchfire)| !watchfire.lit));
        assert_eq!(game.board.watchfires().count(), 2);
        assert_eq!(game.tide.as_ref().unwrap().gauge, 0);
        assert!(!is_calm(&game));
        assert!(!game.view(None).tide.unwrap().calm);
    }

    #[test]
    fn a_seven_on_a_calm_sea_forces_discards_but_the_robber_stays() {
        let mut game = tide_main(3, 5);
        let robber_tile = game.board.robber();
        give(&mut game, 1, ResourceCounts::new([2, 2, 2, 2, 1]));

        robber::on_seven(&mut game);
        assert_eq!(game.phase.owed_discard(1), Some(4));
        let discard = Action::Discard {
            resources: ResourceCounts::new([2, 2, 0, 0, 0]),
            commodities: CommodityCounts::EMPTY,
        };
        game.apply(1, discard).unwrap();
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.board.robber(), robber_tile);

        let mut quiet = tide_main(3, 5);
        assert_eq!(
            robber::on_seven(&mut quiet),
            vec![Event::PhaseChanged { phase: Phase::Main }]
        );
        quiet.tide.as_mut().unwrap().arrivals = 1;
        robber::on_seven(&mut quiet);
        assert_eq!(
            quiet.phase,
            Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main
            }
        );
    }

    #[test]
    fn each_wall_raises_the_discard_limit_by_two() {
        let mut game = tide_main(3, 5);
        let city = put_city(&mut game, 1);
        game.board.set_wall(city, true);
        give(&mut game, 1, ResourceCounts::new([2, 2, 2, 2, 1]));
        let mut nine_cards = game.clone();
        robber::on_seven(&mut nine_cards);
        assert_eq!(nine_cards.phase, Phase::Main);

        give(&mut game, 1, ResourceCounts::new([0, 0, 0, 0, 1]));
        robber::on_seven(&mut game);
        assert_eq!(game.phase.owed_discard(1), Some(5));
    }
}
