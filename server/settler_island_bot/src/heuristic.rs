mod evaluation;
mod hand;
mod progress;
mod sea;
mod tide;

use settler_island_game::{
    Action, CommodityCounts, OwnView, Phase, PlayerView, Purchase, Resource, ResourceCounts,
    Ruleset, Seat, TradeOffer, DISCARD_ABOVE_CARDS, MIN_LARGEST_ARMY,
};

use crate::Bot;
use evaluation::{
    city_value, has_open_site, port_point_worth, road_value, robber_blocks, robber_value,
    seat_production, site_value,
};
use hand::{bank_trade_toward, goal, keep_score, missing, offer_toward};

/// No trade partner this many points short of winning or closer.
const LEADER_MARGIN: u8 = 2;
/// Monopoly only pays when the others hold enough cards.
const MONOPOLY_MIN_CARDS: u32 = 5;

/// Places by pips and resource mix, builds city > settlement > card > road, and trades to finish builds.
pub(crate) struct HeuristicBot {
    offered_on_turn: Option<u32>,
}

impl HeuristicBot {
    pub(crate) fn new() -> HeuristicBot {
        HeuristicBot {
            offered_on_turn: None,
        }
    }

    fn decide(&mut self, view: &PlayerView, own: &OwnView, legal: &[Action]) -> Option<Action> {
        let seat = own.seat;
        let tide_mode = view.ruleset == Ruleset::TideAndWatchfires;
        match &view.phase {
            Phase::SetupSettlement { .. } => {
                let existing = seat_production(&view.board, seat);
                best(legal, |action| match action {
                    Action::PlaceSettlement { corner } => Some(site_value(
                        &view.board,
                        *corner,
                        &existing,
                        port_point_worth(view, seat),
                    )),
                    _ => None,
                })
            }
            Phase::SetupRoad { .. } | Phase::RoadBuilding { .. } => best_road(view, seat, legal),
            Phase::Roll if tide_mode => Some(tide::before_roll(view, seat, legal)),
            Phase::Roll => Some(before_roll(view, seat, legal)),
            Phase::Main if tide_mode => Some(self.tide_main_action(view, own, legal)),
            Phase::Main => Some(self.main_action(view, own, legal)),
            Phase::Discard { .. } => discard(view, own, legal),
            Phase::ChooseLode { .. } => lode_choice(view, own, legal),
            Phase::MoveRobber { .. } => best(legal, |action| match action {
                Action::MoveRobber { tile } => Some(robber_value(view, seat, *tile)),
                Action::MoveCorsair { tile, victim } => {
                    Some(sea::corsair_value(view, seat, *tile, *victim))
                }
                _ => None,
            }),
            Phase::Steal { .. } => steal(view, legal),
            Phase::TradeOffered { offer } => Some(answer_trade(view, own, offer, legal)),
            Phase::PlaceLandmark { .. } => tide::landmark_choice(view, seat, legal),
            Phase::Flooding { .. } => tide::flood_choice(view, seat, legal),
            Phase::Displaced { .. } => tide::relocation(view, legal),
            Phase::DiscardProgress => progress::discard_choice(view, seat, legal),
            Phase::ChooseProgressDeck { .. } => progress::deck_choice(view, seat, legal),
            Phase::Finished { .. } => None,
        }
    }

    fn main_action(&mut self, view: &PlayerView, own: &OwnView, legal: &[Action]) -> Action {
        let seat = own.seat;
        let hand = own.hand;
        let target = goal(view, seat, &hand);
        let choices = [
            knight(view, seat, legal),
            best(legal, |action| match action {
                Action::BuildCity { corner } => Some(city_value(
                    &view.board,
                    *corner,
                    port_point_worth(view, seat),
                )),
                _ => None,
            }),
            best(legal, |action| match action {
                Action::BuildSettlement { corner } => Some(sea::settlement_value(
                    view,
                    seat,
                    *corner,
                    &seat_production(&view.board, seat),
                )),
                _ => None,
            }),
            year_of_plenty(&hand, target, legal),
            monopoly(view, seat, &hand, target, legal),
            sea::ship_move(view, seat, legal),
            expansion(view, seat, legal),
            buy_card(&hand, target, legal),
            bank_trade(view, own, &hand, target, legal),
        ];
        // The offer is tried last because it records the turn.
        choices
            .into_iter()
            .flatten()
            .next()
            .or_else(|| self.offer(view, seat, &hand, target))
            .unwrap_or(Action::EndTurn)
    }

