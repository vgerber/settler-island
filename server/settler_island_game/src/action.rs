use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{CornerId, EdgeId, TileId};
use crate::game::Seat;
use crate::resource::{CommodityCounts, Resource, ResourceCounts};
use crate::tide::Track;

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
    /// Resources and, under Tide and Watchfires, commodities; together exactly the owed count.
    Discard {
        resources: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        commodities: CommodityCounts,
    },
    /// Each given resource in whole multiples of its rate (from the seat's ports, 4:1 by default), one card back per
    /// multiple, nothing on both sides: 6 wood at 3:1 buys 2 cards. `legal_actions` lists only the single-card trades;
    /// their multiples and mixes are valid all the same. Under Tide and Watchfires commodities trade too, 4:1 or 2:1
    /// from Harbour level 3, never at ports.
    BankTrade {
        give: ResourceCounts,
        receive: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        give_commodities: CommodityCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        receive_commodities: CommodityCounts,
    },
    OfferTrade {
        give: ResourceCounts,
        receive: ResourceCounts,
        to: Option<Seat>,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        give_commodities: CommodityCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        receive_commodities: CommodityCounts,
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
    /// Tide and Watchfires: raises the track one level for as many of its commodity as the new level; needs a city.
    RaiseTrack {
        track: Track,
    },
    /// Tide and Watchfires, in `Phase::PlaceLandmark`: the city that becomes the landmark.
    PlaceLandmark {
        corner: CornerId,
    },
}
