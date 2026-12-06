//! Effects of the Harbour deck, and the Pedlar token its Pedlar cards move.

use crate::board::{CornerId, TileId};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::resource::{Cards, Commodity, CommodityCounts, Resource, ResourceCounts};
use crate::rules::robber::take_random_card;
use crate::rules::scoring::public_points;
use crate::tide::Pedlar;

/// The bank rate of a Sail Bargain's kind and of the Pedlar's resource.
const BARGAIN_RATE: u8 = 2;
/// Cards of the named resource each other seat gives to a Market Bell.
const MARKET_BELL_TAKE: u8 = 2;
/// Random cards a Guild Factor takes.
const GUILD_FACTOR_TAKE: u8 = 2;

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::MarketBell => market_bell(game, seat, targets),
        ProgressCard::CargoClaim => cargo_claim(game, seat, targets),
        ProgressCard::Pedlar => pedlar(game, seat, targets),
        ProgressCard::SailBargain => sail_bargain(targets),
        ProgressCard::GuildFactor => guild_factor(game, seat, targets),
        ProgressCard::HarbourExchange => harbour_exchange(game, seat, targets),
        _ => Err(GameError::CardNotImplemented),
    }
}

pub(super) fn legal_targets(
    game: &Game,
    seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::MarketBell => resource_targets().map(|target| vec![target]).collect(),
        ProgressCard::CargoClaim => commodity_targets().map(|target| vec![target]).collect(),
        ProgressCard::Pedlar => pedlar_tiles(game, seat)
            .into_iter()
            .map(|tile| vec![ProgressTarget::Tile { tile }])
            .collect(),
        ProgressCard::SailBargain => resource_targets()
            .chain(commodity_targets())
            .map(|target| vec![target])
            .collect(),
        ProgressCard::GuildFactor => (0..game.settings.seats)
            .filter(|victim| check_guild_factor(game, seat, *victim).is_ok())
            .map(|victim| vec![ProgressTarget::Seat { seat: victim }])
            .collect(),
        ProgressCard::HarbourExchange => exchange_offers(game, seat),
        _ => Vec::new(),
    }
}

fn resource_targets() -> impl Iterator<Item = ProgressTarget> {
    Resource::ALL
        .into_iter()
        .map(|resource| ProgressTarget::Resource { resource })
}

fn commodity_targets() -> impl Iterator<Item = ProgressTarget> {
    Commodity::ALL
        .into_iter()
        .map(|commodity| ProgressTarget::Commodity { commodity })
}

/// The other seats from `seat` on, in turn order.
fn others(game: &Game, seat: Seat) -> impl Iterator<Item = Seat> {
    let seats = game.settings.seats;
    (1..seats).map(move |offset| (seat + offset) % seats)
}

/// `rates` lowered to 2 for the kinds of this turn's Sail Bargains and for the resource of the Pedlar's tile while
/// `seat` holds it.
pub(crate) fn lower_resource_rates(
    game: &Game,
    seat: Seat,
    mut rates: ResourceCounts,
) -> ResourceCounts {
    let bargains = bargain_targets(game, seat).filter_map(|target| match target {
        ProgressTarget::Resource { resource } => Some(resource),
        _ => None,
    });
    for resource in bargains.chain(pedlar_resource(game, seat)) {
        rates.set(resource, rates.get(resource).min(BARGAIN_RATE));
    }
    rates
}

/// `rates` lowered to 2 for the commodities of this turn's Sail Bargains.
pub(crate) fn lower_commodity_rates(
    game: &Game,
    seat: Seat,
    mut rates: CommodityCounts,
) -> CommodityCounts {
    let bargains = bargain_targets(game, seat).filter_map(|target| match target {
        ProgressTarget::Commodity { commodity } => Some(commodity),
        _ => None,
    });
    for commodity in bargains {
        rates.set(commodity, rates.get(commodity).min(BARGAIN_RATE));
    }
    rates
}

fn bargain_targets(game: &Game, seat: Seat) -> impl Iterator<Item = ProgressTarget> + '_ {
    game.players
        .get(usize::from(seat))
        .and_then(|player| player.city_works.as_ref())
        .into_iter()
        .flat_map(|works| &works.played_this_turn)
        .filter(|played| played.card == ProgressCard::SailBargain)
        .flat_map(|played| played.targets.iter().copied())
}