    /// Under Tide and Watchfires the goal model chooses; the open offer and the end of the turn come last.
    fn tide_main_action(&mut self, view: &PlayerView, own: &OwnView, legal: &[Action]) -> Action {
        if let Some(action) = tide::main_choice(view, own, legal) {
            return action;
        }
        let target = goal_of(view, own);
        self.offer(view, own.seat, &own.hand, target)
            .unwrap_or(Action::EndTurn)
    }

    /// At most one offer per turn: one spare card for the last missing one, to everybody.
    fn offer(
        &mut self,
        view: &PlayerView,
        seat: Seat,
        hand: &ResourceCounts,
        target: Purchase,
    ) -> Option<Action> {
        let points = view.players.get(usize::from(seat))?.points;
        let offered = self.offered_on_turn == Some(view.turn_number);
        // The build turn has no player trades.
        if offered || view.partner_turn || near_win(view, points) {
            return None;
        }
        let (give, receive) = offer_toward(hand, &target.cost())?;
        self.offered_on_turn = Some(view.turn_number);
        Some(Action::OfferTrade {
            give: ResourceCounts::single(give, 1),
            receive: ResourceCounts::single(receive, 1),
            to: None,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        })
    }
}

impl Bot for HeuristicBot {
    fn choose(&mut self, view: &PlayerView, legal: &[Action]) -> Action {
        let fallback = legal.first().cloned().unwrap_or(Action::EndTurn);
        let Some(own) = &view.own else {
            return fallback;
        };
        match self.decide(view, own, legal) {
            Some(action @ Action::OfferTrade { .. }) => action,
            Some(action) if legal.contains(&action) => action,
            decision => {
                // A decision outside the legal list means the bot's model of the rules drifted.
                debug_assert!(decision.is_none(), "illegal bot decision {decision:?}");
                fallback
            }
        }
    }
}

/// The legal action with the highest score; actions scored `None` are skipped.
fn best(legal: &[Action], score: impl Fn(&Action) -> Option<f64>) -> Option<Action> {
    legal
        .iter()
        .filter_map(|action| score(action).map(|value| (action, value)))
        .max_by(|first, second| first.1.total_cmp(&second.1))
        .map(|(action, _)| action.clone())
}

fn best_road(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    best(legal, |action| match action {
        Action::PlaceRoad { edge } | Action::BuildRoad { edge } => Some(road_value(
            &view.board,
            seat,
            *edge,
            port_point_worth(view, seat),
        )),
        Action::BuildShip { edge } => Some(sea::ship_value(view, seat, *edge, None)),
        _ => None,
    })
}

fn before_roll(view: &PlayerView, seat: Seat, legal: &[Action]) -> Action {
    if legal.contains(&Action::PlayKnight) && robber_blocks(&view.board, seat) {
        return Action::PlayKnight;
    }
    Action::RollDice
}

/// Against a blocked own tile, or when one more knight takes the largest army.
fn knight(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    if !legal.contains(&Action::PlayKnight) {
        return None;
    }
    let mine = view.players.get(usize::from(seat))?.knights_played + 1;
    let others_best = view
        .players
        .iter()
        .filter(|player| player.seat != seat)
        .map(|player| player.knights_played)
        .max()
        .unwrap_or(0);
    let takes_army =
        view.largest_army != Some(seat) && mine >= MIN_LARGEST_ARMY && mine > others_best;
    (takes_army || robber_blocks(&view.board, seat)).then_some(Action::PlayKnight)
}

/// Only when the two cards complete the goal.
fn year_of_plenty(hand: &ResourceCounts, target: Purchase, legal: &[Action]) -> Option<Action> {
    legal
        .iter()
        .find(|action| {
            let Action::PlayYearOfPlenty { first, second } = action else {
                return false;
            };
            let mut gained = *hand;
            gained.set(*first, gained.get(*first).saturating_add(1));
            gained.set(*second, gained.get(*second).saturating_add(1));
            !missing(hand, &target.cost()).is_empty() && missing(&gained, &target.cost()).is_empty()
        })
        .cloned()
}

