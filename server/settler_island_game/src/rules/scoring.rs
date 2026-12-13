use crate::action::Action;
use crate::board::{Board, BuildingKind, CornerId, EdgeId, EdgeSet};
use crate::event::Event;
use crate::game::{DevelopmentCard, Game, PlayerState, Seat};
use crate::phase::Phase;
use crate::rules::improvements;
use crate::rules::islands::LANDFALL_POINTS;
use crate::tide::PEDLAR_POINTS;

const MIN_LONGEST_ROAD: u8 = 5;
/// Knights a player needs to hold the largest army.
pub const MIN_LARGEST_ARMY: u8 = 3;
const AWARD_POINTS: u8 = 2;
/// Port points the harbour master needs.
const MIN_HARBOUR_POINTS: u8 = 3;

/// Points everyone can see: buildings and awards, without hidden victory point cards.
pub(crate) fn public_points(game: &Game, seat: Seat) -> u8 {
    let buildings: u8 = game
        .board
        .buildings_of(seat)
        .map(|(_, building)| match building.kind {
            BuildingKind::Settlement => 1,
            BuildingKind::City => 2,
        })
        .sum();
    let awards = [game.longest_road, game.largest_army, game.harbour_master]
        .into_iter()
        .filter(|holder| *holder == Some(seat))
        .count() as u8;
    let player = game.players.get(usize::from(seat));
    let landfalls = player.map_or(0, |player| player.landfalls.len() as u8);
    let works = player.and_then(|player| player.city_works.as_ref());
    // Point cards are revealed when drawn, so they are public.
    let mode_points = works.map_or(0, |works| {
        works.keepers_marks + works.point_cards.len() as u8
    });
    let pedlar = game
        .tide
        .as_ref()
        .and_then(|tide| tide.pedlar)
        .filter(|pedlar| pedlar.seat == seat)
        .map_or(0, |_| PEDLAR_POINTS);
    buildings
        + awards * AWARD_POINTS
        + landfalls * LANDFALL_POINTS
        + improvements::landmark_points(game, seat)
        + mode_points
        + pedlar
}

/// Public points plus the seat's hidden victory point cards.
pub(crate) fn total_points(game: &Game, seat: Seat) -> u8 {
    let cards = game
        .players
        .get(usize::from(seat))
        .map_or(0, victory_point_cards);
    public_points(game, seat) + cards
}

fn victory_point_cards(player: &PlayerState) -> u8 {
    player
        .development_cards
        .iter()
        .chain(&player.new_development_cards)
        .filter(|card| **card == DevelopmentCard::VictoryPoint)
        .count() as u8
}

/// Runs after every accepted action: awards, then the win check for the seat whose turn it is. `routes_changed` is
/// false when the action left every road, ship and building where it was, so no trade route can have changed.
pub(crate) fn after_action(game: &mut Game, routes_changed: bool) -> Vec<Event> {
    if matches!(game.phase, Phase::Finished { .. }) {
        return Vec::new();
    }
    let mut events = if routes_changed {
        update_longest_road(game)
    } else {
        Vec::new()
    };
    events.extend(update_largest_army(game));
    events.extend(update_harbour_master(game));
    let seat = game.current;
    events.extend(check_winner(game, seat));
    events
}

/// Whether `action` can change a trade route: it places or moves a road or ship, or puts a building on an empty corner
/// (an opponent's settlement breaks a route, an own one lets roads and ships join). Upgrading to a city changes neither
/// the corner's owner nor whether it holds a building. No wildcard, so a new action needs a decision here.
pub(crate) fn changes_routes(action: &Action) -> bool {
    match action {
        Action::PlaceSettlement { .. }
        | Action::PlaceRoad { .. }
        | Action::BuildRoad { .. }
        | Action::BuildSettlement { .. }
        | Action::BuildShip { .. }
        | Action::MoveShip { .. }
        | Action::BuildWatchfire { .. }
        | Action::MoveWatchfire { .. }
        | Action::FloodCity { .. }
        | Action::PlayProgress { .. } => true,
        Action::RollDice
        | Action::EndTurn
        | Action::BuildCity { .. }
        | Action::MoveRobber { .. }
        | Action::Steal { .. }
        | Action::MoveCorsair { .. }
        | Action::ChooseLode { .. }
        | Action::Discard { .. }
        | Action::BankTrade { .. }
        | Action::OfferTrade { .. }
        | Action::AcceptTrade
        | Action::RejectTrade
        | Action::ConfirmTrade { .. }
        | Action::CancelTrade
        | Action::DiscardProgress { .. }
        | Action::ChooseProgressDeck { .. }
        | Action::BuyDevelopmentCard
        | Action::PlayKnight
        | Action::PlayRoadBuilding
        | Action::PlayYearOfPlenty { .. }
        | Action::PlayMonopoly { .. }
        | Action::RaiseTrack { .. }
        | Action::PlaceLandmark { .. }
        | Action::BuildWall { .. }
        | Action::RaiseWatchfire { .. }
        | Action::LightWatchfire { .. }
        | Action::ChaseRobber { .. } => false,
    }
}