fn pedlar_resource(game: &Game, seat: Seat) -> Option<Resource> {
    let pedlar = game.tide.as_ref()?.pedlar?;
    if pedlar.seat != seat {
        return None;
    }
    game.board.tile(pedlar.tile)?.resource
}

/// Every other seat gives up to 2 of the named resource.
fn market_bell(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Resource { resource }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let givers: Vec<Seat> = others(game, seat).collect();
    let mut events = Vec::new();
    for giver in givers {
        let held = game.cards_of(Holder::Seat(giver))?.resources.get(*resource);
        let amount = held.min(MARKET_BELL_TAKE);
        if amount == 0 {
            continue;
        }
        let resources = ResourceCounts::single(*resource, amount);
        game.move_resources(Holder::Seat(giver), Holder::Seat(seat), resources)?;
        events.push(Event::CardsTaken {
            seat,
            from: Some(giver),
            resources,
            commodities: CommodityCounts::EMPTY,
        });
    }
    Ok(events)
}

/// Every other seat holding the named commodity gives one of it.
fn cargo_claim(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Commodity { commodity }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let one = CommodityCounts::single(*commodity, 1);
    let amount = Cards::new(ResourceCounts::default(), one);
    let givers: Vec<Seat> = others(game, seat).collect();
    let mut events = Vec::new();
    for giver in givers {
        if !game.cards_of(Holder::Seat(giver))?.contains(&amount) {
            continue;
        }
        game.move_cards(Holder::Seat(giver), Holder::Seat(seat), amount)?;
        events.push(Event::CardsTaken {
            seat,
            from: Some(giver),
            resources: ResourceCounts::default(),
            commodities: one,
        });
    }
    Ok(events)
}

/// Puts the Pedlar on a resource tile next to the seat's building; it takes the Pedlar's point and rate from the
/// previous holder.
fn pedlar(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Tile { tile }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    if !pedlar_tiles(game, seat).contains(tile) {
        return Err(GameError::InvalidTargets);
    }
    let tide = game.tide.as_mut().ok_or(GameError::NotInRuleset)?;
    let from = tide.pedlar.map(|pedlar| pedlar.seat);
    tide.pedlar = Some(Pedlar { seat, tile: *tile });
    Ok(vec![Event::PedlarMoved {
        seat,
        tile: *tile,
        from,
    }])
}

/// Land tiles with a resource next to a building of `seat`, without the one where the seat's Pedlar stands already.
fn pedlar_tiles(game: &Game, seat: Seat) -> Vec<TileId> {
    let Some(tide) = game.tide.as_ref() else {
        return Vec::new();
    };
    let owns = |corner: &CornerId| {
        game.board
            .building(*corner)
            .is_some_and(|building| building.seat == seat)
    };
    game.board
        .tile_ids()
        .filter(|tile| tide.pedlar != Some(Pedlar { seat, tile: *tile }))
        .filter(|tile| {
            game.board.tile(*tile).is_some_and(|data| {
                data.kind.is_land() && data.resource.is_some() && data.corners.iter().any(owns)
            })
        })
        .collect()
}

/// Names the resource or commodity; the rate itself comes from `lower_resource_rates` and `lower_commodity_rates`
/// while the card is in `played_this_turn`.
fn sail_bargain(targets: &[ProgressTarget]) -> Result<Vec<Event>, GameError> {
    match targets {
        [ProgressTarget::Resource { .. }] | [ProgressTarget::Commodity { .. }] => Ok(Vec::new()),
        _ => Err(GameError::InvalidTargets),
    }
}

/// Takes up to 2 random cards, resources and commodities alike, from a seat with more public points; the events are
/// steals, so only thief and victim see the cards.
fn guild_factor(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Seat { seat: victim }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let held = check_guild_factor(game, seat, *victim)?;
    (0..held.min(u32::from(GUILD_FACTOR_TAKE)))
        .map(|_| take_random_card(game, seat, *victim))
        .collect()
}

/// The victim's hand size, if `seat` may take from it: another seat with more public points and at least one card.
fn check_guild_factor(game: &Game, seat: Seat, victim: Seat) -> Result<u32, GameError> {
    if victim == seat || victim >= game.settings.seats {
        return Err(GameError::InvalidTargets);
    }
    if public_points(game, victim) <= public_points(game, seat) {
        return Err(GameError::InvalidTargets);
    }
    let held = game.cards_of(Holder::Seat(victim))?.total();
    if held == 0 {
        return Err(GameError::InvalidTargets);
    }
    Ok(held)
}

