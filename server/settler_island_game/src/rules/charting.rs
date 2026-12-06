use rand::seq::SliceRandom;
use rand_chacha::ChaCha8Rng;

use crate::board::{EdgeId, HiddenPool, HiddenTile, TileId, TileKind};
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::resource::{Resource, ResourceCounts};

/// The hidden stack and its chips, each shuffled from the game's RNG; empty for maps without mist.
pub(crate) fn shuffled_stacks(
    pool: &HiddenPool,
    rng: &mut ChaCha8Rng,
) -> (Vec<HiddenTile>, Vec<u8>) {
    let mut terrain: Vec<HiddenTile> = pool
        .terrain
        .iter()
        .flat_map(|(tile, count)| std::iter::repeat_n(*tile, *count))
        .collect();
    terrain.shuffle(rng);
    let mut chips = pool.chips.to_vec();
    chips.shuffle(rng);
    (terrain, chips)
}

/// After every action: each uncharted tile that a road or ship now touches turns up, in id order, for `finder`.
pub(crate) fn after_action(game: &mut Game, finder: Seat) -> Vec<Event> {
    if game.uncharted.is_empty() {
        return Vec::new();
    }
    let reached: Vec<TileId> = game
        .board
        .tile_ids()
        .filter(|tile| is_reached(game, *tile))
        .collect();
    let mut events = Vec::new();
    for tile in reached {
        events.push(chart(game, tile, finder));
        events.extend(strand_ships(game, tile));
    }
    events
}

/// A ship left with no sea on either side of its edge goes back to its owner's supply.
fn strand_ships(game: &mut Game, tile: TileId) -> Vec<Event> {
    let stranded: Vec<(EdgeId, Seat)> = game
        .board
        .tile_edges(tile)
        .into_iter()
        .filter(|edge| !game.board.edge_touches(*edge, TileKind::carries_ships))
        .filter_map(|edge| game.board.ship(edge).map(|seat| (edge, seat)))
        .collect();
    stranded
        .into_iter()
        .map(|(edge, seat)| {
            game.board.set_ship(edge, None);
            if let Ok(player) = game.player_mut(seat) {
                player.ships_left = player.ships_left.saturating_add(1);
                player.ships_built_this_turn.retain(|built| *built != edge);
            }
            Event::ShipStranded { seat, edge }
        })
        .collect()
}

/// An uncharted tile with a road or ship on one of its edges.
fn is_reached(game: &Game, tile: TileId) -> bool {
    let board = &game.board;
    let uncharted = board
        .tile(tile)
        .is_some_and(|tile| tile.kind == TileKind::Uncharted);
    uncharted
        && board
            .tile_edges(tile)
            .into_iter()
            .any(|edge| board.road(edge).is_some() || board.ship(edge).is_some())
}

/// Turns the tile up as the top of the hidden stack (sea if the stack ran out), with a chip for a resource tile, and
/// pays the finder one card of that resource while the bank has one.
fn chart(game: &mut Game, tile: TileId, finder: Seat) -> Event {
    let drawn = game.uncharted.pop().unwrap_or(HiddenTile::Sea);
    let (kind, resource) = match drawn {
        HiddenTile::Sea => (TileKind::Sea, None),
        HiddenTile::Desert => (TileKind::Land, None),
        HiddenTile::Resource(resource) => (TileKind::Land, Some(resource)),
    };
    let number = resource.and_then(|_| game.uncharted_chips.pop());
    game.board.chart(tile, kind, resource, number);
    let harvest = resource.filter(|resource| pay_harvest(game, finder, *resource));
    Event::TileCharted {
        tile,
        kind,
        resource,
        number,
        finder,
        harvest,
    }
}

