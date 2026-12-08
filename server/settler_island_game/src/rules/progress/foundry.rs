//! Effects of the Foundry deck.

use std::ops::RangeInclusive;

use crate::board::{CornerId, TileId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::phase::{Phase, Resume};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::resource::{CommodityCounts, Resource, ResourceCounts};
use crate::rules::{building, improvements, ships, turn, watchfires};
use crate::tide::Track;

/// Cards per matching tile of Good Harvest and Deep Seam.
const HARVEST_PER_TILE: u8 = 2;
const DIE_FACES: RangeInclusive<u8> = 1..=6;
/// Hoist raises a track for this many commodities fewer.
const HOIST_DISCOUNT: u8 = 1;
/// Swap Chips never moves the rarest and the most frequent numbers.
const FIXED_CHIPS: [u8; 4] = [2, 12, 6, 8];
/// The city of Raise the Beams.
const BEAMS_COST: ResourceCounts = ResourceCounts::EMPTY
    .with(Resource::Ore, 2)
    .with(Resource::Wheat, 1);
const ROAD_CREW_ROADS: u8 = 2;

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::SetTheDice => set_the_dice(game, seat, targets),
        ProgressCard::Hoist => hoist(game, seat, targets),
        ProgressCard::StoneMason => stone_mason(game, seat, targets),
        ProgressCard::SwapChips => swap_chips(game, targets),
        ProgressCard::GoodHarvest => harvest(game, seat, Resource::Wheat, targets),
        ProgressCard::RaiseTheBeams => raise_the_beams(game, seat, targets),
        ProgressCard::DeepSeam => harvest(game, seat, Resource::Ore, targets),
        ProgressCard::RoadCrew => road_crew(game, seat, targets),
        ProgressCard::ForgeHands => forge_hands(game, seat, targets),
        // Cornerstone is a point card and never in a hand; the other decks never reach this module.
        _ => Err(GameError::CardNotPlayable),
    }
}

pub(super) fn legal_targets(
    game: &Game,
    seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::SetTheDice => DIE_FACES
            .flat_map(|first| DIE_FACES.map(move |second| vec![die(first), die(second)]))
            .collect(),
        ProgressCard::Hoist => Track::ALL
            .into_iter()
            .filter(|track| improvements::check_raise(game, seat, *track, HOIST_DISCOUNT).is_ok())
            .map(|track| vec![ProgressTarget::Track { track }])
            .collect(),
        ProgressCard::StoneMason => improvements::cities_of(game, seat)
            .filter(|corner| improvements::check_wall_site(game, seat, *corner).is_ok())
            .map(|corner| vec![ProgressTarget::Corner { corner }])
            .collect(),
        ProgressCard::SwapChips => chip_swaps(game),
        ProgressCard::GoodHarvest | ProgressCard::DeepSeam => vec![Vec::new()],
        ProgressCard::RaiseTheBeams => game
            .board
            .corner_ids()
            .filter(|corner| check_beams(game, seat, *corner).is_ok())
            .map(|corner| vec![ProgressTarget::Corner { corner }])
            .collect(),
        ProgressCard::RoadCrew if check_road_crew(game, seat).is_ok() => vec![Vec::new()],
        ProgressCard::ForgeHands => forge_choices(game, seat),
        _ => Vec::new(),
    }
}

fn die(value: u8) -> ProgressTarget {
    ProgressTarget::Die { value }
}

fn single_corner(targets: &[ProgressTarget]) -> Result<CornerId, GameError> {
    match targets {
        [ProgressTarget::Corner { corner }] => Ok(*corner),
        _ => Err(GameError::InvalidTargets),
    }
}

/// Rolls the two chosen production dice, the first the red one; the event die still comes from the game's RNG.
fn set_the_dice(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Die { value: first }, ProgressTarget::Die { value: second }] = targets
    else {
        return Err(GameError::InvalidTargets);
    };
    if !DIE_FACES.contains(first) || !DIE_FACES.contains(second) {
        return Err(GameError::InvalidTargets);
    }
    Ok(turn::roll_these(game, seat, *first, *second))
}