/// Each other seat holding a commodity, in turn order, gets the next named resource and gives back the commodity it
/// holds most of (the first of `Commodity::ALL` on a tie), standing in for its own choice so the card needs no
/// extra phase.
fn harbour_exchange(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let partners = exchange_partners(game, seat);
    if partners.is_empty() || partners.len() != targets.len() {
        return Err(GameError::InvalidTargets);
    }
    let offered = offered_resources(targets)?;
    let mut total = ResourceCounts::EMPTY;
    for resource in &offered {
        total.set(*resource, total.get(*resource).saturating_add(1));
    }
    if !game
        .cards_of(Holder::Seat(seat))?
        .resources
        .contains(&total)
    {
        return Err(GameError::NotEnoughResources);
    }
    let mut events = Vec::new();
    for (partner, resource) in partners.into_iter().zip(offered) {
        events.extend(exchange_with(game, seat, partner, resource)?);
    }
    Ok(events)
}

fn offered_resources(targets: &[ProgressTarget]) -> Result<Vec<Resource>, GameError> {
    targets
        .iter()
        .map(|target| match target {
            ProgressTarget::Resource { resource } => Ok(*resource),
            _ => Err(GameError::InvalidTargets),
        })
        .collect()
}

fn exchange_with(
    game: &mut Game,
    seat: Seat,
    partner: Seat,
    resource: Resource,
) -> Result<[Event; 2], GameError> {
    let held = game.cards_of(Holder::Seat(partner))?.commodities;
    let commodity = Commodity::ALL
        .into_iter()
        .rev()
        .max_by_key(|commodity| held.get(*commodity))
        .ok_or(GameError::InvalidTargets)?;
    let given = ResourceCounts::single(resource, 1);
    let returned = CommodityCounts::single(commodity, 1);
    game.move_resources(Holder::Seat(seat), Holder::Seat(partner), given)?;
    let back = Cards::new(ResourceCounts::EMPTY, returned);
    game.move_cards(Holder::Seat(partner), Holder::Seat(seat), back)?;
    Ok([
        Event::CardsTaken {
            seat: partner,
            from: Some(seat),
            resources: given,
            commodities: CommodityCounts::EMPTY,
        },
        Event::CardsTaken {
            seat,
            from: Some(partner),
            resources: ResourceCounts::EMPTY,
            commodities: returned,
        },
    ])
}

/// The other seats holding at least one commodity, in turn order.
fn exchange_partners(game: &Game, seat: Seat) -> Vec<Seat> {
    others(game, seat)
        .filter(|other| {
            game.cards_of(Holder::Seat(*other))
                .is_ok_and(|cards| !cards.commodities.is_empty())
        })
        .collect()
}

/// One offer per multiset of resources the hand can pay, one resource per partner in `Resource::ALL` order: which
/// partner gets which kind is left out, which keeps the list at most 126 long for five partners.
fn exchange_offers(game: &Game, seat: Seat) -> Vec<Vec<ProgressTarget>> {
    let partners = exchange_partners(game, seat).len();
    let Ok(hand) = game.cards_of(Holder::Seat(seat)) else {
        return Vec::new();
    };
    if partners == 0 {
        return Vec::new();
    }
    let mut offers = Vec::new();
    collect_offers(hand.resources, partners, 0, &mut Vec::new(), &mut offers);
    offers
}

