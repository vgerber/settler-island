//! Tide and Watchfires: candidate goals scored in points, then the action that advances the best one.

use settler_island_game::{
    Action, BuildingKind, Commodity, CommodityCounts, CornerId, OwnView, PlayerView,
    ProgressTarget, Purchase, Resource, ResourceCounts, Seat, TileId, Track, DISCARD_ABOVE_CARDS,
    LANDMARK_LEVEL, LANDMARK_POINTS, MAX_TRACK_LEVEL, MAX_WALLS, PERK_LEVEL, PROGRESS_HAND_LIMIT,
};

use super::evaluation::{
    city_value, corner_production, has_open_site, port_point_worth, robber_blocks, robber_value,
};
use super::hand::missing;
use super::{bank_trade, best, expansion, progress};

/// A city adds one point over its settlement; its extra production and commodity make it worth a little more.
const CITY_WORTH: f64 = 1.3;
const SETTLEMENT_WORTH: f64 = 1.2;
/// A flooded city costs its point, its production and its wall.
const CITY_LOSS: f64 = 1.5;
const KEEPERS_MARK_WORTH: f64 = 1.0;
/// A wall keeps about two cards on the next 7.
const WALL_WORTH: f64 = 0.5;
/// Each missing card makes a goal this much less pressing than an affordable one.
const MISSING_CARD_DISCOUNT: f64 = 0.25;
/// A track level raises the chance to draw progress cards.
const TRACK_DRAW_WORTH: f64 = 0.3;
const HARBOUR_PERK_WORTH: f64 = 0.6;
const LAMPLIGHTERS_PERK_WORTH: f64 = 0.4;
const FOUNDRY_PERK_WORTH: f64 = 0.6;
/// A level on the way to an unclaimed landmark carries this share of the landmark per level.
const LANDMARK_RACE_SHARE: f64 = 0.25;
/// Half the event die's faces are tide faces.
const TIDE_FACE_CHANCE: f64 = 0.5;
/// A watchfire acting goes dark; with the tide this many steps away or fewer it stays lit.
const ACT_MIN_STEPS: u8 = 3;
/// A watchfire on a free settlement site takes it from the own next settlement.
const BLOCKED_SITE_PENALTY: f64 = 10.0;
/// A walled city loses its wall with it.
const WALL_CITY_WORTH: f64 = 3.0;
/// Commodities missing for a track's next level weigh like this many goal-card points when discarding.
const COMMODITY_KEEP_WEIGHT: i64 = 4;
/// Set the Dice is worth playing when the chosen total yields at least this many cards.
const SET_DICE_MIN_YIELD: u32 = 3;
const DICE_DRAW_WORTH: f64 = 0.2;
const SEVEN: u8 = 7;

/// What the seat may spend its resources on.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Goal {
    Defend,
    City,
    Settlement,
    Wall,
}

/// The goals worth pursuing, most pressing first.
fn ranked_goals(view: &PlayerView, own: &OwnView) -> Vec<(Goal, Purchase)> {
    let mut scored: Vec<(Goal, Purchase, f64)> =
        [Goal::Defend, Goal::City, Goal::Settlement, Goal::Wall]
            .into_iter()
            .filter_map(|goal| {
                let worth = goal_worth(view, own, goal);
                let purchase = goal_purchase(view, own.seat, goal);
                let short = missing(&own.hand, &purchase.cost()).total();
                (worth > 0.0).then(|| {
                    let priority = worth / (1.0 + MISSING_CARD_DISCOUNT * f64::from(short));
                    (goal, purchase, priority)
                })
            })
            .collect();
    scored.sort_by(|first, second| second.2.total_cmp(&first.2));
    scored
        .into_iter()
        .map(|(goal, purchase, _)| (goal, purchase))
        .collect()
}

fn goal_worth(view: &PlayerView, own: &OwnView, goal: Goal) -> f64 {
    let seat = own.seat;
    let Some(player) = view.players.get(usize::from(seat)) else {
        return 0.0;
    };
    match goal {
        Goal::Defend => arrival_chance(view) * defence_stake(view, seat, lit_defence(view, seat)),
        Goal::City
            if player.cities_left > 0 && has_building(view, seat, BuildingKind::Settlement) =>
        {
            CITY_WORTH
        }
        Goal::Settlement if player.settlements_left > 0 && has_open_site(&view.board, seat) => {
            SETTLEMENT_WORTH
        }
        Goal::Wall if needs_wall(view, own) => WALL_WORTH,
        _ => 0.0,
    }
}

