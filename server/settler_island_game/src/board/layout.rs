use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{HiddenTile, Port};
use crate::coordinates::CubeCoordinates;
use crate::game::{DevelopmentCard, DEFAULT_POINTS_TO_WIN};
use crate::resource::Resource;

/// The island size, which follows the seat count and is never chosen on its own.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BoardSize {
    /// 3 and 4 seats: the 3-4-5-4-3 hexagon of 19 tiles.
    Small,
    /// 5 and 6 seats: the 3-4-5-6-5-4-3 island of 30 tiles.
    Large,
}

impl BoardSize {
    pub fn for_seats(seats: u8) -> BoardSize {
        if seats <= 4 {
            BoardSize::Small
        } else {
            BoardSize::Large
        }
    }

    pub(crate) fn layout(self) -> &'static BoardLayout {
        match self {
            BoardSize::Small => &SMALL,
            BoardSize::Large => &LARGE,
        }
    }
}

/// The map a game is played on. `Classic` is the generated island without sea; the others are hand-made maps with
/// sea, ships and landfall, for 3 and 4 seats.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub enum Scenario {
    #[default]
    Classic,
    OuterReefs,
    MistyReach,
    ScatteredIsles,
}

impl Scenario {
    /// The goal a lobby starts from; it may still be changed within the usual limits.
    pub fn points_to_win(self) -> u8 {
        match self {
            Scenario::Classic => DEFAULT_POINTS_TO_WIN,
            Scenario::OuterReefs | Scenario::MistyReach => 13,
            Scenario::ScatteredIsles => 14,
        }
    }

    /// Whether this map exists for `seats`; the scenario maps have no 5–6 seat versions yet.
    pub fn supports_seats(self, seats: u8) -> bool {
        self == Scenario::Classic || BoardSize::for_seats(seats) == BoardSize::Small
    }

    /// `None` for a seat count the map does not support.
    pub(crate) fn layout(self, seats: u8) -> Option<&'static BoardLayout> {
        if !self.supports_seats(seats) {
            return None;
        }
        match self {
            Scenario::Classic => Some(BoardSize::for_seats(seats).layout()),
            Scenario::OuterReefs => Some(&OUTER_REEFS),
            Scenario::MistyReach => Some(&MISTY_REACH),
            Scenario::ScatteredIsles => Some(&SCATTERED_ISLES),
        }
    }
}

/// Everything that differs between boards: the shape, what is dealt onto it, and the supplies beside it.
#[derive(Debug)]
pub(crate) struct BoardLayout {
    pub shape: Shape,
    /// Land pools, each dealt (terrain and chips shuffled) onto its own cells.
    pub pools: &'static [LandPool],
    pub ports: Ports,
    pub bank_per_resource: u8,
    pub deck: &'static [(DevelopmentCard, usize)],
    /// The corsair's start tile as `q`, `r` of a sea cell; `None` plays without the corsair.
    pub corsair: Option<(i32, i32)>,
    /// Dealt face down onto the mist cells as they are charted.
    pub hidden: HiddenPool,
}

/// The hidden stack of a map with mist: one terrain per mist cell, one chip per resource tile in it.
#[derive(Debug)]
pub(crate) struct HiddenPool {
    pub terrain: &'static [(HiddenTile, usize)],
    pub chips: &'static [u8],
}

/// Maps without mist.
pub(crate) const NO_MIST: HiddenPool = HiddenPool {
    terrain: &[],
    chips: &[],
};

#[derive(Debug)]
pub(crate) enum Shape {
    /// Land tiles per row, top to bottom, rows centred; every tile is land of pool 0 and there is no sea.
    Rows(&'static [u8]),
    /// A cell map, top to bottom, one whitespace-separated token per cell: `~` sea, `?` mist (an uncharted tile
    /// until charting deals it from the hidden stack), `.` no tile, a digit the land pool. Rows have equal token counts; odd rows sit half a cell to the right (indented by one space).
    Cells(&'static [&'static str]),
}

/// What a land cell can be dealt.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Terrain {
    Resource(Resource),
    Desert,
    Lode,
}

impl Terrain {
    /// Resource tiles and lodes carry a number chip.
    pub(crate) fn takes_chip(self) -> bool {
        self != Terrain::Desert
    }
}

