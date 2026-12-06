//! Effects of the Lamplighters deck.

use rand::Rng;

use crate::board::{Board, CornerId, EdgeId, TileId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::resource::{Cards, Commodity, CommodityCounts, Resource, ResourceCounts};
use crate::rules::scoring::public_points;
use crate::rules::{building, improvements, robber, tide, watchfires};
use crate::tide::{Track, Watchfire, MAX_WATCHFIRE_RANK, PERK_LEVEL, WATCHFIRES_PER_RANK};

/// Cards each seat ahead gives the Banquet's host.
const BANQUET_GIFT: u32 = 2;

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::WatchPatrol => watch_patrol(game, seat, targets),
        ProgressCard::Turncoat => turncoat(game, seat, targets),
        ProgressCard::Envoy => envoy(game, seat, targets),
        ProgressCard::Whisper => whisper(game, seat, targets),
        ProgressCard::Sapper => sapper(game, seat, targets),
        ProgressCard::Lookout => lookout(game, seat, targets),
        ProgressCard::Muster => muster(game, seat, targets),
        ProgressCard::Banquet => banquet(game, seat, targets),
        // Sea Charter is a point card, revealed when drawn; other decks' cards never reach this module.
        _ => Err(GameError::CardNotPlayable),
    }
}

pub(super) fn legal_targets(
    game: &Game,
    seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::WatchPatrol => patrol_targets(game, seat),
        ProgressCard::Turncoat => turncoat_targets(game, seat),
        ProgressCard::Envoy => envoy_targets(game, seat),
        ProgressCard::Whisper => whisper_targets(game, seat),
        ProgressCard::Lookout => lookout_targets(game, seat),
        ProgressCard::Sapper | ProgressCard::Muster | ProgressCard::Banquet => vec![Vec::new()],
        _ => Vec::new(),
    }
}

/// After the first arrival: the robber moves to the tile and every other seat with a building there loses one random
/// card, as after a 7; the newcomer shelter applies.
fn watch_patrol(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Tile { tile }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    check_patrol(game, seat, *tile)?;
    game.board.set_robber(*tile);
    let mut events = vec![Event::RobberMoved { seat, tile: *tile }];
    for victim in robber::victims(game, seat, *tile) {
        events.push(robber::take_random_card(game, seat, victim)?);
    }
    Ok(events)
}

fn check_patrol(game: &Game, seat: Seat, tile: TileId) -> Result<(), GameError> {
    if tide::is_calm(game) {
        return Err(GameError::CalmSea);
    }
    robber::check_destination(game, seat, tile)
}

fn patrol_targets(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    game.board
        .tile_ids()
        .filter(|tile| check_patrol(game, seat, *tile).is_ok())
        .map(|tile| vec![ProgressTarget::Tile { tile }])
        .collect()
}

/// `[taken]` or `[taken, placed]`: the enemy watchfire at `taken` goes back to its owner's supply; when the seat has a
/// piece of that rank in supply and a free corner at an own road, it must place it there, dark.
fn turncoat(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let (taken, placed) = match targets {
        [ProgressTarget::Corner { corner }] => (*corner, None),
        [ProgressTarget::Corner { corner }, ProgressTarget::Corner { corner: second }] => {
            (*corner, Some(*second))
        }
        _ => return Err(GameError::InvalidTargets),
    };
    let enemy = enemy_watchfire(&game.board, seat, taken)?;
    let spots = turncoat_spots(game, seat, taken, enemy.rank);
    match placed {
        None if !spots.is_empty() => return Err(GameError::InvalidTargets),
        Some(corner) if !spots.contains(&corner) => return Err(GameError::InvalidLocation),
        _ => {}
    }
    game.board.set_watchfire(taken, None);
    let mut events = vec![Event::WatchfireDisplaced {
        seat: enemy.seat,
        from: taken,
        to: None,
    }];
    if let Some(corner) = placed {
        let deserter = Watchfire {
            seat,
            rank: enemy.rank,
            lit: false,
            ready: false,
        };
        game.board.set_watchfire(corner, Some(deserter));
        events.push(Event::WatchfireBuilt { seat, corner });
    }
    Ok(events)
}

/// Where the seat places its piece of `rank` once `taken` is cleared: empty corners at its roads, none when the
/// supply has no such piece or a beacon needs Lamplighters 3.
fn turncoat_spots(game: &Game, seat: Seat, taken: CornerId, rank: u8) -> Vec<CornerId> {
    let in_supply = watchfires::on_board(&game.board, seat, rank) < WATCHFIRES_PER_RANK;
    let rank_allowed = rank < MAX_WATCHFIRE_RANK
        || improvements::level(game, seat, Track::Lamplighters) >= PERK_LEVEL;
    if !in_supply || !rank_allowed {
        return Vec::new();
    }
    game.board
        .corner_ids()
        .filter(|corner| *corner == taken || game.board.is_empty_corner(*corner))
        .filter(|corner| game.board.touches_road(seat, *corner))
        .collect()
}