fn goal_purchase(view: &PlayerView, seat: Seat, goal: Goal) -> Purchase {
    match goal {
        Goal::Defend if dark_ranks(view, seat) > 0 => Purchase::Lighting,
        Goal::Defend => Purchase::Watchfire,
        Goal::City => Purchase::City,
        Goal::Settlement => Purchase::Settlement,
        Goal::Wall => Purchase::Wall,
    }
}

/// The build the seat saves for; `None` when no goal is open.
pub(crate) fn saving_target(view: &PlayerView, own: &OwnView) -> Option<Purchase> {
    ranked_goals(view, own)
        .into_iter()
        .map(|(_, purchase)| purchase)
        .next()
}

/// The main-phase choice before the open offer and the end of the turn.
pub(crate) fn main_choice(view: &PlayerView, own: &OwnView, legal: &[Action]) -> Option<Action> {
    let goals = ranked_goals(view, own);
    let saving = goals.first().map(|(_, purchase)| *purchase);
    if let Some(play) = progress::best_play(view, own, legal, saving, false) {
        return Some(play);
    }
    if let Some(trade) = landmark_trade(view, own, legal) {
        return Some(trade);
    }
    if let Some(raise) = best_raise(view, own.seat, legal) {
        return Some(raise);
    }
    for (goal, _) in &goals {
        if let Some(action) = advance(view, own.seat, *goal, legal) {
            return Some(action);
        }
    }
    let choices = [
        chase_robber(view, own.seat, legal),
        expansion(view, own.seat, legal),
        saving.and_then(|target| bank_trade(view, own, &own.hand, target, legal)),
        saving.and_then(|target| spare_commodity_trade(view, own, target, legal)),
        progress::best_play(view, own, legal, saving, true),
    ];
    choices.into_iter().flatten().next()
}

/// The legal action that builds toward `goal` now, if any.
fn advance(view: &PlayerView, seat: Seat, goal: Goal, legal: &[Action]) -> Option<Action> {
    match goal {
        Goal::Defend => defend(view, seat, legal),
        Goal::City => best(legal, |action| match action {
            Action::BuildCity { corner } => Some(city_value(
                &view.board,
                *corner,
                port_point_worth(view, seat),
            )),
            _ => None,
        }),
        Goal::Settlement => best(legal, |action| match action {
            Action::BuildSettlement { corner } => Some(super::sea::settlement_value(
                view,
                seat,
                *corner,
                &super::evaluation::seat_production(&view.board, seat),
            )),
            _ => None,
        }),
        Goal::Wall => best(legal, |action| match action {
            Action::BuildWall { corner } => Some(city_value(&view.board, *corner, 0.0)),
            _ => None,
        }),
    }
}

/// Light a dark watchfire first, then raise a lit one, then build a torch, while the stake asks for more.
fn defend(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    let light = best(legal, |action| match action {
        Action::LightWatchfire { corner } => view
            .board
            .watchfire(*corner)
            .map(|watchfire| f64::from(watchfire.rank)),
        _ => None,
    });
    if light.is_some() {
        return light;
    }
    let potential = lit_defence(view, seat) + dark_ranks(view, seat);
    if defence_stake(view, seat, potential) <= 0.0 {
        return None;
    }
    let is_lit = |corner: &CornerId| {
        view.board
            .watchfire(*corner)
            .is_some_and(|watchfire| watchfire.lit)
    };
    let raise_lit = legal
        .iter()
        .find(|action| matches!(action, Action::RaiseWatchfire { corner } if is_lit(corner)));
    if let Some(raise) = raise_lit {
        return Some(raise.clone());
    }
    let build = best(legal, |action| match action {
        Action::BuildWatchfire { corner } => Some(watchfire_site_value(view, *corner)),
        _ => None,
    });
    let raise_dark = legal
        .iter()
        .find(|action| matches!(action, Action::RaiseWatchfire { .. }))
        .cloned();
    build.or(raise_dark)
}

