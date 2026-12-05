use rand::seq::SliceRandom;
use rand::Rng;
use rand_chacha::ChaCha8Rng;

use crate::board::{topology, Board, BoardLayout, Corner, Edge, Port, Tile, TileId};
use crate::resource::Resource;

/// A board of `layout`: shuffled terrain (deserts anywhere), shuffled chips with no 6 or 8 touching, ports on the
/// coast, robber on a desert.
pub(crate) fn generate(layout: &BoardLayout, rng: &mut ChaCha8Rng) -> Board {
    let topology = topology::build(layout.rows);

    let mut terrains: Vec<Option<Resource>> = layout
        .terrain
        .iter()
        .flat_map(|(terrain, count)| std::iter::repeat_n(*terrain, *count))
        .collect();
    terrains.shuffle(rng);

    let mut tiles = Vec::with_capacity(topology.tiles.len());
    let mut robber = TileId(0);
    for (index, (coordinates, corners)) in topology
        .tiles
        .iter()
        .zip(topology.tile_corners.iter())
        .enumerate()
    {
        let resource = terrains.get(index).copied().flatten();
        if resource.is_none() {
            robber = TileId(index as u16);
        }
        tiles.push(Tile {
            coordinates: *coordinates,
            resource,
            number: None,
            corners: *corners,
        });
    }
    deal_chips(&mut tiles, layout.chips, rng);

    let mut corners = topology.corners;
    let mut edges = topology.edges;
    place_ports(&mut corners, &mut edges, layout, rng);

    Board {
        buildings: vec![None; corners.len()],
        roads: vec![None; edges.len()],
        tiles,
        corners,
        edges,
        robber,
    }
}

/// Shuffled chips on every land tile, dealt again until no 6 or 8 touches another (base rules, variable setup).
fn deal_chips(tiles: &mut [Tile], chips: &[u8], rng: &mut ChaCha8Rng) {
    let mut chips = chips.to_vec();
    loop {
        chips.shuffle(rng);
        let mut remaining = chips.iter().copied();
        for tile in tiles.iter_mut() {
            tile.number = tile.resource.and_then(|_| remaining.next());
        }
        if !red_numbers_touch(tiles) {
            return;
        }
    }
}

fn red_numbers_touch(tiles: &[Tile]) -> bool {
    let red: Vec<&Tile> = tiles
        .iter()
        .filter(|tile| matches!(tile.number, Some(6 | 8)))
        .collect();
    red.iter().enumerate().any(|(index, first)| {
        red[index + 1..]
            .iter()
            .any(|second| first.coordinates.distance(&second.coordinates) == 1)
    })
}

/// Coast edges (one land tile on both corners) in order around the island.
fn coast_ring(corners: &[Corner], edges: &[Edge]) -> Vec<usize> {
    let on_coast = |edge: &Edge| {
        let [first, second] = edge.corners;
        let first_tiles = &corners[usize::from(first.0)].tiles;
        let second_tiles = &corners[usize::from(second.0)].tiles;
        first_tiles
            .iter()
            .filter(|tile| second_tiles.contains(tile))
            .count()
            == 1
    };
    let coast: Vec<usize> = (0..edges.len())
        .filter(|index| on_coast(&edges[*index]))
        .collect();
    let shares_corner = |first: usize, second: usize| {
        edges[first]
            .corners
            .iter()
            .any(|corner| edges[second].corners.contains(corner))
    };

    let mut ring = vec![coast[0]];
    while ring.len() < coast.len() {
        let last = ring[ring.len() - 1];
        let next = coast
            .iter()
            .copied()
            .find(|candidate| !ring.contains(candidate) && shares_corner(last, *candidate));
        match next {
            Some(edge) => ring.push(edge),
            None => break,
        }
    }
    ring
}

