use crate::game::DevelopmentCard;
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

/// Everything that differs between board sizes: the shape, what is dealt onto it, and the supplies beside it.
#[derive(Debug)]
pub(crate) struct BoardLayout {
    /// Tiles per row, top to bottom; rows are centred.
    pub rows: &'static [u8],
    /// Terrain tiles per resource; `None` is the desert.
    pub terrain: &'static [(Option<Resource>, usize)],
    /// One chip per non-desert tile.
    pub chips: &'static [u8],
    pub generic_ports: usize,
    /// Specific 2:1 ports beyond one per resource; the seed picks their resources.
    pub extra_specific_ports: usize,
    pub bank_per_resource: u8,
    pub deck: &'static [(DevelopmentCard, usize)],
}

const SMALL: BoardLayout = BoardLayout {
    rows: &[3, 4, 5, 4, 3],
    terrain: &[
        (Some(Resource::Wood), 4),
        (Some(Resource::Sheep), 4),
        (Some(Resource::Wheat), 4),
        (Some(Resource::Clay), 3),
        (Some(Resource::Ore), 3),
        (None, 1),
    ],
    chips: &[2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12],
    generic_ports: 4,
    extra_specific_ports: 0,
    bank_per_resource: 19,
    deck: &[
        (DevelopmentCard::Knight, 14),
        (DevelopmentCard::VictoryPoint, 5),
        (DevelopmentCard::RoadBuilding, 2),
        (DevelopmentCard::YearOfPlenty, 2),
        (DevelopmentCard::Monopoly, 2),
    ],
};

const LARGE: BoardLayout = BoardLayout {
    rows: &[3, 4, 5, 6, 5, 4, 3],
    terrain: &[
        (Some(Resource::Wood), 6),
        (Some(Resource::Sheep), 6),
        (Some(Resource::Wheat), 6),
        (Some(Resource::Clay), 5),
        (Some(Resource::Ore), 5),
        (None, 2),
    ],
    // The small set, one more of 3 to 11 without 7, and a 6 and an 8 as fillers: of all filler pairs these keep each
    // number's share closest to its dice odds (squared error over 28 chips).
    chips: &[
        2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 6, 8, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11, 11, 12,
    ],
    generic_ports: 5,
    extra_specific_ports: 1,
    bank_per_resource: 24,
    deck: &[
        (DevelopmentCard::Knight, 20),
        (DevelopmentCard::VictoryPoint, 5),
        (DevelopmentCard::RoadBuilding, 3),
        (DevelopmentCard::YearOfPlenty, 3),
        (DevelopmentCard::Monopoly, 3),
    ],
};

impl BoardLayout {
    pub(crate) fn port_count(&self) -> usize {
        self.generic_ports + Resource::ALL.len() + self.extra_specific_ports
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn board_size_follows_the_seat_count() {
        assert_eq!(BoardSize::for_seats(3), BoardSize::Small);
        assert_eq!(BoardSize::for_seats(4), BoardSize::Small);
        assert_eq!(BoardSize::for_seats(5), BoardSize::Large);
        assert_eq!(BoardSize::for_seats(6), BoardSize::Large);
    }

    #[test]
    fn every_layout_has_one_terrain_per_tile_and_one_chip_per_land_tile() {
        for size in [BoardSize::Small, BoardSize::Large] {
            let layout = size.layout();
            let tiles: usize = layout.rows.iter().map(|row| usize::from(*row)).sum();
            let terrain: usize = layout.terrain.iter().map(|(_, count)| count).sum();
            let deserts: usize = layout
                .terrain
                .iter()
                .filter(|(resource, _)| resource.is_none())
                .map(|(_, count)| count)
                .sum();
            assert_eq!(terrain, tiles, "{size:?}");
            assert_eq!(layout.chips.len(), tiles - deserts, "{size:?}");
            assert!(!layout.chips.contains(&7), "{size:?}");
        }
    }
}
