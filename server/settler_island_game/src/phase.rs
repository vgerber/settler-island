use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{CornerId, TileId};
use crate::game::{Seat, TradeOffer};
use crate::tide::{Track, Watchfire};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(tag = "type")]
pub enum Phase {
    SetupSettlement {
        round: SetupRound,
    },
    SetupRoad {
        round: SetupRound,
        settlement: CornerId,
    },
    Roll,
    Main,
    /// Seats that still have to discard, one entry per seat (step 2d).
    Discard {
        owed: Vec<OwedDiscard>,
    },
    /// Seats with a building at a rolled lode, or under Tide and Watchfires seats with Foundry level 3 that a
    /// production roll gave no resource, choose their cards, then `Main` (all owed seats at once while the bank covers
    /// everyone, otherwise one at a time from the roller on).
    ChooseLode {
        owed: Vec<OwedLode>,
    },
    /// After a 7 or a knight; on maps with the corsair the mover may move the corsair instead.
    MoveRobber {
        then_steal: bool,
        resume: Resume,
    },
    /// Step 2d.
    Steal {
        tile: TileId,
        resume: Resume,
    },
    /// Step 2b.
    RoadBuilding {
        roads_left: u8,
        resume: Resume,
    },
    /// A player trade is open (step 2a).
    TradeOffered {
        offer: TradeOffer,
    },
    /// Tide and Watchfires: `seat` earned the track's landmark and chooses which of its cities holds it.
    PlaceLandmark {
        seat: Seat,
        track: Track,
        resume: Resume,
    },
    /// Tide and Watchfires: the tide broke through; each listed seat gives up one of its cities (all at once), then the
    /// roll of `total` is resolved (production or the 7).
    Flooding {
        owed: Vec<Seat>,
        total: u8,
    },
    /// Tide and Watchfires: a stronger watchfire took `from`; `seat` moves its displaced `watchfire` to a free corner
    /// its roads reach from there.
    Displaced {
        seat: Seat,
        watchfire: Watchfire,
        from: CornerId,
        resume: Resume,
    },
    /// Tide and Watchfires: the current seat ends its turn above the progress hand limit and gives cards back until
    /// it holds 4, then the turn ends.
    DiscardProgress,
    /// Tide and Watchfires: a held tide's top defence is tied; each listed seat picks the deck it draws one progress
    /// card from (all at once), then the roll of `total` is resolved.
    ChooseProgressDeck {
        owed: Vec<Seat>,
        total: u8,
    },
    Finished {
        winner: Seat,
    },
}

/// The first round places in seat order, the second in reverse order and yields resources.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum SetupRound {
    First,
    Second,
}

/// The turn phase an interruption returns to; a card played before the roll returns to `Roll`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum Resume {
    Roll,
    Main,
}

impl Resume {
    /// The resume point for an interruption that starts in `phase`.
    pub(crate) fn from_phase(phase: &Phase) -> Resume {
        match phase {
            Phase::Roll => Resume::Roll,
            _ => Resume::Main,
        }
    }

    pub(crate) fn phase(self) -> Phase {
        match self {
            Resume::Roll => Phase::Roll,
            Resume::Main => Phase::Main,
        }
    }
}

/// A seat that has to discard `cards` cards after a 7.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct OwedDiscard {
    pub seat: Seat,
    pub cards: u8,
}

/// A seat that takes `cards` cards of its choice for its buildings at a rolled lode.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct OwedLode {
    pub seat: Seat,
    pub cards: u8,
}

impl Phase {
    /// How many cards `seat` still has to discard, if any.
    pub fn owed_discard(&self, seat: Seat) -> Option<u8> {
        let Phase::Discard { owed } = self else {
            return None;
        };
        owed.iter()
            .find(|entry| entry.seat == seat)
            .map(|entry| entry.cards)
    }

    /// The open player trade, which exists only in `TradeOffered`.
    pub fn trade_offer(&self) -> Option<&TradeOffer> {
        match self {
            Phase::TradeOffered { offer } => Some(offer),
            _ => None,
        }
    }
}
