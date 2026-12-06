use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{BoardSize, CornerId};
use crate::game::Seat;
use crate::resource::{Commodity, CommodityCounts};

/// The highest level of an improvement track.
pub const MAX_TRACK_LEVEL: u8 = 5;
/// The level whose first holder takes the track's landmark.
pub const LANDMARK_LEVEL: u8 = 4;
/// The level from which a track grants its perk.
pub const PERK_LEVEL: u8 = 3;
/// Points a placed landmark adds to its city.
pub const LANDMARK_POINTS: u8 = 2;
const COMMODITY_BANK_SMALL: u8 = 12;
const COMMODITY_BANK_LARGE: u8 = 18;

/// A city-improvement track, raised with one commodity.
// The declaration order is the order of `ALL` and of `CityWorks::levels`.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
pub enum Track {
    /// Raised with sailcloth; level 3 trades commodities 2:1 with the bank; landmark: the Tide Exchange.
    Harbour,
    /// Raised with ironware; level 3 allows rank-3 watchfires; landmark: the Lighthouse.
    Lamplighters,
    /// Raised with resin; level 3 gives a resource of choice on a production roll that gave none; landmark: the Bell
    /// Foundry.
    Foundry,
}

impl Track {
    pub const ALL: [Track; 3] = [Track::Harbour, Track::Lamplighters, Track::Foundry];

    /// The position in `ALL`, in `CityWorks::levels` and in `TideState::landmarks`.
    pub const fn index(self) -> usize {
        self as usize
    }

    pub fn commodity(self) -> Commodity {
        match self {
            Track::Harbour => Commodity::Sailcloth,
            Track::Lamplighters => Commodity::Ironware,
            Track::Foundry => Commodity::Resin,
        }
    }
}

/// A seat's part of the Tide and Watchfires mode; absent in classic games, so their stored form is unchanged.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct CityWorks {
    pub commodities: CommodityCounts,
    /// Level per track, in the order of `Track::ALL`.
    pub levels: [u8; 3],
}

impl CityWorks {
    pub fn level(&self, track: Track) -> u8 {
        self.levels[track.index()]
    }
}

/// The holder of a track's landmark; `corner` is `None` while the holder has no free city to put it on.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct Landmark {
    pub seat: Seat,
    pub corner: Option<CornerId>,
}

/// The game-wide state of the Tide and Watchfires mode; absent in classic games.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct TideState {
    pub commodity_bank: CommodityCounts,
    /// Per track, in the order of `Track::ALL`.
    pub landmarks: [Option<Landmark>; 3],
}

impl TideState {
    pub(crate) fn new(size: BoardSize) -> TideState {
        let per_kind = match size {
            BoardSize::Small => COMMODITY_BANK_SMALL,
            BoardSize::Large => COMMODITY_BANK_LARGE,
        };
        TideState {
            commodity_bank: CommodityCounts::new([per_kind; 3]),
            landmarks: [None; 3],
        }
    }

    pub fn landmark(&self, track: Track) -> Option<Landmark> {
        self.landmarks[track.index()]
    }

    /// The track whose landmark stands on `corner`.
    pub fn landmark_at(&self, corner: CornerId) -> Option<Track> {
        Track::ALL.into_iter().find(|track| {
            self.landmark(*track).and_then(|landmark| landmark.corner) == Some(corner)
        })
    }
}
