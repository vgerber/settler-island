mod edge_set;
mod generator;
mod layout;
mod topology;

use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::coordinates::CubeCoordinates;
use crate::game::Seat;
use crate::resource::Resource;
use crate::tide::Watchfire;

pub(crate) use edge_set::EdgeSet;
pub(crate) use generator::generate;
#[cfg(test)]
pub(crate) use layout::NO_MIST;
pub(crate) use layout::{BoardLayout, HiddenPool};
pub use layout::{BoardSize, Scenario};
#[cfg(test)]
pub(crate) use layout::{
    LandPool, Ports, Shape, Terrain, MISTY_REACH, OUTER_REEFS, SCATTERED_ISLES,
};

#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
pub struct TileId(pub u16);

#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
pub struct CornerId(pub u16);

#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
pub struct EdgeId(pub u16);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum Port {
    /// Trades 3:1 for any resource.
    Generic,
    /// Trades 2:1 for this resource.
    Specific(Resource),
}

/// An island: a connected group of land tiles, named by its lowest tile id.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
pub struct IslandId(pub u16);

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum TileKind {
    /// A resource tile, or the desert when it has no resource.
    #[default]
    Land,
    /// Produces nothing, never holds the robber or a number chip.
    Sea,
    /// Land whose owners choose the resource it yields.
    Lode,
    /// A face-down mist tile: what it is stays in the game's hidden stack until a road or ship charts it.
    Uncharted,
}

impl TileKind {
    /// Land and lode tiles form islands and hold settlements and the robber.
    pub fn is_land(self) -> bool {
        matches!(self, TileKind::Land | TileKind::Lode)
    }

    /// Ships sail along sea and along the mist, which counts as sea until it is charted.
    pub fn carries_ships(self) -> bool {
        matches!(self, TileKind::Sea | TileKind::Uncharted)
    }
}

/// What an uncharted tile turns out to be; lodes are never hidden, so charting never needs a choice.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum HiddenTile {
    Sea,
    Desert,
    Resource(Resource),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct Tile {
    pub coordinates: CubeCoordinates,
    /// Absent means land: boards without sea leave it out, so their stored form is unchanged. The schema calls it
    /// optional so generated clients also leave it out (null) for land.
    #[serde(default, skip_serializing_if = "is_plain_land")]
    #[schemars(with = "Option<TileKind>")]
    pub kind: TileKind,
    /// `None` on land is the desert.
    pub resource: Option<Resource>,
    pub number: Option<u8>,
    /// Corners going around the tile; corner `i` lies between neighbour `i` and `i + 1`.
    pub corners: [CornerId; 6],
}