/// The layout's ports on shuffled coast edges with at least one free coast edge between.
fn place_ports(
    corners: &mut [Corner],
    edges: &mut [Edge],
    layout: &BoardLayout,
    rng: &mut ChaCha8Rng,
) {
    let ring = coast_ring(corners, edges);
    let port_count = layout.port_count();
    let extra_specific: Vec<Port> = (0..layout.extra_specific_ports)
        .map(|_| Port::Specific(Resource::ALL[rng.random_range(0..Resource::ALL.len())]))
        .collect();
    let mut ports: Vec<Port> = std::iter::repeat_n(Port::Generic, layout.generic_ports)
        .chain(Resource::ALL.into_iter().map(Port::Specific))
        .chain(extra_specific)
        .collect();
    ports.shuffle(rng);

    // Every port is followed by one free edge; the leftover free edges go to random gaps.
    let mut gaps = vec![1usize; port_count];
    for _ in 0..ring.len().saturating_sub(port_count * 2) {
        gaps[rng.random_range(0..port_count)] += 1;
    }
    let mut position = rng.random_range(0..ring.len());
    for (port, gap) in ports.into_iter().zip(gaps) {
        let edge = &mut edges[ring[position % ring.len()]];
        edge.port = Some(port);
        for corner in edge.corners {
            corners[usize::from(corner.0)].port = Some(port);
        }
        position += 1 + gap;
    }
}

#[cfg(test)]
mod tests {
    use rand::SeedableRng;

    use super::*;
    use crate::board::layout::BoardSize;
    use crate::board::CornerId;

    const SIZES: [BoardSize; 2] = [BoardSize::Small, BoardSize::Large];

    fn board_of(size: BoardSize, seed: u64) -> Board {
        generate(size.layout(), &mut ChaCha8Rng::seed_from_u64(seed))
    }

    fn board_for(seed: u64) -> Board {
        board_of(BoardSize::Small, seed)
    }

    #[test]
    fn chips_and_terrain_are_exactly_the_layouts_set() {
        for size in SIZES {
            let layout = size.layout();
            let board = board_of(size, 7);
            let mut chips: Vec<u8> = board
                .tiles()
                .iter()
                .filter_map(|tile| tile.number)
                .collect();
            chips.sort();
            let count = |resource: Option<Resource>| {
                board
                    .tiles()
                    .iter()
                    .filter(|tile| tile.resource == resource)
                    .count()
            };

            assert_eq!(chips, layout.chips.to_vec(), "{size:?}");
            for (terrain, expected) in layout.terrain {
                assert_eq!(count(*terrain), *expected, "{size:?}");
            }
        }
    }

    #[test]
    fn port_edges_name_exactly_the_port_corners() {
        for size in SIZES {
            for seed in 0..50 {
                let board = board_of(size, seed);
                let port_edges: Vec<&Edge> = board
                    .edges()
                    .iter()
                    .filter(|edge| edge.port.is_some())
                    .collect();
                assert_eq!(port_edges.len(), size.layout().port_count());
                let mut from_edges: Vec<CornerId> = Vec::new();
                for edge in &port_edges {
                    for corner in edge.corners {
                        assert_eq!(
                            board.corner(corner).and_then(|corner| corner.port),
                            edge.port
                        );
                        from_edges.push(corner);
                    }
                }
                from_edges.sort();
                let from_corners: Vec<CornerId> =
                    port_corners(&board).into_iter().map(|(id, _)| id).collect();
                assert_eq!(from_edges, from_corners, "{size:?} seed {seed}");
            }
        }
    }

    fn assert_red_numbers_apart(board: &Board, seed: u64) {
        let red: Vec<&Tile> = board
            .tiles()
            .iter()
            .filter(|tile| matches!(tile.number, Some(6 | 8)))
            .collect();
        for (index, first) in red.iter().enumerate() {
            for second in &red[index + 1..] {
                assert!(
                    first.coordinates.distance(&second.coordinates) > 1,
                    "seed {seed}: a 6 or 8 touches another"
                );
            }
        }
    }

    #[test]
    fn red_numbers_never_touch() {
        for seed in 0..300 {
            assert_red_numbers_apart(&board_for(seed), seed);
        }
    }

    #[test]
    fn robber_starts_on_the_desert_which_has_no_chip() {
        for seed in 0..20 {
            let board = board_for(seed);
            let desert = board.tile(board.robber());

            assert_eq!(desert.map(|tile| tile.resource), Some(None));
            assert_eq!(desert.and_then(|tile| tile.number), None);
        }
    }

    #[test]
    fn same_seed_same_board_different_seed_different_board() {
        assert_eq!(board_for(42), board_for(42));
        assert_ne!(board_for(42), board_for(43));
    }

    #[test]
    fn desert_is_not_always_in_the_centre() {
        let desert_positions: Vec<TileId> = (0..20).map(|seed| board_for(seed).robber()).collect();

        assert!(desert_positions
            .iter()
            .any(|position| *position != desert_positions[0]));
    }

