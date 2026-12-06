use rand::seq::SliceRandom;
use rand::Rng;
use rand_chacha::ChaCha8Rng;

use crate::board::layout::{CellKind, FixedPort, LandPool, Ports, Terrain};
use crate::board::{
    topology, Board, BoardLayout, Corner, CornerId, Edge, IslandId, Port, Tile, TileId, TileKind,
};
use crate::coordinates::CubeCoordinates;
use crate::resource::Resource;

/// A board of `layout`: each pool's terrain and chips shuffled onto its cells (deserts anywhere) with no 6 or 8
/// touching, ports on the coast, robber on a desert.
pub(crate) fn generate(layout: &BoardLayout, rng: &mut ChaCha8Rng) -> Board {
    let mut cells = layout.cells();
    cells.sort_by_key(|cell| cell.coordinates);
    let coordinates: Vec<CubeCoordinates> = cells.iter().map(|cell| cell.coordinates).collect();
    let topology = topology::build(&coordinates);
    let pools: Vec<Option<usize>> = cells
        .iter()
        .map(|cell| match cell.kind {
            CellKind::Land { pool } => Some(pool),
            CellKind::Sea | CellKind::Uncharted => None,
        })
        .collect();
    let terrains = deal_terrain(layout.pools, &pools, rng);

    let mut tiles = Vec::with_capacity(topology.tiles.len());
    let mut robber = TileId(0);
    for (index, ((coordinates, corners), cell)) in topology
        .tiles
        .iter()
        .zip(topology.tile_corners.iter())
        .zip(&cells)
        .enumerate()
    {
        let terrain = terrains.get(index).copied().flatten();
        if terrain == Some(Terrain::Desert) {
            robber = TileId(index as u16);
        }
        let (kind, resource) = match terrain {
            Some(Terrain::Resource(resource)) => (TileKind::Land, Some(resource)),
            Some(Terrain::Desert) => (TileKind::Land, None),
            Some(Terrain::Lode) => (TileKind::Lode, None),
            None if cell.kind == CellKind::Uncharted => (TileKind::Uncharted, None),
            None => (TileKind::Sea, None),
        };
        tiles.push(Tile {
            coordinates: *coordinates,
            kind,
            resource,
            number: None,
            corners: *corners,
        });
    }
    deal_chips(&mut tiles, &terrains, &pools, layout.pools, rng);

    let mut corners = topology.corners;
    let mut edges = topology.edges;
    match layout.ports {
        Ports::Shuffled {
            generic,
            extra_specific,
        } => place_ports(&mut corners, &mut edges, generic, extra_specific, rng),
        Ports::Fixed(ports) => place_fixed_ports(&mut corners, &mut edges, &tiles, ports),
    }

    let mut board = Board {
        buildings: vec![None; corners.len()],
        roads: vec![None; edges.len()],
        ships: Vec::new(),
        tiles,
        corners,
        edges,
        robber,
        start_islands: None,
        corsair: None,
        walls: Vec::new(),
        watchfires: Vec::new(),
    };
    board.start_islands = start_islands(&board, &pools, layout.pools);
    board.corsair = layout
        .corsair
        .and_then(|(q, r)| board.tile_at(CubeCoordinates::from_qr(q, r)));
    board
}

/// Each pool's terrain shuffled onto its cells in tile order; `None` for sea.
fn deal_terrain(
    land_pools: &[LandPool],
    pools: &[Option<usize>],
    rng: &mut ChaCha8Rng,
) -> Vec<Option<Terrain>> {
    let mut terrains = vec![None; pools.len()];
    for (pool_index, pool) in land_pools.iter().enumerate() {
        let mut stack: Vec<Terrain> = pool
            .terrain
            .iter()
            .flat_map(|(terrain, count)| std::iter::repeat_n(*terrain, *count))
            .collect();
        stack.shuffle(rng);
        let mut remaining = stack.into_iter();
        for (slot, pool) in terrains.iter_mut().zip(pools) {
            if *pool == Some(pool_index) {
                *slot = remaining.next();
            }
        }
    }
    terrains
}