fn update_longest_road(game: &mut Game) -> Vec<Event> {
    let lengths: Vec<u8> = (0..game.settings.seats)
        .map(|seat| route_length(&game.board, seat))
        .collect();
    let holder = award_holder(game.longest_road, &lengths, MIN_LONGEST_ROAD);
    if holder == game.longest_road {
        return Vec::new();
    }
    game.longest_road = holder;
    let length = holder.map_or(0, |seat| lengths[usize::from(seat)]);
    vec![Event::LongestRoadChanged { holder, length }]
}

/// One rule for every award: the holder keeps it while tied for the lead; otherwise it goes to the unique leader with at
/// least `minimum`, or to nobody while several seats tie for the lead (a broken road, a flooded port city).
fn award_holder(holder: Option<Seat>, counts: &[u8], minimum: u8) -> Option<Seat> {
    let most = counts.iter().copied().max().unwrap_or(0);
    if most < minimum {
        return None;
    }
    let leaders: Vec<Seat> = (0..counts.len() as Seat)
        .filter(|seat| counts[usize::from(*seat)] == most)
        .collect();
    if holder.is_some_and(|seat| leaders.contains(&seat)) {
        return holder;
    }
    match leaders.as_slice() {
        [leader] => Some(*leader),
        _ => None,
    }
}

fn update_largest_army(game: &mut Game) -> Vec<Event> {
    let knights: Vec<u8> = game
        .players
        .iter()
        .map(|player| player.knights_played)
        .collect();
    let holder = award_holder(game.largest_army, &knights, MIN_LARGEST_ARMY);
    if holder == game.largest_army {
        return Vec::new();
    }
    game.largest_army = holder;
    let knights = holder.map_or(0, |seat| knights[usize::from(seat)]);
    vec![Event::LargestArmyChanged { holder, knights }]
}

fn update_harbour_master(game: &mut Game) -> Vec<Event> {
    if !game.settings.rules.harbour_master {
        return Vec::new();
    }
    let ports: Vec<u8> = (0..game.settings.seats)
        .map(|seat| port_points(&game.board, seat))
        .collect();
    let holder = award_holder(game.harbour_master, &ports, MIN_HARBOUR_POINTS);
    if holder == game.harbour_master {
        return Vec::new();
    }
    game.harbour_master = holder;
    vec![Event::HarbourMasterChanged { seat: holder }]
}

/// A settlement on a port corner counts 1, a city 2.
fn port_points(board: &Board, seat: Seat) -> u8 {
    board
        .buildings_of(seat)
        .filter(|(corner, _)| {
            board
                .corner(*corner)
                .is_some_and(|data| data.port.is_some())
        })
        .map(|(_, building)| match building.kind {
            BuildingKind::Settlement => 1,
            BuildingKind::City => 2,
        })
        .sum()
}

/// A piece of a trade route.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Piece {
    Road,
    Ship,
}

/// Longest trail of the seat's roads and ships (the longest road on maps without sea): each piece used once, corners
/// may repeat, roads and ships switch only at an own building, never passing a corner that holds an opponent's
/// building.
pub(crate) fn route_length(board: &Board, seat: Seat) -> u8 {
    let network = Network::of(board, seat);
    let all_pieces = u8::try_from(network.pieces).unwrap_or(u8::MAX);
    // Every search removes the pieces it added, so one set serves all start corners.
    let mut used = EdgeSet::for_edges(network.pieces);
    let mut longest = 0;
    for corner in 0..network.corners.len() {
        // No trail is longer than all the seat's pieces.
        if longest >= all_pieces {
            break;
        }
        longest = longest.max(network.longest_trail_from(corner, None, &mut used));
    }
    longest
}