    fn port_corners(board: &Board) -> Vec<(CornerId, Port)> {
        board
            .corner_ids()
            .filter_map(|id| Some((id, board.corner(id)?.port?)))
            .collect()
    }

    /// Two corners per port; twice as many distinct corners as ports also means no two ports share a corner.
    fn assert_ports_on_the_coast(board: &Board, generic: usize, seed: u64) -> Vec<usize> {
        let corners = port_corners(board);
        let count = |wanted: Port| corners.iter().filter(|(_, port)| *port == wanted).count();

        assert_eq!(count(Port::Generic), generic * 2, "seed {seed}");
        for (corner, _) in &corners {
            assert!(
                board.corner(*corner).unwrap().tiles.len() < 3,
                "seed {seed}"
            );
        }
        Resource::ALL
            .into_iter()
            .map(|resource| count(Port::Specific(resource)) / 2)
            .collect()
    }

    #[test]
    fn nine_ports_of_the_right_kinds_on_the_coast() {
        for seed in 0..50 {
            let board = board_for(seed);
            assert_eq!(port_corners(&board).len(), 18, "seed {seed}");
            let specific = assert_ports_on_the_coast(&board, 4, seed);
            assert_eq!(specific, vec![1; 5], "seed {seed}");
        }
    }

    #[test]
    fn both_corners_of_a_port_are_joined_by_a_coast_edge() {
        for size in SIZES {
            for seed in 0..50 {
                let board = board_of(size, seed);
                let joined = |corner: CornerId, port: Port| {
                    board
                        .corner(corner)
                        .unwrap()
                        .neighbors
                        .iter()
                        .any(|other| board.corner(*other).unwrap().port == Some(port))
                };

                for (corner, port) in port_corners(&board) {
                    assert!(joined(corner, port), "seed {seed} corner {corner:?}");
                }
            }
        }
    }

    #[test]
    fn ports_vary_with_the_seed() {
        assert_ne!(port_corners(&board_for(1)), port_corners(&board_for(2)));
    }

    /// The acceptance of the large island: 30 tiles in rows 3-4-5-6-5-4-3, 2 deserts, 28 chips with no red
    /// neighbours, 11 coastal ports (5 generic, at least one 2:1 per resource, one extra), robber on a desert.
    #[test]
    fn a_thousand_large_boards_meet_the_layout() {
        let mut extra_resources = Vec::new();
        for seed in 0..1000 {
            let board = board_of(BoardSize::Large, seed);
            let mut rows: Vec<(i32, usize)> = Vec::new();
            for tile in board.tiles() {
                match rows.iter_mut().find(|(r, _)| *r == tile.coordinates.r) {
                    Some((_, count)) => *count += 1,
                    None => rows.push((tile.coordinates.r, 1)),
                }
            }
            rows.sort();
            let row_lengths: Vec<usize> = rows.iter().map(|(_, count)| *count).collect();
            assert_eq!(row_lengths, vec![3, 4, 5, 6, 5, 4, 3], "seed {seed}");
            let deserts = board
                .tiles()
                .iter()
                .filter(|tile| tile.resource.is_none())
                .count();
            assert_eq!(deserts, 2, "seed {seed}");
            let chips = board
                .tiles()
                .iter()
                .filter(|tile| tile.number.is_some())
                .count();
            assert_eq!(chips, 28, "seed {seed}");
            assert_red_numbers_apart(&board, seed);
            assert_eq!(port_corners(&board).len(), 22, "seed {seed}");
            let specific = assert_ports_on_the_coast(&board, 5, seed);
            assert_eq!(specific.iter().sum::<usize>(), 6, "seed {seed}");
            assert!(specific.iter().all(|count| *count >= 1), "seed {seed}");
            extra_resources.push(specific.iter().position(|count| *count == 2));
            let robber = board.tile(board.robber()).unwrap();
            assert_eq!(
                (robber.resource, robber.number),
                (None, None),
                "seed {seed}"
            );
            assert!(
                board.corners().len() <= usize::from(u16::MAX),
                "seed {seed}"
            );
            assert!(board.edges().len() <= usize::from(u16::MAX), "seed {seed}");
        }
        extra_resources.sort();
        extra_resources.dedup();
        assert_eq!(extra_resources.len(), 5, "the seed picks every resource");
    }
}
