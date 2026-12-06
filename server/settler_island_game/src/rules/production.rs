use crate::board::{BuildingKind, CornerId};
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::resource::{Cards, Commodity, CommodityCounts, Resource, ResourceCounts};

/// Cards a city yields per producing tile; a settlement yields one.
pub const CITY_PRODUCTION_FACTOR: u8 = 2;

/// Pays every tile showing `number` that does not hold the robber: 1 per settlement, 2 per city; under Tide and
/// Watchfires a city on wood, sheep or ore takes 1 resource and 1 commodity instead.
pub(crate) fn produce(game: &mut Game, number: u8) -> Vec<Event> {
    let mut owed = vec![Cards::default(); game.players.len()];
    let producing = game
        .board
        .tile_ids()
        .filter(|tile| *tile != game.board.robber())
        .filter_map(|tile| game.board.tile(tile))
        .filter(|tile| tile.kind.is_land() && tile.number == Some(number));
    for tile in producing {
        let Some(resource) = tile.resource else {
            continue;
        };
        for corner in tile.corners {
            add_building_yield(game, corner, resource, &mut owed);
        }
    }
    distribute(game, &owed)
}

/// What the second setup settlement yields: one of each adjacent resource.
pub(crate) fn settlement_yield(game: &Game, corner: CornerId) -> ResourceCounts {
    let mut resources = ResourceCounts::default();
    let tiles = game
        .board
        .corner(corner)
        .map(|corner| corner.tiles.as_slice())
        .unwrap_or_default();
    for tile in tiles {
        if let Some(resource) = game.board.tile(*tile).and_then(|tile| tile.resource) {
            resources.set(resource, resources.get(resource) + 1);
        }
    }
    resources
}

fn add_building_yield(game: &Game, corner: CornerId, resource: Resource, owed: &mut [Cards]) {
    let Some(building) = game.board.building(corner) else {
        return;
    };
    let Some(cards) = owed.get_mut(usize::from(building.seat)) else {
        return;
    };
    let commodity = Commodity::from_resource(resource).filter(|_| game.tide.is_some());
    let (amount, commodity) = match (building.kind, commodity) {
        (BuildingKind::Settlement, _) => (1, None),
        (BuildingKind::City, None) => (CITY_PRODUCTION_FACTOR, None),
        (BuildingKind::City, Some(commodity)) => (1, Some(commodity)),
    };
    let resources = &mut cards.resources;
    resources.set(resource, resources.get(resource) + amount);
    if let Some(commodity) = commodity {
        let commodities = &mut cards.commodities;
        commodities.set(commodity, commodities.get(commodity) + 1);
    }
}

/// Pays `owed[seat]` from the bank. If the bank cannot cover a resource or commodity for everyone, nobody gets it,
/// unless only one seat is owed it: that seat gets what is left.
pub(crate) fn distribute(game: &mut Game, owed: &[Cards]) -> Vec<Event> {
    let owed_resources: Vec<[u8; 5]> = owed
        .iter()
        .map(|cards| cards.resources.to_array())
        .collect();
    let mut bank = game.bank.to_array();
    let paid_resources = pay_out(&mut bank, &owed_resources);
    game.bank = ResourceCounts::new(bank);
    let mut paid_commodities = vec![[0; 3]; owed.len()];
    if let Some(tide) = game.tide.as_mut() {
        let owed_commodities: Vec<[u8; 3]> = owed
            .iter()
            .map(|cards| cards.commodities.to_array())
            .collect();
        let mut bank = tide.commodity_bank.to_array();
        paid_commodities = pay_out(&mut bank, &owed_commodities);
        tide.commodity_bank = CommodityCounts::new(bank);
    }

    let mut events = Vec::new();
    for (seat, (resources, commodities)) in
        paid_resources.into_iter().zip(paid_commodities).enumerate()
    {
        let payment = Cards::new(
            ResourceCounts::new(resources),
            CommodityCounts::new(commodities),
        );
        if payment.is_empty() {
            continue;
        }
        if let Some(player) = game.players.get_mut(seat) {
            player.hand.deposit(&payment.resources);
            if let Some(works) = player.city_works.as_mut() {
                works.commodities.deposit(&payment.commodities);
            }
        }
        events.push(Event::ResourcesProduced {
            seat: seat as Seat,
            resources: payment.resources,
            commodities: payment.commodities,
        });
    }
    events
}