/// Points at stake at the next arrival with `defence` for the seat: a flooded city, or a Keeper's mark within reach.
pub(crate) fn defence_stake(view: &PlayerView, seat: Seat, defence: u8) -> f64 {
    let Some(tide) = &view.tide else {
        return 0.0;
    };
    let others: Vec<(Seat, u8)> = tide
        .defence
        .iter()
        .enumerate()
        .map(|(index, ranks)| (index as Seat, *ranks))
        .filter(|(other, _)| *other != seat)
        .collect();
    let others_total: u32 = others.iter().map(|(_, ranks)| u32::from(*ranks)).sum();
    let total = others_total + u32::from(defence);
    let strength = u32::from(tide.strength);
    let others_lowest = others
        .iter()
        .filter(|(other, _)| floodable_cities(view, *other) > 0)
        .map(|(_, ranks)| *ranks)
        .min()
        .unwrap_or(u8::MAX);
    let others_highest = others.iter().map(|(_, ranks)| *ranks).max().unwrap_or(0);
    let mut stake = 0.0;
    if floodable_cities(view, seat) > 0 && total < strength && defence <= others_lowest {
        stake += CITY_LOSS;
    }
    // One more rank would make the seat the unique top of a held tide.
    if defence <= others_highest && total + 1 >= strength {
        stake += KEEPERS_MARK_WORTH;
    }
    stake
}

/// The chance that the tide arrives within one round of rolls.
pub(crate) fn arrival_chance(view: &PlayerView) -> f64 {
    let Some(tide) = &view.tide else {
        return 0.0;
    };
    let steps = tide.gauge_peak.saturating_sub(tide.gauge);
    let seats = view.players.len();
    // With paired turns (5–6 seats) only every second turn rolls.
    let rolls = if seats > 4 { seats.div_ceil(2) } else { seats };
    at_least(rolls, usize::from(steps), TIDE_FACE_CHANCE)
}

/// The chance of at least `wanted` successes in `trials`, each with `chance`.
fn at_least(trials: usize, wanted: usize, chance: f64) -> f64 {
    if wanted == 0 {
        return 1.0;
    }
    let mut below = 0.0;
    let mut combinations = 1.0;
    for successes in 0..wanted.min(trials + 1) {
        if successes > 0 {
            combinations = combinations * (trials + 1 - successes) as f64 / successes as f64;
        }
        below += combinations
            * chance.powi(successes as i32)
            * (1.0 - chance).powi((trials - successes) as i32);
    }
    (1.0 - below).max(0.0)
}

fn lit_defence(view: &PlayerView, seat: Seat) -> u8 {
    view.tide
        .as_ref()
        .and_then(|tide| tide.defence.get(usize::from(seat)).copied())
        .unwrap_or(0)
}

fn dark_ranks(view: &PlayerView, seat: Seat) -> u8 {
    view.board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat && !watchfire.lit)
        .map(|(_, watchfire)| watchfire.rank)
        .sum()
}

fn has_building(view: &PlayerView, seat: Seat, kind: BuildingKind) -> bool {
    view.board
        .buildings_of(seat)
        .any(|(_, building)| building.kind == kind)
}

/// Own cities the tide can take: every city but the landmark ones.
fn floodable_cities(view: &PlayerView, seat: Seat) -> usize {
    view.board
        .buildings_of(seat)
        .filter(|(corner, building)| {
            building.kind == BuildingKind::City && !is_landmark(view, *corner)
        })
        .count()
}

fn is_landmark(view: &PlayerView, corner: CornerId) -> bool {
    view.tide.as_ref().is_some_and(|tide| {
        tide.landmarks
            .iter()
            .flatten()
            .any(|landmark| landmark.corner == Some(corner))
    })
}