/// Takes the goal's most-missing resource when the others hold enough cards.
fn monopoly(
    view: &PlayerView,
    seat: Seat,
    hand: &ResourceCounts,
    target: Purchase,
    legal: &[Action],
) -> Option<Action> {
    let others: u32 = view
        .players
        .iter()
        .filter(|player| player.seat != seat)
        .map(|player| u32::from(player.resource_count))
        .sum();
    if others < MONOPOLY_MIN_CARDS {
        return None;
    }
    let needed = missing(hand, &target.cost());
    let resource = Resource::ALL
        .into_iter()
        .filter(|resource| needed.get(*resource) > 0)
        .max_by_key(|resource| needed.get(*resource))?;
    let action = Action::PlayMonopoly { resource };
    legal.contains(&action).then_some(action)
}

/// Roads (bought or from the card) only while no free site touches an own road.
fn expansion(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    let player = view.players.get(usize::from(seat))?;
    let open_site = has_open_site(&view.board, seat) && !sea::explores(view, seat);
    if player.settlements_left == 0 || open_site {
        return None;
    }
    let road = best(legal, |action| match action {
        Action::BuildRoad { edge } => Some(road_value(
            &view.board,
            seat,
            *edge,
            port_point_worth(view, seat),
        ))
        .filter(|value| *value > 0.0),
        _ => None,
    });
    let card = (player.roads_left >= 2 && legal.contains(&Action::PlayRoadBuilding))
        .then_some(Action::PlayRoadBuilding);
    let ship = sea::best_ship_build(view, seat, legal);
    let sailing = match (road, ship) {
        (Some(road), Some((ship, ship_worth))) => {
            let road_worth = road_worth(view, seat, &road);
            Some(if ship_worth > road_worth { ship } else { road })
        }
        (road, ship) => road.or(ship.map(|(ship, _)| ship)),
    };
    card.or(sailing)
}

fn road_worth(view: &PlayerView, seat: Seat, action: &Action) -> f64 {
    match action {
        Action::BuildRoad { edge } => {
            road_value(&view.board, seat, *edge, port_point_worth(view, seat))
        }
        _ => 0.0,
    }
}

/// When the card is the goal, or when paying for it leaves the goal no further away.
fn buy_card(hand: &ResourceCounts, target: Purchase, legal: &[Action]) -> Option<Action> {
    if !legal.contains(&Action::BuyDevelopmentCard) {
        return None;
    }
    let mut after = *hand;
    after.try_remove(&Purchase::DevelopmentCard.cost()).ok()?;
    let keeps_goal =
        missing(&after, &target.cost()).total() == missing(hand, &target.cost()).total();
    (target == Purchase::DevelopmentCard || keeps_goal).then_some(Action::BuyDevelopmentCard)
}

/// Trades that finish the goal, or any step toward it while a seven would cost cards.
fn bank_trade(
    view: &PlayerView,
    own: &OwnView,
    hand: &ResourceCounts,
    target: Purchase,
    legal: &[Action],
) -> Option<Action> {
    let complete_only = hand.total() <= DISCARD_ABOVE_CARDS;
    let (give, receive) = bank_trade_toward(
        hand,
        &target.cost(),
        &own.bank_rates,
        &view.bank,
        complete_only,
    )?;
    let action = Action::BankTrade {
        give: ResourceCounts::single(give, own.bank_rates.get(give)),
        receive: ResourceCounts::single(receive, 1),
        give_commodities: CommodityCounts::EMPTY,
        receive_commodities: CommodityCounts::EMPTY,
    };
    legal.contains(&action).then_some(action)
}

/// The build to save for: the goal model's under Tide and Watchfires, else the classic one.
fn goal_of(view: &PlayerView, own: &OwnView) -> Purchase {
    let classic = || goal(view, own.seat, &own.hand);
    if view.ruleset != Ruleset::TideAndWatchfires {
        return classic();
    }
    tide::saving_target(view, own).unwrap_or_else(classic)
}