/// Raises the named track at once, one commodity cheaper than `RaiseTrack`; level 1 is free.
fn hoist(game: &mut Game, seat: Seat, targets: &[ProgressTarget]) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Track { track }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    improvements::raise_track_with_discount(game, seat, *track, HOIST_DISCOUNT)
}

/// A wall on an own city without one, free, within the three per seat.
fn stone_mason(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let corner = single_corner(targets)?;
    improvements::check_wall_site(game, seat, corner)?;
    game.board.set_wall(corner, true);
    Ok(vec![Event::WallBuilt { seat, corner }])
}

/// Exchanges two different movable number chips; the view shows the new numbers.
fn swap_chips(game: &mut Game, targets: &[ProgressTarget]) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Tile { tile: first }, ProgressTarget::Tile { tile: second }] = targets
    else {
        return Err(GameError::InvalidTargets);
    };
    let first_number = movable_number(game, *first).ok_or(GameError::InvalidTargets)?;
    let second_number = movable_number(game, *second).ok_or(GameError::InvalidTargets)?;
    // Two chips of one number, or one tile twice, would change nothing.
    if first_number == second_number {
        return Err(GameError::InvalidTargets);
    }
    game.board.swap_numbers(*first, *second);
    Ok(Vec::new())
}

/// The tile's number chip, if Swap Chips may move it.
fn movable_number(game: &Game, tile: TileId) -> Option<u8> {
    let number = game.board.tile(tile)?.number?;
    (!FIXED_CHIPS.contains(&number)).then_some(number)
}

/// Each unordered pair of movable chips with different numbers once.
fn chip_swaps(game: &Game) -> Vec<Vec<ProgressTarget>> {
    let movable: Vec<(TileId, u8)> = game
        .board
        .tile_ids()
        .filter_map(|tile| Some((tile, movable_number(game, tile)?)))
        .collect();
    let mut swaps = Vec::new();
    for (position, (first, first_number)) in movable.iter().enumerate() {
        for (second, second_number) in movable.iter().skip(position + 1) {
            if first_number != second_number {
                swaps.push(vec![
                    ProgressTarget::Tile { tile: *first },
                    ProgressTarget::Tile { tile: *second },
                ]);
            }
        }
    }
    swaps
}

/// Builds the city at once on the named own settlement for 2 ore and 1 wheat.
fn raise_the_beams(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let corner = single_corner(targets)?;
    check_beams(game, seat, corner)?;
    let mut events = vec![game.pay_to_bank(seat, BEAMS_COST)?];
    events.extend(building::place_city(game, seat, corner)?);
    Ok(events)
}

fn check_beams(game: &Game, seat: Seat, corner: CornerId) -> Result<(), GameError> {
    building::check_city_site(game, seat, corner)?;
    if !game.player(seat)?.hand.contains(&BEAMS_COST) {
        return Err(GameError::NotEnoughResources);
    }
    Ok(())
}

/// Two free roads (or ships) through `Phase::RoadBuilding`, as the development card places them.
fn road_crew(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    check_road_crew(game, seat)?;
    let resume = Resume::from_phase(&game.phase);
    Ok(vec![game.enter(Phase::RoadBuilding {
        roads_left: ROAD_CREW_ROADS,
        resume,
    })])
}

/// The card needs a place for at least one free road or ship.
fn check_road_crew(game: &Game, seat: Seat) -> Result<(), GameError> {
    let placeable = game.board.edge_ids().any(|edge| {
        building::check_road_placement(game, seat, edge).is_ok()
            || ships::check_ship_placement(game, seat, edge).is_ok()
    });
    if !placeable {
        return Err(GameError::NotConnected);
    }
    Ok(())
}

