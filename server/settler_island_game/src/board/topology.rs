use crate::board::{Corner, CornerId, Edge, EdgeId, TileId};
use crate::coordinates::CubeCoordinates;

/// The board geometry without terrain: tiles, corners and edges with dense ids ordered by coordinates.
pub(crate) struct Topology {
    pub tiles: Vec<CubeCoordinates>,
    pub tile_corners: Vec<[CornerId; 6]>,
    pub corners: Vec<Corner>,
    pub edges: Vec<Edge>,
}

/// A corner is identified by the three hexes (land or sea) that meet there, sorted.
type CornerKey = [CubeCoordinates; 3];

/// Builds the board geometry of `cells`, land and sea alike; tile ids follow the sorted coordinates.
pub(crate) fn build(cells: &[CubeCoordinates]) -> Topology {
    let mut tiles = cells.to_vec();
    tiles.sort();
    tiles.dedup();
    let corner_keys = corner_keys(&tiles);
    let tile_corners: Vec<[CornerId; 6]> = tiles
        .iter()
        .map(|tile| tile_corner_keys(tile).map(|key| position_of(&corner_keys, &key)))
        .collect();
    let edge_pairs = edge_pairs(&tile_corners);

    let mut corners: Vec<Corner> = corner_keys
        .iter()
        .map(|key| Corner {
            tiles: touching_tiles(&tiles, key),
            neighbors: Vec::new(),
            edges: Vec::new(),
            port: None,
        })
        .collect();
    for (index, [first, second]) in edge_pairs.iter().enumerate() {
        let edge = EdgeId(index as u16);
        corners[usize::from(first.0)].edges.push(edge);
        corners[usize::from(first.0)].neighbors.push(*second);
        corners[usize::from(second.0)].edges.push(edge);
        corners[usize::from(second.0)].neighbors.push(*first);
    }

    let edges = edge_pairs
        .into_iter()
        .map(|corners| Edge {
            corners,
            port: None,
        })
        .collect();
    Topology {
        tiles,
        tile_corners,
        corners,
        edges,
    }
}

fn tile_corner_keys(tile: &CubeCoordinates) -> [CornerKey; 6] {
    let neighbors = tile.neighbors();
    std::array::from_fn(|index| {
        let mut key = [*tile, neighbors[index], neighbors[(index + 1) % 6]];
        key.sort();
        key
    })
}

fn corner_keys(tiles: &[CubeCoordinates]) -> Vec<CornerKey> {
    let mut keys: Vec<CornerKey> = tiles.iter().flat_map(tile_corner_keys).collect();
    keys.sort();
    keys.dedup();
    keys
}

/// Index of `key` in the sorted `keys`; `key` is always present because both come from the same tiles.
fn position_of(keys: &[CornerKey], key: &CornerKey) -> CornerId {
    CornerId(keys.partition_point(|candidate| candidate < key) as u16)
}

fn edge_pairs(tile_corners: &[[CornerId; 6]]) -> Vec<[CornerId; 2]> {
    let mut pairs: Vec<[CornerId; 2]> = tile_corners
        .iter()
        .flat_map(|corners| {
            (0..6).map(move |index| {
                let mut pair = [corners[index], corners[(index + 1) % 6]];
                pair.sort();
                pair
            })
        })
        .collect();
    pairs.sort();
    pairs.dedup();
    pairs
}

fn touching_tiles(tiles: &[CubeCoordinates], key: &CornerKey) -> Vec<TileId> {
    key.iter()
        .filter_map(|coordinates| tiles.binary_search(coordinates).ok())
        .map(|index| TileId(index as u16))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    use crate::board::BoardSize;

    fn tiles_of(size: BoardSize) -> Vec<CubeCoordinates> {
        size.layout()
            .cells()
            .iter()
            .map(|cell| cell.coordinates)
            .collect()
    }

    fn small_tiles() -> Vec<CubeCoordinates> {
        tiles_of(BoardSize::Small)
    }

    #[test]
    fn small_rows_are_the_hexagon_of_radius_two() {
        let topology = build(&small_tiles());

        assert_eq!(topology.tiles.len(), 19);
        assert!(topology
            .tiles
            .iter()
            .all(|tile| CubeCoordinates::ORIGIN.distance(tile) <= 2));
    }

    #[test]
    fn large_rows_have_30_tiles_80_corners_109_edges_and_38_coast_edges() {
        let topology = build(&tiles_of(BoardSize::Large));
        let coast = topology
            .edges
            .iter()
            .filter(|edge| {
                let [first, second] = edge.corners;
                let second_tiles = &topology.corners[usize::from(second.0)].tiles;
                topology.corners[usize::from(first.0)]
                    .tiles
                    .iter()
                    .filter(|tile| second_tiles.contains(tile))
                    .count()
                    == 1
            })
            .count();
        let land_neighbours = |tile: &CubeCoordinates| {
            topology
                .tiles
                .iter()
                .filter(|other| tile.distance(other) == 1)
                .count()
        };

        assert_eq!(topology.tiles.len(), 30);
        assert_eq!(topology.corners.len(), 80);
        assert_eq!(topology.edges.len(), 109);
        assert_eq!(coast, 38);
        // No gaps: 6 shape corners with 3 land neighbours, 10 side tiles with 4, 14 inner tiles with 6.
        let mut counts = [0; 7];
        for tile in &topology.tiles {
            counts[land_neighbours(tile)] += 1;
        }
        assert_eq!(counts, [0, 0, 0, 6, 10, 0, 14]);
    }

    #[test]
    fn base_island_has_19_tiles_54_corners_72_edges() {
        let topology = build(&small_tiles());

        assert_eq!(topology.tiles.len(), 19);
        assert_eq!(topology.corners.len(), 54);
        assert_eq!(topology.edges.len(), 72);
    }

    #[test]
    fn corner_degrees_match_a_hexagonal_island() {
        let topology = build(&small_tiles());
        let count_with = |tile_count: usize, neighbor_count: usize| {
            topology
                .corners
                .iter()
                .filter(|corner| corner.tiles.len() == tile_count)
                .inspect(|corner| assert_eq!(corner.neighbors.len(), neighbor_count))
                .count()
        };

        assert_eq!(count_with(3, 3), 24);
        assert_eq!(count_with(2, 3), 12);
        assert_eq!(count_with(1, 2), 18);
    }

    #[test]
    fn tile_corners_are_distinct_and_list_the_tile() {
        let topology = build(&small_tiles());

        for (tile_index, corners) in topology.tile_corners.iter().enumerate() {
            let mut sorted = corners.to_vec();
            sorted.sort();
            sorted.dedup();
            assert_eq!(sorted.len(), 6);
            for corner in corners {
                let tiles = &topology.corners[usize::from(corner.0)].tiles;
                assert!(tiles.contains(&TileId(tile_index as u16)));
            }
        }
    }

    #[test]
    fn edges_join_neighboring_corners() {
        let topology = build(&small_tiles());

        for (index, edge) in topology.edges.iter().enumerate() {
            let [first, second] = edge.corners;
            let first_corner = &topology.corners[usize::from(first.0)];
            assert!(first_corner.neighbors.contains(&second));
            assert!(first_corner.edges.contains(&EdgeId(index as u16)));
        }
    }
}