fn discard(view: &PlayerView, own: &OwnView, legal: &[Action]) -> Option<Action> {
    let target = goal_of(view, own);
    let scored = legal.iter().filter_map(|action| {
        let Action::Discard {
            resources,
            commodities,
        } = action
        else {
            return None;
        };
        let mut kept = own.hand;
        kept.try_remove(resources).ok()?;
        let commodity_score = match own.commodities {
            Some(mut kept_commodities) => {
                kept_commodities.try_remove(commodities).ok()?;
                tide::commodity_keep_score(view, own.seat, &kept_commodities)
            }
            None => 0,
        };
        Some((action, keep_score(&kept, target) + commodity_score))
    });
    scored
        .max_by_key(|(_, score)| *score)
        .map(|(action, _)| action.clone())
}

/// The pick that leaves the hand closest to the goal.
fn lode_choice(view: &PlayerView, own: &OwnView, legal: &[Action]) -> Option<Action> {
    let target = goal_of(view, own);
    let scored = legal.iter().filter_map(|action| {
        let Action::ChooseLode { resources } = action else {
            return None;
        };
        let kept = own.hand.checked_add(resources)?;
        Some((action, keep_score(&kept, target)))
    });
    scored
        .max_by_key(|(_, score)| *score)
        .map(|(action, _)| action.clone())
}

/// From the seat with the most public points, then the most cards.
fn steal(view: &PlayerView, legal: &[Action]) -> Option<Action> {
    legal
        .iter()
        .filter_map(|action| match action {
            Action::Steal { victim } => view
                .players
                .get(usize::from(*victim))
                .map(|player| (action, (player.points, player.resource_count))),
            _ => None,
        })
        .max_by_key(|(_, rank)| *rank)
        .map(|(action, _)| action.clone())
}

/// Too close to the win target to help.
fn near_win(view: &PlayerView, points: u8) -> bool {
    points >= view.points_to_win.saturating_sub(LEADER_MARGIN)
}

/// Own offers settle with the weakest accepting seat; foreign offers are accepted when they help the goal.
fn answer_trade(view: &PlayerView, own: &OwnView, offer: &TradeOffer, legal: &[Action]) -> Action {
    let partner = legal
        .iter()
        .filter_map(|action| match action {
            Action::ConfirmTrade { with } => view.players.get(usize::from(*with)),
            _ => None,
        })
        .filter(|player| !near_win(view, player.points))
        .min_by_key(|player| player.points);
    if let Some(player) = partner {
        return Action::ConfirmTrade { with: player.seat };
    }
    if legal.contains(&Action::CancelTrade) {
        return Action::CancelTrade;
    }
    if legal.contains(&Action::AcceptTrade) && helps_goal(view, own, offer) {
        return Action::AcceptTrade;
    }
    Action::RejectTrade
}

/// We receive `give` and pay `receive`: accept a gift, or a trade that closes the gap to the goal without opening another.
fn helps_goal(view: &PlayerView, own: &OwnView, offer: &TradeOffer) -> bool {
    let Some(offerer) = view.players.get(usize::from(offer.offerer)) else {
        return false;
    };
    let mut after = own.hand;
    if after.try_remove(&offer.receive).is_err() || near_win(view, offerer.points) {
        return false;
    }
    // Commodities are not weighed yet, so the bot never pays them.
    if !offer.receive_commodities.is_empty() {
        return false;
    }
    // A gift costs nothing, so any card is welcome.
    if offer.receive.is_empty() {
        return true;
    }
    for resource in Resource::ALL {
        after.set(
            resource,
            after.get(resource).saturating_add(offer.give.get(resource)),
        );
    }
    let cost = goal_of(view, own).cost();
    let (before, now) = (missing(&own.hand, &cost), missing(&after, &cost));
    let opens_gap = Resource::ALL
        .into_iter()
        .any(|resource| now.get(resource) > before.get(resource));
    now.total() < before.total() && !opens_gap
}

#[cfg(test)]
mod tests {
    use super::*;
    use evaluation::corner_production;
    use settler_island_game::{
        BuildingKind, CornerId, Game, GameSettings, OwedDiscard, OwedLode, Resume, RuleOptions,
        Ruleset, Scenario, TileId,
    };

