use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{CornerId, EdgeId, IslandId, TileId, TileKind};
use crate::game::{DevelopmentCard, Seat};
use crate::phase::Phase;
use crate::progress::ProgressCard;
use crate::resource::{Commodity, CommodityCounts, Resource, ResourceCounts};
use crate::tide::{DieFace, Track};

/// What happened; random outcomes (dice, stolen card, drawn card) are events so a record replays without the seed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(tag = "type")]
pub enum Event {
    SettlementPlaced {
        seat: Seat,
        corner: CornerId,
    },
    RoadPlaced {
        seat: Seat,
        edge: EdgeId,
    },
    CityBuilt {
        seat: Seat,
        corner: CornerId,
    },
    ShipBuilt {
        seat: Seat,
        edge: EdgeId,
    },
    ShipMoved {
        seat: Seat,
        from: EdgeId,
        to: EdgeId,
    },
    /// Charting left the ship's edge with no sea on either side, so the ship went back to the seat's supply.
    ShipStranded {
        seat: Seat,
        edge: EdgeId,
    },
    /// The seat's first settlement on an island it did not start on.
    LandfallEarned {
        seat: Seat,
        island: IslandId,
    },
    /// A road or ship of `finder` reached an uncharted tile, which turned up as this; `harvest` is the finder's free
    /// card (none for sea and desert, or when the bank is out).
    TileCharted {
        tile: TileId,
        kind: TileKind,
        resource: Option<Resource>,
        number: Option<u8>,
        finder: Seat,
        harvest: Option<Resource>,
    },
    DiceRolled {
        seat: Seat,
        first: u8,
        second: u8,
    },
    ResourcesProduced {
        seat: Seat,
        resources: ResourceCounts,
        /// Tide and Watchfires only; classic events leave it out.
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        commodities: CommodityCounts,
    },
    ResourcesPaid {
        seat: Seat,
        resources: ResourceCounts,
    },
    RobberMoved {
        seat: Seat,
        tile: TileId,
    },
    CorsairMoved {
        seat: Seat,
        tile: TileId,
        victim: Option<Seat>,
    },
    LodeChosen {
        seat: Seat,
        resources: ResourceCounts,
    },
    CardsDiscarded {
        seat: Seat,
        resources: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        commodities: CommodityCounts,
    },
    /// `resource` or, under Tide and Watchfires, `commodity` names the card for thief and victim; both are `None` for
    /// everyone else.
    ResourceStolen {
        thief: Seat,
        victim: Seat,
        resource: Option<Resource>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        commodity: Option<Commodity>,
    },
    BankTraded {
        seat: Seat,
        gave: ResourceCounts,
        received: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        gave_commodities: CommodityCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        received_commodities: CommodityCounts,
    },
    TradeOffered {
        seat: Seat,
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
    TradeAnswered {
        seat: Seat,
        accepted: bool,
    },
    TradeCompleted {
        seat: Seat,
        with: Seat,
        gave: ResourceCounts,
        received: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        gave_commodities: CommodityCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        received_commodities: CommodityCounts,
    },
    TradeCancelled {
        seat: Seat,
    },
    DevelopmentCardBought {
        seat: Seat,
        card: Option<DevelopmentCard>,
    },
    DevelopmentCardPlayed {
        seat: Seat,
        card: DevelopmentCard,
    },
    MonopolyTaken {
        seat: Seat,
        resource: Resource,
        amount: u8,
    },
    YearOfPlentyTaken {
        seat: Seat,
        resources: ResourceCounts,
    },
    /// The longest road, or on maps with sea the longest trade route of roads and ships.
    LongestRoadChanged {
        holder: Option<Seat>,
        length: u8,
    },
    LargestArmyChanged {
        holder: Option<Seat>,
        knights: u8,
    },
    HarbourMasterChanged {
        seat: Option<Seat>,
    },
    /// The seat paid `level` of the track's commodity and raised the track to `level`.
    TrackRaised {
        seat: Seat,
        track: Track,
        level: u8,
    },
    /// The track's landmark went to `seat`; `corner` is its city, `None` while the seat has no free city or still
    /// chooses one in `Phase::PlaceLandmark`.
    LandmarkChanged {
        track: Track,
        seat: Seat,
        corner: Option<CornerId>,
    },
    /// Tide and Watchfires: the event die, rolled right after the production dice of the active seat's roll.
    EventDieRolled {
        seat: Seat,
        face: DieFace,
    },
    /// The tide gauge rose to `gauge`; at `TIDE_PEAK` the tide arrives.
    TideRose {
        gauge: u8,
    },
    /// The tide arrived: `strength` is every city on the board, `defence` the lit watchfire ranks per seat; held when
    /// their sum reached the strength.
    TideArrived {
        strength: u8,
        defence: Vec<u8>,
        held: bool,
    },
    /// The unique top defence of a held tide earned a Keeper's mark (1 point).
    KeepersMarkTaken {
        seat: Seat,
    },
    /// After an arrival every watchfire is dark and the gauge is back at 0.
    WatchfiresDarkened,
    /// The tide took the city: a settlement again, or an empty corner when no settlement piece was left (`removed`).
    CityFlooded {
        seat: Seat,
        corner: CornerId,
        removed: bool,
    },
    WallBuilt {
        seat: Seat,
        corner: CornerId,
    },
    /// The wall went down with its city.
    WallLost {
        seat: Seat,
        corner: CornerId,
    },
    WatchfireBuilt {
        seat: Seat,
        corner: CornerId,
    },
    WatchfireRaised {
        seat: Seat,
        corner: CornerId,
        rank: u8,
    },
    WatchfireLit {
        seat: Seat,
        corner: CornerId,
    },
    /// The watchfire moved and went dark.
    WatchfireMoved {
        seat: Seat,
        from: CornerId,
        to: CornerId,
    },
    /// `seat`'s watchfire was pushed off `from`; `to` is where it went, `None` when it was lost (no free corner). With
    /// several free corners it comes after the owner's choice in `Phase::Displaced`.
    WatchfireDisplaced {
        seat: Seat,
        from: CornerId,
        to: Option<CornerId>,
    },
    /// The watchfire at `corner` chased the robber and went dark; `RobberMoved` follows.
    RobberChased {
        seat: Seat,
        corner: CornerId,
    },
    /// Tide and Watchfires: `seat` drew from `track`'s deck; `card` only for the drawer, and for everyone when it is
    /// a point card, which is revealed at once.
    ProgressCardDrawn {
        seat: Seat,
        track: Track,
        card: Option<ProgressCard>,
    },
    /// Tide and Watchfires: the card went under its deck; the effect's events follow.
    ProgressCardPlayed {
        seat: Seat,
        card: ProgressCard,
    },
    /// Tide and Watchfires: a card from a hand above the limit went under its deck; `card` only for its owner.
    ProgressCardDiscarded {
        seat: Seat,
        track: Track,
        card: Option<ProgressCard>,
    },
    /// Tide and Watchfires: a card effect gave `seat` these cards from `from` (`None` is the bank); cards from a hand
    /// are named only for the two seats, everyone else gets empty counts.
    CardsTaken {
        seat: Seat,
        from: Option<Seat>,
        resources: ResourceCounts,
        #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
        #[schemars(with = "Option<CommodityCounts>")]
        commodities: CommodityCounts,
    },
    /// Tide and Watchfires: a Pedlar card put the Pedlar on `tile` next to `seat`'s building; `from` held it before.
    PedlarMoved {
        seat: Seat,
        tile: TileId,
        from: Option<Seat>,
    },
    TurnEnded {
        seat: Seat,
    },
    TurnStarted {
        seat: Seat,
    },
    /// 5–6 seats: the active seat ended its turn and its partner plays the build turn (no roll, no player trades).
    PartnerTurnStarted {
        seat: Seat,
    },
    PhaseChanged {
        phase: Phase,
    },
    GameWon {
        seat: Seat,
        points: u8,
    },
}

impl Event {
    /// The event as `viewer` may see it (`None` is a spectator): stolen resources, cards taken from a hand, bought and
    /// drawn cards are hidden from everyone not involved.
    pub fn visible_to(&self, viewer: Option<Seat>) -> Event {
        match self {
            Event::ResourceStolen { thief, victim, .. }
                if viewer != Some(*thief) && viewer != Some(*victim) =>
            {
                Event::ResourceStolen {
                    thief: *thief,
                    victim: *victim,
                    resource: None,
                    commodity: None,
                }
            }
            Event::DevelopmentCardBought { seat, .. } if viewer != Some(*seat) => {
                Event::DevelopmentCardBought {
                    seat: *seat,
                    card: None,
                }
            }
            Event::ProgressCardDrawn { seat, track, card }
                if viewer != Some(*seat) && !card.is_some_and(ProgressCard::is_point) =>
            {
                Event::ProgressCardDrawn {
                    seat: *seat,
                    track: *track,
                    card: None,
                }
            }
            Event::ProgressCardDiscarded { seat, track, .. } if viewer != Some(*seat) => {
                Event::ProgressCardDiscarded {
                    seat: *seat,
                    track: *track,
                    card: None,
                }
            }
            Event::CardsTaken {
                seat,
                from: Some(giver),
                ..
            } if viewer != Some(*seat) && viewer != Some(*giver) => Event::CardsTaken {
                seat: *seat,
                from: Some(*giver),
                resources: ResourceCounts::EMPTY,
                commodities: CommodityCounts::EMPTY,
            },
            other => other.clone(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stolen_resource_is_visible_only_to_thief_and_victim() {
        let stolen = Event::ResourceStolen {
            thief: 0,
            victim: 2,
            resource: Some(Resource::Ore),
            commodity: None,
        };
        let hidden = Event::ResourceStolen {
            thief: 0,
            victim: 2,
            resource: None,
            commodity: None,
        };

        assert_eq!(stolen.visible_to(Some(0)), stolen);
        assert_eq!(stolen.visible_to(Some(2)), stolen);
        assert_eq!(stolen.visible_to(Some(1)), hidden);
        assert_eq!(stolen.visible_to(None), hidden);
    }

    /// Classic events leave the commodity fields out, so classic records keep their stored form.
    #[test]
    fn classic_events_and_actions_serialise_without_commodity_fields() {
        let produced = Event::ResourcesProduced {
            seat: 1,
            resources: ResourceCounts::single(Resource::Wood, 2),
            commodities: CommodityCounts::EMPTY,
        };
        let json = serde_json::to_string(&produced).unwrap();
        assert_eq!(
            json,
            r#"{"type":"ResourcesProduced","seat":1,"resources":[0,2,0,0,0]}"#
        );
        assert_eq!(serde_json::from_str::<Event>(&json).unwrap(), produced);
        let stolen = Event::ResourceStolen {
            thief: 0,
            victim: 2,
            resource: None,
            commodity: None,
        };
        assert!(!serde_json::to_string(&stolen)
            .unwrap()
            .contains("commodity"));
        let trade = crate::action::Action::BankTrade {
            give: ResourceCounts::single(Resource::Wood, 4),
            receive: ResourceCounts::single(Resource::Ore, 1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };
        assert!(!serde_json::to_string(&trade)
            .unwrap()
            .contains("commodities"));
        let with_commodities = Event::ResourcesProduced {
            seat: 1,
            resources: ResourceCounts::single(Resource::Wood, 1),
            commodities: CommodityCounts::single(Commodity::Resin, 1),
        };
        let json = serde_json::to_string(&with_commodities).unwrap();
        assert_eq!(
            serde_json::from_str::<Event>(&json).unwrap(),
            with_commodities
        );
    }

    /// A Banquet draws from a hidden hand; a Market Bell's counts follow from one too, so no hand-to-hand move is named.
    #[test]
    fn cards_taken_from_a_hand_are_named_only_for_giver_and_taker() {
        let taken = Event::CardsTaken {
            seat: 0,
            from: Some(2),
            resources: ResourceCounts::single(Resource::Sheep, 1),
            commodities: CommodityCounts::single(Commodity::Resin, 1),
        };
        let hidden = Event::CardsTaken {
            seat: 0,
            from: Some(2),
            resources: ResourceCounts::EMPTY,
            commodities: CommodityCounts::EMPTY,
        };
        assert_eq!(taken.visible_to(Some(0)), taken);
        assert_eq!(taken.visible_to(Some(2)), taken);
        assert_eq!(taken.visible_to(Some(1)), hidden);
        assert_eq!(taken.visible_to(None), hidden);
        let from_bank = Event::CardsTaken {
            seat: 0,
            from: None,
            resources: ResourceCounts::single(Resource::Ore, 2),
            commodities: CommodityCounts::EMPTY,
        };
        assert_eq!(from_bank.visible_to(None), from_bank);
    }

    #[test]
    fn a_drawn_or_discarded_progress_card_is_visible_only_to_its_owner_unless_it_scores() {
        let drawn = |card| Event::ProgressCardDrawn {
            seat: 1,
            track: Track::Harbour,
            card,
        };
        let secret = drawn(Some(ProgressCard::Pedlar));
        assert_eq!(secret.visible_to(Some(1)), secret);
        assert_eq!(secret.visible_to(Some(0)), drawn(None));
        assert_eq!(secret.visible_to(None), drawn(None));
        let point = drawn(Some(ProgressCard::SeaCharter));
        assert_eq!(point.visible_to(Some(0)), point);

        let discarded = Event::ProgressCardDiscarded {
            seat: 2,
            track: Track::Foundry,
            card: Some(ProgressCard::Hoist),
        };
        assert_eq!(discarded.visible_to(Some(2)), discarded);
        assert_eq!(
            discarded.visible_to(Some(1)),
            Event::ProgressCardDiscarded {
                seat: 2,
                track: Track::Foundry,
                card: None
            }
        );
        let played = Event::ProgressCardPlayed {
            seat: 2,
            card: ProgressCard::Muster,
        };
        assert_eq!(played.visible_to(None), played);
    }

    #[test]
    fn bought_card_is_visible_only_to_the_buyer() {
        let bought = Event::DevelopmentCardBought {
            seat: 1,
            card: Some(DevelopmentCard::Knight),
        };

        assert_eq!(bought.visible_to(Some(1)), bought);
        assert_eq!(
            bought.visible_to(Some(0)),
            Event::DevelopmentCardBought {
                seat: 1,
                card: None
            }
        );
    }
}