/// Promotes one or two different own watchfires by one rank each, free, in the order named; the supply and the
/// Lamplighters rule for rank 3 apply after the earlier promotion.
fn forge_hands(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let corners = match targets {
        [ProgressTarget::Corner { corner }] => vec![*corner],
        [ProgressTarget::Corner { corner: first }, ProgressTarget::Corner { corner: second }]
            if first != second =>
        {
            vec![*first, *second]
        }
        _ => return Err(GameError::InvalidTargets),
    };
    // Promoting on a copy first keeps the game unchanged when the second promotion fails.
    let mut trial = game.clone();
    let events = promote_all(&mut trial, seat, &corners)?;
    game.board = trial.board;
    Ok(events)
}

fn promote_all(game: &mut Game, seat: Seat, corners: &[CornerId]) -> Result<Vec<Event>, GameError> {
    let mut events = Vec::new();
    for corner in corners {
        let mut watchfire = watchfires::check_promotion(game, seat, *corner)?;
        watchfire.rank += 1;
        game.board.set_watchfire(*corner, Some(watchfire));
        events.push(Event::WatchfireRaised {
            seat,
            corner: *corner,
            rank: watchfire.rank,
        });
    }
    Ok(events)
}

/// Each own watchfire that may be promoted alone, then each pair once, in the first order that works.
fn forge_choices(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    let own: Vec<CornerId> = game
        .board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat)
        .map(|(corner, _)| corner)
        .collect();
    let works = |corners: &[CornerId]| promote_all(&mut game.clone(), seat, corners).is_ok();
    let as_targets = |corners: &[CornerId]| {
        corners
            .iter()
            .map(|corner| ProgressTarget::Corner { corner: *corner })
            .collect::<Vec<_>>()
    };
    let mut choices: Vec<Vec<ProgressTarget>> = own
        .iter()
        .filter(|corner| watchfires::check_promotion(game, seat, **corner).is_ok())
        .map(|corner| as_targets(&[*corner]))
        .collect();
    for (position, first) in own.iter().enumerate() {
        for second in own.iter().skip(position + 1) {
            let order = [[*first, *second], [*second, *first]]
                .into_iter()
                .find(|order| works(order));
            choices.extend(order.map(|order| as_targets(&order)));
        }
    }
    choices
}

/// Two of `resource` per tile of it next to the seat's buildings, the robber's tile excluded; a short bank pays what
/// it has.
fn harvest(
    game: &mut Game,
    seat: Seat,
    resource: Resource,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let tiles = harvest_tiles(game, seat, resource).len();
    let owed = u8::try_from(tiles)
        .unwrap_or(u8::MAX)
        .saturating_mul(HARVEST_PER_TILE);
    let amount = owed.min(game.bank.get(resource));
    if amount == 0 {
        return Ok(Vec::new());
    }
    let resources = ResourceCounts::single(resource, amount);
    game.move_resources(Holder::Bank, Holder::Seat(seat), resources)?;
    Ok(vec![Event::CardsTaken {
        seat,
        from: None,
        resources,
        commodities: CommodityCounts::EMPTY,
    }])
}