/// Holding at least as many cards as a 7 lets keep, with a city still free for a wall.
fn needs_wall(view: &PlayerView, own: &OwnView) -> bool {
    let Some(works) = view
        .players
        .get(usize::from(own.seat))
        .and_then(|player| player.city_works.as_ref())
    else {
        return false;
    };
    let cards = own.hand.total() + own.commodities.map_or(0, |commodities| commodities.total());
    let limit = DISCARD_ABOVE_CARDS + 2 * u32::from(works.walls);
    let free_city = view
        .board
        .buildings_of(own.seat)
        .any(|(corner, building)| building.kind == BuildingKind::City && !view.board.wall(corner));
    works.walls < MAX_WALLS && free_city && cards >= limit
}

fn levels(view: &PlayerView, seat: Seat) -> Option<[u8; 3]> {
    view.players
        .get(usize::from(seat))?
        .city_works
        .as_ref()
        .map(|works| works.levels)
}

/// The worth of the seat's next level in `track`; `None` at the top.
pub(crate) fn track_score(view: &PlayerView, seat: Seat, track: Track) -> Option<f64> {
    let level = levels(view, seat)?[track.index()];
    if level >= MAX_TRACK_LEVEL {
        return None;
    }
    let next = level + 1;
    let perk = match track {
        _ if next != PERK_LEVEL => 0.0,
        Track::Harbour => HARBOUR_PERK_WORTH,
        Track::Lamplighters => LAMPLIGHTERS_PERK_WORTH,
        Track::Foundry => FOUNDRY_PERK_WORTH,
    };
    Some(TRACK_DRAW_WORTH + perk + landmark_gain(view, seat, track, next))
}

/// Points the level `next` wins in the landmark race: all of the landmark when it takes it, a share on the way.
fn landmark_gain(view: &PlayerView, seat: Seat, track: Track, next: u8) -> f64 {
    let Some(tide) = &view.tide else {
        return 0.0;
    };
    let landmark_points = f64::from(LANDMARK_POINTS);
    let Some(holder) = tide.landmarks[track.index()] else {
        if next >= LANDMARK_LEVEL {
            return landmark_points;
        }
        return landmark_points * LANDMARK_RACE_SHARE * f64::from(next) / f64::from(LANDMARK_LEVEL);
    };
    let holder_level = levels(view, holder.seat).map_or(0, |levels| levels[track.index()]);
    if holder.seat == seat || holder_level >= MAX_TRACK_LEVEL || next < LANDMARK_LEVEL {
        return 0.0;
    }
    if next == MAX_TRACK_LEVEL {
        return landmark_points;
    }
    landmark_points * LANDMARK_RACE_SHARE
}

fn best_raise(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    best(legal, |action| match action {
        Action::RaiseTrack { track } => track_score(view, seat, *track),
        _ => None,
    })
}

fn track_of(commodity: Commodity) -> Track {
    Track::ALL
        .into_iter()
        .find(|track| track.commodity() == commodity)
        .unwrap_or(Track::Harbour)
}

/// A bank trade of other commodities that completes the next level of a track that takes or wins a landmark.
fn landmark_trade(view: &PlayerView, own: &OwnView, legal: &[Action]) -> Option<Action> {
    let commodities = own.commodities?;
    let rates = own.commodity_rates?;
    let seat_levels = levels(view, own.seat)?;
    let race = Track::ALL.into_iter().find(|track| {
        let next = seat_levels[track.index()] + 1;
        next >= LANDMARK_LEVEL
            && landmark_gain(view, own.seat, *track, next) >= f64::from(LANDMARK_POINTS)
    })?;
    let wanted = race.commodity();
    let short = (seat_levels[race.index()] + 1).saturating_sub(commodities.get(wanted));
    let others = Commodity::ALL.into_iter().filter(|kind| *kind != wanted);
    let tradeable: u8 = others
        .clone()
        .map(|kind| commodities.get(kind) / rates.get(kind).max(1))
        .sum();
    if short == 0 || tradeable < short {
        return None;
    }
    let give = others.max_by_key(|kind| commodities.get(*kind) / rates.get(*kind).max(1))?;
    let action = Action::BankTrade {
        give: ResourceCounts::EMPTY,
        receive: ResourceCounts::EMPTY,
        give_commodities: CommodityCounts::single(give, rates.get(give)),
        receive_commodities: CommodityCounts::single(wanted, 1),
    };
    legal.contains(&action).then_some(action)
}