fn turncoat_targets(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    let mut targets = Vec::new();
    for (taken, enemy) in enemy_watchfires(&game.board, seat) {
        let spots = turncoat_spots(game, seat, taken, enemy.rank);
        if spots.is_empty() {
            targets.push(vec![ProgressTarget::Corner { corner: taken }]);
        }
        targets.extend(spots.into_iter().map(|corner| {
            vec![
                ProgressTarget::Corner { corner: taken },
                ProgressTarget::Corner { corner },
            ]
        }));
    }
    targets
}

/// `[road]` removes any seat's open-ended road back to its owner's supply; `[road, to]` moves an own open-ended road.
fn envoy(game: &mut Game, seat: Seat, targets: &[ProgressTarget]) -> Result<Vec<Event>, GameError> {
    match targets {
        [ProgressTarget::Edge { edge }] => remove_open_road(game, *edge),
        [ProgressTarget::Edge { edge }, ProgressTarget::Edge { edge: to }] => {
            move_open_road(game, seat, *edge, *to)
        }
        _ => Err(GameError::InvalidTargets),
    }
}

fn remove_open_road(game: &mut Game, edge: EdgeId) -> Result<Vec<Event>, GameError> {
    let owner = open_road_owner(&game.board, edge)?;
    game.player_mut(owner)?.roads_left += 1;
    game.board.remove_road(edge);
    // No road-removal event exists; the board in every view shows the gap.
    Ok(Vec::new())
}

fn move_open_road(
    game: &mut Game,
    seat: Seat,
    from: EdgeId,
    to: EdgeId,
) -> Result<Vec<Event>, GameError> {
    if open_road_owner(&game.board, from)? != seat {
        return Err(GameError::InvalidLocation);
    }
    check_moved_road(&game.board, seat, from, to)?;
    game.board.remove_road(from);
    game.board.set_road(to, seat);
    Ok(vec![Event::RoadPlaced { seat, edge: to }])
}

/// The owner of the road on `edge` if one of its ends continues into nothing of the owner's: no own building, road,
/// ship or watchfire there.
fn open_road_owner(board: &Board, edge: EdgeId) -> Result<Seat, GameError> {
    let owner = board.road(edge).ok_or(GameError::InvalidLocation)?;
    let location = board.edge(edge).ok_or(GameError::InvalidLocation)?;
    let open = location
        .corners
        .iter()
        .any(|corner| is_dead_end(board, owner, *corner, edge));
    if !open {
        return Err(GameError::InvalidLocation);
    }
    Ok(owner)
}

fn is_dead_end(board: &Board, owner: Seat, corner: CornerId, edge: EdgeId) -> bool {
    if board
        .building(corner)
        .is_some_and(|building| building.seat == owner)
    {
        return false;
    }
    if board.touches_ship(owner, corner, None) {
        return false;
    }
    if board
        .watchfire(corner)
        .is_some_and(|watchfire| watchfire.seat == owner)
    {
        return false;
    }
    board.corner(corner).is_some_and(|location| {
        !location
            .edges
            .iter()
            .any(|other| *other != edge && board.road(*other) == Some(owner))
    })
}

/// `to` is a free road site that joins the seat's network without the road leaving `from`.
fn check_moved_road(board: &Board, seat: Seat, from: EdgeId, to: EdgeId) -> Result<(), GameError> {
    let corners = building::check_road_site(board, to)?;
    let connected = corners
        .iter()
        .any(|corner| building::road_continues_from(board, seat, *corner, from));
    if !connected {
        return Err(GameError::NotConnected);
    }
    Ok(())
}

fn envoy_targets(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    let board = &game.board;
    let open: Vec<(EdgeId, Seat)> = board
        .edge_ids()
        .filter_map(|edge| Some((edge, open_road_owner(board, edge).ok()?)))
        .collect();
    let mut targets: Vec<Vec<ProgressTarget>> = open
        .iter()
        .map(|(edge, _)| vec![ProgressTarget::Edge { edge: *edge }])
        .collect();
    for (from, _) in open.iter().filter(|(_, owner)| *owner == seat) {
        let moves = board
            .edge_ids()
            .filter(|to| check_moved_road(board, seat, *from, *to).is_ok())
            .map(|to| {
                vec![
                    ProgressTarget::Edge { edge: *from },
                    ProgressTarget::Edge { edge: to },
                ]
            });
        targets.extend(moves);
    }
    targets
}

/// An enemy watchfire on a corner at an own road is displaced as if a stronger one moved onto it, whatever its rank.
fn whisper(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Corner { corner }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let enemy = check_whisper(&game.board, seat, *corner)?;
    game.board.set_watchfire(*corner, None);
    Ok(watchfires::displace(game, enemy, *corner))
}

fn check_whisper(board: &Board, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    let enemy = enemy_watchfire(board, seat, corner)?;
    if !board.touches_road(seat, corner) {
        return Err(GameError::NotConnected);
    }
    Ok(enemy)
}