/// Each pool's chips shuffled onto its tiles that take one, dealt again until no 6 or 8 touches another (base
/// rules, variable setup). A retry shuffles the previous order again.
fn deal_chips(
    tiles: &mut [Tile],
    terrains: &[Option<Terrain>],
    pools: &[Option<usize>],
    land_pools: &[LandPool],
    rng: &mut ChaCha8Rng,
) {
    let mut stacks: Vec<Vec<u8>> = land_pools.iter().map(|pool| pool.chips.to_vec()).collect();
    loop {
        for (pool_index, stack) in stacks.iter_mut().enumerate() {
            stack.shuffle(rng);
            let mut remaining = stack.iter().copied();
            let dealt = tiles.iter_mut().zip(terrains).zip(pools);
            for ((tile, terrain), pool) in dealt {
                if *pool != Some(pool_index) {
                    continue;
                }
                tile.number = terrain
                    .filter(|terrain| terrain.takes_chip())
                    .and_then(|_| remaining.next());
            }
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

/// `None` when every pool is a start pool, so a board without sea keeps its stored form.
fn start_islands(
    board: &Board,
    pools: &[Option<usize>],
    land_pools: &[LandPool],
) -> Option<Vec<IslandId>> {
    if land_pools.iter().all(|pool| pool.start) {
        return None;
    }
    let is_start = |pool: &Option<usize>| {
        pool.and_then(|pool| land_pools.get(pool))
            .is_some_and(|pool| pool.start)
    };
    let mut islands: Vec<IslandId> = board
        .tile_ids()
        .zip(pools)
        .filter(|(_, pool)| is_start(pool))
        .filter_map(|(tile, _)| board.island_of(tile))
        .collect();
    islands.sort();
    islands.dedup();
    Some(islands)
}

/// Each port on the edge its tile shares with the neighbour on its side; corner `i` of a tile lies between
/// neighbours `i` and `i + 1`, so that edge joins corners `side - 1` and `side`.
fn place_fixed_ports(
    corners: &mut [Corner],
    edges: &mut [Edge],
    tiles: &[Tile],
    ports: &[FixedPort],
) {
    for fixed in ports {
        let coordinates = CubeCoordinates::from_qr(fixed.q, fixed.r);
        let Ok(tile) = tiles.binary_search_by(|tile| tile.coordinates.cmp(&coordinates)) else {
            continue;
        };
        let tile_corners = tiles[tile].corners;
        let ends = [
            tile_corners[(fixed.side + 5) % 6],
            tile_corners[fixed.side % 6],
        ];
        let Some(edge) = edge_joining(corners, ends) else {
            continue;
        };
        edges[edge].port = Some(fixed.port);
        for corner in ends {
            corners[usize::from(corner.0)].port = Some(fixed.port);
        }
    }
}

fn edge_joining(corners: &[Corner], [first, second]: [CornerId; 2]) -> Option<usize> {
    let corner = corners.get(usize::from(first.0))?;
    corner
        .neighbors
        .iter()
        .zip(&corner.edges)
        .find(|(neighbour, _)| **neighbour == second)
        .map(|(_, edge)| usize::from(edge.0))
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

/// `generic` 3:1 ports, one 2:1 port per resource and `extra_specific` 2:1 ports on shuffled coast edges with at
/// least one free coast edge between.
fn place_ports(
    corners: &mut [Corner],
    edges: &mut [Edge],
    generic: usize,
    extra_specific: usize,
    rng: &mut ChaCha8Rng,
) {
    let ring = coast_ring(corners, edges);
    let port_count = generic + Resource::ALL.len() + extra_specific;
    let extra_ports: Vec<Port> = (0..extra_specific)
        .map(|_| Port::Specific(Resource::ALL[rng.random_range(0..Resource::ALL.len())]))
        .collect();
    let mut ports: Vec<Port> = std::iter::repeat_n(Port::Generic, generic)
        .chain(Resource::ALL.into_iter().map(Port::Specific))
        .chain(extra_ports)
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
    use crate::board::{MISTY_REACH, OUTER_REEFS, SCATTERED_ISLES};

    const SIZES: [BoardSize; 2] = [BoardSize::Small, BoardSize::Large];

    fn board_of(size: BoardSize, seed: u64) -> Board {
        generate(size.layout(), &mut ChaCha8Rng::seed_from_u64(seed))
    }

    fn board_for(seed: u64) -> Board {
        board_of(BoardSize::Small, seed)
    }

    fn port_count(layout: &BoardLayout) -> usize {
        match layout.ports {
            Ports::Shuffled {
                generic,
                extra_specific,
            } => generic + Resource::ALL.len() + extra_specific,
            Ports::Fixed(ports) => ports.len(),
        }
    }

    fn terrain_of(tile: &Tile) -> Option<Terrain> {
        match (tile.kind, tile.resource) {
            (TileKind::Land, Some(resource)) => Some(Terrain::Resource(resource)),
            (TileKind::Land, None) => Some(Terrain::Desert),
            (TileKind::Lode, _) => Some(Terrain::Lode),
            _ => None,
        }
    }

    #[test]
    fn chips_and_terrain_are_exactly_the_layouts_set() {
        let layouts = [
            BoardSize::Small.layout(),
            BoardSize::Large.layout(),
            &OUTER_REEFS,
            &MISTY_REACH,
            &SCATTERED_ISLES,
        ];
        for layout in layouts {
            let board = generate(layout, &mut ChaCha8Rng::seed_from_u64(7));
            let mut chips: Vec<u8> = board
                .tiles()
                .iter()
                .filter_map(|tile| tile.number)
                .collect();
            chips.sort();
            let mut expected_chips: Vec<u8> = layout
                .pools
                .iter()
                .flat_map(|pool| pool.chips.iter().copied())
                .collect();
            expected_chips.sort();
            let count = |terrain: Terrain| {
                board
                    .tiles()
                    .iter()
                    .filter(|tile| terrain_of(tile) == Some(terrain))
                    .count()
            };
            let expected_count = |terrain: Terrain| -> usize {
                layout
                    .pools
                    .iter()
                    .flat_map(|pool| pool.terrain.iter())
                    .filter(|(pooled, _)| *pooled == terrain)
                    .map(|(_, count)| count)
                    .sum()
            };

            assert_eq!(chips, expected_chips, "{layout:?}");
            for (terrain, _) in layout.pools.iter().flat_map(|pool| pool.terrain.iter()) {
                assert_eq!(count(*terrain), expected_count(*terrain), "{terrain:?}");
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
                assert_eq!(port_edges.len(), port_count(size.layout()));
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

    fn island_size(board: &Board, island: IslandId) -> usize {
        board
            .tile_ids()
            .filter(|tile| board.island_of(*tile) == Some(island))
            .count()
    }

    /// What a scenario map must deal for every seed.
    struct MapSpec {
        name: &'static str,
        layout: &'static BoardLayout,
        tiles: usize,
        sea: usize,
        uncharted: usize,
        lodes: usize,
        deserts: usize,
        /// Sorted.
        island_sizes: &'static [usize],
        /// Sorted.
        start_island_sizes: &'static [usize],
        ports: usize,
        ports_on_start_islands: usize,
        /// Islands with a lode, by size, sorted.
        lode_island_sizes: &'static [usize],
        /// The corsair starts on a sea tile.
        corsair: bool,
    }

    const MAPS: [MapSpec; 3] = [
        MapSpec {
            name: "outer reefs",
            layout: &OUTER_REEFS,
            tiles: 99,
            sea: 71,
            uncharted: 0,
            lodes: 1,
            deserts: 1,
            island_sizes: &[2, 3, 3, 4, 16],
            start_island_sizes: &[16],
            ports: 8,
            ports_on_start_islands: 8,
            lode_island_sizes: &[4],
            corsair: true,
        },
        MapSpec {
            name: "misty reach",
            layout: &MISTY_REACH,
            tiles: 77,
            sea: 45,
            uncharted: 12,
            lodes: 1,
            deserts: 1,
            island_sizes: &[1, 19],
            start_island_sizes: &[19],
            ports: 9,
            ports_on_start_islands: 9,
            lode_island_sizes: &[1],
            corsair: false,
        },
        MapSpec {
            name: "scattered isles",
            layout: &SCATTERED_ISLES,
            tiles: 117,
            sea: 85,
            uncharted: 0,
            lodes: 2,
            deserts: 2,
            island_sizes: &[6, 6, 10, 10],
            start_island_sizes: &[10, 10],
            ports: 10,
            ports_on_start_islands: 8,
            lode_island_sizes: &[6, 6],
            corsair: true,
        },
    ];

    fn sizes_of(board: &Board, islands: impl Iterator<Item = IslandId>) -> Vec<usize> {
        let mut sizes: Vec<usize> = islands.map(|island| island_size(board, island)).collect();
        sizes.sort();
        sizes
    }

    /// The acceptance of the scenario maps: tile, sea, lode and desert counts, island and start island sizes, every
    /// land tile but the deserts with a chip and no red neighbours, the robber on a start island's desert, fixed
    /// ports on coast edges with no shared corner, and ids that fit `u16`.
    #[test]
    fn a_thousand_boards_of_each_scenario_map_meet_the_map() {
        for map in &MAPS {
            for seed in 0..1000 {
                let board = generate(map.layout, &mut ChaCha8Rng::seed_from_u64(seed));
                assert_map(&board, map, seed);
            }
        }
    }

    fn assert_map(board: &Board, map: &MapSpec, seed: u64) {
        let name = map.name;
        let kinds = |kind: TileKind| {
            board
                .tiles()
                .iter()
                .filter(|tile| tile.kind == kind)
                .count()
        };
        assert_eq!(board.tiles().len(), map.tiles, "{name} seed {seed}");
        assert_eq!(
            (
                kinds(TileKind::Sea),
                kinds(TileKind::Uncharted),
                kinds(TileKind::Lode)
            ),
            (map.sea, map.uncharted, map.lodes),
            "{name} seed {seed}"
        );
        for tile in board.tiles() {
            let expected_chip = tile.kind == TileKind::Lode || tile.resource.is_some();
            assert_eq!(tile.number.is_some(), expected_chip, "{name} seed {seed}");
            if !tile.kind.is_land() {
                assert_eq!(tile.resource, None, "{name} seed {seed}");
            }
        }
        let deserts = board
            .tiles()
            .iter()
            .filter(|tile| tile.kind == TileKind::Land && tile.resource.is_none())
            .count();
        assert_eq!(deserts, map.deserts, "{name} seed {seed}");

        let islands = board.islands();
        let start: Vec<IslandId> = islands
            .iter()
            .copied()
            .filter(|island| board.is_start_island(*island))
            .collect();
        assert_eq!(
            sizes_of(board, islands.iter().copied()),
            map.island_sizes,
            "{name} seed {seed}"
        );
        assert_eq!(
            sizes_of(board, start.iter().copied()),
            map.start_island_sizes,
            "{name} seed {seed}"
        );
        let lode_islands = board
            .tile_ids()
            .filter(|tile| board.tile(*tile).unwrap().kind == TileKind::Lode)
            .filter_map(|tile| board.island_of(tile));
        assert_eq!(
            sizes_of(board, lode_islands),
            map.lode_island_sizes,
            "{name} seed {seed}"
        );

        let corsair_tile = board.corsair().and_then(|tile| board.tile(tile));
        assert_eq!(corsair_tile.is_some(), map.corsair, "{name} seed {seed}");
        assert!(
            corsair_tile.is_none_or(|tile| tile.kind == TileKind::Sea),
            "{name} seed {seed}"
        );

        assert_red_numbers_apart(board, seed);
        let robber = board.tile(board.robber()).unwrap();
        assert_eq!(
            (robber.kind, robber.resource, robber.number),
            (TileKind::Land, None, None),
            "{name} seed {seed}"
        );
        let robber_island = board.island_of(board.robber()).unwrap();
        assert!(start.contains(&robber_island), "{name} seed {seed}");

        assert_fixed_ports(board, map, &start, seed);
        assert!(board.edges().len() <= usize::from(u16::MAX), "seed {seed}");
    }

    fn assert_fixed_ports(board: &Board, map: &MapSpec, start: &[IslandId], seed: u64) {
        let name = map.name;
        let port_edges: Vec<&Edge> = board
            .edges()
            .iter()
            .filter(|edge| edge.port.is_some())
            .collect();
        assert_eq!(port_edges.len(), map.ports, "{name} seed {seed}");
        assert_eq!(
            port_corners(board).len(),
            map.ports * 2,
            "{name} seed {seed}: two ports share a corner"
        );
        let mut on_start_islands = 0;
        for edge in port_edges {
            let [first, second] = edge.corners.map(|corner| board.corner(corner).unwrap());
            let shared: Vec<TileId> = first
                .tiles
                .iter()
                .copied()
                .filter(|tile| second.tiles.contains(tile))
                .collect();
            let land: Vec<TileId> = shared
                .iter()
                .copied()
                .filter(|tile| board.tile(*tile).unwrap().kind.is_land())
                .collect();
            assert_eq!(
                (shared.len(), land.len()),
                (2, 1),
                "{name} seed {seed}: a port off the coast"
            );
            if board
                .island_of(land[0])
                .is_some_and(|island| start.contains(&island))
            {
                on_start_islands += 1;
            }
            assert!(edge
                .corners
                .iter()
                .all(|corner| board.corner(*corner).unwrap().port == edge.port));
        }
        assert_eq!(
            on_start_islands, map.ports_on_start_islands,
            "{name} seed {seed}"
        );
    }

    #[test]
    fn a_board_without_sea_is_one_start_island() {
        let board = board_for(3);
        assert_eq!(board.islands(), vec![IslandId(0)]);
        assert!(board.is_start_island(IslandId(0)));
        assert!(board.tiles().iter().all(|tile| tile.kind == TileKind::Land));
    }
}