/// Commodities of a track at the top buy nothing else: they go to the bank for a missing resource.
fn spare_commodity_trade(
    view: &PlayerView,
    own: &OwnView,
    target: Purchase,
    legal: &[Action],
) -> Option<Action> {
    let commodities = own.commodities?;
    let rates = own.commodity_rates?;
    let seat_levels = levels(view, own.seat)?;
    let give = Commodity::ALL.into_iter().find(|kind| {
        seat_levels[track_of(*kind).index()] >= MAX_TRACK_LEVEL
            && commodities.get(*kind) >= rates.get(*kind)
    })?;
    let needed = missing(&own.hand, &target.cost());
    let receive = Resource::ALL
        .into_iter()
        .filter(|resource| needed.get(*resource) > 0 && view.bank.get(*resource) > 0)
        .max_by_key(|resource| needed.get(*resource))?;
    let action = Action::BankTrade {
        give: ResourceCounts::EMPTY,
        receive: ResourceCounts::single(receive, 1),
        give_commodities: CommodityCounts::single(give, rates.get(give)),
        receive_commodities: CommodityCounts::EMPTY,
    };
    legal.contains(&action).then_some(action)
}

/// A lit watchfire next to the robber sends it away from an own tile while the tide is far.
fn chase_robber(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    let far = view
        .tide
        .as_ref()
        .is_some_and(|tide| tide.gauge_peak.saturating_sub(tide.gauge) >= ACT_MIN_STEPS);
    if !far || !robber_blocks(&view.board, seat) {
        return None;
    }
    best(legal, |action| match action {
        Action::ChaseRobber { tile, .. } => Some(robber_value(view, seat, *tile)),
        _ => None,
    })
}

/// A watchfire stands best by rich tiles, for chasing the robber off them, and never on a free settlement site.
pub(crate) fn watchfire_site_value(view: &PlayerView, corner: CornerId) -> f64 {
    let pips: u32 = corner_production(&view.board, corner).iter().sum();
    let blocked = if view.board.is_settlement_site(corner) {
        BLOCKED_SITE_PENALTY
    } else {
        0.0
    };
    f64::from(pips) - blocked
}

/// What a city is worth keeping: its pips, plus the wall that goes with it.
fn city_keep_value(view: &PlayerView, seat: Seat, corner: CornerId) -> f64 {
    let wall = if view.board.wall(corner) {
        WALL_CITY_WORTH
    } else {
        0.0
    };
    city_value(&view.board, corner, port_point_worth(view, seat)) + wall
}

/// The tide takes the least valuable city.
pub(crate) fn flood_choice(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    best(legal, |action| match action {
        Action::FloodCity { corner } => Some(-city_keep_value(view, seat, *corner)),
        _ => None,
    })
}

/// The landmark protects the most valuable city.
pub(crate) fn landmark_choice(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    best(legal, |action| match action {
        Action::PlaceLandmark { corner } => Some(city_keep_value(view, seat, *corner)),
        _ => None,
    })
}

/// The displaced watchfire goes to the best free corner.
pub(crate) fn relocation(view: &PlayerView, legal: &[Action]) -> Option<Action> {
    best(legal, |action| match action {
        Action::MoveWatchfire { to, .. } => Some(watchfire_site_value(view, *to)),
        _ => None,
    })
}

/// Kept commodities scored like kept resources: each one missing for a track's next level costs points.
pub(crate) fn commodity_keep_score(view: &PlayerView, seat: Seat, kept: &CommodityCounts) -> i64 {
    let Some(seat_levels) = levels(view, seat) else {
        return 0;
    };
    let short: u32 = Track::ALL
        .into_iter()
        .filter(|track| seat_levels[track.index()] < MAX_TRACK_LEVEL)
        .map(|track| {
            let next = seat_levels[track.index()] + 1;
            u32::from(next.saturating_sub(kept.get(track.commodity())))
        })
        .sum();
    -COMMODITY_KEEP_WEIGHT * i64::from(short)
}

