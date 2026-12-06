use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{CornerId, EdgeId, TileId};
use crate::game::Seat;
use crate::resource::{Commodity, Resource};
use crate::tide::Track;

/// Progress cards a seat may hold outside its own turn; point cards do not count.
pub const PROGRESS_HAND_LIMIT: usize = 4;
/// During its own turn a seat may hold one card more and discards down to the limit at its end.
pub const PROGRESS_HAND_LIMIT_OWN_TURN: usize = 5;

/// The 25 kinds of the 54 progress cards, 18 per track's deck (Tide and Watchfires).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub enum ProgressCard {
    MarketBell,
    CargoClaim,
    Pedlar,
    SailBargain,
    GuildFactor,
    HarbourExchange,
    WatchPatrol,
    SeaCharter,
    Turncoat,
    Envoy,
    Whisper,
    Sapper,
    Lookout,
    Muster,
    Banquet,
    SetTheDice,
    Hoist,
    StoneMason,
    SwapChips,
    GoodHarvest,
    RaiseTheBeams,
    DeepSeam,
    Cornerstone,
    RoadCrew,
    ForgeHands,
}

impl ProgressCard {
    /// Every kind with its copies, deck by deck in the order of `Track::ALL`.
    pub const COMPOSITION: [(ProgressCard, u8); 25] = [
        (ProgressCard::MarketBell, 4),
        (ProgressCard::CargoClaim, 2),
        (ProgressCard::Pedlar, 6),
        (ProgressCard::SailBargain, 2),
        (ProgressCard::GuildFactor, 2),
        (ProgressCard::HarbourExchange, 2),
        (ProgressCard::WatchPatrol, 2),
        (ProgressCard::SeaCharter, 1),
        (ProgressCard::Turncoat, 2),
        (ProgressCard::Envoy, 2),
        (ProgressCard::Whisper, 2),
        (ProgressCard::Sapper, 2),
        (ProgressCard::Lookout, 3),
        (ProgressCard::Muster, 2),
        (ProgressCard::Banquet, 2),
        (ProgressCard::SetTheDice, 2),
        (ProgressCard::Hoist, 2),
        (ProgressCard::StoneMason, 1),
        (ProgressCard::SwapChips, 2),
        (ProgressCard::GoodHarvest, 2),
        (ProgressCard::RaiseTheBeams, 2),
        (ProgressCard::DeepSeam, 2),
        (ProgressCard::Cornerstone, 1),
        (ProgressCard::RoadCrew, 2),
        (ProgressCard::ForgeHands, 2),
    ];

    /// The track whose deck holds the card.
    pub fn deck(self) -> Track {
        match self {
            ProgressCard::MarketBell
            | ProgressCard::CargoClaim
            | ProgressCard::Pedlar
            | ProgressCard::SailBargain
            | ProgressCard::GuildFactor
            | ProgressCard::HarbourExchange => Track::Harbour,
            ProgressCard::WatchPatrol
            | ProgressCard::SeaCharter
            | ProgressCard::Turncoat
            | ProgressCard::Envoy
            | ProgressCard::Whisper
            | ProgressCard::Sapper
            | ProgressCard::Lookout
            | ProgressCard::Muster
            | ProgressCard::Banquet => Track::Lamplighters,
            ProgressCard::SetTheDice
            | ProgressCard::Hoist
            | ProgressCard::StoneMason
            | ProgressCard::SwapChips
            | ProgressCard::GoodHarvest
            | ProgressCard::RaiseTheBeams
            | ProgressCard::DeepSeam
            | ProgressCard::Cornerstone
            | ProgressCard::RoadCrew
            | ProgressCard::ForgeHands => Track::Foundry,
        }
    }

    /// A point card is revealed when drawn, never played and never counted in the hand.
    pub fn is_point(self) -> bool {
        matches!(self, ProgressCard::SeaCharter | ProgressCard::Cornerstone)
    }

    /// Played before the roll, never after it and never on a partner's build turn.
    pub fn is_pre_roll(self) -> bool {
        self == ProgressCard::SetTheDice
    }

    /// The unshuffled deck of `track`.
    pub fn deck_of(track: Track) -> Vec<ProgressCard> {
        ProgressCard::COMPOSITION
            .iter()
            .filter(|(card, _)| card.deck() == track)
            .flat_map(|(card, count)| std::iter::repeat_n(*card, usize::from(*count)))
            .collect()
    }
}

/// One thing a played card points at. A card takes a list of them, in the order its effect names them, so every
/// card shares one action: e.g. `[Corner, Corner]` for a watchfire taken and the corner of its replacement.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(tag = "type")]
pub enum ProgressTarget {
    Seat {
        seat: Seat,
    },
    Resource {
        resource: Resource,
    },
    Commodity {
        commodity: Commodity,
    },
    Track {
        track: Track,
    },
    Tile {
        tile: TileId,
    },
    /// A corner, also the corner of a watchfire.
    Corner {
        corner: CornerId,
    },
    Edge {
        edge: EdgeId,
    },
    /// A production die's value, 1 to 6.
    Die {
        value: u8,
    },
}

/// A card played this turn with its targets, for effects that last until the turn ends.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct PlayedProgress {
    pub card: ProgressCard,
    pub targets: Vec<ProgressTarget>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_deck_holds_eighteen_cards_and_the_two_point_cards_sit_in_two_decks() {
        let mut total = 0;
        for track in Track::ALL {
            let deck = ProgressCard::deck_of(track);
            assert_eq!(deck.len(), 18, "{track:?}");
            total += deck.len();
        }
        assert_eq!(total, 54);
        let points: Vec<ProgressCard> = Track::ALL
            .into_iter()
            .flat_map(ProgressCard::deck_of)
            .filter(|card| card.is_point())
            .collect();
        assert_eq!(
            points,
            vec![ProgressCard::SeaCharter, ProgressCard::Cornerstone]
        );
    }
}