fn whisper_targets(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    enemy_watchfires(&game.board, seat)
        .into_iter()
        .filter(|(corner, _)| check_whisper(&game.board, seat, *corner).is_ok())
        .map(|(corner, _)| vec![ProgressTarget::Corner { corner }])
        .collect()
}

/// Every other seat with at least the player's public points discards half its hand, rounded down, commodities
/// included. The cards are drawn at random, since one action cannot wait for several seats' choices.
fn sapper(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let points = public_points(game, seat);
    let victims: Vec<Seat> = other_seats(game, seat)
        .filter(|other| public_points(game, *other) >= points)
        .collect();
    let mut events = Vec::new();
    for victim in victims {
        let hand = game.cards_of(Holder::Seat(victim))?;
        let lost = random_cards(game, hand, hand.total() / 2);
        if lost.is_empty() {
            continue;
        }
        game.move_cards(Holder::Seat(victim), Holder::Bank, lost)?;
        events.push(Event::CardsDiscarded {
            seat: victim,
            resources: lost.resources,
            commodities: lost.commodities,
        });
    }
    Ok(events)
}

/// The player takes one progress card from another seat's hand, drawn at random: the look and the pick would need a
/// second action.
fn lookout(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Seat { seat: target }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let held = check_lookout(game, seat, *target)?;
    let position = game.rng.random_range(0..held);
    let taken = super::works_mut(game, *target)
        .ok_or(GameError::NotInRuleset)?
        .progress_cards
        .remove(position);
    super::works_mut(game, seat)
        .ok_or(GameError::NotInRuleset)?
        .progress_cards
        .push(taken);
    // No event names the card; each hand's view shows it.
    Ok(Vec::new())
}

/// The number of progress cards of `target`, another seat holding at least one.
fn check_lookout(game: &Game, seat: Seat, target: Seat) -> Result<usize, GameError> {
    if target == seat {
        return Err(GameError::InvalidVictim);
    }
    let held = super::hand(game, target).map_or(0, <[ProgressCard]>::len);
    if held == 0 {
        return Err(GameError::InvalidVictim);
    }
    Ok(held)
}

fn lookout_targets(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    other_seats(game, seat)
        .filter(|target| check_lookout(game, seat, *target).is_ok())
        .map(|target| vec![ProgressTarget::Seat { seat: target }])
        .collect()
}

/// Lights every dark watchfire of the seat for free; like a paid light, none of them acts this turn.
fn muster(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let dark: Vec<_> = game
        .board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat && !watchfire.lit)
        .collect();
    let mut events = Vec::new();
    for (corner, watchfire) in dark {
        let lit = Watchfire {
            lit: true,
            ready: false,
            ..watchfire
        };
        game.board.set_watchfire(corner, Some(lit));
        events.push(Event::WatchfireLit { seat, corner });
    }
    Ok(events)
}

/// Every seat with more public points gives the player 2 cards, or all it has; drawn at random, since one action
/// cannot wait for several seats' choices.
fn banquet(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let points = public_points(game, seat);
    let givers: Vec<Seat> = other_seats(game, seat)
        .filter(|other| public_points(game, *other) > points)
        .collect();
    let mut events = Vec::new();
    for giver in givers {
        let hand = game.cards_of(Holder::Seat(giver))?;
        let gift = random_cards(game, hand, BANQUET_GIFT);
        if gift.is_empty() {
            continue;
        }
        game.move_cards(Holder::Seat(giver), Holder::Seat(seat), gift)?;
        events.push(Event::CardsTaken {
            seat,
            from: Some(giver),
            resources: gift.resources,
            commodities: gift.commodities,
        });
    }
    Ok(events)
}

/// Up to `count` cards of `hand`, each drawn uniformly from the cards still left, resources and commodities alike.
fn random_cards(game: &mut Game, hand: Cards, count: u32) -> Cards {
    let mut left = hand;
    let mut picked = Cards::default();
    for _ in 0..count.min(hand.total()) {
        let mut pick = game.rng.random_range(0..left.total());
        let resource = Resource::ALL
            .into_iter()
            .find(|resource| take_if_picked(&mut pick, left.resources.get(*resource)));
        if let Some(resource) = resource {
            move_one_resource(&mut left.resources, &mut picked.resources, resource);
            continue;
        }
        let commodity = Commodity::ALL
            .into_iter()
            .find(|commodity| take_if_picked(&mut pick, left.commodities.get(*commodity)));
        if let Some(commodity) = commodity {
            move_one_commodity(&mut left.commodities, &mut picked.commodities, commodity);
        }
    }
    picked
}

/// Whether `pick` falls among the next `count` cards; otherwise steps past them.
fn take_if_picked(pick: &mut u32, count: u8) -> bool {
    if *pick < u32::from(count) {
        return true;
    }
    *pick -= u32::from(count);
    false
}

fn move_one_resource(from: &mut ResourceCounts, to: &mut ResourceCounts, resource: Resource) {
    from.set(resource, from.get(resource).saturating_sub(1));
    to.set(resource, to.get(resource).saturating_add(1));
}