#[derive(Debug)]
pub(crate) struct LandPool {
    /// Its islands are start islands, where setup settlements go.
    pub start: bool,
    pub terrain: &'static [(Terrain, usize)],
    /// One chip per tile that takes one.
    pub chips: &'static [u8],
}

#[derive(Debug)]
pub(crate) enum Ports {
    /// Shuffled onto the one coast: `generic` 3:1 ports, one 2:1 port per resource and `extra_specific` 2:1 ports
    /// whose resources the seed picks.
    Shuffled {
        generic: usize,
        extra_specific: usize,
    },
    /// Fixed in the map.
    Fixed(&'static [FixedPort]),
}

/// A port on the edge between the land tile at `q`, `r` and its neighbour in direction `side` (an index into
/// `CubeCoordinates::neighbors`).
#[derive(Debug)]
pub(crate) struct FixedPort {
    pub q: i32,
    pub r: i32,
    pub side: usize,
    pub port: Port,
}

const fn port(q: i32, r: i32, side: usize, port: Port) -> FixedPort {
    FixedPort { q, r, side, port }
}

/// One cell of a layout's shape.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct LayoutCell {
    pub coordinates: CubeCoordinates,
    pub kind: CellKind,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum CellKind {
    Land { pool: usize },
    Sea,
    Uncharted,
}

const CLASSIC_DECK: &[(DevelopmentCard, usize)] = &[
    (DevelopmentCard::Knight, 14),
    (DevelopmentCard::VictoryPoint, 5),
    (DevelopmentCard::RoadBuilding, 2),
    (DevelopmentCard::YearOfPlenty, 2),
    (DevelopmentCard::Monopoly, 2),
];

const SMALL: BoardLayout = BoardLayout {
    shape: Shape::Rows(&[3, 4, 5, 4, 3]),
    pools: &[LandPool {
        start: true,
        terrain: &[
            (Terrain::Resource(Resource::Wood), 4),
            (Terrain::Resource(Resource::Sheep), 4),
            (Terrain::Resource(Resource::Wheat), 4),
            (Terrain::Resource(Resource::Clay), 3),
            (Terrain::Resource(Resource::Ore), 3),
            (Terrain::Desert, 1),
        ],
        chips: &[2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12],
    }],
    ports: Ports::Shuffled {
        generic: 4,
        extra_specific: 0,
    },
    bank_per_resource: 19,
    deck: CLASSIC_DECK,
    corsair: None,
    hidden: NO_MIST,
};

const LARGE: BoardLayout = BoardLayout {
    shape: Shape::Rows(&[3, 4, 5, 6, 5, 4, 3]),
    pools: &[LandPool {
        start: true,
        terrain: &[
            (Terrain::Resource(Resource::Wood), 6),
            (Terrain::Resource(Resource::Sheep), 6),
            (Terrain::Resource(Resource::Wheat), 6),
            (Terrain::Resource(Resource::Clay), 5),
            (Terrain::Resource(Resource::Ore), 5),
            (Terrain::Desert, 2),
        ],
        // The small set, one more of 3 to 11 without 7, and a 6 and an 8 as fillers: of all filler pairs these keep
        // each number's share closest to its dice odds (squared error over 28 chips).
        chips: &[
            2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 6, 8, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11, 11,
            12,
        ],
    }],
    ports: Ports::Shuffled {
        generic: 5,
        extra_specific: 1,
    },
    bank_per_resource: 24,
    deck: &[
        (DevelopmentCard::Knight, 20),
        (DevelopmentCard::VictoryPoint, 5),
        (DevelopmentCard::RoadBuilding, 3),
        (DevelopmentCard::YearOfPlenty, 3),
        (DevelopmentCard::Monopoly, 3),
    ],
    corsair: None,
    hidden: NO_MIST,
};

/// Outer Reefs (3–4 seats): a start island of 16 tiles in a sea frame and four islets of 2 to 4 tiles, one with a
/// lode. Pool 0 is the start island, pools 1 to 4 the islets. The corsair starts in the channel below the start
/// island.
pub(crate) const OUTER_REEFS: BoardLayout = BoardLayout {
    shape: Shape::Cells(&[
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
        " ~ ~ 0 0 0 ~ ~ 1 1 ~ ~",
        "~ ~ 0 0 0 0 ~ ~ 1 ~ ~",
        " ~ 0 0 0 0 0 ~ ~ ~ 2 ~",
        "~ ~ 0 0 0 0 ~ ~ ~ 2 ~",
        " ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
        "~ ~ 3 3 ~ ~ 4 4 4 ~ ~",
        " ~ ~ 3 ~ ~ ~ 4 ~ ~ ~ ~",
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
    ]),
    pools: &[
        LandPool {
            start: true,
            terrain: &[
                (Terrain::Resource(Resource::Wood), 4),
                (Terrain::Resource(Resource::Sheep), 3),
                (Terrain::Resource(Resource::Wheat), 3),
                (Terrain::Resource(Resource::Clay), 3),
                (Terrain::Resource(Resource::Ore), 2),
                (Terrain::Desert, 1),
            ],
            chips: &[3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11],
        },
        LandPool {
            start: false,
            terrain: &[
                (Terrain::Resource(Resource::Ore), 1),
                (Terrain::Resource(Resource::Clay), 1),
                (Terrain::Resource(Resource::Wheat), 1),
            ],
            // Islets of three touching tiles take at most one 6 or 8, so the no-touching rule can always hold.
            chips: &[4, 6, 10],
        },
        LandPool {
            start: false,
            terrain: &[
                (Terrain::Resource(Resource::Sheep), 1),
                (Terrain::Resource(Resource::Ore), 1),
            ],
            chips: &[3, 8],
        },
        LandPool {
            start: false,
            terrain: &[
                (Terrain::Resource(Resource::Wood), 1),
                (Terrain::Resource(Resource::Clay), 1),
                (Terrain::Resource(Resource::Wheat), 1),
            ],
            chips: &[5, 9, 11],
        },
        LandPool {
            start: false,
            terrain: &[
                (Terrain::Lode, 1),
                (Terrain::Resource(Resource::Ore), 1),
                (Terrain::Resource(Resource::Wheat), 1),
                (Terrain::Resource(Resource::Sheep), 1),
            ],
            chips: &[4, 6, 9, 11],
        },
    ],
    // Around the start island, clockwise from its top left.
    ports: Ports::Fixed(&[
        FixedPort {
            q: -1,
            r: -3,
            side: 4,
            port: Port::Generic,
        },
        FixedPort {
            q: 1,
            r: -3,
            side: 4,
            port: Port::Specific(Resource::Wood),
        },
        FixedPort {
            q: 1,
            r: -2,
            side: 5,
            port: Port::Generic,
        },
        FixedPort {
            q: 1,
            r: -1,
            side: 1,
            port: Port::Specific(Resource::Ore),
        },
        FixedPort {
            q: 0,
            r: 0,
            side: 2,
            port: Port::Specific(Resource::Sheep),
        },
        FixedPort {
            q: -2,
            r: 0,
            side: 2,
            port: Port::Generic,
        },
        FixedPort {
            q: -3,
            r: 0,
            side: 3,
            port: Port::Specific(Resource::Clay),
        },
        FixedPort {
            q: -2,
            r: -2,
            side: 3,
            port: Port::Specific(Resource::Wheat),
        },
    ]),
    bank_per_resource: 19,
    deck: CLASSIC_DECK,
    corsair: Some((1, 1)),
    hidden: NO_MIST,
};

/// Misty Reach (3–4 seats): the classic hexagon as the start island, a channel of sea, a mist area of 12 cells and a
/// lode at the mist's far edge. The mist cells are uncharted until a road or ship reaches them: 8 land tiles and 4
/// sea from the hidden stack; there is no corsair.
pub(crate) const MISTY_REACH: BoardLayout = BoardLayout {
    shape: Shape::Cells(&[
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
        " ~ ~ 0 0 0 ~ ~ ? ? ~ ~",
        "~ ~ 0 0 0 0 ~ ? ? ? ~",
        " ~ 0 0 0 0 0 ~ ? ? 1 ~",
        "~ ~ 0 0 0 0 ~ ? ? ? ~",
        " ~ ~ 0 0 0 ~ ~ ? ? ~ ~",
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
    ]),
    pools: &[
        LandPool {
            start: true,
            terrain: SMALL.pools[0].terrain,
            chips: SMALL.pools[0].chips,
        },
        LandPool {
            start: false,
            terrain: &[(Terrain::Lode, 1)],
            chips: &[10],
        },
    ],
    // Around the start island, clockwise from its top; the east coast faces the mist.
    ports: Ports::Fixed(&[
        port(-2, -2, 4, Port::Generic),
        port(-1, -2, 5, Port::Specific(Resource::Wood)),
        port(0, -2, 0, Port::Generic),
        port(0, 0, 0, Port::Specific(Resource::Ore)),
        port(-1, 1, 1, Port::Specific(Resource::Sheep)),
        port(-2, 2, 2, Port::Generic),
        port(-4, 2, 2, Port::Specific(Resource::Clay)),
        port(-4, 1, 3, Port::Generic),
        port(-3, -1, 4, Port::Specific(Resource::Wheat)),
    ]),
    bank_per_resource: 19,
    deck: CLASSIC_DECK,
    corsair: None,
    hidden: HiddenPool {
        terrain: &[
            (HiddenTile::Resource(Resource::Wood), 2),
            (HiddenTile::Resource(Resource::Sheep), 1),
            (HiddenTile::Resource(Resource::Wheat), 2),
            (HiddenTile::Resource(Resource::Clay), 1),
            (HiddenTile::Resource(Resource::Ore), 2),
            (HiddenTile::Sea, 4),
        ],
        chips: &[3, 4, 5, 6, 8, 9, 10, 11],
    },
};

/// Scattered Isles (3–4 seats): two start islands of 10 tiles (two seats each at 4 seats), each with a desert, and
/// two islands of 6 tiles with a lode each; none is large enough to win alone. Pools 0 and 1 are the start islands,
/// 2 and 3 the lode islands. The corsair starts in the strait at the centre of the map.
pub(crate) const SCATTERED_ISLES: BoardLayout = BoardLayout {
    shape: Shape::Cells(&[
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
        " ~ ~ 0 0 0 ~ ~ ~ ~ 2 2 ~ ~",
        "~ ~ 0 0 0 0 ~ ~ ~ 2 2 2 ~",
        " ~ ~ 0 0 0 ~ ~ ~ ~ 2 ~ ~ ~",
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
        " ~ ~ ~ 3 ~ ~ ~ ~ 1 1 1 ~ ~",
        "~ ~ ~ 3 3 3 ~ ~ 1 1 1 1 ~",
        " ~ ~ 3 3 ~ ~ ~ ~ 1 1 1 ~ ~",
        "~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~",
    ]),
    pools: &[
        LandPool {
            start: true,
            terrain: &[
                (Terrain::Resource(Resource::Wood), 2),
                (Terrain::Resource(Resource::Sheep), 2),
                (Terrain::Resource(Resource::Wheat), 2),
                (Terrain::Resource(Resource::Clay), 2),
                (Terrain::Resource(Resource::Ore), 1),
                (Terrain::Desert, 1),
            ],
            chips: &[2, 3, 4, 5, 6, 8, 9, 10, 11],
        },
        LandPool {
            start: true,
            terrain: &[
                (Terrain::Resource(Resource::Wood), 2),
                (Terrain::Resource(Resource::Sheep), 2),
                (Terrain::Resource(Resource::Wheat), 2),
                (Terrain::Resource(Resource::Clay), 1),
                (Terrain::Resource(Resource::Ore), 2),
                (Terrain::Desert, 1),
            ],
            chips: &[3, 4, 5, 6, 8, 9, 10, 11, 12],
        },
        LandPool {
            start: false,
            terrain: LODE_ISLAND,
            chips: &[3, 4, 6, 9, 10, 11],
        },
        LandPool {
            start: false,
            terrain: LODE_ISLAND,
            chips: &[2, 5, 8, 9, 10, 12],
        },
    ],
    // Four on each start island, one on each lode island.
    ports: Ports::Fixed(&[
        port(-1, -3, 4, Port::Generic),
        port(0, -2, 0, Port::Specific(Resource::Wood)),
        port(-2, -1, 1, Port::Generic),
        port(-3, -2, 3, Port::Specific(Resource::Clay)),
        port(3, 1, 4, Port::Generic),
        port(4, 2, 0, Port::Specific(Resource::Wheat)),
        port(2, 3, 1, Port::Generic),
        port(1, 2, 3, Port::Specific(Resource::Ore)),
        port(4, -1, 2, Port::Specific(Resource::Sheep)),
        port(-2, 2, 0, Port::Generic),
    ]),
    bank_per_resource: 19,
    deck: CLASSIC_DECK,
    corsair: Some((0, 0)),
    hidden: NO_MIST,
};

const LODE_ISLAND: &[(Terrain, usize)] = &[
    (Terrain::Lode, 1),
    (Terrain::Resource(Resource::Ore), 1),
    (Terrain::Resource(Resource::Clay), 1),
    (Terrain::Resource(Resource::Wheat), 1),
    (Terrain::Resource(Resource::Sheep), 1),
    (Terrain::Resource(Resource::Wood), 1),
];

/// The map token of a mist cell.
const MIST: &str = "?";

impl BoardLayout {
    /// Every cell of the shape in map order; tokens that are no cell are left out.
    pub(crate) fn cells(&self) -> Vec<LayoutCell> {
        match self.shape {
            Shape::Rows(rows) => row_cells(rows),
            Shape::Cells(map) => map_cells(map),
        }
    }
}

/// Row `r` (0 is the middle row) starts at `q = -floor((length - 1 + r) / 2)`, which puts every row's centre on one
/// vertical line; the rows 3-4-5-4-3 give the hexagon of radius 2 around the origin.
fn row_cells(rows: &[u8]) -> Vec<LayoutCell> {
    let middle = (rows.len() as i32 - 1) / 2;
    rows.iter()
        .enumerate()
        .flat_map(|(index, length)| {
            let r = index as i32 - middle;
            let length = i32::from(*length);
            let first_q = -(length - 1 + r).div_euclid(2);
            (first_q..first_q + length).map(move |q| LayoutCell {
                coordinates: CubeCoordinates::from_qr(q, r),
                kind: CellKind::Land { pool: 0 },
            })
        })
        .collect()
}

/// Row `r` (0 is the middle row) starts half a cell further right on odd map rows, so the map text shows the
/// neighbours; the map's centre lies near the origin.
fn map_cells(map: &[&str]) -> Vec<LayoutCell> {
    let middle = (map.len() as i32 - 1) / 2;
    let width = map
        .first()
        .map_or(0, |row| row.split_whitespace().count() as i32);
    map.iter()
        .enumerate()
        .flat_map(|(index, row)| {
            let index = index as i32;
            let r = index - middle;
            let first_q = -index.div_euclid(2) - ((width - 1) / 2 - middle / 2);
            row.split_whitespace()
                .zip(first_q..)
                .filter_map(move |(token, q)| {
                    Some(LayoutCell {
                        coordinates: CubeCoordinates::from_qr(q, r),
                        kind: cell_kind(token)?,
                    })
                })
        })
        .collect()
}

fn cell_kind(token: &str) -> Option<CellKind> {
    if token == "~" {
        return Some(CellKind::Sea);
    }
    if token == MIST {
        return Some(CellKind::Uncharted);
    }
    let pool = token.parse().ok()?;
    Some(CellKind::Land { pool })
}

#[cfg(test)]
mod tests {
    use super::*;