/// The seat's roads and ships as a small graph over the corners they touch, so the trail search reads no board.
struct Network {
    corners: Vec<NetworkCorner>,
    pieces: usize,
}

#[derive(Default)]
struct NetworkCorner {
    links: Vec<Link>,
    /// Holds a building, where roads and ships may join.
    switches: bool,
    /// Holds an opponent's building or watchfire, where a trail ends.
    blocks: bool,
}

/// A piece leaving a corner; `piece` numbers it within the network (an id for `EdgeSet`), `to` is the far corner.
#[derive(Clone, Copy)]
struct Link {
    piece: EdgeId,
    kind: Piece,
    to: usize,
}

impl Network {
    fn of(board: &Board, seat: Seat) -> Network {
        let mut network = Network {
            corners: Vec::new(),
            pieces: 0,
        };
        let mut local: Vec<Option<usize>> = vec![None; board.corners().len()];
        for (index, edge) in board.edges().iter().enumerate() {
            let id = EdgeId(index as u16);
            // A road wins over a ship on the same edge, as one piece.
            let kind = if board.road(id) == Some(seat) {
                Piece::Road
            } else if board.ship(id) == Some(seat) {
                Piece::Ship
            } else {
                continue;
            };
            let [first, second] = edge
                .corners
                .map(|corner| network.corner_index(board, seat, corner, &mut local));
            let piece = EdgeId(network.pieces as u16);
            network.pieces += 1;
            network.link(first, second, piece, kind);
            network.link(second, first, piece, kind);
        }
        network
    }

    fn link(&mut self, from: usize, to: usize, piece: EdgeId, kind: Piece) {
        if let Some(corner) = self.corners.get_mut(from) {
            corner.links.push(Link { piece, kind, to });
        }
    }

    fn corner_index(
        &mut self,
        board: &Board,
        seat: Seat,
        corner: CornerId,
        local: &mut [Option<usize>],
    ) -> usize {
        let slot = usize::from(corner.0);
        if let Some(index) = local.get(slot).copied().flatten() {
            return index;
        }
        self.corners.push(NetworkCorner {
            links: Vec::new(),
            switches: board.building(corner).is_some(),
            blocks: board.blocks_route(seat, corner),
        });
        let index = self.corners.len() - 1;
        if let Some(entry) = local.get_mut(slot) {
            *entry = Some(index);
        }
        index
    }

    /// `used` holds the pieces already on the trail, `arrived` the piece that reached `corner`; `used` is the same set
    /// again on return.
    fn longest_trail_from(&self, corner: usize, arrived: Option<Piece>, used: &mut EdgeSet) -> u8 {
        let Some(here) = self.corners.get(corner) else {
            return 0;
        };
        let mut longest = 0;
        for link in &here.links {
            if used.contains(link.piece) {
                continue;
            }
            if !here.switches && arrived.is_some_and(|arrived| arrived != link.kind) {
                continue;
            }
            let length = if self.corners.get(link.to).is_some_and(|far| far.blocks) {
                1
            } else {
                used.insert(link.piece);
                let rest = self.longest_trail_from(link.to, Some(link.kind), used);
                used.remove(link.piece);
                1 + rest
            };
            longest = longest.max(length);
        }
        longest
    }
}

/// Ends the game when `seat` reached the target during its own turn.
fn check_winner(game: &mut Game, seat: Seat) -> Vec<Event> {
    let points = total_points(game, seat);
    if points < game.settings.points_to_win {
        return Vec::new();
    }
    vec![
        Event::GameWon { seat, points },
        game.enter(Phase::Finished { winner: seat }),
    ]
}

#[cfg(test)]
mod tests {
    use proptest::prelude::*;

    use super::*;
    use crate::board::{Building, Scenario};
    use crate::coordinates::CubeCoordinates;
    use crate::game::{GameSettings, RuleOptions, Ruleset};
    use crate::rules::test_support::{
        coast_corner, land_edge, new_game, outer_reefs_main, put_road, put_settlement, put_ship,
        sea_edge, walk, wide_board,
    };
    use rand::{Rng, SeedableRng};
    use rand_chacha::ChaCha8Rng;

    /// A clean board (no pieces) in `Main` for seat 0.
    fn scoring_game() -> Game {
        let mut game = new_game(3, 7);
        game.phase = Phase::Main;
        game
    }