fn collect_offers(
    left: ResourceCounts,
    wanted: usize,
    first_kind: usize,
    offer: &mut Vec<ProgressTarget>,
    offers: &mut Vec<Vec<ProgressTarget>>,
) {
    if offer.len() == wanted {
        offers.push(offer.clone());
        return;
    }
    for (index, resource) in Resource::ALL.into_iter().enumerate().skip(first_kind) {
        let mut rest = left;
        if rest
            .try_remove(&ResourceCounts::single(resource, 1))
            .is_err()
        {
            continue;
        }
        offer.push(ProgressTarget::Resource { resource });
        collect_offers(rest, wanted, index, offer, offers);
        offer.pop();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::TileId;
    use crate::resource::Resource;
    use crate::rules::progress::on_turn_end;
    use crate::rules::scoring::public_points;
    use crate::rules::test_support::{give, give_progress, put_city, put_settlement, tide_main};
    use crate::rules::trade::bank_rates;
    use crate::tide::Pedlar;

    fn play(
        game: &mut Game,
        seat: Seat,
        card: ProgressCard,
        targets: Vec<ProgressTarget>,
    ) -> Result<Vec<Event>, GameError> {
        game.apply(seat, Action::PlayProgress { card, targets })
    }

    fn commodities(game: &Game, seat: usize) -> CommodityCounts {
        game.players[seat].city_works.as_ref().unwrap().commodities
    }

    fn set_commodities(game: &mut Game, seat: usize, counts: [u8; 3]) {
        game.players[seat].city_works.as_mut().unwrap().commodities = CommodityCounts::new(counts);
    }

    /// A land tile with a resource and two of its corners three apart, so two seats can build on it.
    fn resource_tile(game: &Game) -> (TileId, Resource, [CornerId; 2]) {
        game.board
            .tile_ids()
            .find_map(|id| {
                let tile = game.board.tile(id).unwrap();
                let resource = tile.resource.filter(|_| tile.kind.is_land())?;
                Some((id, resource, [tile.corners[0], tile.corners[3]]))
            })
            .unwrap()
    }

    #[test]
    fn market_bell_takes_up_to_two_of_the_named_resource_from_every_other_seat() {
        let mut game = tide_main(4, 3);
        give_progress(&mut game, 0, ProgressCard::MarketBell);
        give(&mut game, 1, ResourceCounts::single(Resource::Wheat, 3));
        give(&mut game, 3, ResourceCounts::single(Resource::Wheat, 1));
        give(&mut game, 2, ResourceCounts::single(Resource::Ore, 2));

        let events = play(
            &mut game,
            0,
            ProgressCard::MarketBell,
            vec![ProgressTarget::Resource {
                resource: Resource::Wheat,
            }],
        )
        .unwrap();

        let wheat: Vec<u8> = (0..4)
            .map(|seat| game.players[seat].hand.get(Resource::Wheat))
            .collect();
        assert_eq!(wheat, vec![3, 1, 0, 0]);
        assert_eq!(game.players[2].hand.get(Resource::Ore), 2);
        let taken = events
            .iter()
            .filter(|event| matches!(event, Event::CardsTaken { .. }))
            .count();
        assert_eq!(taken, 2);
    }

    #[test]
    fn pedlar_gives_its_tile_two_to_one_and_a_point_until_a_rival_moves_it_away() {
        let mut game = tide_main(3, 3);
        let (tile, resource, [own, rival]) = resource_tile(&game);
        put_settlement(&mut game, 0, own);
        put_settlement(&mut game, 1, rival);
        give_progress(&mut game, 0, ProgressCard::Pedlar);
        give_progress(&mut game, 1, ProgressCard::Pedlar);
        let target = vec![ProgressTarget::Tile { tile }];

        play(&mut game, 0, ProgressCard::Pedlar, target.clone()).unwrap();

        let placed = Some(Pedlar { seat: 0, tile });
        assert_eq!(game.tide.as_ref().unwrap().pedlar, placed);
        assert_eq!(game.view(Some(2)).tide.unwrap().pedlar, placed);
        assert_eq!(bank_rates(&game, 0).get(resource), 2);
        assert_eq!(public_points(&game, 0), 2);

        game.current = 1;
        let events = play(&mut game, 1, ProgressCard::Pedlar, target).unwrap();

        assert!(events.contains(&Event::PedlarMoved {
            seat: 1,
            tile,
            from: Some(0)
        }));
        assert_eq!(bank_rates(&game, 0).get(resource), 4);
        assert_eq!(bank_rates(&game, 1).get(resource), 2);
        assert_eq!(public_points(&game, 0), 1);
        assert_eq!(public_points(&game, 1), 2);
    }

    #[test]
    fn pedlar_away_from_own_buildings_on_the_desert_or_on_its_own_tile_again_is_rejected() {
        let mut game = tide_main(3, 3);
        let (tile, _, [own, _]) = resource_tile(&game);
        give_progress(&mut game, 0, ProgressCard::Pedlar);
        give_progress(&mut game, 0, ProgressCard::Pedlar);
        let target = vec![ProgressTarget::Tile { tile }];
        let before = game.clone();
        let away = play(&mut game, 0, ProgressCard::Pedlar, target.clone());
        assert_eq!(away, Err(GameError::InvalidTargets));
        assert_eq!(game, before);

        let desert = game
            .board
            .tile_ids()
            .find(|id| {
                let data = game.board.tile(*id).unwrap();
                data.kind.is_land() && data.resource.is_none()
            })
            .unwrap();
        let desert_corner = game.board.tile(desert).unwrap().corners[0];
        put_settlement(&mut game, 0, desert_corner);
        put_settlement(&mut game, 0, own);
        let on_desert = vec![ProgressTarget::Tile { tile: desert }];
        assert_eq!(
            play(&mut game, 0, ProgressCard::Pedlar, on_desert.clone()),
            Err(GameError::InvalidTargets)
        );
        assert!(!legal_targets(&game, 0, ProgressCard::Pedlar).contains(&on_desert));

        play(&mut game, 0, ProgressCard::Pedlar, target.clone()).unwrap();
        assert!(!legal_targets(&game, 0, ProgressCard::Pedlar).contains(&target));
        let again = play(&mut game, 0, ProgressCard::Pedlar, target);
        assert_eq!(again, Err(GameError::InvalidTargets));
    }

    #[test]
    fn sail_bargain_trades_the_named_kind_two_to_one_until_the_turn_ends() {
        let mut game = tide_main(3, 3);
        give_progress(&mut game, 0, ProgressCard::SailBargain);
        give_progress(&mut game, 0, ProgressCard::SailBargain);
        give(&mut game, 0, ResourceCounts::single(Resource::Ore, 2));
        let ore = vec![ProgressTarget::Resource {
            resource: Resource::Ore,
        }];
        let resin = vec![ProgressTarget::Commodity {
            commodity: Commodity::Resin,
        }];

        play(&mut game, 0, ProgressCard::SailBargain, ore).unwrap();
        play(&mut game, 0, ProgressCard::SailBargain, resin).unwrap();

        assert_eq!(bank_rates(&game, 0).get(Resource::Ore), 2);
        assert_eq!(bank_rates(&game, 0).get(Resource::Wheat), 4);
        assert_eq!(bank_rates(&game, 1).get(Resource::Ore), 4);
        let rates = game.view(Some(0)).own.unwrap().commodity_rates;
        assert_eq!(rates, Some(CommodityCounts::new([2, 4, 4])));
        let trade = Action::BankTrade {
            give: ResourceCounts::single(Resource::Ore, 2),
            receive: ResourceCounts::single(Resource::Wheat, 1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };
        game.apply(0, trade).unwrap();
        assert_eq!(game.players[0].hand.get(Resource::Wheat), 1);

        on_turn_end(&mut game, 0);
        assert_eq!(bank_rates(&game, 0).get(Resource::Ore), 4);
    }

    #[test]
    fn guild_factor_takes_two_hidden_random_cards_only_from_a_seat_with_more_public_points() {
        let mut game = tide_main(3, 3);
        give_progress(&mut game, 0, ProgressCard::GuildFactor);
        put_city(&mut game, 1);
        give(&mut game, 1, ResourceCounts::single(Resource::Clay, 3));
        give(&mut game, 2, ResourceCounts::single(Resource::Clay, 3));
        let before = game.clone();

        let poorer = vec![ProgressTarget::Seat { seat: 2 }];
        let result = play(&mut game, 0, ProgressCard::GuildFactor, poorer);

        assert_eq!(result, Err(GameError::InvalidTargets));
        assert_eq!(game, before);
        let richer = vec![ProgressTarget::Seat { seat: 1 }];
        assert_eq!(
            legal_targets(&game, 0, ProgressCard::GuildFactor),
            vec![richer.clone()]
        );
        let events = play(&mut game, 0, ProgressCard::GuildFactor, richer).unwrap();
        assert_eq!(game.players[0].hand.get(Resource::Clay), 2);
        assert_eq!(game.players[1].hand.get(Resource::Clay), 1);
        let hidden = events
            .iter()
            .map(|event| event.visible_to(Some(2)))
            .filter(|event| {
                matches!(
                    event,
                    Event::ResourceStolen {
                        resource: None,
                        commodity: None,
                        ..
                    }
                )
            });
        assert_eq!(hidden.count(), 2);
    }

    #[test]
    fn guild_factor_takes_the_one_card_a_richer_seat_has() {
        let mut game = tide_main(3, 3);
        give_progress(&mut game, 0, ProgressCard::GuildFactor);
        put_city(&mut game, 1);
        set_commodities(&mut game, 1, [0, 1, 0]);

        let richer = vec![ProgressTarget::Seat { seat: 1 }];
        play(&mut game, 0, ProgressCard::GuildFactor, richer).unwrap();

        assert_eq!(commodities(&game, 0), CommodityCounts::new([0, 1, 0]));
        assert!(commodities(&game, 1).is_empty());
    }

    #[test]
    fn harbour_exchange_swaps_a_resource_for_the_most_held_commodity_of_each_seat_holding_one() {
        let mut game = tide_main(4, 3);
        give_progress(&mut game, 0, ProgressCard::HarbourExchange);
        let offered = ResourceCounts::single(Resource::Wood, 1).with(Resource::Clay, 1);
        give(&mut game, 0, offered);
        set_commodities(&mut game, 1, [0, 1, 2]);
        // A tie gives the first commodity in `Commodity::ALL` order.
        set_commodities(&mut game, 3, [1, 1, 0]);
        let targets = vec![
            ProgressTarget::Resource {
                resource: Resource::Wood,
            },
            ProgressTarget::Resource {
                resource: Resource::Clay,
            },
        ];

        play(&mut game, 0, ProgressCard::HarbourExchange, targets).unwrap();

        assert_eq!(commodities(&game, 0), CommodityCounts::new([1, 0, 1]));
        assert_eq!(commodities(&game, 1), CommodityCounts::new([0, 1, 1]));
        assert_eq!(commodities(&game, 3), CommodityCounts::new([0, 1, 0]));
        assert_eq!(game.players[1].hand.get(Resource::Wood), 1);
        assert_eq!(game.players[3].hand.get(Resource::Clay), 1);
        assert_eq!(game.players[2].hand.total(), 0);
        assert_eq!(game.players[0].hand.total(), 0);
    }

    #[test]
    fn harbour_exchange_without_a_resource_for_every_seat_is_rejected_and_nothing_moves() {
        let mut game = tide_main(4, 3);
        give_progress(&mut game, 0, ProgressCard::HarbourExchange);
        give(&mut game, 0, ResourceCounts::single(Resource::Wood, 1));
        set_commodities(&mut game, 1, [0, 1, 0]);
        set_commodities(&mut game, 3, [1, 0, 0]);
        let before = game.clone();
        let wood = ProgressTarget::Resource {
            resource: Resource::Wood,
        };

        let result = play(
            &mut game,
            0,
            ProgressCard::HarbourExchange,
            vec![wood, wood],
        );

        assert_eq!(result, Err(GameError::NotEnoughResources));
        assert_eq!(game, before);
        assert!(legal_targets(&game, 0, ProgressCard::HarbourExchange).is_empty());
    }

    fn sailcloth(game: &Game, seat: usize) -> u8 {
        game.players[seat]
            .city_works
            .as_ref()
            .unwrap()
            .commodities
            .get(Commodity::Sailcloth)
    }

    #[test]
    fn cargo_claim_takes_one_named_commodity_from_every_other_seat_holding_it() {
        let mut game = tide_main(4, 3);
        give_progress(&mut game, 0, ProgressCard::CargoClaim);
        for (seat, amount) in [(1usize, 2u8), (2, 0), (3, 1)] {
            game.players[seat].city_works.as_mut().unwrap().commodities =
                CommodityCounts::single(Commodity::Sailcloth, amount);
        }

        let events = game
            .apply(
                0,
                Action::PlayProgress {
                    card: ProgressCard::CargoClaim,
                    targets: vec![ProgressTarget::Commodity {
                        commodity: Commodity::Sailcloth,
                    }],
                },
            )
            .unwrap();

        let held: Vec<u8> = (0..4).map(|seat| sailcloth(&game, seat)).collect();
        assert_eq!(held, vec![2, 1, 0, 0]);
        let givers: Vec<Option<Seat>> = events
            .iter()
            .filter_map(|event| match event {
                Event::CardsTaken { from, .. } => Some(*from),
                _ => None,
            })
            .collect();
        assert_eq!(givers, vec![Some(1), Some(3)]);
    }

    #[test]
    fn cargo_claim_without_a_commodity_is_rejected_and_the_card_stays() {
        let mut game = tide_main(3, 3);
        give_progress(&mut game, 0, ProgressCard::CargoClaim);
        let before = game.clone();

        let result = game.apply(
            0,
            Action::PlayProgress {
                card: ProgressCard::CargoClaim,
                targets: Vec::new(),
            },
        );

        assert_eq!(result, Err(GameError::InvalidTargets));
        assert_eq!(game, before);
    }
}