    const CELL_MAPS: [(&str, &BoardLayout); 3] = [
        ("outer reefs", &OUTER_REEFS),
        ("misty reach", &MISTY_REACH),
        ("scattered isles", &SCATTERED_ISLES),
    ];

    const LAYOUTS: [(&str, &BoardLayout); 5] = [
        ("small", &SMALL),
        ("large", &LARGE),
        CELL_MAPS[0],
        CELL_MAPS[1],
        CELL_MAPS[2],
    ];

    #[test]
    fn board_size_follows_the_seat_count() {
        assert_eq!(BoardSize::for_seats(3), BoardSize::Small);
        assert_eq!(BoardSize::for_seats(4), BoardSize::Small);
        assert_eq!(BoardSize::for_seats(5), BoardSize::Large);
        assert_eq!(BoardSize::for_seats(6), BoardSize::Large);
    }

    #[test]
    fn each_scenario_has_its_map_and_goal_and_only_classic_seats_five_and_six() {
        let scenarios = [
            (Scenario::Classic, 10),
            (Scenario::OuterReefs, 13),
            (Scenario::MistyReach, 13),
            (Scenario::ScatteredIsles, 14),
        ];
        for (scenario, points) in scenarios {
            assert_eq!(scenario.points_to_win(), points, "{scenario:?}");
        }
        let debug_of = |layout: Option<&BoardLayout>| layout.map(|layout| format!("{layout:?}"));
        let expected = |layout: &BoardLayout| Some(format!("{layout:?}"));
        assert_eq!(debug_of(Scenario::Classic.layout(4)), expected(&SMALL));
        assert_eq!(debug_of(Scenario::Classic.layout(6)), expected(&LARGE));
        let maps = [
            (Scenario::OuterReefs, &OUTER_REEFS),
            (Scenario::MistyReach, &MISTY_REACH),
            (Scenario::ScatteredIsles, &SCATTERED_ISLES),
        ];
        for (scenario, map) in maps {
            for seats in [3, 4] {
                assert_eq!(
                    debug_of(scenario.layout(seats)),
                    expected(map),
                    "{scenario:?}"
                );
            }
            for seats in [5, 6] {
                assert!(scenario.layout(seats).is_none(), "{scenario:?} {seats}");
                assert!(!scenario.supports_seats(seats), "{scenario:?} {seats}");
            }
        }
    }