fn move_one_commodity(from: &mut CommodityCounts, to: &mut CommodityCounts, commodity: Commodity) {
    from.set(commodity, from.get(commodity).saturating_sub(1));
    to.set(commodity, to.get(commodity).saturating_add(1));
}

fn other_seats(game: &Game, seat: Seat) -> impl Iterator<Item = Seat> {
    (0..game.settings.seats).filter(move |other| *other != seat)
}

fn enemy_watchfire(board: &Board, seat: Seat, corner: CornerId) -> Result<Watchfire, GameError> {
    board
        .watchfire(corner)
        .filter(|watchfire| watchfire.seat != seat)
        .ok_or(GameError::InvalidLocation)
}

fn enemy_watchfires(board: &Board, seat: Seat) -> Vec<(CornerId, Watchfire)> {
    board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat != seat)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::{CornerId, EdgeId, TileId};
    use crate::coordinates::CubeCoordinates;
    use crate::game::Holder;
    use crate::phase::Phase;
    use crate::resource::{Commodity, CommodityCounts, Resource, ResourceCounts};
    use crate::rules::test_support::{
        edge_between, give, give_commodities, give_progress, land_edge, put_city, put_road,
        put_roads, put_settlement, put_watchfire, tide_main, walk,
    };

    fn play_card(
        game: &mut Game,
        card: ProgressCard,
        targets: Vec<ProgressTarget>,
    ) -> Result<Vec<Event>, GameError> {
        game.apply(0, Action::PlayProgress { card, targets })
    }

    /// Asserts that seat 0 playing `card` at `targets` fails with `error` and leaves the game as it was.
    fn assert_rejected(
        game: &mut Game,
        card: ProgressCard,
        targets: Vec<ProgressTarget>,
        error: GameError,
    ) {
        let before = game.clone();
        assert_eq!(play_card(game, card, targets), Err(error));
        assert_eq!(*game, before);
    }

    fn corner(corner: CornerId) -> ProgressTarget {
        ProgressTarget::Corner { corner }
    }

    fn edge(edge: EdgeId) -> ProgressTarget {
        ProgressTarget::Edge { edge }
    }

    fn seat_target(seat: Seat) -> ProgressTarget {
        ProgressTarget::Seat { seat }
    }

    /// A path of `length` land edges from a corner of the centre tile.
    fn centre_path(game: &Game, length: usize) -> Vec<CornerId> {
        let centre = game.board.tile_at(CubeCoordinates::from_qr(0, 0)).unwrap();
        let start = game.board.tile(centre).unwrap().corners[0];
        walk(game, start, length, &[], land_edge(game))
    }

    /// Corners touching no road, so no seat's watchfire there is next to a road.
    fn roadless_corners(game: &Game) -> Vec<CornerId> {
        game.board
            .corner_ids()
            .filter(|corner| {
                game.board
                    .corner(*corner)
                    .unwrap()
                    .edges
                    .iter()
                    .all(|edge| game.board.road(*edge).is_none())
            })
            .collect()
    }

    fn cards_held(game: &Game, seat: Seat) -> u32 {
        game.cards_of(Holder::Seat(seat)).unwrap().total()
    }

    fn progress_hand(game: &Game, seat: Seat) -> &[ProgressCard] {
        &game.players[usize::from(seat)]
            .city_works
            .as_ref()
            .unwrap()
            .progress_cards
    }

    fn land_tile_off_the_robber(game: &Game) -> TileId {
        game.board
            .tile_ids()
            .find(|tile| {
                *tile != game.board.robber() && game.board.tile(*tile).unwrap().kind.is_land()
            })
            .unwrap()
    }

    #[test]
    fn watch_patrol_waits_for_the_first_tide_then_robs_each_other_seat_on_the_tile_once() {
        let mut game = tide_main(4, 5);
        give_progress(&mut game, 0, ProgressCard::WatchPatrol);
        let tile = land_tile_off_the_robber(&game);
        let corners = game.board.tile(tile).unwrap().corners.to_vec();
        // Seat 1 has two buildings there and is robbed once; seat 2 has no card; seat 3 has no building there.
        put_settlement(&mut game, 1, corners[0]);
        put_settlement(&mut game, 1, corners[2]);
        put_settlement(&mut game, 2, corners[4]);
        put_settlement(&mut game, 0, corners[3]);
        give(&mut game, 0, ResourceCounts::single(Resource::Clay, 1));
        give(&mut game, 1, ResourceCounts::single(Resource::Wood, 3));
        give(&mut game, 3, ResourceCounts::single(Resource::Ore, 2));
        let patrol = vec![ProgressTarget::Tile { tile }];

        assert_rejected(
            &mut game,
            ProgressCard::WatchPatrol,
            patrol.clone(),
            GameError::CalmSea,
        );
        assert!(legal_targets(&game, 0, ProgressCard::WatchPatrol).is_empty());
        game.tide.as_mut().unwrap().arrivals = 1;
        let robber = ProgressTarget::Tile {
            tile: game.board.robber(),
        };
        assert_rejected(
            &mut game,
            ProgressCard::WatchPatrol,
            vec![robber],
            GameError::InvalidLocation,
        );
        assert!(legal_targets(&game, 0, ProgressCard::WatchPatrol).contains(&patrol));

        let events = play_card(&mut game, ProgressCard::WatchPatrol, patrol).unwrap();

        assert_eq!(game.board.robber(), tile);
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(
            [0, 1, 2, 3].map(|seat| cards_held(&game, seat)),
            [2, 2, 0, 2]
        );
        let steals = events
            .iter()
            .filter(|event| matches!(event, Event::ResourceStolen { victim: 1, .. }))
            .count();
        assert_eq!(steals, 1);
    }

    #[test]
    fn sea_charter_is_a_point_card_and_never_played() {
        let mut game = tide_main(3, 4);
        give_progress(&mut game, 0, ProgressCard::SeaCharter);
        assert!(legal_targets(&game, 0, ProgressCard::SeaCharter).is_empty());
        assert_rejected(
            &mut game,
            ProgressCard::SeaCharter,
            Vec::new(),
            GameError::CardNotPlayable,
        );
    }

    #[test]
    fn turncoat_takes_an_enemy_watchfire_and_places_one_of_its_rank_only_from_the_supply() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 3);
        put_roads(&mut game, 0, &path);
        let far = roadless_corners(&game);
        put_watchfire(&mut game, 1, far[0], 2, true);
        put_watchfire(&mut game, 0, path[3], 1, true);
        give_progress(&mut game, 0, ProgressCard::Turncoat);
        give_progress(&mut game, 0, ProgressCard::Turncoat);
        let card = ProgressCard::Turncoat;

        assert_rejected(
            &mut game,
            card,
            vec![corner(path[3])],
            GameError::InvalidLocation,
        );
        // A brazier is in the supply, so the replacement is due, and only next to an own road.
        assert_rejected(
            &mut game,
            card,
            vec![corner(far[0])],
            GameError::InvalidTargets,
        );
        assert_rejected(
            &mut game,
            card,
            vec![corner(far[0]), corner(far[1])],
            GameError::InvalidLocation,
        );
        play_card(&mut game, card, vec![corner(far[0]), corner(path[1])]).unwrap();
        assert_eq!(game.board.watchfire(far[0]), None);
        assert_eq!(
            game.board.watchfire(path[1]),
            Some(Watchfire {
                seat: 0,
                rank: 2,
                lit: false,
                ready: false
            })
        );

        // Both braziers of seat 0 stand on the board now: the second card only removes.
        put_watchfire(&mut game, 0, path[2], 2, false);
        put_watchfire(&mut game, 1, far[0], 2, true);
        assert_eq!(legal_targets(&game, 0, card), vec![vec![corner(far[0])]]);
        assert_rejected(
            &mut game,
            card,
            vec![corner(far[0]), corner(path[0])],
            GameError::InvalidLocation,
        );
        play_card(&mut game, card, vec![corner(far[0])]).unwrap();
        assert_eq!(game.board.watchfire(far[0]), None);
        assert_eq!(game.board.watchfire(path[0]), None);
    }

    #[test]
    fn turncoat_places_no_beacon_below_lamplighters_three() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 2);
        put_roads(&mut game, 0, &path);
        let far = roadless_corners(&game);
        put_watchfire(&mut game, 1, far[0], 3, true);
        give_progress(&mut game, 0, ProgressCard::Turncoat);

        assert_eq!(
            legal_targets(&game, 0, ProgressCard::Turncoat),
            vec![vec![corner(far[0])]]
        );
        play_card(&mut game, ProgressCard::Turncoat, vec![corner(far[0])]).unwrap();
        assert!(game.board.watchfires().next().is_none());
    }

    #[test]
    fn envoy_removes_only_a_road_with_an_open_end_and_returns_it_to_its_owner() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 3);
        put_roads(&mut game, 1, &path);
        put_settlement(&mut game, 1, path[3]);
        give_progress(&mut game, 0, ProgressCard::Envoy);
        let open = edge_between(&game, path[0], path[1]);
        let middle = edge_between(&game, path[1], path[2]);
        let at_settlement = edge_between(&game, path[2], path[3]);
        let card = ProgressCard::Envoy;

        assert_rejected(
            &mut game,
            card,
            vec![edge(middle)],
            GameError::InvalidLocation,
        );
        assert_rejected(
            &mut game,
            card,
            vec![edge(at_settlement)],
            GameError::InvalidLocation,
        );
        // Another seat's road is removed, never moved.
        let beside = game
            .board
            .corner(path[0])
            .unwrap()
            .edges
            .iter()
            .copied()
            .find(|candidate| *candidate != open && land_edge(&game)(*candidate))
            .unwrap();
        assert_rejected(
            &mut game,
            card,
            vec![edge(open), edge(beside)],
            GameError::InvalidLocation,
        );
        assert!(legal_targets(&game, 0, card).contains(&vec![edge(open)]));
        let roads_left = game.players[1].roads_left;

        play_card(&mut game, card, vec![edge(open)]).unwrap();

        assert_eq!(game.board.road(open), None);
        assert_eq!(game.players[1].roads_left, roads_left + 1);
    }

    #[test]
    fn envoy_leaves_a_road_ending_at_its_owners_watchfire() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 1);
        put_settlement(&mut game, 1, path[0]);
        put_road(&mut game, 1, path[0], path[1]);
        put_watchfire(&mut game, 1, path[1], 1, false);
        let road = edge_between(&game, path[0], path[1]);
        give_progress(&mut game, 0, ProgressCard::Envoy);

        // The published Diplomat removes "a road with no other roads or other pieces at one end": both ends hold one.
        assert!(!legal_targets(&game, 0, ProgressCard::Envoy).contains(&vec![edge(road)]));
        assert_rejected(
            &mut game,
            ProgressCard::Envoy,
            vec![edge(road)],
            GameError::InvalidLocation,
        );
    }

    #[test]
    fn envoy_moves_a_road_on_past_an_own_road_but_not_past_an_enemy_watchfire() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 2);
        put_settlement(&mut game, 0, path[0]);
        put_road(&mut game, 0, path[0], path[1]);
        put_road(&mut game, 0, path[1], path[2]);
        let moved = edge_between(&game, path[1], path[2]);
        let beside = game
            .board
            .corner(path[1])
            .unwrap()
            .edges
            .iter()
            .copied()
            .find(|candidate| {
                *candidate != moved
                    && *candidate != edge_between(&game, path[0], path[1])
                    && land_edge(&game)(*candidate)
            })
            .unwrap();
        give_progress(&mut game, 0, ProgressCard::Envoy);
        let targets = vec![edge(moved), edge(beside)];
        assert!(play_card(&mut game.clone(), ProgressCard::Envoy, targets.clone()).is_ok());

        put_watchfire(&mut game, 1, path[1], 1, false);

        assert!(!legal_targets(&game, 0, ProgressCard::Envoy).contains(&targets));
        assert_rejected(
            &mut game,
            ProgressCard::Envoy,
            targets,
            GameError::NotConnected,
        );
    }

    #[test]
    fn envoy_moves_an_own_open_road_only_where_it_connects_without_itself() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 1);
        put_settlement(&mut game, 0, path[0]);
        put_road(&mut game, 0, path[0], path[1]);
        let moved = edge_between(&game, path[0], path[1]);
        let other_edge_at = |game: &Game, at: CornerId| {
            game.board
                .corner(at)
                .unwrap()
                .edges
                .iter()
                .copied()
                .find(|candidate| *candidate != moved && land_edge(game)(*candidate))
                .unwrap()
        };
        let beyond = other_edge_at(&game, path[1]);
        let beside = other_edge_at(&game, path[0]);
        give_progress(&mut game, 0, ProgressCard::Envoy);
        let card = ProgressCard::Envoy;

        assert_rejected(
            &mut game,
            card,
            vec![edge(moved), edge(beyond)],
            GameError::NotConnected,
        );
        assert_rejected(
            &mut game,
            card,
            vec![edge(moved), edge(moved)],
            GameError::Occupied,
        );
        let offered = legal_targets(&game, 0, card);
        assert!(offered.contains(&vec![edge(moved), edge(beside)]));
        assert!(!offered.contains(&vec![edge(moved), edge(beyond)]));
        let roads_left = game.players[0].roads_left;

        play_card(&mut game, card, vec![edge(moved), edge(beside)]).unwrap();

        assert_eq!(game.board.road(moved), None);
        assert_eq!(game.board.road(beside), Some(0));
        assert_eq!(game.players[0].roads_left, roads_left);
    }

    #[test]
    fn whisper_displaces_an_enemy_watchfire_at_an_own_road_whatever_its_rank() {
        let mut game = tide_main(3, 4);
        let path = centre_path(&game, 2);
        put_roads(&mut game, 0, &path);
        let branch = walk(&game, path[2], 1, &path, land_edge(&game));
        put_roads(&mut game, 1, &branch);
        put_watchfire(&mut game, 1, path[2], 3, true);
        let far = roadless_corners(&game)[0];
        put_watchfire(&mut game, 2, far, 1, true);
        give_progress(&mut game, 0, ProgressCard::Whisper);
        give_progress(&mut game, 0, ProgressCard::Whisper);
        let card = ProgressCard::Whisper;

        assert_rejected(&mut game, card, vec![corner(far)], GameError::NotConnected);
        assert_eq!(legal_targets(&game, 0, card), vec![vec![corner(path[2])]]);
        let events = play_card(&mut game, card, vec![corner(path[2])]).unwrap();
        assert!(events.contains(&Event::WatchfireDisplaced {
            seat: 1,
            from: path[2],
            to: Some(branch[1]),
        }));
        assert_eq!(game.board.watchfire(path[2]), None);
        assert_eq!(game.board.watchfire(branch[1]).unwrap().rank, 3);

        // Seat 2 has no road, so its watchfire has nowhere to go and is lost.
        put_watchfire(&mut game, 2, path[1], 1, true);
        let events = play_card(&mut game, card, vec![corner(path[1])]).unwrap();
        assert!(events.contains(&Event::WatchfireDisplaced {
            seat: 2,
            from: path[1],
            to: None,
        }));
        assert_eq!(game.board.watchfire(path[1]), None);
    }

    #[test]
    fn sapper_halves_the_hands_of_the_other_seats_with_at_least_the_players_points() {
        let mut game = tide_main(4, 4);
        put_city(&mut game, 0);
        put_city(&mut game, 1);
        put_city(&mut game, 2);
        put_city(&mut game, 2);
        give(&mut game, 0, ResourceCounts::single(Resource::Clay, 5));
        give(&mut game, 1, ResourceCounts::single(Resource::Wood, 5));
        give_commodities(
            &mut game,
            1,
            CommodityCounts::single(Commodity::Ironware, 2),
        );
        give(&mut game, 2, ResourceCounts::single(Resource::Sheep, 1));
        give(&mut game, 3, ResourceCounts::single(Resource::Wheat, 4));
        give_progress(&mut game, 0, ProgressCard::Sapper);

        let events = play_card(&mut game, ProgressCard::Sapper, Vec::new()).unwrap();

        // Seat 1 ties seat 0 and loses 3 of 7; seat 2 leads with a single card; seat 3 trails.
        assert_eq!(
            [0, 1, 2, 3].map(|seat| cards_held(&game, seat)),
            [5, 4, 1, 4]
        );
        let discards: Vec<(Seat, u32)> = events
            .iter()
            .filter_map(|event| match event {
                Event::CardsDiscarded {
                    seat,
                    resources,
                    commodities,
                } => Some((*seat, resources.total() + commodities.total())),
                _ => None,
            })
            .collect();
        assert_eq!(discards, vec![(1, 3)]);
    }

    #[test]
    fn lookout_takes_one_card_of_another_seat_holding_some() {
        let mut game = tide_main(3, 4);
        give_progress(&mut game, 0, ProgressCard::Lookout);
        // The player's own Muster is no target for its Lookout.
        give_progress(&mut game, 0, ProgressCard::Muster);
        give_progress(&mut game, 1, ProgressCard::Hoist);
        give_progress(&mut game, 1, ProgressCard::RoadCrew);
        let card = ProgressCard::Lookout;

        assert_rejected(
            &mut game,
            card,
            vec![seat_target(2)],
            GameError::InvalidVictim,
        );
        assert_rejected(
            &mut game,
            card,
            vec![seat_target(0)],
            GameError::InvalidVictim,
        );
        assert_eq!(legal_targets(&game, 0, card), vec![vec![seat_target(1)]]);

        play_card(&mut game, card, vec![seat_target(1)]).unwrap();

        let mut both = [progress_hand(&game, 0), progress_hand(&game, 1)].concat();
        assert_eq!(progress_hand(&game, 0).len(), 2);
        both.sort_by_key(|card| *card as u8);
        let all = vec![
            ProgressCard::Muster,
            ProgressCard::Hoist,
            ProgressCard::RoadCrew,
        ];
        assert_eq!(both, all);
    }

    #[test]
    fn banquet_shows_the_random_gifts_only_to_giver_and_host() {
        let mut game = tide_main(3, 4);
        put_city(&mut game, 1);
        give(&mut game, 1, ResourceCounts::new([1, 1, 1, 1, 1]));
        give_progress(&mut game, 0, ProgressCard::Banquet);

        let events = play_card(&mut game, ProgressCard::Banquet, Vec::new()).unwrap();

        // Seat 1's hand is hidden (views show its count only), so a third seat must not learn which cards left it.
        let gift = events
            .iter()
            .find(|event| matches!(event, Event::CardsTaken { from: Some(1), .. }))
            .unwrap();
        for viewer in [Some(2), None] {
            let Event::CardsTaken {
                resources,
                commodities,
                ..
            } = gift.visible_to(viewer)
            else {
                panic!("{gift:?}");
            };
            assert_eq!(
                resources.total() + commodities.total(),
                0,
                "{viewer:?} sees {gift:?}"
            );
        }
    }

    #[test]
    fn banquet_takes_two_cards_from_each_seat_ahead_and_what_a_short_hand_has() {
        let mut game = tide_main(4, 4);
        put_city(&mut game, 0);
        put_city(&mut game, 1);
        put_city(&mut game, 1);
        put_city(&mut game, 2);
        put_city(&mut game, 2);
        put_city(&mut game, 3);
        give(&mut game, 1, ResourceCounts::single(Resource::Wood, 3));
        give_commodities(&mut game, 1, CommodityCounts::single(Commodity::Resin, 2));
        give(&mut game, 2, ResourceCounts::single(Resource::Ore, 1));
        give(&mut game, 3, ResourceCounts::single(Resource::Wheat, 3));
        give_progress(&mut game, 0, ProgressCard::Banquet);

        let events = play_card(&mut game, ProgressCard::Banquet, Vec::new()).unwrap();

        // Seat 3 ties seat 0 and gives nothing.
        assert_eq!(
            [0, 1, 2, 3].map(|seat| cards_held(&game, seat)),
            [3, 3, 0, 3]
        );
        let gifts: Vec<(Option<Seat>, u32)> = events
            .iter()
            .filter_map(|event| match event {
                Event::CardsTaken {
                    seat: 0,
                    from,
                    resources,
                    commodities,
                } => Some((*from, resources.total() + commodities.total())),
                _ => None,
            })
            .collect();
        assert_eq!(gifts, vec![(Some(1), 2), (Some(2), 1)]);
    }

    #[test]
    fn banquet_cards_drawn_from_a_hand_stay_hidden_from_uninvolved_seats() {
        let mut game = tide_main(3, 4);
        put_city(&mut game, 1);
        give(&mut game, 1, ResourceCounts::new([1, 1, 1, 1, 1]));
        give_progress(&mut game, 0, ProgressCard::Banquet);

        let events = play_card(&mut game, ProgressCard::Banquet, Vec::new()).unwrap();

        let shown_to_seat_two: Vec<Event> = events
            .iter()
            .map(|event| event.visible_to(Some(2)))
            .filter(|event| match event {
                Event::CardsTaken {
                    from: Some(1),
                    resources,
                    commodities,
                    ..
                } => !resources.is_empty() || !commodities.is_empty(),
                _ => false,
            })
            .collect();
        assert_eq!(shown_to_seat_two, Vec::new());
    }

    #[test]
    fn every_offered_lamplighters_play_is_accepted() {
        let mut game = tide_main(3, 6);
        game.tide.as_mut().unwrap().arrivals = 1;
        let path = centre_path(&game, 3);
        put_settlement(&mut game, 0, path[0]);
        put_roads(&mut game, 0, &path);
        let branch = walk(&game, path[3], 2, &path, land_edge(&game));
        put_roads(&mut game, 1, &branch);
        put_watchfire(&mut game, 1, path[3], 2, true);
        put_watchfire(&mut game, 1, branch[2], 1, true);
        put_city(&mut game, 1);
        give(&mut game, 1, ResourceCounts::single(Resource::Wood, 4));
        give_progress(&mut game, 1, ProgressCard::Hoist);
        for card in [
            ProgressCard::WatchPatrol,
            ProgressCard::Turncoat,
            ProgressCard::Envoy,
            ProgressCard::Whisper,
            ProgressCard::Sapper,
            ProgressCard::Lookout,
            ProgressCard::Banquet,
        ] {
            give_progress(&mut game, 0, card);
        }
        let plays: Vec<Action> = game
            .legal_actions(0)
            .into_iter()
            .filter(|action| matches!(action, Action::PlayProgress { .. }))
            .collect();
        for card in [
            ProgressCard::WatchPatrol,
            ProgressCard::Turncoat,
            ProgressCard::Envoy,
            ProgressCard::Whisper,
            ProgressCard::Sapper,
            ProgressCard::Lookout,
            ProgressCard::Banquet,
        ] {
            let offered = plays.iter().any(
                |action| matches!(action, Action::PlayProgress { card: played, .. } if *played == card),
            );
            assert!(offered, "{card:?} not offered");
        }
        for action in plays {
            let mut trial = game.clone();
            assert!(trial.apply(0, action.clone()).is_ok(), "{action:?}");
        }
    }
    #[test]
    fn muster_lights_only_the_own_dark_watchfires_and_none_may_act_this_turn() {
        let mut game = tide_main(3, 4);
        give_progress(&mut game, 0, ProgressCard::Muster);
        let corners: Vec<CornerId> = game.board.corner_ids().step_by(7).take(3).collect();
        put_watchfire(&mut game, 0, corners[0], 1, false);
        put_watchfire(&mut game, 0, corners[1], 2, true);
        put_watchfire(&mut game, 1, corners[2], 1, false);

        let events = game
            .apply(
                0,
                Action::PlayProgress {
                    card: ProgressCard::Muster,
                    targets: Vec::new(),
                },
            )
            .unwrap();

        let lit = game.board.watchfire(corners[0]).unwrap();
        assert!(lit.lit && !lit.ready);
        assert!(game.board.watchfire(corners[1]).unwrap().ready);
        assert!(!game.board.watchfire(corners[2]).unwrap().lit);
        let lit_events = events
            .iter()
            .filter(|event| matches!(event, Event::WatchfireLit { .. }))
            .count();
        assert_eq!(lit_events, 1);
    }
}