    fn ring(game: &Game, q: i32, r: i32) -> [CornerId; 6] {
        let coordinates = CubeCoordinates::from_qr(q, r);
        game.board
            .tiles()
            .iter()
            .find(|tile| tile.coordinates == coordinates)
            .unwrap()
            .corners
    }

    /// A simple path of `length` roads from `start`, stepping to the lowest corner not yet used or avoided.
    fn line(game: &Game, start: CornerId, length: usize, avoid: &[CornerId]) -> Vec<CornerId> {
        let mut path = vec![start];
        for _ in 0..length {
            let last = *path.last().unwrap();
            let next = game
                .board
                .corner(last)
                .unwrap()
                .neighbors
                .iter()
                .copied()
                .find(|corner| !path.contains(corner) && !avoid.contains(corner));
            path.push(next.unwrap());
        }
        path
    }

    fn put_path(game: &mut Game, seat: Seat, corners: &[CornerId]) {
        for pair in corners.windows(2) {
            put_road(game, seat, pair[0], pair[1]);
        }
    }

    fn put_city(game: &mut Game, seat: Seat, corner: CornerId) {
        let building = Building {
            seat,
            kind: BuildingKind::City,
        };
        game.board.set_building(corner, building);
    }

    fn closed(ring: [CornerId; 6]) -> Vec<CornerId> {
        let mut corners = ring.to_vec();
        corners.push(ring[0]);
        corners
    }

    fn longest_road_events(events: &[Event]) -> Vec<Event> {
        events
            .iter()
            .filter(|event| matches!(event, Event::LongestRoadChanged { .. }))
            .cloned()
            .collect()
    }

    #[test]
    fn branch_counts_the_longest_path_not_every_road() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        put_path(&mut game, 0, &center);
        let spur = line(&game, center[2], 3, &center);
        put_path(&mut game, 0, &spur);