/// The shortage rule for one bank, kind by kind: what each owed seat is paid, taken from `bank`.
fn pay_out<const KINDS: usize>(bank: &mut [u8; KINDS], owed: &[[u8; KINDS]]) -> Vec<[u8; KINDS]> {
    let mut paid = vec![[0; KINDS]; owed.len()];
    for kind in 0..KINDS {
        let total: u32 = owed.iter().map(|counts| u32::from(counts[kind])).sum();
        let receivers = owed.iter().filter(|counts| counts[kind] > 0).count();
        if total > u32::from(bank[kind]) && receivers > 1 {
            continue;
        }
        for (counts, payment) in owed.iter().zip(paid.iter_mut()) {
            let amount = counts[kind].min(bank[kind]);
            payment[kind] = amount;
            bank[kind] -= amount;
        }
    }
    paid
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::board::Building;
    use crate::rules::test_support::{new_game, tide_main, tile_with_number};

    fn put_building(game: &mut Game, seat: Seat, corner: CornerId, kind: BuildingKind) {
        game.board.set_building(corner, Building { seat, kind });
    }

    fn resources_only(resources: ResourceCounts) -> Cards {
        Cards::new(resources, CommodityCounts::EMPTY)
    }

    /// A tile of `resource` and one of its corners whose other tiles show another number, so only it produces.
    fn lone_corner(game: &Game, resource: Resource) -> (u8, CornerId) {
        game.board
            .tile_ids()
            .filter_map(|id| game.board.tile(id))
            .filter(|tile| tile.resource == Some(resource) && tile.number.is_some())
            .find_map(|tile| {
                let number = tile.number?;
                let corner = tile.corners.into_iter().find(|corner| {
                    let touching = &game.board.corner(*corner).unwrap().tiles;
                    touching
                        .iter()
                        .filter(|other| game.board.tile(**other).unwrap().number == Some(number))
                        .count()
                        == 1
                })?;
                Some((number, corner))
            })
            .unwrap()
    }

    #[test]
    fn a_tide_city_on_wood_sheep_or_ore_yields_one_resource_and_its_commodity() {
        let expected = [
            (Resource::Clay, None),
            (Resource::Wood, Some(Commodity::Resin)),
            (Resource::Sheep, Some(Commodity::Sailcloth)),
            (Resource::Wheat, None),
            (Resource::Ore, Some(Commodity::Ironware)),
        ];
        for (resource, commodity) in expected {
            let mut game = tide_main(4, 5);
            let (number, corner) = lone_corner(&game, resource);
            put_building(&mut game, 1, corner, BuildingKind::City);

            let events = produce(&mut game, number);

            let (resources, commodities) = match commodity {
                Some(commodity) => (1, CommodityCounts::single(commodity, 1)),
                None => (2, CommodityCounts::EMPTY),
            };
            assert_eq!(
                events,
                vec![Event::ResourcesProduced {
                    seat: 1,
                    resources: ResourceCounts::single(resource, resources),
                    commodities,
                }],
                "{resource:?}"
            );
            let works = game.players[1].city_works.as_ref().unwrap();
            assert_eq!(works.commodities, commodities);

            let mut settlement_game = tide_main(4, 5);
            put_building(&mut settlement_game, 1, corner, BuildingKind::Settlement);
            let events = produce(&mut settlement_game, number);
            assert!(
                matches!(&events[..], [Event::ResourcesProduced { resources, commodities, .. }]
                if *resources == ResourceCounts::single(resource, 1) && commodities.is_empty())
            );
        }
    }

    #[test]
    fn the_commodity_bank_holds_twelve_per_kind_at_three_and_four_seats_and_eighteen_at_five_and_six(
    ) {
        for (seats, per_kind) in [(3, 12), (4, 12), (5, 18), (6, 18)] {
            let game = tide_main(seats, 2);
            let bank = game.tide.as_ref().unwrap().commodity_bank;
            assert_eq!(bank, CommodityCounts::new([per_kind; 3]), "{seats} seats");
            assert!(game
                .players
                .iter()
                .all(|player| player.city_works.is_some()));
            assert!(game.deck.is_empty());
        }
        let classic = new_game(4, 2);
        assert!(classic.tide.is_none() && classic.players[0].city_works.is_none());
    }

    #[test]
    fn a_short_commodity_bank_pays_nobody_of_that_kind_unless_one_seat_is_owed() {
        let mut game = tide_main(3, 3);
        let tide = game.tide.as_mut().unwrap();
        tide.commodity_bank.set(Commodity::Sailcloth, 1);
        let sailcloth = |amount| {
            Cards::new(
                ResourceCounts::single(Resource::Sheep, 1),
                CommodityCounts::single(Commodity::Sailcloth, amount),
            )
        };
        distribute(&mut game, &[sailcloth(1), sailcloth(1), Cards::default()]);
        let held =
            |game: &Game, seat: usize| game.players[seat].city_works.as_ref().unwrap().commodities;
        assert_eq!(held(&game, 0), CommodityCounts::EMPTY);
        assert_eq!(
            game.players[0].hand,
            ResourceCounts::single(Resource::Sheep, 1)
        );

        distribute(
            &mut game,
            &[Cards::default(), sailcloth(2), Cards::default()],
        );
        assert_eq!(
            held(&game, 1),
            CommodityCounts::single(Commodity::Sailcloth, 1)
        );
        let bank = game.tide.as_ref().unwrap().commodity_bank;
        assert_eq!(bank.get(Commodity::Sailcloth), 0);
    }

    #[test]
    fn cities_pay_double_and_the_robber_blocks_its_tile() {
        let mut game = new_game(4, 11);
        // 12 is on exactly one tile, so nothing else produces.
        let (tile, resource) = tile_with_number(&game, 12);
        let corners = game.board.tiles()[usize::from(tile.0)].corners;
        let settlement = Building {
            seat: 1,
            kind: BuildingKind::Settlement,
        };
        let city = Building {
            seat: 2,
            kind: BuildingKind::City,
        };
        game.board.set_building(corners[0], settlement);
        game.board.set_building(corners[3], city);

        let events = produce(&mut game, 12);

        let expected = vec![
            Event::ResourcesProduced {
                seat: 1,
                resources: ResourceCounts::single(resource, 1),
                commodities: CommodityCounts::EMPTY,
            },
            Event::ResourcesProduced {
                seat: 2,
                resources: ResourceCounts::single(resource, 2),
                commodities: CommodityCounts::EMPTY,
            },
        ];
        assert_eq!(events, expected);
        assert_eq!(game.bank.get(resource), 19 - 3);

        game.board.set_robber(tile);
        assert_eq!(produce(&mut game, 12), Vec::new());
        assert_eq!(game.bank.get(resource), 19 - 3);
    }

    #[test]
    fn bank_shortage_pays_nobody_when_several_are_owed() {
        let mut game = new_game(4, 3);
        game.bank.set(Resource::Ore, 2);
        let owed = [
            ResourceCounts::new([1, 0, 0, 0, 2]),
            ResourceCounts::new([0, 0, 0, 0, 1]),
            ResourceCounts::default(),
            ResourceCounts::default(),
        ];

        let events = distribute(&mut game, &owed.map(resources_only));

        assert_eq!(game.players[0].hand, ResourceCounts::new([1, 0, 0, 0, 0]));
        assert_eq!(game.players[1].hand, ResourceCounts::default());
        assert_eq!(game.bank.get(Resource::Ore), 2);
        assert_eq!(events.len(), 1);
    }

    #[test]
    fn bank_shortage_gives_a_single_receiver_what_is_left() {
        let mut game = new_game(3, 3);
        game.bank.set(Resource::Wheat, 1);
        let owed = [
            ResourceCounts::default(),
            ResourceCounts::single(Resource::Wheat, 2),
            ResourceCounts::default(),
        ];

        distribute(&mut game, &owed.map(resources_only));

        assert_eq!(
            game.players[1].hand,
            ResourceCounts::single(Resource::Wheat, 1)
        );
        assert_eq!(game.bank.get(Resource::Wheat), 0);
    }
}
