use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{CornerId, EdgeId, TileId};
use crate::game::Seat;
use crate::resource::{Resource, ResourceCounts};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(tag = "type")]
pub enum Action {
    /// Setup phase.
    PlaceSettlement {
        corner: CornerId,
    },
    /// Setup phase.
    PlaceRoad {
        edge: EdgeId,
    },
    RollDice,
    EndTurn,
    BuildRoad {
        edge: EdgeId,
    },
    BuildSettlement {
        corner: CornerId,
    },
    BuildCity {
        corner: CornerId,
    },
    /// Paid in `Main`, free in `RoadBuilding` (the card places roads or ships).
    BuildShip {
        edge: EdgeId,
    },
    /// Once per turn, a ship at an open end of a route that was not built this turn.
    MoveShip {
        from: EdgeId,
        to: EdgeId,
    },
    MoveRobber {
        tile: TileId,
    },
    Steal {
        victim: Seat,
    },
    /// Instead of `MoveRobber` on maps with the corsair: the corsair to another sea tile, and the seat robbed of one
    /// random card among those with a ship on the tile's edges (`None` when there is nobody to rob).
    MoveCorsair {
        tile: TileId,
        victim: Option<Seat>,
    },
    /// The cards a seat takes from the bank for its buildings at a rolled lode.
    ChooseLode {
        resources: ResourceCounts,
    },
    Discard {
        resources: ResourceCounts,
    },
    /// Each given resource in whole multiples of its rate (from the seat's ports, 4:1 by default), one card back per
    /// multiple, nothing on both sides: 6 wood at 3:1 buys 2 cards. `legal_actions` lists only the single-card trades;
    /// their multiples and mixes are valid all the same.
    BankTrade {
        give: ResourceCounts,
        receive: ResourceCounts,
    },
    OfferTrade {
        give: ResourceCounts,
        receive: ResourceCounts,
        to: Option<Seat>,
    },
    AcceptTrade,
    RejectTrade,
    ConfirmTrade {
        with: Seat,
    },
    CancelTrade,
    BuyDevelopmentCard,
    PlayKnight,
    PlayRoadBuilding,
    PlayYearOfPlenty {
        first: Resource,
        second: Resource,
    },
    PlayMonopoly {
        resource: Resource,
    },
}
