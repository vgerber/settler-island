use crate::action::Action;
use crate::board::{BuildingKind, CornerId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::{OwedLode, Phase, Resume};
use crate::resource::CommodityCounts;
use crate::rules::progress;
use crate::rules::purchase::Purchase;
use crate::rules::robber::DISCARD_ABOVE_CARDS;
use crate::tide::{
    CityWorks, Landmark, Track, LANDMARK_LEVEL, LANDMARK_POINTS, MAX_TRACK_LEVEL, MAX_WALLS,
    PERK_LEVEL,
};

/// Each wall lets its seat keep this many more cards on a 7.
const WALL_DISCARD_BONUS: u32 = 2;

/// The seat's commodities and levels; `NotInRuleset` in classic games.
pub(crate) fn works(game: &Game, seat: Seat) -> Result<&CityWorks, GameError> {
    game.player(seat)?
        .city_works
        .as_ref()
        .ok_or(GameError::NotInRuleset)
}

/// The seat's level in `track`, 0 in classic games.
pub(crate) fn level(game: &Game, seat: Seat, track: Track) -> u8 {
    works(game, seat).map_or(0, |works| works.level(track))
}

/// Raises the track by one level for that many of its commodity; needs a city on the board. Reaching level 4 first,
/// or level 5 while the holder is below 5, takes the track's landmark.
pub(crate) fn raise_track(
    game: &mut Game,
    seat: Seat,
    track: Track,
) -> Result<Vec<Event>, GameError> {
    raise_track_with_discount(game, seat, track, 0)
}

/// `raise_track` for `discount` commodities fewer (the Hoist card).
pub(crate) fn raise_track_with_discount(
    game: &mut Game,
    seat: Seat,
    track: Track,
    discount: u8,
) -> Result<Vec<Event>, GameError> {
    let cost = check_raise(game, seat, track, discount)?;
    let tide = game.tide.as_mut().ok_or(GameError::NotInRuleset)?;
    let works = game
        .players
        .get_mut(usize::from(seat))
        .and_then(|player| player.city_works.as_mut())
        .ok_or(GameError::NotInRuleset)?;
    // `check_raise` saw the commodities, so neither step can fail.
    works.commodities.try_remove(&cost)?;
    tide.commodity_bank.deposit(&cost);
    let level = works.levels[track.index()] + 1;
    works.levels[track.index()] = level;
    let mut events = vec![Event::TrackRaised { seat, track, level }];
    if takes_landmark(game, seat, track, level) {
        events.extend(claim_landmark(game, seat, track));
    }
    Ok(events)
}

/// What raising costs now: as many of the track's commodity as the next level, less `discount`.
pub(crate) fn check_raise(
    game: &Game,
    seat: Seat,
    track: Track,
    discount: u8,
) -> Result<CommodityCounts, GameError> {
    game.require_main_turn(seat)?;
    let works = works(game, seat)?;
    let level = works.level(track);
    if level >= MAX_TRACK_LEVEL {
        return Err(GameError::TrackComplete);
    }
    if cities_of(game, seat).next().is_none() {
        return Err(GameError::NeedsCity);
    }
    let cost = CommodityCounts::single(track.commodity(), (level + 1).saturating_sub(discount));
    if !works.commodities.contains(&cost) {
        return Err(GameError::NotEnoughResources);
    }
    Ok(cost)
}

pub(crate) fn legal_raises(game: &Game, seat: Seat) -> Vec<Action> {
    Track::ALL
        .into_iter()
        .filter(|track| check_raise(game, seat, *track, 0).is_ok())
        .map(|track| Action::RaiseTrack { track })
        .collect()
}

/// The first seat at level 4 takes a free landmark; a seat reaching 5 takes it from a holder below 5.
fn takes_landmark(game: &Game, seat: Seat, track: Track, level: u8) -> bool {
    let holder = game
        .tide
        .as_ref()
        .and_then(|tide| tide.landmark(track))
        .map(|landmark| landmark.seat);
    match holder {
        None => level >= LANDMARK_LEVEL,
        Some(holder) if holder == seat => false,
        Some(holder) => {
            level == MAX_TRACK_LEVEL && self::level(game, holder, track) < MAX_TRACK_LEVEL
        }
    }
}

/// Gives the landmark to `seat`: on its only free city at once, by choice in `PlaceLandmark` when it has several,
/// and as a kept claim when it has none. The city it leaves takes a claim its former holder keeps.
fn claim_landmark(game: &mut Game, seat: Seat, track: Track) -> Vec<Event> {
    let free = free_cities(game, seat);
    let corner = match free.as_slice() {
        [only] => Some(*only),
        _ => None,
    };
    let Some(tide) = game.tide.as_mut() else {
        return Vec::new();
    };
    let previous = tide.landmarks[track.index()].replace(Landmark { seat, corner });
    let mut events = vec![Event::LandmarkChanged {
        track,
        seat,
        corner,
    }];
    if let Some(Landmark {
        seat: former,
        corner: Some(freed),
    }) = previous
    {
        events.extend(place_waiting_claim(game, former, freed));
    }
    if free.len() > 1 {
        let resume = Resume::from_phase(&game.phase);
        events.push(game.enter(Phase::PlaceLandmark {
            seat,
            track,
            resume,
        }));
    }
    events
}

/// Puts the landmark the seat is choosing for on one of its free cities.
pub(crate) fn place_landmark(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    let Phase::PlaceLandmark {
        seat: chooser,
        track,
        resume,
    } = game.phase
    else {
        return Err(GameError::WrongPhase);
    };
    if seat != chooser {
        return Err(GameError::NotYourTurn);
    }
    if !free_cities(game, seat).contains(&corner) {
        return Err(GameError::InvalidLocation);
    }
    let tide = game.tide.as_mut().ok_or(GameError::NotInRuleset)?;
    tide.landmarks[track.index()] = Some(Landmark {
        seat,
        corner: Some(corner),
    });
    Ok(vec![
        Event::LandmarkChanged {
            track,
            seat,
            corner: Some(corner),
        },
        game.enter(resume.phase()),
    ])
}

pub(crate) fn legal_landmarks(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::PlaceLandmark { seat: chooser, .. } = game.phase else {
        return Vec::new();
    };
    if seat != chooser {
        return Vec::new();
    }
    free_cities(game, seat)
        .into_iter()
        .map(|corner| Action::PlaceLandmark { corner })
        .collect()
}

/// A new or freed city takes a landmark the seat holds without a city, the first such track in track order.
pub(crate) fn place_waiting_claim(game: &mut Game, seat: Seat, corner: CornerId) -> Vec<Event> {
    let Some(tide) = game.tide.as_mut() else {
        return Vec::new();
    };
    let waiting = Track::ALL.into_iter().find(|track| {
        tide.landmark(*track)
            .is_some_and(|landmark| landmark.seat == seat && landmark.corner.is_none())
    });
    let Some(track) = waiting else {
        return Vec::new();
    };
    tide.landmarks[track.index()] = Some(Landmark {
        seat,
        corner: Some(corner),
    });
    vec![Event::LandmarkChanged {
        track,
        seat,
        corner: Some(corner),
    }]
}

/// Points for the seat's placed landmarks.
pub(crate) fn landmark_points(game: &Game, seat: Seat) -> u8 {
    let Some(tide) = game.tide.as_ref() else {
        return 0;
    };
    let placed = tide
        .landmarks
        .iter()
        .flatten()
        .filter(|landmark| landmark.seat == seat && landmark.corner.is_some())
        .count() as u8;
    placed * LANDMARK_POINTS
}

/// Foundry level 3: seats with a building whose production roll paid them no resource take one of their choice,
/// from the roller on in seat order.
pub(crate) fn aqueduct_owed(game: &Game, produced: &[Event]) -> Vec<OwedLode> {
    if game.tide.is_none() {
        return Vec::new();
    }
    let paid = |seat: Seat| {
        produced.iter().any(|event| {
            matches!(event, Event::ResourcesProduced { seat: paid, resources, .. }
                if *paid == seat && !resources.is_empty())
        })
    };
    let seats = game.settings.seats;
    (0..seats)
        .map(|offset| (game.current + offset) % seats)
        .filter(|seat| level(game, *seat, Track::Foundry) >= PERK_LEVEL)
        .filter(|seat| game.board.buildings_of(*seat).next().is_some())
        .filter(|seat| !paid(*seat))
        .map(|seat| OwedLode { seat, cards: 1 })
        .collect()
}

/// Harbour level 3 trades commodities 2:1 with the bank, everyone else 4:1; ports never apply. `None` in classic
/// games.
pub(crate) fn commodity_rates(game: &Game, seat: Seat) -> Option<CommodityCounts> {
    const BANK_RATE: u8 = 4;
    const HARBOUR_RATE: u8 = 2;
    let works = works(game, seat).ok()?;
    let rate = if works.level(Track::Harbour) >= PERK_LEVEL {
        HARBOUR_RATE
    } else {
        BANK_RATE
    };
    Some(progress::lower_commodity_rates(
        game,
        seat,
        CommodityCounts::new([rate; 3]),
    ))
}

/// Puts a wall on an own city without one, for 2 clay; at most 3 per seat.
pub(crate) fn build_wall(
    game: &mut Game,
    seat: Seat,
    corner: CornerId,
) -> Result<Vec<Event>, GameError> {
    check_wall(game, seat, corner)?;
    let paid = game.pay_to_bank(seat, Purchase::Wall.cost())?;
    game.board.set_wall(corner, true);
    Ok(vec![paid, Event::WallBuilt { seat, corner }])
}

fn check_wall(game: &Game, seat: Seat, corner: CornerId) -> Result<(), GameError> {
    check_wall_site(game, seat, corner)?;
    if !game.player(seat)?.hand.contains(&Purchase::Wall.cost()) {
        return Err(GameError::NotEnoughResources);
    }
    Ok(())
}

/// Everything a wall needs but its cost: an own city without a wall and a wall left in the supply.
pub(crate) fn check_wall_site(game: &Game, seat: Seat, corner: CornerId) -> Result<(), GameError> {
    game.require_main_turn(seat)?;
    works(game, seat)?;
    if !cities_of(game, seat).any(|city| city == corner) {
        return Err(GameError::InvalidLocation);
    }
    if game.board.wall(corner) {
        return Err(GameError::Occupied);
    }
    if walls_of(game, seat) >= MAX_WALLS {
        return Err(GameError::NoPiecesLeft);
    }
    Ok(())
}

pub(crate) fn legal_walls(game: &Game, seat: Seat) -> Vec<Action> {
    cities_of(game, seat)
        .filter(|corner| check_wall(game, seat, *corner).is_ok())
        .map(|corner| Action::BuildWall { corner })
        .collect()
}

/// Walls on the seat's cities.
pub(crate) fn walls_of(game: &Game, seat: Seat) -> u8 {
    cities_of(game, seat)
        .filter(|corner| game.board.wall(*corner))
        .count() as u8
}

/// A seat discards on a 7 above this many cards: 7, plus 2 per wall.
pub(crate) fn discard_limit(game: &Game, seat: Seat) -> u32 {
    DISCARD_ABOVE_CARDS + WALL_DISCARD_BONUS * u32::from(walls_of(game, seat))
}

pub(crate) fn cities_of(game: &Game, seat: Seat) -> impl Iterator<Item = CornerId> + '_ {
    game.board
        .buildings_of(seat)
        .filter(|(_, building)| building.kind == BuildingKind::City)
        .map(|(corner, _)| corner)
}

