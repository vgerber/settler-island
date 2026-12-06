use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{BoardSize, CornerId, TileId};
use crate::game::Seat;
use crate::progress::{PlayedProgress, ProgressCard};
use crate::resource::{Commodity, CommodityCounts};

/// The highest level of an improvement track.
pub const MAX_TRACK_LEVEL: u8 = 5;
/// The level whose first holder takes the track's landmark.
pub const LANDMARK_LEVEL: u8 = 4;
/// The level from which a track grants its perk.
pub const PERK_LEVEL: u8 = 3;
/// Points a placed landmark adds to its city.
pub const LANDMARK_POINTS: u8 = 2;
/// The gauge step at which the storm tide arrives.
pub const TIDE_PEAK: u8 = 7;
/// Walls a seat may own, each on one of its cities.
pub const MAX_WALLS: u8 = 3;
/// Supply per seat of each watchfire rank (torch, brazier, beacon).
pub const WATCHFIRES_PER_RANK: u8 = 2;
/// The beacon; it needs Lamplighters level 3.
pub const MAX_WATCHFIRE_RANK: u8 = 3;
/// Points the Pedlar's holder has while it holds it.
pub const PEDLAR_POINTS: u8 = 1;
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

/// The face of the event die rolled after the production dice: three tide faces and one per track.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum DieFace {
    Tide,
    Harbour,
    Lamplighters,
    Foundry,
}

impl DieFace {
    /// The six sides of the die.
    pub const SIDES: [DieFace; 6] = [
        DieFace::Tide,
        DieFace::Tide,
        DieFace::Tide,
        DieFace::Harbour,
        DieFace::Lamplighters,
        DieFace::Foundry,
    ];

    /// The track whose progress deck the face draws from; `None` for the tide.
    pub fn track(self) -> Option<Track> {
        match self {
            DieFace::Tide => None,
            DieFace::Harbour => Some(Track::Harbour),
            DieFace::Lamplighters => Some(Track::Lamplighters),
            DieFace::Foundry => Some(Track::Foundry),
        }
    }
}

/// A defender on a corner: rank 1 torch, 2 brazier, 3 beacon. Only a lit watchfire defends or acts.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct Watchfire {
    pub seat: Seat,
    pub rank: u8,
    pub lit: bool,
    /// False while built or lit this turn: it acts from the end of its owner's turn on.
    pub ready: bool,
}

/// A seat's part of the Tide and Watchfires mode; absent in classic games, so their stored form is unchanged.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct CityWorks {
    pub commodities: CommodityCounts,
    /// Level per track, in the order of `Track::ALL`.
    pub levels: [u8; 3],
    /// Keeper's marks, 1 point each, for the top defence of a held tide.
    #[serde(default)]
    pub keepers_marks: u8,
    /// The hidden hand: only the owner's view shows it.
    #[serde(default)]
    pub progress_cards: Vec<ProgressCard>,
    /// Point cards, revealed when drawn; 1 point each.
    #[serde(default)]
    pub point_cards: Vec<ProgressCard>,
    /// Cards played in the running turn, for effects that last until it ends.
    #[serde(default)]
    pub played_this_turn: Vec<PlayedProgress>,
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

/// The Pedlar token: it stands on a land tile next to its holder's building, gives the holder 2:1 bank trades for
/// that tile's resource and `PEDLAR_POINTS`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct Pedlar {
    pub seat: Seat,
    pub tile: TileId,
}

/// The game-wide state of the Tide and Watchfires mode; absent in classic games.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct TideState {
    pub commodity_bank: CommodityCounts,
    /// Per track, in the order of `Track::ALL`.
    pub landmarks: [Option<Landmark>; 3],
    /// Steps of the tide gauge, 0 up to `TIDE_PEAK`.
    #[serde(default)]
    pub gauge: u8,
    /// How often the tide arrived; before the first arrival the sea is calm and the robber stays put.
    #[serde(default)]
    pub arrivals: u16,
    /// Per track, in the order of `Track::ALL`, drawn from the end; hidden from every view and event like the dice deck.
    #[serde(default)]
    pub progress_decks: [Vec<ProgressCard>; 3],
    /// Off the board until a Pedlar card places it.
    #[serde(default)]
    pub pedlar: Option<Pedlar>,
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
            gauge: 0,
            arrivals: 0,
            progress_decks: Track::ALL.map(ProgressCard::deck_of),
            pedlar: None,
        }
    }

    /// Before the first arrival the robber neither moves nor steals.
    pub fn is_calm(&self) -> bool {
        self.arrivals == 0
    }

    pub(crate) fn deck(&self, track: Track) -> &[ProgressCard] {
        &self.progress_decks[track.index()]
    }

    pub(crate) fn deck_mut(&mut self, track: Track) -> &mut Vec<ProgressCard> {
        &mut self.progress_decks[track.index()]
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