        assert_eq!(route_length(&game.board, 0), 6);
    }

    #[test]
    fn cycle_with_a_tail_reuses_the_corner_where_the_tail_joins() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        put_path(&mut game, 0, &closed(center));
        assert_eq!(route_length(&game.board, 0), 6);

        let tail = line(&game, center[0], 1, &center);
        put_path(&mut game, 0, &tail);
        assert_eq!(route_length(&game.board, 0), 7);
    }

    #[test]
    fn two_rings_sharing_a_road_form_one_trail() {
        let mut game = scoring_game();
        let piece = closed(ring(&game, 0, 0));
        put_path(&mut game, 0, &piece);
        let piece = closed(ring(&game, 1, 0));
        put_path(&mut game, 0, &piece);

        assert_eq!(route_length(&game.board, 0), 11);
    }

    #[test]
    fn opponent_settlement_breaks_the_road_only_in_the_middle() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        put_path(&mut game, 0, &center);
        let events = after_action(&mut game, true);
        assert_eq!(
            longest_road_events(&events),
            vec![Event::LongestRoadChanged {
                holder: Some(0),
                length: 5
            }]
        );

        put_settlement(&mut game, 0, center[3]);
        put_settlement(&mut game, 1, center[0]);
        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(route_length(&game.board, 0), 5);

        put_settlement(&mut game, 1, center[2]);
        let events = after_action(&mut game, true);
        assert_eq!(route_length(&game.board, 0), 3);
        assert_eq!(
            longest_road_events(&events),
            vec![Event::LongestRoadChanged {
                holder: None,
                length: 0
            }]
        );
        assert_eq!(game.longest_road, None);
    }

    #[test]
    fn tie_keeps_the_holder_and_a_longer_road_takes_over() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        let far = ring(&game, 2, -2);
        put_path(&mut game, 0, &center);
        after_action(&mut game, true);
        put_path(&mut game, 1, &far);

        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.longest_road, Some(0));
        assert_eq!(public_points(&game, 0), 2);

        put_path(&mut game, 1, &[far[5], far[0]]);
        let events = after_action(&mut game, true);
        assert_eq!(
            events,
            vec![Event::LongestRoadChanged {
                holder: Some(1),
                length: 6
            }]
        );
        assert_eq!(public_points(&game, 0), 0);
        assert_eq!(public_points(&game, 1), 2);
    }

    #[test]
    fn broken_holder_with_a_tie_behind_leaves_nobody_then_a_unique_leader_takes_it() {
        let mut game = scoring_game();
        let first = ring(&game, 2, -2);
        let second = ring(&game, -2, 2);
        let center = ring(&game, 0, 0);
        let mut holder_road = center.to_vec();
        let avoid: Vec<CornerId> = first
            .iter()
            .chain(&second)
            .chain(&center)
            .copied()
            .collect();
        holder_road.extend(line(&game, center[5], 2, &avoid).into_iter().skip(1));
        put_path(&mut game, 0, &holder_road);
        put_path(&mut game, 1, &first);
        put_path(&mut game, 2, &second);
        after_action(&mut game, true);
        assert_eq!(game.longest_road, Some(0));
        assert_eq!(route_length(&game.board, 0), 7);

        put_settlement(&mut game, 1, holder_road[3]);
        let events = after_action(&mut game, true);
        assert_eq!(
            events,
            vec![Event::LongestRoadChanged {
                holder: None,
                length: 0
            }]
        );

        put_path(&mut game, 2, &[second[5], second[0]]);
        after_action(&mut game, true);
        assert_eq!(game.longest_road, Some(2));
    }

    #[test]
    fn broken_holder_still_tied_keeps_the_award() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        let far = ring(&game, 2, -2);
        put_path(&mut game, 0, &center);
        let piece = line(&game, center[5], 1, &center);
        put_path(&mut game, 0, &piece);
        after_action(&mut game, true);
        put_path(&mut game, 1, &far);
        put_settlement(&mut game, 1, center[1]);
        assert_eq!(route_length(&game.board, 0), 5);

        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.longest_road, Some(0));
    }

    #[test]
    fn trade_route_joins_roads_and_ships_only_at_an_own_building_and_breaks_at_an_opponent() {
        let mut game = outer_reefs_main(3, 5);
        let start = coast_corner(&game);
        let roads = walk(&game, start, 3, &[], land_edge(&game));
        let ships = walk(&game, start, 2, &roads[1..], sea_edge(&game));
        put_path(&mut game, 0, &roads);
        for pair in ships.windows(2) {
            put_ship(&mut game, 0, pair[0], pair[1]);
        }
        assert_eq!(route_length(&game.board, 0), 3);
        assert!(after_action(&mut game, true).is_empty());

        put_settlement(&mut game, 0, start);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::LongestRoadChanged {
                holder: Some(0),
                length: 5
            }]
        );
        assert_eq!(public_points(&game, 0), 1 + AWARD_POINTS);

        put_settlement(&mut game, 1, roads[2]);
        assert_eq!(route_length(&game.board, 0), 4);
        put_settlement(&mut game, 1, start);
        assert_eq!(route_length(&game.board, 0), 2);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::LongestRoadChanged {
                holder: None,
                length: 0
            }]
        );
    }

    #[test]
    fn largest_army_needs_three_and_strictly_more_to_take_over() {
        let mut game = scoring_game();
        game.players[1].knights_played = 2;
        assert!(after_action(&mut game, true).is_empty());

        game.players[1].knights_played = 3;
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::LargestArmyChanged {
                holder: Some(1),
                knights: 3
            }]
        );

        game.players[2].knights_played = 3;
        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.largest_army, Some(1));

        game.players[2].knights_played = 4;
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::LargestArmyChanged {
                holder: Some(2),
                knights: 4
            }]
        );
        assert_eq!(public_points(&game, 2), 2);
        assert_eq!(public_points(&game, 1), 0);
    }

    #[test]
    fn hidden_cards_count_only_for_the_own_view_and_win_only_on_own_turn() {
        let mut game = scoring_game();
        let center = ring(&game, 0, 0);
        for corner in [center[0], center[2], center[4]] {
            put_city(&mut game, 1, corner);
        }
        let piece = ring(&game, 2, -2)[0];
        put_settlement(&mut game, 1, piece);
        let piece = ring(&game, -2, 2)[0];
        put_settlement(&mut game, 1, piece);
        game.players[1].development_cards =
            vec![DevelopmentCard::VictoryPoint, DevelopmentCard::Knight];
        game.players[1].new_development_cards = vec![DevelopmentCard::VictoryPoint];

        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.view(Some(2)).players[1].points, 8);
        assert_eq!(game.view(None).players[1].points, 8);
        assert_eq!(game.view(Some(1)).players[1].points, 10);

        game.current = 1;
        assert_eq!(
            after_action(&mut game, true),
            vec![
                Event::GameWon {
                    seat: 1,
                    points: 10
                },
                Event::PhaseChanged {
                    phase: Phase::Finished { winner: 1 }
                },
            ]
        );
    }

    #[test]
    fn award_gained_by_the_action_counts_for_the_win() {
        let mut game = scoring_game();
        let far = ring(&game, 2, -2);
        for corner in [far[0], far[2], far[4]] {
            put_city(&mut game, 0, corner);
        }
        let piece = ring(&game, -2, 2)[0];
        put_settlement(&mut game, 0, piece);
        let piece = ring(&game, 0, 2)[0];
        put_settlement(&mut game, 0, piece);
        let piece = ring(&game, 0, 0);
        put_path(&mut game, 0, &piece);

        let events = after_action(&mut game, true);
        assert!(events.contains(&Event::GameWon {
            seat: 0,
            points: 10
        }));
        assert_eq!(game.phase, Phase::Finished { winner: 0 });
    }

    /// The plain search over the whole board from every corner, as it was before the search ran on the seat's network.
    fn full_route_length(board: &Board, seat: Seat) -> u8 {
        let mut used = EdgeSet::for_edges(board.edges().len());
        board
            .corner_ids()
            .map(|corner| full_trail_from(board, seat, corner, None, &mut used))
            .max()
            .unwrap_or(0)
    }

    fn full_trail_from(
        board: &Board,
        seat: Seat,
        corner: CornerId,
        arrived: Option<Piece>,
        used: &mut EdgeSet,
    ) -> u8 {
        let switches = board.building(corner).is_some();
        let mut longest = 0;
        for edge in &board.corner(corner).unwrap().edges {
            let Some((piece, next)) = next_piece(board, seat, corner, *edge, used) else {
                continue;
            };
            if !switches && arrived.is_some_and(|arrived| arrived != piece) {
                continue;
            }
            let length = if blocks(board, seat, next) {
                1
            } else {
                used.insert(*edge);
                let rest = full_trail_from(board, seat, next, Some(piece), used);
                used.remove(*edge);
                1 + rest
            };
            longest = longest.max(length);
        }
        longest
    }

    fn next_piece(
        board: &Board,
        seat: Seat,
        corner: CornerId,
        edge: EdgeId,
        used: &EdgeSet,
    ) -> Option<(Piece, CornerId)> {
        if used.contains(edge) {
            return None;
        }
        let piece = if board.road(edge) == Some(seat) {
            Piece::Road
        } else if board.ship(edge) == Some(seat) {
            Piece::Ship
        } else {
            return None;
        };
        Some((piece, board.edge(edge)?.other_end(corner)?))
    }

    fn blocks(board: &Board, seat: Seat, corner: CornerId) -> bool {
        board.blocks_route(seat, corner)
    }

    /// Everything a trade route reads: each edge's road and ship, each corner's building owner.
    type RoutePieces = (Vec<(Option<Seat>, Option<Seat>)>, Vec<Option<Seat>>);

    fn route_pieces(board: &Board) -> RoutePieces {
        let edges = (0..board.edges().len() as u16)
            .map(EdgeId)
            .map(|edge| (board.road(edge), board.ship(edge)))
            .collect();
        let owners = board
            .corner_ids()
            .map(|corner| board.building(corner).map(|building| building.seat))
            .collect();
        (edges, owners)
    }

    /// Random play on one map: after every action each seat's route equals the full search, the award equals the one
    /// recomputed from those lengths, and an action that skips the recompute left every route piece in place.
    fn check_routes_in_random_game(scenario: Scenario, seats: u8, seed: u64, actions: usize) {
        let mut game = Game::new(GameSettings {
            seats,
            points_to_win: scenario.points_to_win(),
            seed,
            rules: RuleOptions::default(),
            scenario,
            ruleset: Ruleset::Classic,
        })
        .unwrap();
        let mut rng = ChaCha8Rng::seed_from_u64(seed);
        let mut holder = None;
        let mut lengths = vec![0; usize::from(seats)];
        for step in 0..actions {
            let pending = game.pending_seats();
            if game.is_finished() || pending.is_empty() {
                return;
            }
            let seat = pending[rng.random_range(0..pending.len())];
            let legal = game.legal_actions(seat);
            let action = legal[rng.random_range(0..legal.len())].clone();
            let before = route_pieces(&game.board);
            let recompute = changes_routes(&action);
            game.apply(seat, action.clone()).unwrap();

            let place = || format!("{scenario:?} seats {seats} seed {seed} step {step} {action:?}");
            // Unchanged pieces give unchanged lengths, so the full search runs only after a recompute.
            if !recompute {
                assert!(route_pieces(&game.board) == before, "{}", place());
            } else {
                lengths = (0..seats)
                    .map(|seat| full_route_length(&game.board, seat))
                    .collect();
                for seat in 0..seats {
                    let length = route_length(&game.board, seat);
                    assert_eq!(
                        length,
                        lengths[usize::from(seat)],
                        "{} seat {seat}",
                        place()
                    );
                }
            }
            holder = award_holder(holder, &lengths, MIN_LONGEST_ROAD);
            assert_eq!(game.longest_road, holder, "{}", place());
        }
    }

    #[test]
    fn routes_and_the_longest_road_match_the_full_search_in_random_games_on_every_map() {
        let maps = [
            (Scenario::Classic, 3),
            (Scenario::Classic, 4),
            (Scenario::Classic, 5),
            (Scenario::Classic, 6),
            (Scenario::OuterReefs, 3),
            (Scenario::OuterReefs, 4),
            (Scenario::MistyReach, 3),
            (Scenario::MistyReach, 4),
            (Scenario::ScatteredIsles, 3),
            (Scenario::ScatteredIsles, 4),
        ];
        for (scenario, seats) in maps {
            for seed in 0..2 {
                check_routes_in_random_game(scenario, seats, seed, 1500);
            }
        }
    }

    /// Brute force: the largest road subset that is one connected trail once every opponent-held corner is split into
    /// one dead end per road (Euler: at most two odd corners).
    fn brute_force_length(board: &Board, seat: Seat) -> u8 {
        let roads: Vec<EdgeId> = board
            .edge_ids()
            .filter(|edge| board.road(*edge) == Some(seat))
            .collect();
        let ends = |edge: EdgeId| -> [(CornerId, Option<EdgeId>); 2] {
            board.edge(edge).unwrap().corners.map(|corner| {
                let split = blocks(board, seat, corner).then_some(edge);
                (corner, split)
            })
        };
        (0u32..1 << roads.len())
            .filter_map(|mask| {
                let chosen: Vec<EdgeId> = (0..roads.len())
                    .filter(|bit| mask & (1 << bit) != 0)
                    .map(|bit| roads[bit])
                    .collect();
                is_trail(&chosen, ends).then_some(chosen.len() as u8)
            })
            .max()
            .unwrap_or(0)
    }

    fn is_trail(
        chosen: &[EdgeId],
        ends: impl Fn(EdgeId) -> [(CornerId, Option<EdgeId>); 2],
    ) -> bool {
        let mut vertices: Vec<(CornerId, Option<EdgeId>)> =
            chosen.iter().flat_map(|edge| ends(*edge)).collect();
        vertices.sort();
        let odd = vertices
            .chunk_by(PartialEq::eq)
            .filter(|group| group.len() % 2 == 1)
            .count();
        vertices.dedup();
        let mut reached: Vec<(CornerId, Option<EdgeId>)> =
            vertices.first().copied().into_iter().collect();
        // Each pass grows the reached set by at least one road while the chosen roads are connected.
        for _ in chosen {
            let touching: Vec<(CornerId, Option<EdgeId>)> = chosen
                .iter()
                .map(|edge| ends(*edge))
                .filter(|pair| pair.iter().any(|vertex| reached.contains(vertex)))
                .flatten()
                .collect();
            reached.extend(touching);
            reached.sort();
            reached.dedup();
        }
        odd <= 2 && reached.len() == vertices.len()
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(256))]

        #[test]
        fn road_length_matches_brute_force(
            start in 0usize..54,
            steps in proptest::collection::vec((any::<usize>(), any::<usize>()), 1..11),
            blockers in proptest::collection::vec(any::<usize>(), 0..3),
        ) {
            let mut game = scoring_game();
            random_network(&mut game.board, CornerId(start as u16), &steps, &blockers);

            prop_assert_eq!(route_length(&game.board, 0), brute_force_length(&game.board, 0));
        }

        /// Roads beyond edge id 127, which no 128-bit mask can hold.
        #[test]
        fn road_length_matches_brute_force_on_edge_ids_past_127(
            start in 128usize..155,
            steps in proptest::collection::vec((any::<usize>(), any::<usize>()), 1..11),
            blockers in proptest::collection::vec(any::<usize>(), 0..3),
        ) {
            let mut board = wide_board(3);
            prop_assert_eq!(board.edges().len(), 155);
            let first_road = EdgeId(start as u16);
            board.set_road(first_road, 0);
            let start = board.edges()[start].corners[0];
            random_network(&mut board, start, &steps, &blockers);


            prop_assert_eq!(route_length(&board, 0), brute_force_length(&board, 0));
        }
    }

    /// Seat 0 roads grown from `start` along chosen edges, then seat 1 settlements on chosen corners of the network.
    fn random_network(
        board: &mut Board,
        start: CornerId,
        steps: &[(usize, usize)],
        blockers: &[usize],
    ) {
        let mut touched = vec![start];
        for (corner_choice, edge_choice) in steps {
            let corner = touched[corner_choice % touched.len()];
            let edges = &board.corner(corner).unwrap().edges;
            let edge = edges[edge_choice % edges.len()];
            board.set_road(edge, 0);
            for next in board.edge(edge).unwrap().corners {
                if !touched.contains(&next) {
                    touched.push(next);
                }
            }
        }
        for choice in blockers {
            let building = Building {
                seat: 1,
                kind: BuildingKind::Settlement,
            };
            board.set_building(touched[choice % touched.len()], building);
        }
    }
    fn port_corners(game: &Game) -> Vec<CornerId> {
        game.board
            .corner_ids()
            .filter(|corner| {
                game.board
                    .corner(*corner)
                    .is_some_and(|data| data.port.is_some())
            })
            .collect()
    }

    fn harbour_game() -> Game {
        let mut game = scoring_game();
        game.settings.rules.harbour_master = true;
        game
    }

    #[test]
    fn harbour_master_goes_to_three_port_points_and_a_tie_does_not_move_it() {
        let mut game = harbour_game();
        let ports = port_corners(&game);
        put_settlement(&mut game, 0, ports[0]);
        put_settlement(&mut game, 0, ports[2]);
        assert!(after_action(&mut game, true).is_empty());

        put_settlement(&mut game, 0, ports[4]);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::HarbourMasterChanged { seat: Some(0) }]
        );
        assert_eq!(public_points(&game, 0), 3 + 2);
        assert_eq!(game.view(Some(0)).harbour_master, Some(0));

        put_settlement(&mut game, 1, ports[6]);
        put_settlement(&mut game, 1, ports[8]);
        put_settlement(&mut game, 1, ports[10]);
        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.harbour_master, Some(0));

        put_city(&mut game, 1, ports[6]);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::HarbourMasterChanged { seat: Some(1) }]
        );
        assert_eq!(public_points(&game, 0), 3);
    }

    #[test]
    fn a_harbour_master_overtaken_by_tied_seats_goes_to_nobody_until_one_leads() {
        let mut game = harbour_game();
        let ports = port_corners(&game);
        put_city(&mut game, 0, ports[0]);
        put_settlement(&mut game, 0, ports[2]);
        game.harbour_master = Some(0);
        // A flood can lift two seats above the holder in one action.
        for (seat, first, second) in [(1, ports[4], ports[6]), (2, ports[8], ports[10])] {
            put_city(&mut game, seat, first);
            put_city(&mut game, seat, second);
        }
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::HarbourMasterChanged { seat: None }]
        );

        put_settlement(&mut game, 2, ports[12]);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::HarbourMasterChanged { seat: Some(2) }]
        );
    }

    #[test]
    fn a_city_on_a_port_counts_two() {
        let mut game = harbour_game();
        let ports = port_corners(&game);
        put_city(&mut game, 0, ports[0]);
        assert!(after_action(&mut game, true).is_empty());
        put_settlement(&mut game, 0, ports[2]);
        assert_eq!(
            after_action(&mut game, true),
            vec![Event::HarbourMasterChanged { seat: Some(0) }]
        );
    }

    #[test]
    fn harbour_master_is_never_awarded_with_the_option_off() {
        let mut game = scoring_game();
        let ports = port_corners(&game);
        for corner in [ports[0], ports[2], ports[4]] {
            put_settlement(&mut game, 0, corner);
        }
        assert!(after_action(&mut game, true).is_empty());
        assert_eq!(game.harbour_master, None);
        assert_eq!(public_points(&game, 0), 3);
    }
}