    /// A real board after four heuristic bots placed their setup pieces.
    fn after_setup(seed: u64) -> Game {
        let settings = GameSettings {
            seats: 4,
            points_to_win: 10,
            seed,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        };
        let mut game = Game::new(settings).unwrap();
        let mut bots: Vec<HeuristicBot> = (0..4).map(|_| HeuristicBot::new()).collect();
        while *game.phase() != Phase::Roll {
            let seat = game.current_seat();
            let action =
                bots[usize::from(seat)].choose(&game.view(Some(seat)), &game.legal_actions(seat));
            game.apply(seat, action).unwrap();
        }
        game
    }

    fn view_with(game: &Game, phase: Phase, hand: ResourceCounts) -> PlayerView {
        let mut view = game.view(Some(0));
        view.phase = phase;
        if let Some(own) = view.own.as_mut() {
            own.hand = hand;
        }
        view
    }

    fn settlements_of(view: &PlayerView, seat: Seat) -> Vec<CornerId> {
        view.board
            .corner_ids()
            .filter(|corner| {
                view.board.building(*corner).is_some_and(|building| {
                    building.seat == seat && building.kind == BuildingKind::Settlement
                })
            })
            .collect()
    }

    fn seats_on(view: &PlayerView, tile: TileId) -> Vec<Seat> {
        view.board
            .tile(tile)
            .unwrap()
            .corners
            .iter()
            .filter_map(|corner| view.board.building(*corner))
            .map(|building| building.seat)
            .collect()
    }

    #[test]
    fn first_settlement_is_close_to_the_most_pips() {
        let pips = |view: &PlayerView, corner: CornerId| -> u32 {
            corner_production(&view.board, corner).iter().sum()
        };
        for seed in 0..20 {
            let game = Game::new(GameSettings {
                seats: 4,
                points_to_win: 10,
                seed,
                rules: RuleOptions::default(),
                scenario: Scenario::Classic,
                ruleset: Ruleset::Classic,
            })
            .unwrap();
            let view = game.view(Some(0));
            let legal = game.legal_actions(0);
            let most = view
                .board
                .corner_ids()
                .map(|corner| pips(&view, corner))
                .max()
                .unwrap();

            let Action::PlaceSettlement { corner } = HeuristicBot::new().choose(&view, &legal)
            else {
                panic!("no settlement placed");
            };

            // Resource mix and ports may cost a few pips, never more.
            let taken = pips(&view, corner);
            assert!(taken + 5 >= most, "seed {seed}: {taken} of {most} pips");
        }
    }

    /// A port corner whose plain site value trails a non-port corner by less than a port point is worth.
    fn close_port_and_inland_corners(view: &PlayerView) -> Option<(CornerId, CornerId)> {
        let value = |corner| site_value(&view.board, corner, &[0; 5], 0.0);
        let has_port = |corner: &CornerId| {
            view.board
                .corner(*corner)
                .is_some_and(|location| location.port.is_some())
        };
        let sites: Vec<CornerId> = view
            .board
            .corner_ids()
            .filter(|corner| view.board.is_settlement_site(*corner))
            .collect();
        sites
            .iter()
            .filter(|corner| has_port(corner))
            .find_map(|port| {
                sites
                    .iter()
                    .find(|inland| {
                        let lead = value(**inland) - value(*port);
                        !has_port(inland) && lead > 0.5 && lead < 2.0
                    })
                    .map(|inland| (*port, *inland))
            })
    }

    #[test]
    fn prefers_a_port_corner_while_the_harbour_master_is_open() {
        let (mut view, (port, inland)) = (0..100)
            .find_map(|seed| {
                let game = Game::new(GameSettings {
                    seats: 4,
                    points_to_win: 10,
                    seed,
                    rules: RuleOptions::default(),
                    scenario: Scenario::Classic,
                    ruleset: Ruleset::Classic,
                })
                .unwrap();
                let view = game.view(Some(0));
                close_port_and_inland_corners(&view).map(|pair| (view, pair))
            })
            .unwrap();
        let legal = vec![
            Action::PlaceSettlement { corner: port },
            Action::PlaceSettlement { corner: inland },
        ];
        let choose = |view: &PlayerView| HeuristicBot::new().choose(view, &legal);

        assert_eq!(choose(&view), legal[1]);
        view.rules.harbour_master = true;
        assert_eq!(choose(&view), legal[0]);
        view.harbour_master = Some(0);
        assert_eq!(choose(&view), legal[1]);
    }