fn is_plain_land(kind: &TileKind) -> bool {
    *kind == TileKind::Land
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct Corner {
    /// Tiles touching this corner (1 to 3), land or sea.
    pub tiles: Vec<TileId>,
    pub neighbors: Vec<CornerId>,
    pub edges: Vec<EdgeId>,
    pub port: Option<Port>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct Edge {
    pub corners: [CornerId; 2],
    /// The port this coast edge holds; both its corners trade at that port.
    #[serde(default)]
    pub port: Option<Port>,
}

impl Edge {
    /// The corner at the other end, or `None` when `corner` is not an end of this edge.
    pub fn other_end(&self, corner: CornerId) -> Option<CornerId> {
        let [first, second] = self.corners;
        if corner == first {
            return Some(second);
        }
        (corner == second).then_some(first)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum BuildingKind {
    Settlement,
    City,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct Building {
    pub seat: Seat,
    pub kind: BuildingKind,
}

/// The layout plus the pieces on it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct Board {
    tiles: Vec<Tile>,
    corners: Vec<Corner>,
    edges: Vec<Edge>,
    buildings: Vec<Option<Building>>,
    roads: Vec<Option<Seat>>,
    /// Ships per edge; empty until the first ship, so boards without ships keep their stored form. The schema calls it
    /// optional so generated clients also leave it out (null) when there are none.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    #[schemars(with = "Option<Vec<Option<Seat>>>")]
    ships: Vec<Option<Seat>>,
    robber: TileId,
    /// The islands that take setup settlements; `None` (maps without sea, one island) means every island.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    start_islands: Option<Vec<IslandId>>,
    /// The sea tile of the corsair on maps that have one; it blocks ships on the tile's six edges.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    corsair: Option<TileId>,
    /// Tide and Watchfires: a wall per city corner; empty until the first wall, like `ships`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    #[schemars(with = "Option<Vec<bool>>")]
    walls: Vec<bool>,
    /// Tide and Watchfires: the watchfire per corner; empty until the first one, like `ships`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    #[schemars(with = "Option<Vec<Option<Watchfire>>>")]
    watchfires: Vec<Option<Watchfire>>,
}

impl Board {
    pub fn tiles(&self) -> &[Tile] {
        &self.tiles
    }

    pub fn corners(&self) -> &[Corner] {
        &self.corners
    }

    pub fn edges(&self) -> &[Edge] {
        &self.edges
    }

    pub fn tile(&self, id: TileId) -> Option<&Tile> {
        self.tiles.get(usize::from(id.0))
    }

    pub fn corner(&self, id: CornerId) -> Option<&Corner> {
        self.corners.get(usize::from(id.0))
    }

    pub fn edge(&self, id: EdgeId) -> Option<&Edge> {
        self.edges.get(usize::from(id.0))
    }

    /// The tile at `coordinates`; tiles are ordered by coordinates.
    pub fn tile_at(&self, coordinates: CubeCoordinates) -> Option<TileId> {
        let index = self
            .tiles
            .binary_search_by(|tile| tile.coordinates.cmp(&coordinates))
            .ok()?;
        Some(TileId(index as u16))
    }

    /// The island of a land tile; `None` for sea and unknown tiles.
    pub fn island_of(&self, id: TileId) -> Option<IslandId> {
        let land = |tile: TileId| self.tile(tile).is_some_and(|tile| tile.kind.is_land());
        if !land(id) {
            return None;
        }
        let mut found = vec![id];
        let mut index = 0;
        while let Some(tile) = found.get(index).and_then(|tile| self.tile(*tile)) {
            let neighbours = tile
                .coordinates
                .neighbors()
                .into_iter()
                .filter_map(|coordinates| self.tile_at(coordinates))
                .filter(|neighbour| land(*neighbour));
            for neighbour in neighbours {
                if !found.contains(&neighbour) {
                    found.push(neighbour);
                }
            }
            index += 1;
        }
        found.into_iter().min().map(|tile| IslandId(tile.0))
    }

    /// Every island, in id order.
    pub fn islands(&self) -> Vec<IslandId> {
        let mut islands: Vec<IslandId> = self
            .tile_ids()
            .filter_map(|tile| self.island_of(tile))
            .collect();
        islands.sort();
        islands.dedup();
        islands
    }

    pub fn is_start_island(&self, island: IslandId) -> bool {
        self.start_islands
            .as_ref()
            .is_none_or(|start| start.contains(&island))
    }

    /// The corner touches a land tile.
    pub fn touches_land(&self, id: CornerId) -> bool {
        self.land_tiles_at(id).next().is_some()
    }

    /// The corner touches a land tile of a start island.
    pub fn touches_start_island(&self, id: CornerId) -> bool {
        let Some(start) = &self.start_islands else {
            return self.touches_land(id);
        };
        self.land_tiles_at(id)
            .filter_map(|tile| self.island_of(tile))
            .any(|island| start.contains(&island))
    }

    fn land_tiles_at(&self, id: CornerId) -> impl Iterator<Item = TileId> + '_ {
        self.corner(id)
            .map(|corner| corner.tiles.as_slice())
            .unwrap_or_default()
            .iter()
            .copied()
            .filter(|tile| self.tile(*tile).is_some_and(|tile| tile.kind.is_land()))
    }

    pub fn building(&self, id: CornerId) -> Option<Building> {
        self.buildings.get(usize::from(id.0)).copied().flatten()
    }

    /// Whether a wall stands on the city at `id`.
    pub fn wall(&self, id: CornerId) -> bool {
        self.walls.get(usize::from(id.0)).copied().unwrap_or(false)
    }

    pub fn watchfire(&self, id: CornerId) -> Option<Watchfire> {
        self.watchfires.get(usize::from(id.0)).copied().flatten()
    }

    /// Every watchfire with its corner, in corner order.
    pub fn watchfires(&self) -> impl Iterator<Item = (CornerId, Watchfire)> + '_ {
        self.watchfires
            .iter()
            .enumerate()
            .filter_map(|(index, watchfire)| Some((CornerId(index as u16), (*watchfire)?)))
    }

    /// An opponent's building or watchfire on the corner ends the seat's roads and ships there.
    pub fn blocks_route(&self, seat: Seat, id: CornerId) -> bool {
        let rival_building = self
            .building(id)
            .is_some_and(|building| building.seat != seat);
        let rival_watchfire = self
            .watchfire(id)
            .is_some_and(|watchfire| watchfire.seat != seat);
        rival_building || rival_watchfire
    }

    /// The corner holds neither a building nor a watchfire.
    pub fn is_empty_corner(&self, id: CornerId) -> bool {
        self.corner(id).is_some() && self.building(id).is_none() && self.watchfire(id).is_none()
    }

    /// The corner exists, touches land, is empty and no neighbouring corner holds a building (the distance rule).
    pub fn is_settlement_site(&self, id: CornerId) -> bool {
        let Some(location) = self.corner(id) else {
            return false;
        };
        self.touches_land(id)
            && self.is_empty_corner(id)
            && location
                .neighbors
                .iter()
                .all(|neighbor| self.building(*neighbor).is_none())
    }

    /// The seat's buildings with their corners, in corner order.
    pub fn buildings_of(&self, seat: Seat) -> impl Iterator<Item = (CornerId, Building)> + '_ {
        self.corner_ids().filter_map(move |corner| {
            let building = self.building(corner)?;
            (building.seat == seat).then_some((corner, building))
        })
    }

    /// The corner exists and one of its edges holds a road of `seat`.
    pub fn touches_road(&self, seat: Seat, id: CornerId) -> bool {
        self.corner(id).is_some_and(|location| {
            location
                .edges
                .iter()
                .any(|edge| self.road(*edge) == Some(seat))
        })
    }

    pub fn road(&self, id: EdgeId) -> Option<Seat> {
        self.roads.get(usize::from(id.0)).copied().flatten()
    }

    pub fn ship(&self, id: EdgeId) -> Option<Seat> {
        self.ships.get(usize::from(id.0)).copied().flatten()
    }

    /// The corner exists and one of its edges, other than `except`, holds a ship of `seat`.
    pub fn touches_ship(&self, seat: Seat, id: CornerId, except: Option<EdgeId>) -> bool {
        self.corner(id).is_some_and(|location| {
            location
                .edges
                .iter()
                .any(|edge| Some(*edge) != except && self.ship(*edge) == Some(seat))
        })
    }

    /// The tiles on both sides of an edge; one for an edge on the rim of the map.
    pub fn edge_tiles(&self, id: EdgeId) -> Vec<TileId> {
        let Some([first, second]) = self.edge(id).map(|edge| edge.corners) else {
            return Vec::new();
        };
        let (Some(first), Some(second)) = (self.corner(first), self.corner(second)) else {
            return Vec::new();
        };
        first
            .tiles
            .iter()
            .copied()
            .filter(|tile| second.tiles.contains(tile))
            .collect()
    }

    /// At least one side of the edge is a tile whose kind passes `wanted`.
    pub fn edge_touches(&self, id: EdgeId, wanted: impl Fn(TileKind) -> bool) -> bool {
        self.edge_tiles(id)
            .into_iter()
            .any(|tile| self.tile(tile).is_some_and(|tile| wanted(tile.kind)))
    }

    /// Ships need sea tiles: maps without them play with roads only.
    pub fn has_sea(&self) -> bool {
        self.tiles.iter().any(|tile| tile.kind == TileKind::Sea)
    }

    /// The island a corner lies on; land tiles sharing a corner always share an island.
    pub fn island_at(&self, id: CornerId) -> Option<IslandId> {
        let tile = self.land_tiles_at(id).next()?;
        self.island_of(tile)
    }

    pub fn robber(&self) -> TileId {
        self.robber
    }

    pub fn corsair(&self) -> Option<TileId> {
        self.corsair
    }

    /// The six edges around a tile, edge `i` between its corners `i` and `i + 1`; empty for an unknown tile.
    pub fn tile_edges(&self, id: TileId) -> Vec<EdgeId> {
        let Some(tile) = self.tile(id) else {
            return Vec::new();
        };
        let corners = tile.corners;
        corners
            .iter()
            .zip(corners.iter().cycle().skip(1))
            .filter_map(|(first, second)| {
                let location = self.corner(*first)?;
                location.edges.iter().copied().find(|edge| {
                    self.edge(*edge).and_then(|edge| edge.other_end(*first)) == Some(*second)
                })
            })
            .collect()
    }

    pub fn tile_ids(&self) -> impl Iterator<Item = TileId> + '_ {
        (0..self.tiles.len()).map(|index| TileId(index as u16))
    }

    pub fn corner_ids(&self) -> impl Iterator<Item = CornerId> + '_ {
        (0..self.corners.len()).map(|index| CornerId(index as u16))
    }

    pub fn edge_ids(&self) -> impl Iterator<Item = EdgeId> + '_ {
        (0..self.edges.len()).map(|index| EdgeId(index as u16))
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn set_building(&mut self, id: CornerId, building: Building) {
        if let Some(slot) = self.buildings.get_mut(usize::from(id.0)) {
            *slot = Some(building);
        }
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn remove_building(&mut self, id: CornerId) {
        if let Some(slot) = self.buildings.get_mut(usize::from(id.0)) {
            *slot = None;
        }
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn set_wall(&mut self, id: CornerId, wall: bool) {
        if self.walls.is_empty() {
            self.walls = vec![false; self.corners.len()];
        }
        if let Some(slot) = self.walls.get_mut(usize::from(id.0)) {
            *slot = wall;
        }
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn set_watchfire(&mut self, id: CornerId, watchfire: Option<Watchfire>) {
        if self.watchfires.is_empty() {
            self.watchfires = vec![None; self.corners.len()];
        }
        if let Some(slot) = self.watchfires.get_mut(usize::from(id.0)) {
            *slot = watchfire;
        }
    }

    /// Changes every watchfire in place.
    pub(crate) fn update_watchfires(&mut self, change: impl Fn(&mut Watchfire)) {
        self.watchfires.iter_mut().flatten().for_each(change);
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn set_road(&mut self, id: EdgeId, seat: Seat) {
        if let Some(slot) = self.roads.get_mut(usize::from(id.0)) {
            *slot = Some(seat);
        }
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn remove_road(&mut self, id: EdgeId) {
        if let Some(slot) = self.roads.get_mut(usize::from(id.0)) {
            *slot = None;
        }
    }

    /// Callers validate `id` first; an unknown id changes nothing.
    pub(crate) fn set_ship(&mut self, id: EdgeId, seat: Option<Seat>) {
        if self.ships.is_empty() {
            self.ships = vec![None; self.edges.len()];
        }
        if let Some(slot) = self.ships.get_mut(usize::from(id.0)) {
            *slot = seat;
        }
    }

    /// Turns an uncharted tile face up; callers pass an uncharted tile.
    pub(crate) fn chart(
        &mut self,
        id: TileId,
        kind: TileKind,
        resource: Option<Resource>,
        number: Option<u8>,
    ) {
        if let Some(tile) = self.tiles.get_mut(usize::from(id.0)) {
            tile.kind = kind;
            tile.resource = resource;
            tile.number = number;
        }
    }

    /// Exchanges the number chips of two tiles.
    pub(crate) fn swap_numbers(&mut self, first: TileId, second: TileId) {
        let numbers = (
            self.tile(first).map(|tile| tile.number),
            self.tile(second).map(|tile| tile.number),
        );
        let (Some(first_number), Some(second_number)) = numbers else {
            return;
        };
        if let Some(tile) = self.tiles.get_mut(usize::from(first.0)) {
            tile.number = second_number;
        }
        if let Some(tile) = self.tiles.get_mut(usize::from(second.0)) {
            tile.number = first_number;
        }
    }

    pub(crate) fn set_robber(&mut self, id: TileId) {
        self.robber = id;
    }

    pub(crate) fn set_corsair(&mut self, id: TileId) {
        self.corsair = Some(id);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rules::test_support::{new_game, put_road, put_settlement};

    #[test]
    fn other_end_returns_the_far_corner_only_for_an_end() {
        let game = new_game(3, 7);
        let edge = &game.board.edges()[0];
        let [first, second] = edge.corners;
        assert_eq!(edge.other_end(first), Some(second));
        assert_eq!(edge.other_end(second), Some(first));
        let stranger = game
            .board
            .corner_ids()
            .find(|corner| *corner != first && *corner != second)
            .unwrap();
        assert_eq!(edge.other_end(stranger), None);
    }

    #[test]
    fn buildings_of_lists_only_the_seats_buildings() {
        let mut game = new_game(3, 7);
        let corners: Vec<CornerId> = game.board.corner_ids().take(20).step_by(7).collect();
        put_settlement(&mut game, 0, corners[0]);
        put_settlement(&mut game, 1, corners[1]);
        put_settlement(&mut game, 0, corners[2]);
        let own: Vec<CornerId> = game
            .board
            .buildings_of(0)
            .map(|(corner, _)| corner)
            .collect();
        assert_eq!(own, vec![corners[0], corners[2]]);
    }

    #[test]
    fn touches_road_needs_the_seats_own_road_at_the_corner() {
        let mut game = new_game(3, 7);
        let edge = game.board.edges()[0].clone();
        let [first, second] = edge.corners;
        put_road(&mut game, 0, first, second);
        assert!(game.board.touches_road(0, first));
        assert!(game.board.touches_road(0, second));
        assert!(!game.board.touches_road(1, first));
    }
}