/// Set the Dice on the total that pays the seat most, when it pays enough; else the roll.
pub(crate) fn before_roll(view: &PlayerView, seat: Seat, legal: &[Action]) -> Action {
    let seat_levels = levels(view, seat).unwrap_or_default();
    let chosen = best(legal, |action| {
        let Action::PlayProgress { targets, .. } = action else {
            return None;
        };
        let [ProgressTarget::Die { value: red }, ProgressTarget::Die { value: other }] =
            targets.as_slice()
        else {
            return None;
        };
        let total = red + other;
        let paid = roll_yield(view, seat, total);
        if total == SEVEN || paid < SET_DICE_MIN_YIELD {
            return None;
        }
        let draws = seat_levels
            .iter()
            .filter(|level| **level >= 1 && **level + 1 >= *red)
            .count();
        Some(f64::from(paid) + DICE_DRAW_WORTH * draws as f64)
    });
    chosen.unwrap_or(Action::RollDice)
}

/// Cards the seat's buildings take on a roll of `total`, robber tile excluded.
fn roll_yield(view: &PlayerView, seat: Seat, total: u8) -> u32 {
    let robber = view.board.robber();
    view.board
        .tile_ids()
        .filter(|tile| *tile != robber)
        .filter(|tile| {
            view.board.tile(*tile).is_some_and(|location| {
                location.number == Some(total) && location.resource.is_some()
            })
        })
        .map(|tile| own_weight(view, seat, tile).0)
        .sum()
}

/// Buildings of the seat and of the others on the tile, cities twice.
pub(crate) fn own_weight(view: &PlayerView, seat: Seat, tile: TileId) -> (u32, u32) {
    let Some(location) = view.board.tile(tile) else {
        return (0, 0);
    };
    location
        .corners
        .iter()
        .filter_map(|corner| view.board.building(*corner))
        .fold((0, 0), |(own, others), building| {
            let weight = if building.kind == BuildingKind::City {
                2
            } else {
                1
            };
            if building.seat == seat {
                (own + weight, others)
            } else {
                (own, others + weight)
            }
        })
}