    #[test]
    fn robber_hits_the_leader_and_spares_own_tiles() {
        let game = after_setup(3);
        let phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        let mut view = view_with(&game, phase, ResourceCounts::default());
        view.players[2].points = 6;
        let legal: Vec<Action> = view
            .board
            .tile_ids()
            .filter(|tile| *tile != view.board.robber())
            .map(|tile| Action::MoveRobber { tile })
            .collect();

        let Action::MoveRobber { tile } = HeuristicBot::new().choose(&view, &legal) else {
            panic!("no robber move");
        };

        let seats = seats_on(&view, tile);
        assert!(seats.contains(&2), "{seats:?}");
        assert!(!seats.contains(&0), "{seats:?}");
    }

    #[test]
    fn steals_from_the_seat_with_most_points() {
        let game = after_setup(1);
        let phase = Phase::Steal {
            tile: TileId(0),
            resume: Resume::Main,
        };
        let mut view = view_with(&game, phase, ResourceCounts::default());
        view.players[3].points = 5;
        let legal = vec![Action::Steal { victim: 1 }, Action::Steal { victim: 3 }];

        assert_eq!(
            HeuristicBot::new().choose(&view, &legal),
            Action::Steal { victim: 3 }
        );
    }

    #[test]
    fn discard_keeps_the_city_cards() {
        let game = after_setup(2);
        let hand = ResourceCounts::new([0, 2, 2, 2, 3]);
        let phase = Phase::Discard {
            owed: vec![OwedDiscard { seat: 0, cards: 4 }],
        };
        let view = view_with(&game, phase, hand);
        let legal: Vec<Action> = [
            [0, 2, 0, 2, 0],
            [0, 1, 1, 0, 2],
            [0, 2, 2, 0, 0],
            [0, 0, 2, 2, 0],
        ]
        .into_iter()
        .map(|counts| Action::Discard {
            resources: ResourceCounts::new(counts),
            commodities: CommodityCounts::EMPTY,
        })
        .collect();

        assert_eq!(HeuristicBot::new().choose(&view, &legal), legal[2]);
    }

    #[test]
    fn lode_choice_completes_the_city() {
        let game = after_setup(2);
        let hand = ResourceCounts::new([0, 0, 0, 2, 1]);
        let phase = Phase::ChooseLode {
            owed: vec![OwedLode { seat: 0, cards: 2 }],
        };
        let view = view_with(&game, phase, hand);
        let legal: Vec<Action> = [
            [1, 1, 0, 0, 0],
            [0, 0, 0, 1, 1],
            [0, 0, 0, 0, 2],
            [0, 0, 2, 0, 0],
        ]
        .into_iter()
        .map(|counts| Action::ChooseLode {
            resources: ResourceCounts::new(counts),
        })
        .collect();

        assert_eq!(HeuristicBot::new().choose(&view, &legal), legal[2]);
    }

    #[test]
    fn city_comes_before_settlement_and_card() {
        let game = after_setup(4);
        let view = view_with(&game, Phase::Main, ResourceCounts::new([1, 1, 1, 3, 3]));
        let corner = settlements_of(&view, 0)[0];
        let legal = vec![
            Action::BuyDevelopmentCard,
            Action::BuildSettlement {
                corner: CornerId(0),
            },
            Action::BuildCity { corner },
            Action::EndTurn,
        ];

        assert_eq!(
            HeuristicBot::new().choose(&view, &legal),
            Action::BuildCity { corner }
        );
    }

    #[test]
    fn build_turn_builds_the_affordable_city() {
        let game = after_setup(4);
        let mut view = view_with(&game, Phase::Main, ResourceCounts::new([1, 1, 1, 3, 3]));
        view.partner_turn = true;
        let corner = settlements_of(&view, 0)[0];
        let legal = vec![
            Action::BuyDevelopmentCard,
            Action::BuildCity { corner },
            Action::EndTurn,
        ];

        assert_eq!(
            HeuristicBot::new().choose(&view, &legal),
            Action::BuildCity { corner }
        );
    }

    #[test]
    fn build_turn_ends_when_nothing_useful_is_affordable() {
        let game = after_setup(4);
        let mut view = view_with(&game, Phase::Main, ResourceCounts::new([1, 0, 0, 0, 0]));
        view.partner_turn = true;
        let legal = vec![Action::EndTurn];

        assert_eq!(HeuristicBot::new().choose(&view, &legal), Action::EndTurn);
    }