/// Moves one card from the bank to the finder; false when the bank is out of it.
fn pay_harvest(game: &mut Game, finder: Seat, resource: Resource) -> bool {
    game.move_resources(
        Holder::Bank,
        Holder::Seat(finder),
        ResourceCounts::single(resource, 1),
    )
    .is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::{CornerId, EdgeId, Scenario, TileId, TileKind};
    use crate::error::GameError;
    use crate::game::{GameSettings, RuleOptions, Ruleset};
    use crate::phase::Phase;
    use crate::record::GameRecord;
    use crate::resource::{Resource, ResourceCounts};
    use crate::rules::purchase::Purchase;
    use crate::rules::test_support::{give, new_game, put_settlement};

    fn misty_settings(seed: u64) -> GameSettings {
        GameSettings {
            seats: 3,
            points_to_win: 13,
            seed,
            rules: RuleOptions::default(),
            scenario: Scenario::MistyReach,
            ruleset: Ruleset::Classic,
        }
    }

    /// Misty Reach with no pieces, in `Main` for seat 0 and every hand empty.
    fn misty_main(seed: u64) -> Game {
        let mut game = Game::new(misty_settings(seed)).unwrap();
        game.phase = Phase::Main;
        game
    }

    fn kind_of(game: &Game, tile: TileId) -> TileKind {
        game.board.tile(tile).unwrap().kind
    }

    fn touches_mist(game: &Game, edge: EdgeId) -> bool {
        game.board
            .edge_touches(edge, |kind| kind == TileKind::Uncharted)
    }

    /// The way into the mist: `edge` lies between the uncharted `tile` and a tile of kind `other`; `corner` is one of
    /// its ends and `side` another edge at that corner along sea that touches no mist.
    struct Approach {
        edge: EdgeId,
        tile: TileId,
        corner: CornerId,
        side: Option<EdgeId>,
    }

    fn approach(game: &Game, other: TileKind) -> Approach {
        let board = &game.board;
        let mut found = None;
        for edge in board.edge_ids() {
            let tiles = board.edge_tiles(edge);
            let kinds: Vec<TileKind> = tiles.iter().map(|tile| kind_of(game, *tile)).collect();
            if kinds.len() != 2 || !kinds.contains(&TileKind::Uncharted) || !kinds.contains(&other)
            {
                continue;
            }
            let tile = tiles[kinds
                .iter()
                .position(|kind| *kind == TileKind::Uncharted)
                .unwrap()];
            for corner in board.edge(edge).unwrap().corners {
                let side = board
                    .corner(corner)
                    .unwrap()
                    .edges
                    .iter()
                    .copied()
                    .find(|side| {
                        *side != edge
                            && !touches_mist(game, *side)
                            && board.edge_touches(*side, |kind| kind == TileKind::Sea)
                    });
                let approach = Approach {
                    edge,
                    tile,
                    corner,
                    side,
                };
                if side.is_some() {
                    return approach;
                }
                found.get_or_insert(approach);
            }
        }
        found.unwrap()
    }

    /// Seat 0 builds a ship from its settlement onto the edge next to the mist, with `top` on the hidden stack.
    fn chart_by_ship(game: &mut Game, top: HiddenTile) -> (Approach, Vec<Event>) {
        let way = approach(game, TileKind::Sea);
        game.uncharted.push(top);
        game.uncharted_chips.push(9);
        put_settlement(game, 0, way.corner);
        give(game, 0, Purchase::Ship.cost());
        let events = game.apply(0, Action::BuildShip { edge: way.edge }).unwrap();
        (way, events)
    }

    fn charted(events: &[Event]) -> Vec<Event> {
        events
            .iter()
            .filter(|event| matches!(event, Event::TileCharted { .. }))
            .cloned()
            .collect()
    }

    #[test]
    fn a_ship_built_next_to_the_mist_charts_the_tile_and_gives_the_finder_one_card() {
        let mut game = misty_main(5);
        let stack_before = game.uncharted.len();
        let (way, events) = chart_by_ship(&mut game, HiddenTile::Resource(Resource::Ore));

        assert_eq!(
            charted(&events),
            vec![Event::TileCharted {
                tile: way.tile,
                kind: TileKind::Land,
                resource: Some(Resource::Ore),
                number: Some(9),
                finder: 0,
                harvest: Some(Resource::Ore),
            }]
        );
        let tile = game.board.tile(way.tile).unwrap();
        assert_eq!(
            (tile.kind, tile.resource, tile.number),
            (TileKind::Land, Some(Resource::Ore), Some(9))
        );
        assert_eq!(
            game.players[0].hand,
            ResourceCounts::single(Resource::Ore, 1)
        );
        assert_eq!(game.bank.get(Resource::Ore), 18);
        assert_eq!(game.uncharted.len(), stack_before);
        assert_eq!(usize::from(game.view(None).uncharted_left), stack_before);
    }

    #[test]
    fn a_ship_moved_next_to_the_mist_charts_the_tile_and_sea_gives_nothing() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Sea);
        let side = way.side.unwrap();
        game.uncharted.push(HiddenTile::Sea);
        let chips_before = game.uncharted_chips.clone();
        put_settlement(&mut game, 0, way.corner);
        game.board.set_ship(side, Some(0));

        let events = game
            .apply(
                0,
                Action::MoveShip {
                    from: side,
                    to: way.edge,
                },
            )
            .unwrap();

        assert_eq!(
            charted(&events),
            vec![Event::TileCharted {
                tile: way.tile,
                kind: TileKind::Sea,
                resource: None,
                number: None,
                finder: 0,
                harvest: None,
            }]
        );
        assert_eq!(kind_of(&game, way.tile), TileKind::Sea);
        assert!(game.players[0].hand.is_empty());
        assert_eq!(game.uncharted_chips, chips_before);
    }

    #[test]
    fn a_road_built_next_to_the_mist_charts_the_tile_and_a_desert_takes_no_chip() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Lode);
        game.uncharted.push(HiddenTile::Desert);
        let chips_before = game.uncharted_chips.clone();
        put_settlement(&mut game, 1, way.corner);
        game.current = 1;
        give(&mut game, 1, Purchase::Road.cost());

        let events = game.apply(1, Action::BuildRoad { edge: way.edge }).unwrap();

        assert_eq!(
            charted(&events),
            vec![Event::TileCharted {
                tile: way.tile,
                kind: TileKind::Land,
                resource: None,
                number: None,
                finder: 1,
                harvest: None,
            }]
        );
        assert!(game.players[1].hand.is_empty());
        assert_eq!(game.uncharted_chips, chips_before);
    }

    #[test]
    fn charting_land_next_to_a_ship_leaves_no_ship_on_an_edge_without_sea() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Lode);
        game.uncharted.push(HiddenTile::Resource(Resource::Wood));
        game.uncharted_chips.push(9);
        put_settlement(&mut game, 0, way.corner);
        give(&mut game, 0, Purchase::Ship.cost());
        let ships_before = game.players[0].ships_left;

        let events = game.apply(0, Action::BuildShip { edge: way.edge }).unwrap();

        assert_eq!(charted(&events).len(), 1);
        assert_eq!(
            events.last(),
            Some(&Event::ShipStranded {
                seat: 0,
                edge: way.edge
            })
        );
        assert_eq!(game.players[0].ships_left, ships_before);
        let stranded: Vec<EdgeId> = game
            .board
            .edge_ids()
            .filter(|edge| game.board.ship(*edge).is_some())
            .filter(|edge| !game.board.edge_touches(*edge, TileKind::carries_ships))
            .collect();
        assert_eq!(stranded, Vec::<EdgeId>::new());
    }

    #[test]
    fn a_ship_may_sail_along_the_mist_from_a_lode_coast() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Lode);
        put_settlement(&mut game, 0, way.corner);
        give(&mut game, 0, Purchase::Ship.cost());

        let events = game.apply(0, Action::BuildShip { edge: way.edge }).unwrap();

        assert_eq!(charted(&events).len(), 1);
    }

    #[test]
    fn an_empty_bank_gives_no_harvest_but_the_tile_still_takes_its_chip() {
        let mut without_clay = misty_main(5);
        without_clay.bank.set(Resource::Clay, 0);
        let (way, events_without_clay) =
            chart_by_ship(&mut without_clay, HiddenTile::Resource(Resource::Clay));

        let Event::TileCharted {
            harvest, number, ..
        } = charted(&events_without_clay)[0]
        else {
            unreachable!()
        };
        assert_eq!((harvest, number), (None, Some(9)));
        assert_eq!(without_clay.board.tile(way.tile).unwrap().number, Some(9));
        assert!(without_clay.players[0].hand.is_empty());
    }

    #[test]
    fn a_settlement_may_go_on_charted_land_but_not_on_the_mist() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Sea);
        let tile_corners = game.board.tile(way.tile).unwrap().corners;
        let near_start = game.board.corner(way.corner).unwrap().neighbors.clone();
        let site = tile_corners
            .into_iter()
            .find(|corner| {
                !game.board.touches_land(*corner)
                    && *corner != way.corner
                    && !near_start.contains(corner)
            })
            .unwrap();
        let ship_edge = game.board.corner(site).unwrap().edges[0];
        game.board.set_ship(ship_edge, Some(0));
        give(&mut game, 0, Purchase::Settlement.cost());
        assert_eq!(
            game.apply(0, Action::BuildSettlement { corner: site }),
            Err(GameError::InvalidLocation)
        );

        // The planted ship also charts its other mist tile; sea there keeps the ship afloat.
        game.uncharted.push(HiddenTile::Sea);
        chart_by_ship(&mut game, HiddenTile::Resource(Resource::Wheat));

        assert!(game.board.is_settlement_site(site));
        assert!(game
            .apply(0, Action::BuildSettlement { corner: site })
            .is_ok());
    }

    /// Plays `count` actions, each the legal action a fixed sequence picks.
    fn play(game: &mut Game, count: usize) {
        for step in 0..count {
            let seat = game.pending_seats()[0];
            let actions = game.legal_actions(seat);
            let action = actions[(step * 7919) % actions.len()].clone();
            game.apply(seat, action).unwrap();
        }
    }

    /// Everything a seat or spectator is shown, as text.
    fn shown(game: &Game) -> Vec<String> {
        let mut shown = vec![serde_json::to_string(&GameRecord::new(game).header).unwrap()];
        for viewer in [None, Some(0), Some(1), Some(2)] {
            shown.push(serde_json::to_string(&game.view(viewer)).unwrap());
            let seat = viewer.unwrap_or(0);
            shown.push(serde_json::to_string(&game.legal_actions(seat)).unwrap());
        }
        shown
    }

    #[test]
    fn no_view_legal_action_or_record_header_shows_the_hidden_stack() {
        let mut game = Game::new(misty_settings(11)).unwrap();
        play(&mut game, 120);
        let mut other = game.clone();
        other.uncharted = vec![HiddenTile::Resource(Resource::Ore); other.uncharted.len()];
        other.uncharted_chips = vec![12; other.uncharted_chips.len()];
        assert_ne!(other.uncharted, game.uncharted);

        assert_eq!(shown(&other), shown(&game));
        for viewer in [None, Some(0), Some(1), Some(2)] {
            let view = game.view(viewer);
            let uncharted = view
                .board
                .tiles()
                .iter()
                .filter(|tile| tile.kind == TileKind::Uncharted);
            for tile in uncharted {
                assert_eq!((tile.resource, tile.number), (None, None));
            }
            assert_eq!(view.uncharted_left, 12);
        }
    }

    #[test]
    fn the_same_seed_deals_the_same_hidden_stack_and_other_seeds_others() {
        let first = Game::new(misty_settings(21)).unwrap();
        let again = Game::new(misty_settings(21)).unwrap();
        assert_eq!(
            (&first.uncharted, &first.uncharted_chips),
            (&again.uncharted, &again.uncharted_chips)
        );
        assert_eq!(
            (first.uncharted.len(), first.uncharted_chips.len()),
            (12, 8)
        );
        let differs = (22..30).any(|seed| {
            let other = Game::new(misty_settings(seed)).unwrap();
            other.uncharted != first.uncharted
        });
        assert!(differs);
        let classic = new_game(3, 21);
        assert!(classic.uncharted.is_empty() && classic.uncharted_chips.is_empty());
    }

    #[test]
    fn a_ship_never_ends_up_on_an_edge_without_sea_after_charting() {
        let mut game = misty_main(5);
        let way = approach(&game, TileKind::Lode);
        game.uncharted.push(HiddenTile::Resource(Resource::Wood));
        game.uncharted_chips.push(9);
        put_settlement(&mut game, 0, way.corner);
        give(&mut game, 0, Purchase::Ship.cost());

        let built = game.apply(0, Action::BuildShip { edge: way.edge });

        // A ship needs sea on one side of its edge (ships-and-islands.md, Rules: Ships): either the build is refused or
        // the ship does not stay on an edge between the lode and the new land.
        let ship_on_land = game.board.ship(way.edge).is_some()
            && !game.board.edge_touches(way.edge, TileKind::carries_ships);
        assert!(
            built.is_err() || !ship_on_land,
            "ship left between {:?} and charted land",
            kind_of(&game, way.tile)
        );
    }
}