/// The tiles of `resource` that touch a building of `seat`, each once, without the robber's tile.
fn harvest_tiles(game: &Game, seat: Seat, resource: Resource) -> Vec<TileId> {
    let robber = game.board.robber();
    let owns = |corner: &crate::board::CornerId| {
        game.board
            .building(*corner)
            .is_some_and(|building| building.seat == seat)
    };
    game.board
        .tile_ids()
        .filter(|tile| *tile != robber)
        .filter(|tile| {
            game.board.tile(*tile).is_some_and(|data| {
                data.resource == Some(resource) && data.corners.iter().any(owns)
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::{BuildingKind, CornerId};
    use crate::phase::{Phase, Resume};
    use crate::resource::Commodity;
    use crate::rules::test_support::{
        give, give_progress, put_city, put_settlement, put_watchfire, tide_main,
    };
    use crate::tide::{CityWorks, Track};

    fn play(
        game: &mut Game,
        card: ProgressCard,
        targets: Vec<ProgressTarget>,
    ) -> Result<Vec<Event>, GameError> {
        game.apply(0, Action::PlayProgress { card, targets })
    }

    /// Plays `card` with `targets`, expects `error` and an untouched game.
    fn assert_rejected(
        game: &mut Game,
        card: ProgressCard,
        targets: Vec<ProgressTarget>,
        error: GameError,
    ) {
        let before = game.clone();
        assert_eq!(play(game, card, targets), Err(error));
        assert_eq!(*game, before);
    }

    fn offered(game: &Game, card: ProgressCard) -> Vec<Vec<ProgressTarget>> {
        game.legal_actions(0)
            .into_iter()
            .filter_map(|action| match action {
                Action::PlayProgress {
                    card: played,
                    targets,
                } if played == card => Some(targets),
                _ => None,
            })
            .collect()
    }

    fn corner(corner: CornerId) -> ProgressTarget {
        ProgressTarget::Corner { corner }
    }

    fn tile(tile: TileId) -> ProgressTarget {
        ProgressTarget::Tile { tile }
    }

    fn die(value: u8) -> ProgressTarget {
        ProgressTarget::Die { value }
    }

    fn track(track: Track) -> ProgressTarget {
        ProgressTarget::Track { track }
    }

    fn sites(game: &Game) -> Vec<CornerId> {
        game.board
            .corner_ids()
            .filter(|corner| game.board.is_settlement_site(*corner))
            .collect()
    }

    fn works(game: &mut Game, seat: Seat) -> &mut CityWorks {
        game.players[usize::from(seat)].city_works.as_mut().unwrap()
    }

    #[test]
    fn good_harvest_pays_two_wheat_per_wheat_tile_and_skips_the_robber_tile() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::GoodHarvest);
        let wheat: Vec<(TileId, Vec<CornerId>)> = game
            .board
            .tile_ids()
            .filter_map(|tile| {
                let data = game.board.tile(tile)?;
                (data.resource == Some(Resource::Wheat)).then(|| (tile, data.corners.to_vec()))
            })
            .collect();
        put_settlement(&mut game, 0, wheat[0].1[0]);
        put_settlement(&mut game, 0, wheat[1].1[0]);
        game.board.set_robber(wheat[1].0);
        let paid = harvest_tiles(&game, 0, Resource::Wheat).len();
        assert!(paid >= 1);

        play(&mut game, ProgressCard::GoodHarvest, Vec::new()).unwrap();

        assert_eq!(
            usize::from(game.players[0].hand.get(Resource::Wheat)),
            2 * paid
        );
        assert_eq!(game.players[0].hand.get(Resource::Ore), 0);
    }

    #[test]
    fn set_the_dice_rolls_the_chosen_dice_and_still_rolls_the_event_die() {
        let mut game = tide_main(3, 8);
        game.phase = Phase::Roll;
        give_progress(&mut game, 0, ProgressCard::SetTheDice);
        assert_eq!(offered(&game, ProgressCard::SetTheDice).len(), 36);
        let card = ProgressCard::SetTheDice;
        assert_rejected(
            &mut game,
            card,
            vec![die(3), die(7)],
            GameError::InvalidTargets,
        );
        assert_rejected(&mut game, card, vec![die(3)], GameError::InvalidTargets);

        let events = play(&mut game, card, vec![die(1), die(4)]).unwrap();

        assert!(events.contains(&Event::DiceRolled {
            seat: 0,
            first: 1,
            second: 4
        }));
        assert!(events
            .iter()
            .any(|event| matches!(event, Event::EventDieRolled { seat: 0, .. })));
        assert_eq!(game.players[0].dice_totals[3], 1);
        assert_ne!(game.phase, Phase::Roll);
        assert!(!game.legal_actions(0).contains(&Action::RollDice));
    }

    #[test]
    fn hoist_raises_a_track_for_one_commodity_less_and_can_take_the_landmark() {
        let mut game = tide_main(3, 8);
        put_city(&mut game, 0);
        give_progress(&mut game, 0, ProgressCard::Hoist);
        give_progress(&mut game, 0, ProgressCard::Hoist);
        works(&mut game, 0).levels[Track::Foundry.index()] = 3;
        // Level 1 is free with the card, level 4 costs 4 resin less one.
        works(&mut game, 0).commodities = CommodityCounts::single(Commodity::Resin, 2);
        assert_eq!(
            offered(&game, ProgressCard::Hoist),
            vec![
                vec![track(Track::Harbour)],
                vec![track(Track::Lamplighters)]
            ]
        );
        works(&mut game, 0).commodities = CommodityCounts::single(Commodity::Resin, 3);
        assert_eq!(
            offered(&game, ProgressCard::Hoist),
            vec![
                vec![track(Track::Harbour)],
                vec![track(Track::Lamplighters)],
                vec![track(Track::Foundry)],
            ]
        );

        let events = play(&mut game, ProgressCard::Hoist, vec![track(Track::Foundry)]).unwrap();

        assert!(events.contains(&Event::TrackRaised {
            seat: 0,
            track: Track::Foundry,
            level: 4
        }));
        assert_eq!(works(&mut game, 0).commodities, CommodityCounts::EMPTY);
        let landmark = game
            .tide
            .as_ref()
            .unwrap()
            .landmark(Track::Foundry)
            .unwrap();
        assert_eq!(landmark.seat, 0);
        // Level 5 costs 4 with the card; no resin is left.
        assert_rejected(
            &mut game,
            ProgressCard::Hoist,
            vec![track(Track::Foundry)],
            GameError::NotEnoughResources,
        );
        assert_rejected(
            &mut game,
            ProgressCard::Hoist,
            Vec::new(),
            GameError::InvalidTargets,
        );
    }

    #[test]
    fn hoist_needs_a_city() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::Hoist);
        assert!(offered(&game, ProgressCard::Hoist).is_empty());
        assert_rejected(
            &mut game,
            ProgressCard::Hoist,
            vec![track(Track::Harbour)],
            GameError::NeedsCity,
        );
    }

    #[test]
    fn stone_mason_builds_a_free_wall_but_not_a_fourth() {
        let mut game = tide_main(3, 8);
        let card = ProgressCard::StoneMason;
        give_progress(&mut game, 0, card);
        let cities: Vec<CornerId> = (0..4).map(|_| put_city(&mut game, 0)).collect();
        for city in &cities[..2] {
            game.board.set_wall(*city, true);
        }
        assert_eq!(
            offered(&game, card),
            vec![vec![corner(cities[2])], vec![corner(cities[3])]]
        );
        assert_rejected(
            &mut game,
            card,
            vec![corner(cities[0])],
            GameError::Occupied,
        );
        let bank = game.bank;

        let events = play(&mut game, card, vec![corner(cities[2])]).unwrap();

        assert!(events.contains(&Event::WallBuilt {
            seat: 0,
            corner: cities[2]
        }));
        assert!(game.board.wall(cities[2]));
        assert_eq!(game.bank, bank);
        // Three walls stand; the fourth city stays without one.
        give_progress(&mut game, 0, card);
        assert!(offered(&game, card).is_empty());
        assert_rejected(
            &mut game,
            card,
            vec![corner(cities[3])],
            GameError::NoPiecesLeft,
        );
    }

    #[test]
    fn swap_chips_swaps_two_numbers_but_never_a_two_twelve_six_or_eight() {
        let mut game = tide_main(3, 8);
        let card = ProgressCard::SwapChips;
        give_progress(&mut game, 0, card);
        let numbered = |number: u8| {
            game.board
                .tile_ids()
                .find(|tile| game.board.tile(*tile).unwrap().number == Some(number))
                .unwrap()
        };
        let (five, nine, six, two) = (numbered(5), numbered(9), numbered(6), numbered(2));
        let options = offered(&game, card);
        assert!(
            options.contains(&vec![tile(five), tile(nine)])
                || options.contains(&vec![tile(nine), tile(five)])
        );
        for pair in &options {
            assert_eq!(pair.len(), 2);
            for target in pair {
                let ProgressTarget::Tile { tile } = target else {
                    panic!("{target:?}")
                };
                let number = game.board.tile(*tile).unwrap().number.unwrap();
                assert!(![2, 12, 6, 8].contains(&number), "offered {number}");
            }
        }
        let invalid = GameError::InvalidTargets;
        assert_rejected(&mut game, card, vec![tile(five), tile(six)], invalid);
        assert_rejected(&mut game, card, vec![tile(two), tile(nine)], invalid);
        assert_rejected(&mut game, card, vec![tile(five), tile(five)], invalid);
        assert_rejected(&mut game, card, vec![tile(five)], invalid);

        play(&mut game, card, vec![tile(five), tile(nine)]).unwrap();

        assert_eq!(game.board.tile(five).unwrap().number, Some(9));
        assert_eq!(game.board.tile(nine).unwrap().number, Some(5));
    }

    #[test]
    fn raise_the_beams_builds_a_city_for_two_ore_and_one_wheat() {
        let mut game = tide_main(3, 8);
        let card = ProgressCard::RaiseTheBeams;
        give_progress(&mut game, 0, card);
        let site = sites(&game)[0];
        put_settlement(&mut game, 0, site);
        let rival = sites(&game)[0];
        put_settlement(&mut game, 1, rival);
        give(&mut game, 0, ResourceCounts::single(Resource::Ore, 2));
        assert!(offered(&game, card).is_empty());
        assert_rejected(
            &mut game,
            card,
            vec![corner(site)],
            GameError::NotEnoughResources,
        );
        give(&mut game, 0, ResourceCounts::single(Resource::Wheat, 1));
        assert_eq!(offered(&game, card), vec![vec![corner(site)]]);
        assert_rejected(
            &mut game,
            card,
            vec![corner(rival)],
            GameError::InvalidLocation,
        );
        let cities_left = game.players[0].cities_left;

        let events = play(&mut game, card, vec![corner(site)]).unwrap();

        assert!(events.contains(&Event::CityBuilt {
            seat: 0,
            corner: site
        }));
        assert_eq!(game.board.building(site).unwrap().kind, BuildingKind::City);
        assert!(game.players[0].hand.is_empty());
        assert_eq!(game.players[0].cities_left, cities_left - 1);
    }

    #[test]
    fn road_crew_places_two_free_roads_and_needs_a_place_for_one() {
        let mut game = tide_main(3, 8);
        let card = ProgressCard::RoadCrew;
        give_progress(&mut game, 0, card);
        assert!(offered(&game, card).is_empty());
        assert_rejected(&mut game, card, Vec::new(), GameError::NotConnected);
        let site = sites(&game)[0];
        put_settlement(&mut game, 0, site);
        assert_eq!(offered(&game, card), vec![Vec::<ProgressTarget>::new()]);

        play(&mut game, card, Vec::new()).unwrap();
        assert_eq!(
            game.phase,
            Phase::RoadBuilding {
                roads_left: 2,
                resume: Resume::Main
            }
        );
        for _ in 0..2 {
            let road = game
                .legal_actions(0)
                .into_iter()
                .find(|action| matches!(action, Action::BuildRoad { .. }))
                .unwrap();
            game.apply(0, road).unwrap();
        }

        assert_eq!(game.phase, Phase::Main);
        assert!(game.players[0].hand.is_empty());
        let roads = game.board.edge_ids();
        assert_eq!(
            roads
                .filter(|edge| game.board.road(*edge) == Some(0))
                .count(),
            2
        );
    }

    #[test]
    fn forge_hands_promotes_up_to_two_watchfires_within_the_supply_in_the_order_given() {
        let mut game = tide_main(3, 8);
        let card = ProgressCard::ForgeHands;
        give_progress(&mut game, 0, card);
        let corners: Vec<CornerId> = game.board.corner_ids().step_by(7).take(5).collect();
        let (torch, other_torch, brazier, rival) = (corners[0], corners[1], corners[2], corners[3]);
        put_watchfire(&mut game, 0, torch, 1, true);
        put_watchfire(&mut game, 0, other_torch, 1, false);
        put_watchfire(&mut game, 0, brazier, 2, true);
        put_watchfire(&mut game, 1, rival, 1, true);
        // Two torches would need three braziers; a brazier needs Lamplighters 3 to become a beacon.
        let both_torches = vec![corner(torch), corner(other_torch)];
        assert_rejected(
            &mut game,
            card,
            both_torches.clone(),
            GameError::NoPiecesLeft,
        );
        assert_rejected(
            &mut game,
            card,
            vec![corner(brazier)],
            GameError::RankUnavailable,
        );
        assert_rejected(
            &mut game,
            card,
            vec![corner(rival)],
            GameError::InvalidLocation,
        );
        let twice = vec![corner(torch), corner(torch)];
        assert_rejected(&mut game, card, twice, GameError::InvalidTargets);
        assert_rejected(&mut game, card, Vec::new(), GameError::InvalidTargets);
        assert_eq!(
            offered(&game, card),
            vec![vec![corner(torch)], vec![corner(other_torch)]]
        );
        works(&mut game, 0).levels[Track::Lamplighters.index()] = 3;
        put_watchfire(&mut game, 0, corners[4], 2, false);
        // With both braziers out, the brazier first frees its rank for the torch; the other order finds none.
        let torch_first = vec![corner(torch), corner(brazier)];
        assert_rejected(&mut game, card, torch_first, GameError::NoPiecesLeft);
        assert!(offered(&game, card).contains(&vec![corner(brazier), corner(torch)]));
        let bank = game.bank;

        let events = play(&mut game, card, vec![corner(brazier), corner(torch)]).unwrap();

        assert!(events.contains(&Event::WatchfireRaised {
            seat: 0,
            corner: brazier,
            rank: 3
        }));
        assert!(events.contains(&Event::WatchfireRaised {
            seat: 0,
            corner: torch,
            rank: 2
        }));
        let raised = game.board.watchfire(torch).unwrap();
        assert_eq!((raised.rank, raised.lit), (2, true));
        assert_eq!(game.board.watchfire(brazier).unwrap().rank, 3);
        assert_eq!(game.bank, bank);
    }

    fn play_deep_seam(game: &mut Game) -> Vec<Event> {
        game.apply(
            0,
            Action::PlayProgress {
                card: ProgressCard::DeepSeam,
                targets: Vec::new(),
            },
        )
        .unwrap()
    }

    /// The ore tiles, each with its corners.
    fn ore_tiles(game: &Game) -> Vec<(TileId, Vec<CornerId>)> {
        game.board
            .tile_ids()
            .filter_map(|tile| {
                let data = game.board.tile(tile)?;
                (data.resource == Some(Resource::Ore)).then(|| (tile, data.corners.to_vec()))
            })
            .collect()
    }

    #[test]
    fn deep_seam_pays_two_ore_per_ore_tile_once_and_skips_the_robber_tile() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::DeepSeam);
        let ores = ore_tiles(&game);
        let (_, first_corners) = &ores[0];
        // Two buildings on one ore tile still count it once.
        put_settlement(&mut game, 0, first_corners[0]);
        put_settlement(&mut game, 0, first_corners[3]);
        let (robbed, robbed_corners) = &ores[1];
        put_settlement(&mut game, 0, robbed_corners[0]);
        game.board.set_robber(*robbed);
        let tiles = harvest_tiles(&game, 0, Resource::Ore);
        assert!(!tiles.contains(robbed));
        assert!(!tiles.is_empty());

        play_deep_seam(&mut game);

        assert_eq!(
            usize::from(game.players[0].hand.get(Resource::Ore)),
            2 * tiles.len()
        );
    }

    #[test]
    fn deep_seam_takes_what_a_short_bank_has() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::DeepSeam);
        let (_, corners) = ore_tiles(&game).remove(0);
        put_settlement(&mut game, 0, corners[0]);
        game.bank.set(Resource::Ore, 1);

        let events = play_deep_seam(&mut game);

        assert_eq!(game.players[0].hand.get(Resource::Ore), 1);
        assert!(events.contains(&Event::CardsTaken {
            seat: 0,
            from: None,
            resources: ResourceCounts::single(Resource::Ore, 1),
            commodities: CommodityCounts::EMPTY,
        }));
    }
}