/// Whether the progress hand is full, so a further draw would be lost.
pub(crate) fn hand_full(own: &OwnView) -> bool {
    own.progress_cards
        .as_ref()
        .is_some_and(|cards| cards.len() >= PROGRESS_HAND_LIMIT)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::heuristic::HeuristicBot;
    use crate::Bot;
    use settler_island_game::{
        Game, GameSettings, Phase, ProgressCard, RuleOptions, Ruleset, Scenario,
    };

    const MAX_ACTIONS: usize = 5000;

    /// A mode game played by heuristic bots until seat 0 owns a city and a settlement and acts in `Main`.
    fn seat_zero_with_a_city() -> PlayerView {
        let settings = GameSettings {
            seats: 4,
            points_to_win: Ruleset::TideAndWatchfires.default_points_to_win(),
            seed: 11,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::TideAndWatchfires,
        };
        let mut game = Game::new(settings).unwrap();
        let mut bots: Vec<HeuristicBot> = (0..4).map(|_| HeuristicBot::new()).collect();
        for _ in 0..MAX_ACTIONS {
            let seat = game.pending_seats()[0];
            let view = game.view(Some(seat));
            let ready = seat == 0
                && view.phase == Phase::Main
                && floodable_cities(&view, 0) > 0
                && has_building(&view, 0, BuildingKind::Settlement);
            if ready {
                return view;
            }
            let action = bots[usize::from(seat)].choose(&view, &game.legal_actions(seat));
            game.apply(seat, action).unwrap();
        }
        panic!("seat 0 never held a city and a settlement");
    }

    fn own_mut(view: &mut PlayerView) -> &mut OwnView {
        view.own.as_mut().unwrap()
    }

    fn settlement_of_seat_zero(view: &PlayerView) -> CornerId {
        view.board
            .buildings_of(0)
            .find(|(_, building)| building.kind == BuildingKind::Settlement)
            .map(|(corner, _)| corner)
            .unwrap()
    }

    #[test]
    fn defends_when_the_gauge_is_high_and_defence_is_short() {
        let mut view = seat_zero_with_a_city();
        own_mut(&mut view).hand = ResourceCounts::EMPTY
            .with(Resource::Sheep, 1)
            .with(Resource::Wheat, 2)
            .with(Resource::Ore, 4);
        let tide = view.tide.as_mut().unwrap();
        tide.defence = vec![0, 1, 1, 1];
        tide.strength = 8;
        let city = Action::BuildCity {
            corner: settlement_of_seat_zero(&view),
        };
        let torch = Action::BuildWatchfire {
            corner: CornerId(0),
        };
        let legal = vec![city.clone(), torch.clone(), Action::EndTurn];
        let choose = |gauge: u8, view: &mut PlayerView| {
            view.tide.as_mut().unwrap().gauge = gauge;
            HeuristicBot::new().choose(view, &legal)
        };

        assert_eq!(choose(6, &mut view), torch);
        assert_eq!(choose(1, &mut view), city);
        // Defence above the lowest other seat's: the tide takes someone else's city.
        view.tide.as_mut().unwrap().defence = vec![2, 1, 1, 1];
        assert_eq!(choose(6, &mut view), city);
    }

    #[test]
    fn raises_the_track_toward_a_landmark_when_close() {
        let mut view = seat_zero_with_a_city();
        view.tide.as_mut().unwrap().landmarks = [None; 3];
        let works = view.players[0].city_works.as_mut().unwrap();
        works.levels = [3, 0, 1];
        let own = own_mut(&mut view);
        own.hand = ResourceCounts::EMPTY;
        own.commodity_rates = Some(CommodityCounts::new([4; 3]));
        own.commodities = Some(
            CommodityCounts::EMPTY
                .with(Commodity::Sailcloth, 4)
                .with(Commodity::Resin, 2),
        );
        let foundry = Action::RaiseTrack {
            track: Track::Foundry,
        };
        let harbour = Action::RaiseTrack {
            track: Track::Harbour,
        };
        let legal = vec![foundry.clone(), harbour.clone(), Action::EndTurn];
        assert_eq!(HeuristicBot::new().choose(&view, &legal), harbour);

        // One sailcloth short: four resin buy it rather than a Foundry level.
        own_mut(&mut view).commodities = Some(
            CommodityCounts::EMPTY
                .with(Commodity::Sailcloth, 3)
                .with(Commodity::Resin, 6),
        );
        let trade = Action::BankTrade {
            give: ResourceCounts::EMPTY,
            receive: ResourceCounts::EMPTY,
            give_commodities: CommodityCounts::single(Commodity::Resin, 4),
            receive_commodities: CommodityCounts::single(Commodity::Sailcloth, 1),
        };
        let legal = vec![foundry, trade.clone(), Action::EndTurn];
        assert_eq!(HeuristicBot::new().choose(&view, &legal), trade);
    }

    #[test]
    fn floods_the_least_valuable_city() {
        let mut view = seat_zero_with_a_city();
        view.phase = Phase::Flooding {
            owed: vec![0],
            total: 8,
        };
        let pips =
            |corner: &CornerId| -> u32 { corner_production(&view.board, *corner).iter().sum() };
        let rich = view.board.corner_ids().max_by_key(pips).unwrap();
        let poor = view
            .board
            .corner_ids()
            .filter(|corner| pips(corner) > 0)
            .min_by_key(pips)
            .unwrap();
        let legal = vec![
            Action::FloodCity { corner: rich },
            Action::FloodCity { corner: poor },
        ];

        assert_eq!(
            HeuristicBot::new().choose(&view, &legal),
            Action::FloodCity { corner: poor }
        );
    }

    #[test]
    fn keeps_point_relevant_progress_cards_on_discard() {
        let mut view = seat_zero_with_a_city();
        view.phase = Phase::DiscardProgress;
        let hand = vec![
            ProgressCard::Pedlar,
            ProgressCard::Hoist,
            ProgressCard::Envoy,
            ProgressCard::RaiseTheBeams,
            ProgressCard::SwapChips,
        ];
        let legal: Vec<Action> = hand
            .iter()
            .map(|card| Action::DiscardProgress { card: *card })
            .collect();
        own_mut(&mut view).progress_cards = Some(hand);

        assert_eq!(
            HeuristicBot::new().choose(&view, &legal),
            Action::DiscardProgress {
                card: ProgressCard::Envoy
            }
        );
    }
}