    #[test]
    fn offers_a_held_card_once_per_turn() {
        let game = after_setup(5);
        let view = view_with(&game, Phase::Main, ResourceCounts::new([1, 0, 0, 2, 2]));
        let legal = vec![Action::EndTurn];
        let mut bot = HeuristicBot::new();

        let first = bot.choose(&view, &legal);
        let second = bot.choose(&view, &legal);

        assert_eq!(
            first,
            Action::OfferTrade {
                give: ResourceCounts::single(Resource::Clay, 1),
                receive: ResourceCounts::single(Resource::Ore, 1),
                to: None,
                give_commodities: CommodityCounts::EMPTY,
                receive_commodities: CommodityCounts::EMPTY,
            }
        );
        assert_eq!(second, Action::EndTurn);
    }

    #[test]
    fn knight_before_the_roll_only_when_the_robber_blocks_an_own_tile() {
        let legal = vec![Action::RollDice, Action::PlayKnight];
        let mut game = after_setup(6);
        let mut bots: Vec<HeuristicBot> = (0..4).map(|_| HeuristicBot::new()).collect();
        let mut seen_blocked = false;
        let mut seen_free = false;
        while !(seen_blocked && seen_free) {
            let seat = game.pending_seats()[0];
            let view = game.view(Some(seat));
            if view.phase == Phase::Roll {
                let blocked = robber_blocks(&view.board, seat);
                let expected = if blocked {
                    Action::PlayKnight
                } else {
                    Action::RollDice
                };
                assert_eq!(HeuristicBot::new().choose(&view, &legal), expected);
                seen_blocked |= blocked;
                seen_free |= !blocked;
            }
            let action = bots[usize::from(seat)].choose(&view, &game.legal_actions(seat));
            game.apply(seat, action).unwrap();
        }
    }

    /// Seat 1 offers `give` for `receive` to us; our hand saves for a city (one ore short).
    fn offered_view(give: Resource, receive: Resource, offerer_points: u8) -> PlayerView {
        let game = after_setup(7);
        let hand = ResourceCounts::new([1, 0, 0, 2, 2]);
        let offer = TradeOffer {
            offerer: 1,
            give: ResourceCounts::single(give, 1),
            receive: ResourceCounts::single(receive, 1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
            addressed: None,
            answers: Vec::new(),
        };
        let mut view = view_with(&game, Phase::TradeOffered { offer }, hand);
        view.players[1].points = offerer_points;
        view
    }

    fn answer(view: &PlayerView) -> Action {
        let legal = vec![Action::AcceptTrade, Action::RejectTrade];
        HeuristicBot::new().choose(view, &legal)
    }

    #[test]
    fn accepts_an_offer_that_completes_the_build() {
        let view = offered_view(Resource::Ore, Resource::Clay, 3);

        assert_eq!(answer(&view), Action::AcceptTrade);
    }

    #[test]
    fn rejects_an_offer_that_takes_a_needed_card() {
        let view = offered_view(Resource::Ore, Resource::Wheat, 3);

        assert_eq!(answer(&view), Action::RejectTrade);
    }

    #[test]
    fn rejects_an_offer_that_does_not_help() {
        let view = offered_view(Resource::Sheep, Resource::Clay, 3);

        assert_eq!(answer(&view), Action::RejectTrade);
    }

    #[test]
    fn accepts_a_gift_it_does_not_need_unless_the_giver_is_near_the_win() {
        let mut view = offered_view(Resource::Sheep, Resource::Clay, 3);
        if let Phase::TradeOffered { offer } = &mut view.phase {
            offer.receive = ResourceCounts::default();
        }
        assert_eq!(answer(&view), Action::AcceptTrade);

        view.players[1].points = 8;
        assert_eq!(answer(&view), Action::RejectTrade);
    }

    #[test]
    fn rejects_a_good_offer_from_a_seat_near_the_win() {
        let mut view = offered_view(Resource::Ore, Resource::Clay, 8);
        assert_eq!(answer(&view), Action::RejectTrade);

        view.points_to_win = 15;
        assert_eq!(answer(&view), Action::AcceptTrade);
    }
}