    #[test]
    fn every_pool_has_one_terrain_per_cell_and_one_chip_per_tile_that_takes_one() {
        for (name, layout) in LAYOUTS {
            let cells = layout.cells();
            for (index, pool) in layout.pools.iter().enumerate() {
                let tiles = cells
                    .iter()
                    .filter(|cell| cell.kind == CellKind::Land { pool: index })
                    .count();
                let terrain: usize = pool.terrain.iter().map(|(_, count)| count).sum();
                let taking_chips: usize = pool
                    .terrain
                    .iter()
                    .filter(|(terrain, _)| terrain.takes_chip())
                    .map(|(_, count)| count)
                    .sum();
                assert_eq!(terrain, tiles, "{name} pool {index}");
                assert_eq!(pool.chips.len(), taking_chips, "{name} pool {index}");
                assert!(!pool.chips.contains(&7), "{name} pool {index}");
            }
            let pooled = cells
                .iter()
                .filter(|cell| matches!(cell.kind, CellKind::Land { pool } if pool < layout.pools.len()))
                .count();
            let land = cells
                .iter()
                .filter(|cell| matches!(cell.kind, CellKind::Land { .. }))
                .count();
            assert_eq!(pooled, land, "{name}: a land cell names no pool");
        }
    }

    #[test]
    fn the_hidden_stack_has_one_terrain_per_mist_cell_and_one_chip_per_resource_in_it() {
        for (name, layout) in LAYOUTS {
            let mist = layout
                .cells()
                .iter()
                .filter(|cell| cell.kind == CellKind::Uncharted)
                .count();
            let terrain: usize = layout.hidden.terrain.iter().map(|(_, count)| count).sum();
            let resources: usize = layout
                .hidden
                .terrain
                .iter()
                .filter(|(tile, _)| matches!(tile, HiddenTile::Resource(_)))
                .map(|(_, count)| count)
                .sum();
            assert_eq!(terrain, mist, "{name}");
            assert_eq!(layout.hidden.chips.len(), resources, "{name}");
            assert!(!layout.hidden.chips.contains(&7), "{name}");
        }
        assert_eq!(MISTY_REACH.hidden.chips.len(), 8);
    }

    #[test]
    fn a_cell_map_has_equal_rows_and_only_known_tokens() {
        for (name, layout) in CELL_MAPS {
            let Shape::Cells(map) = layout.shape else {
                panic!("{name} is a cell map");
            };
            let tokens: Vec<Vec<&str>> = map
                .iter()
                .map(|row| row.split_whitespace().collect())
                .collect();
            assert!(
                tokens.iter().all(|row| row.len() == tokens[0].len()),
                "{name}"
            );
            let cells = tokens
                .iter()
                .flatten()
                .filter(|token| **token != ".")
                .count();
            assert_eq!(layout.cells().len(), cells, "{name}");
            for (index, row) in map.iter().enumerate() {
                assert_eq!(
                    row.starts_with(' '),
                    index % 2 == 1,
                    "{name} row {index} indentation"
                );
            }
        }
    }
}
