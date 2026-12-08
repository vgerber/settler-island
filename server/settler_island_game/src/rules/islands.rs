use crate::board::CornerId;
use crate::event::Event;
use crate::game::{Game, Seat};

/// Public points per landfall marker.
pub(crate) const LANDFALL_POINTS: u8 = 2;

/// After a bought settlement on `corner`: the seat's first building on an island earns its landfall. Setup settlements
/// never pass here, so the islands a seat started on never earn one.
pub(crate) fn earn_landfall(game: &mut Game, seat: Seat, corner: CornerId) -> Option<Event> {
    let board = &game.board;
    let island = board.island_at(corner)?;
    let settled_before = board
        .buildings_of(seat)
        .any(|(other, _)| other != corner && board.island_at(other) == Some(island));
    let player = game.player_mut(seat).ok()?;
    if settled_before || player.landfalls.contains(&island) {
        return None;
    }
    player.landfalls.push(island);
    Some(Event::LandfallEarned { seat, island })
}

#[cfg(test)]
mod tests {
    use std::collections::VecDeque;

    use super::*;
    use crate::action::Action;
    use crate::error::GameError;
    use crate::rules::purchase::Purchase;
    use crate::rules::scoring::public_points;
    use crate::rules::test_support::{
        coast_corner, give, outer_reefs_main, put_settlement, put_ship, sea_edge,
    };

    /// The shortest path along sea edges from `start` to a free settlement site on another island.
    fn sea_path_to_another_island(game: &Game, start: CornerId) -> Vec<CornerId> {
        let board = &game.board;
        let home = board.island_at(start);
        let mut previous = vec![None; board.corners().len()];
        let mut queue = VecDeque::from([start]);
        while let Some(corner) = queue.pop_front() {
            let elsewhere = board
                .island_at(corner)
                .is_some_and(|island| Some(island) != home);
            if elsewhere && board.is_settlement_site(corner) {
                let mut path = vec![corner];
                while let Some(before) = previous[usize::from(path[0].0)] {
                    path.insert(0, before);
                }
                return path;
            }
            for edge in &board.corner(corner).unwrap().edges {
                let next = board.edge(*edge).unwrap().other_end(corner).unwrap();
                let index = usize::from(next.0);
                if sea_edge(game)(*edge) && next != start && previous[index].is_none() {
                    previous[index] = Some(corner);
                    queue.push_back(next);
                }
            }
        }
        panic!("no other island reachable from {start:?}");
    }

    #[test]
    fn a_settlement_at_the_end_of_a_ship_route_on_another_island_earns_landfall_once() {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        put_settlement(&mut game, 0, start);
        let path = sea_path_to_another_island(&game, start);
        let end = *path.last().unwrap();
        let island = game.board.island_at(end).unwrap();
        give(&mut game, 0, Purchase::Settlement.cost());
        assert_eq!(
            game.clone()
                .apply(0, Action::BuildSettlement { corner: end }),
            Err(GameError::NotConnected)
        );
        for pair in path.windows(2) {
            put_ship(&mut game, 0, pair[0], pair[1]);
        }

        let events = game
            .apply(0, Action::BuildSettlement { corner: end })
            .unwrap();

        assert!(events.contains(&Event::LandfallEarned { seat: 0, island }));
        assert_eq!(game.players[0].landfalls, vec![island]);
        assert_eq!(public_points(&game, 0), 1 + 1 + LANDFALL_POINTS);
        assert_eq!(game.view(None).players[0].landfalls, vec![island]);

        let second_site = game
            .board
            .corner_ids()
            .find(|corner| {
                game.board.island_at(*corner) == Some(island)
                    && game.board.is_settlement_site(*corner)
            })
            .unwrap();
        put_settlement(&mut game, 0, second_site);
        assert_eq!(earn_landfall(&mut game, 0, second_site), None);
        put_settlement(&mut game, 1, second_site);
        assert_eq!(
            earn_landfall(&mut game, 1, second_site),
            Some(Event::LandfallEarned { seat: 1, island })
        );
        assert_eq!(public_points(&game, 1), 1 + LANDFALL_POINTS);
    }

    #[test]
    fn a_settlement_on_an_island_the_seat_already_holds_earns_nothing() {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        put_settlement(&mut game, 0, start);
        let other = game
            .board
            .corner_ids()
            .find(|corner| {
                game.board.island_at(*corner) == game.board.island_at(start)
                    && game.board.is_settlement_site(*corner)
            })
            .unwrap();
        put_settlement(&mut game, 0, other);

        assert_eq!(earn_landfall(&mut game, 0, other), None);
        assert!(game.players[0].landfalls.is_empty());
    }
}