/// The seat's cities without a landmark.
pub(crate) fn free_cities(game: &Game, seat: Seat) -> Vec<CornerId> {
    cities_of(game, seat)
        .filter(|corner| {
            game.tide
                .as_ref()
                .is_some_and(|tide| tide.landmark_at(*corner).is_none())
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::resource::{Commodity, Resource, ResourceCounts};
    use crate::rules::test_support::{give, put_city, tide_main};

    fn commodities(game: &mut Game, seat: Seat, counts: [u8; 3]) {
        let tide = game.tide.as_mut().unwrap();
        let wanted = CommodityCounts::new(counts);
        tide.commodity_bank.try_remove(&wanted).unwrap();
        let works = game.players[usize::from(seat)].city_works.as_mut().unwrap();
        works.commodities.deposit(&wanted);
    }

    fn set_level(game: &mut Game, seat: Seat, track: Track, level: u8) {
        let works = game.players[usize::from(seat)].city_works.as_mut().unwrap();
        works.levels[track.index()] = level;
    }

    fn own_cities(game: &Game, seat: Seat) -> Vec<CornerId> {
        cities_of(game, seat).collect()
    }

    fn sailcloth(game: &Game, seat: Seat) -> u8 {
        works(game, seat)
            .unwrap()
            .commodities
            .get(Commodity::Sailcloth)
    }

    #[test]
    fn level_n_costs_n_of_the_track_commodity_up_to_five() {
        let mut game = tide_main(4, 3);
        put_city(&mut game, 0);
        for level in 1..=MAX_TRACK_LEVEL {
            // One short first: the price is exactly the new level.
            commodities(&mut game, 0, [0, level - 1, 0]);
            assert_eq!(
                game.apply(
                    0,
                    Action::RaiseTrack {
                        track: Track::Harbour
                    }
                ),
                Err(GameError::NotEnoughResources)
            );
            commodities(&mut game, 0, [0, 1, 0]);
            let before = sailcloth(&game, 0);
            let events = game
                .apply(
                    0,
                    Action::RaiseTrack {
                        track: Track::Harbour,
                    },
                )
                .unwrap();
            assert!(events.contains(&Event::TrackRaised {
                seat: 0,
                track: Track::Harbour,
                level
            }));
            assert_eq!(before - sailcloth(&game, 0), level);
            game.phase = Phase::Main;
        }
        assert_eq!(sailcloth(&game, 0), 0);
        assert_eq!(
            game.tide
                .as_ref()
                .unwrap()
                .commodity_bank
                .get(Commodity::Sailcloth),
            12
        );
        commodities(&mut game, 0, [0, 6, 0]);
        assert_eq!(
            game.apply(
                0,
                Action::RaiseTrack {
                    track: Track::Harbour
                }
            ),
            Err(GameError::TrackComplete)
        );
    }

    #[test]
    fn raising_needs_a_city_and_the_commodity() {
        let mut game = tide_main(3, 3);
        commodities(&mut game, 0, [3, 3, 3]);
        let raise = Action::RaiseTrack {
            track: Track::Foundry,
        };
        assert_eq!(game.apply(0, raise.clone()), Err(GameError::NeedsCity));
        put_city(&mut game, 0);
        set_level(&mut game, 0, Track::Foundry, 3);
        assert_eq!(
            game.apply(0, raise.clone()),
            Err(GameError::NotEnoughResources)
        );
        assert!(!game.legal_actions(0).contains(&raise));
        set_level(&mut game, 0, Track::Foundry, 2);
        assert!(game.legal_actions(0).contains(&raise));
        assert!(game.apply(0, raise).is_ok());
    }

    #[test]
    fn classic_games_refuse_tracks() {
        let mut game = crate::rules::test_support::main_phase_game(3, 3);
        assert_eq!(
            game.apply(
                0,
                Action::RaiseTrack {
                    track: Track::Harbour
                }
            ),
            Err(GameError::NotInRuleset)
        );
    }

    /// Seat 0 at level 3 with enough commodity for level 4; one city each for seats 0 and 1.
    fn landmark_race() -> Game {
        let mut game = tide_main(4, 3);
        put_city(&mut game, 0);
        put_city(&mut game, 1);
        commodities(&mut game, 0, [0, 0, 4]);
        set_level(&mut game, 0, Track::Lamplighters, 3);
        game
    }

    fn holder(game: &Game, track: Track) -> Option<Landmark> {
        game.tide.as_ref().unwrap().landmark(track)
    }

    #[test]
    fn the_first_seat_at_level_four_takes_the_landmark_on_its_only_city_worth_two_points() {
        let mut game = landmark_race();
        let points = crate::rules::scoring::total_points(&game, 0);
        let city = own_cities(&game, 0)[0];
        let events = game
            .apply(
                0,
                Action::RaiseTrack {
                    track: Track::Lamplighters,
                },
            )
            .unwrap();
        assert!(events.contains(&Event::LandmarkChanged {
            track: Track::Lamplighters,
            seat: 0,
            corner: Some(city)
        }));
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(crate::rules::scoring::total_points(&game, 0), points + 2);
    }

    #[test]
    fn a_tie_at_four_keeps_the_landmark_and_five_takes_it_from_a_holder_below_five() {
        let mut game = landmark_race();
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        let first = holder(&game, Track::Lamplighters);

        game.current = 1;
        commodities(&mut game, 1, [0, 0, 9]);
        set_level(&mut game, 1, Track::Lamplighters, 3);
        game.apply(
            1,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        assert_eq!(holder(&game, Track::Lamplighters), first);

        let points = crate::rules::scoring::total_points(&game, 0);
        let city = own_cities(&game, 1)[0];
        let events = game
            .apply(
                1,
                Action::RaiseTrack {
                    track: Track::Lamplighters,
                },
            )
            .unwrap();
        assert!(events.contains(&Event::LandmarkChanged {
            track: Track::Lamplighters,
            seat: 1,
            corner: Some(city)
        }));
        assert_eq!(crate::rules::scoring::total_points(&game, 0), points - 2);
    }

    #[test]
    fn five_does_not_take_the_landmark_from_a_holder_at_five() {
        let mut game = landmark_race();
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        set_level(&mut game, 0, Track::Lamplighters, 5);
        game.current = 1;
        commodities(&mut game, 1, [0, 0, 5]);
        set_level(&mut game, 1, Track::Lamplighters, 4);
        game.apply(
            1,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        assert_eq!(holder(&game, Track::Lamplighters).unwrap().seat, 0);
    }

    #[test]
    fn several_free_cities_ask_where_and_a_seat_without_one_keeps_the_claim() {
        let mut game = landmark_race();
        put_city(&mut game, 0);
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        assert!(matches!(game.phase, Phase::PlaceLandmark { seat: 0, .. }));
        assert_eq!(game.pending_seats(), vec![0]);
        let choices = game.legal_actions(0);
        assert_eq!(choices.len(), 2);
        let opponent_city = own_cities(&game, 1)[0];
        assert_eq!(
            game.apply(
                0,
                Action::PlaceLandmark {
                    corner: opponent_city
                }
            ),
            Err(GameError::InvalidLocation)
        );
        game.apply(0, choices[1].clone()).unwrap();
        assert_eq!(game.phase, Phase::Main);

        // Seat 0's only free city takes the next landmark; a third finds none and waits for a new city.
        set_level(&mut game, 0, Track::Harbour, 3);
        commodities(&mut game, 0, [0, 4, 0]);
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Harbour,
            },
        )
        .unwrap();
        set_level(&mut game, 0, Track::Foundry, 3);
        commodities(&mut game, 0, [4, 0, 0]);
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Foundry,
            },
        )
        .unwrap();
        assert_eq!(
            holder(&game, Track::Foundry),
            Some(Landmark {
                seat: 0,
                corner: None
            })
        );
        let settlement = game
            .board
            .corner_ids()
            .find(|corner| game.board.building(*corner).is_none())
            .unwrap();
        crate::rules::test_support::put_settlement(&mut game, 0, settlement);
        crate::rules::test_support::give(
            &mut game,
            0,
            crate::rules::purchase::Purchase::City.cost(),
        );
        game.apply(0, Action::BuildCity { corner: settlement })
            .unwrap();
        assert_eq!(
            holder(&game, Track::Foundry),
            Some(Landmark {
                seat: 0,
                corner: Some(settlement)
            })
        );
    }

    #[test]
    fn a_kept_claim_takes_the_city_freed_when_another_landmark_is_taken_away() {
        // Seat 0 holds the Lamplighters landmark on its only city, then earns Harbour and keeps the claim.
        let mut game = landmark_race();
        let city = own_cities(&game, 0)[0];
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        set_level(&mut game, 0, Track::Harbour, 3);
        commodities(&mut game, 0, [0, 4, 0]);
        game.apply(
            0,
            Action::RaiseTrack {
                track: Track::Harbour,
            },
        )
        .unwrap();
        assert_eq!(
            holder(&game, Track::Harbour),
            Some(Landmark {
                seat: 0,
                corner: None
            })
        );

        // Seat 1 reaches Lamplighters 5 and takes that landmark: seat 0's city is free again.
        game.current = 1;
        set_level(&mut game, 1, Track::Lamplighters, 4);
        commodities(&mut game, 1, [0, 0, 5]);
        game.apply(
            1,
            Action::RaiseTrack {
                track: Track::Lamplighters,
            },
        )
        .unwrap();
        assert_eq!(holder(&game, Track::Lamplighters).unwrap().seat, 1);

        // The plan: "A seat with no free city when it earns a landmark gets it as soon as it has one".
        assert_eq!(
            holder(&game, Track::Harbour),
            Some(Landmark {
                seat: 0,
                corner: Some(city)
            })
        );
    }

    #[test]
    fn harbour_three_trades_commodities_two_to_one() {
        let mut game = tide_main(3, 3);
        assert_eq!(
            commodity_rates(&game, 0),
            Some(CommodityCounts::new([4; 3]))
        );
        set_level(&mut game, 0, Track::Harbour, 3);
        assert_eq!(
            commodity_rates(&game, 0),
            Some(CommodityCounts::new([2; 3]))
        );
        assert_eq!(
            commodity_rates(&crate::rules::test_support::main_phase_game(3, 3), 0),
            None
        );
    }

    /// Rolls until `wanted` accepts the events of a roll that was not a 7, resetting to `Roll` in between.
    fn roll_until(game: &mut Game, wanted: impl Fn(&[Event]) -> bool) -> Vec<Event> {
        for _ in 0..500 {
            game.phase = Phase::Roll;
            let events = game.apply(0, Action::RollDice).unwrap();
            let seven = events
                .iter()
                .any(|event| matches!(event, Event::DiceRolled { first, second, .. } if first + second == 7));
            if !seven && wanted(&events) {
                return events;
            }
        }
        panic!("no such roll");
    }

    fn paid(events: &[Event], seat: Seat) -> bool {
        events.iter().any(|event| {
            matches!(event, Event::ResourcesProduced { seat: paid, resources, .. }
                if *paid == seat && !resources.is_empty())
        })
    }

    #[test]
    fn foundry_three_takes_a_resource_of_choice_on_a_roll_that_paid_nothing() {
        let mut game = tide_main(3, 8);
        put_city(&mut game, 0);
        put_city(&mut game, 1);
        set_level(&mut game, 0, Track::Foundry, 3);
        set_level(&mut game, 2, Track::Foundry, 3);

        roll_until(&mut game, |events| !paid(events, 0) && !paid(events, 1));
        // Seat 2 has no building, seat 1 is below level 3.
        assert_eq!(
            game.phase,
            Phase::ChooseLode {
                owed: vec![OwedLode { seat: 0, cards: 1 }]
            }
        );
        let choices = game.legal_actions(0);
        assert_eq!(choices.len(), 5);
        let wheat = Action::ChooseLode {
            resources: crate::resource::ResourceCounts::single(Resource::Wheat, 1),
        };
        game.apply(0, wheat).unwrap();
        assert_eq!(game.players[0].hand.get(Resource::Wheat), 1);
        assert_eq!(game.phase, Phase::Main);

        roll_until(&mut game, |events| paid(events, 0));
        assert_eq!(game.phase, Phase::Main);
    }

    #[test]
    fn the_partner_raises_tracks_on_its_build_turn() {
        for seats in [5, 6] {
            let mut game = tide_main(seats, 4);
            put_city(&mut game, 3);
            commodities(&mut game, 3, [1, 0, 0]);
            game.apply(0, Action::EndTurn).unwrap();
            assert_eq!((game.current, game.partner_turn), (3, true));
            let raise = Action::RaiseTrack {
                track: Track::Foundry,
            };
            assert!(game.legal_actions(3).contains(&raise), "{seats} seats");
            game.apply(3, raise).unwrap();
            assert_eq!(level(&game, 3, Track::Foundry), 1);
        }
    }

    #[test]
    fn a_wall_costs_two_clay_on_an_own_city_one_per_city_and_three_per_seat() {
        let mut game = tide_main(4, 3);
        let cities: Vec<CornerId> = (0..4).map(|_| put_city(&mut game, 0)).collect();
        let foreign = put_city(&mut game, 1);
        give(&mut game, 0, ResourceCounts::single(Resource::Clay, 9));
        let wall = |corner| Action::BuildWall { corner };

        assert_eq!(
            game.apply(0, wall(foreign)),
            Err(GameError::InvalidLocation)
        );
        assert_eq!(legal_walls(&game, 0).len(), 4);
        let events = game.apply(0, wall(cities[0])).unwrap();
        assert!(events.contains(&Event::WallBuilt {
            seat: 0,
            corner: cities[0]
        }));
        assert_eq!(game.players[0].hand.get(Resource::Clay), 7);
        assert_eq!(game.apply(0, wall(cities[0])), Err(GameError::Occupied));
        game.apply(0, wall(cities[1])).unwrap();
        game.apply(0, wall(cities[2])).unwrap();
        assert_eq!(game.apply(0, wall(cities[3])), Err(GameError::NoPiecesLeft));
        assert_eq!(walls_of(&game, 0), 3);
        assert_eq!(discard_limit(&game, 0), 13);
        assert_eq!(
            game.view(None).players[0].city_works.clone().unwrap().walls,
            3
        );
        assert!(legal_walls(&game, 0).is_empty());

        let mut poor = tide_main(4, 3);
        let city = put_city(&mut poor, 0);
        give(&mut poor, 0, ResourceCounts::single(Resource::Clay, 1));
        assert_eq!(
            poor.apply(0, wall(city)),
            Err(GameError::NotEnoughResources)
        );
    }

    #[test]
    fn classic_games_have_no_walls() {
        let mut game = crate::rules::test_support::main_phase_game(4, 3);
        let city = put_city(&mut game, 0);
        give(&mut game, 0, ResourceCounts::single(Resource::Clay, 2));
        assert_eq!(
            game.apply(0, Action::BuildWall { corner: city }),
            Err(GameError::NotInRuleset)
        );
        assert_eq!(discard_limit(&game, 0), 7);
    }
}
