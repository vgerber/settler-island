//! Progress cards: a value per card for keeping, choosing a deck and discarding, and a value per play.

use settler_island_game::{
    Action, OwnView, PlayerView, ProgressCard, ProgressTarget, PublicPlayerView, Purchase,
    Resource, ResourceCounts, Seat, TileId, Track,
};

use super::evaluation::{city_value, has_open_site, pips, robber_blocks, robber_value};
use super::hand::missing;
use super::tide::{arrival_chance, hand_full, own_weight, track_score, watchfire_site_value};

/// A point card drawn from a deck is a point.
const POINT_CARD_WORTH: f64 = 4.0;
/// Plays worth less wait for a better moment, unless the hand is full.
const PLAY_THRESHOLD: f64 = 0.5;
/// Market Bell, Banquet and Guild Factor pay off only when the others hold cards.
const MIN_CARDS_TO_TAKE: u32 = 3;
const CARD_WORTH: f64 = 0.35;

/// How much a held card is worth, before its targets are known.
pub(crate) fn keep_value(view: &PlayerView, seat: Seat, card: ProgressCard) -> f64 {
    match card {
        ProgressCard::SeaCharter | ProgressCard::Cornerstone => POINT_CARD_WORTH,
        ProgressCard::Pedlar if holds_pedlar(view, seat) => 0.5,
        ProgressCard::Pedlar => 3.0,
        ProgressCard::Hoist => 2.0,
        ProgressCard::RaiseTheBeams | ProgressCard::MarketBell => 1.5,
        ProgressCard::SetTheDice | ProgressCard::GuildFactor | ProgressCard::Banquet => 1.2,
        ProgressCard::Lookout
        | ProgressCard::ForgeHands
        | ProgressCard::Turncoat
        | ProgressCard::DeepSeam => 1.0,
        ProgressCard::StoneMason
        | ProgressCard::Muster
        | ProgressCard::GoodHarvest
        | ProgressCard::CargoClaim
        | ProgressCard::RoadCrew
        | ProgressCard::WatchPatrol => 0.8,
        ProgressCard::Sapper => 0.7,
        ProgressCard::HarbourExchange | ProgressCard::Whisper => 0.5,
        ProgressCard::SailBargain | ProgressCard::SwapChips => 0.3,
        ProgressCard::Envoy => 0.25,
    }
}

fn holds_pedlar(view: &PlayerView, seat: Seat) -> bool {
    view.tide
        .as_ref()
        .and_then(|tide| tide.pedlar)
        .is_some_and(|pedlar| pedlar.seat == seat)
}

/// The deck whose cards are worth most on average.
pub(crate) fn deck_choice(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    super::best(legal, |action| match action {
        Action::ChooseProgressDeck { track } => Some(deck_value(view, seat, *track)),
        _ => None,
    })
}

fn deck_value(view: &PlayerView, seat: Seat, track: Track) -> f64 {
    let deck = ProgressCard::deck_of(track);
    let total: f64 = deck.iter().map(|card| keep_value(view, seat, *card)).sum();
    total / deck.len().max(1) as f64
}

/// Gives back the card worth least.
pub(crate) fn discard_choice(view: &PlayerView, seat: Seat, legal: &[Action]) -> Option<Action> {
    super::best(legal, |action| match action {
        Action::DiscardProgress { card } => Some(-keep_value(view, seat, *card)),
        _ => None,
    })
}

/// The most valuable play; with `freeing` any play worth something, to make room before the hand is full.
pub(crate) fn best_play(
    view: &PlayerView,
    own: &OwnView,
    legal: &[Action],
    saving: Option<Purchase>,
    freeing: bool,
) -> Option<Action> {
    let threshold = if freeing && hand_full(own) {
        0.0
    } else {
        PLAY_THRESHOLD
    };
    super::best(legal, |action| match action {
        Action::PlayProgress { card, targets } => {
            play_value(view, own, saving, *card, targets).filter(|value| *value > threshold)
        }
        _ => None,
    })
}

fn play_value(
    view: &PlayerView,
    own: &OwnView,
    saving: Option<Purchase>,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Option<f64> {
    let seat = own.seat;
    match (card, targets) {
        (ProgressCard::MarketBell, [ProgressTarget::Resource { resource }]) => {
            market_bell(view, own, saving, *resource)
        }
        (ProgressCard::CargoClaim, [ProgressTarget::Commodity { commodity }]) => {
            let track = Track::ALL
                .into_iter()
                .find(|track| track.commodity() == *commodity)?;
            let held: u32 = others(view, seat)
                .filter_map(|player| player.city_works.as_ref())
                .map(|works| u32::from(works.commodity_count))
                .sum();
            (held >= 2).then(|| track_score(view, seat, track).unwrap_or(0.0))
        }
        (ProgressCard::Pedlar, [ProgressTarget::Tile { tile }]) if !holds_pedlar(view, seat) => {
            let pips = view
                .board
                .tile(*tile)
                .and_then(|location| location.number)
                .map_or(0, pips);
            Some(3.0 + f64::from(pips) / 10.0)
        }
        (ProgressCard::SailBargain, _) => Some(0.1),
        (ProgressCard::GuildFactor, [ProgressTarget::Seat { seat: victim }]) => {
            let cards = view.players.get(usize::from(*victim))?.resource_count;
            (cards > 0).then(|| 1.0 + f64::from(cards) / 10.0)
        }
        (ProgressCard::HarbourExchange, offered) => harbour_exchange(own, saving, offered),
        (ProgressCard::WatchPatrol, [ProgressTarget::Tile { tile }]) => {
            let value = robber_value(view, seat, *tile);
            let unblocks = if robber_blocks(&view.board, seat) {
                1.0
            } else {
                0.0
            };
            (value > 0.0).then(|| 0.6 + unblocks + value / 10_000.0)
        }
        (ProgressCard::Turncoat, [ProgressTarget::Corner { corner }, rest @ ..]) => {
            let rank = view.board.watchfire(*corner)?.rank;
            let kept = match rest {
                [ProgressTarget::Corner { corner: placed }] => {
                    0.3 + watchfire_site_value(view, *placed) / 100.0
                }
                _ => 0.0,
            };
            Some(0.3 + 0.3 * f64::from(rank) + kept + arrival_chance(view))
        }
        (ProgressCard::Envoy, [ProgressTarget::Edge { edge }]) => {
            // Only against the longest road: stripping other roads can leave a seat without a place for watchfires.
            let owner = view.board.road(*edge)?;
            (owner != seat && view.longest_road == Some(owner)).then_some(0.6)
        }
        (ProgressCard::Whisper, [ProgressTarget::Corner { corner }]) => {
            let rank = view.board.watchfire(*corner)?.rank;
            Some(0.2 + 0.2 * f64::from(rank))
        }
        (ProgressCard::Sapper, []) => {
            let points = view.players.get(usize::from(seat))?.points;
            let lost: u32 = others(view, seat)
                .filter(|player| player.points >= points)
                .map(|player| u32::from(player.resource_count) / 2)
                .sum();
            Some(CARD_WORTH * f64::from(lost))
        }
        (ProgressCard::Lookout, [ProgressTarget::Seat { seat: target }]) => {
            let cards = view
                .players
                .get(usize::from(*target))?
                .city_works
                .as_ref()?
                .progress_card_count;
            Some(0.8 + f64::from(cards) / 10.0)
        }
        (ProgressCard::Muster, []) => {
            let dark: u8 = view
                .board
                .watchfires()
                .filter(|(_, watchfire)| watchfire.seat == seat && !watchfire.lit)
                .map(|(_, watchfire)| watchfire.rank)
                .sum();
            Some(0.4 * f64::from(dark) * (0.3 + arrival_chance(view)))
        }
        (ProgressCard::Banquet, []) => {
            let points = view.players.get(usize::from(seat))?.points;
            let richer = others(view, seat)
                .filter(|player| player.points > points && player.resource_count > 0)
                .count();
            Some(2.0 * CARD_WORTH * richer as f64)
        }
        (ProgressCard::Hoist, [ProgressTarget::Track { track }]) => {
            track_score(view, seat, *track).map(|score| score + 0.5)
        }
        (ProgressCard::StoneMason, [ProgressTarget::Corner { corner }]) => {
            Some(0.8 + city_value(&view.board, *corner, 0.0) / 100.0)
        }
        (
            ProgressCard::SwapChips,
            [ProgressTarget::Tile { tile: first }, ProgressTarget::Tile { tile: second }],
        ) => swap_gain(view, seat, *first, *second),
        (ProgressCard::GoodHarvest, []) => {
            Some(CARD_WORTH * f64::from(harvest(view, seat, Resource::Wheat)))
        }
        (ProgressCard::DeepSeam, []) => {
            Some(CARD_WORTH * f64::from(harvest(view, seat, Resource::Ore)))
        }
        (ProgressCard::RaiseTheBeams, [ProgressTarget::Corner { corner }]) => {
            Some(2.0 + city_value(&view.board, *corner, 0.0) / 100.0)
        }
        (ProgressCard::RoadCrew, []) => {
            let player = view.players.get(usize::from(seat))?;
            let wants_roads = player.settlements_left > 0
                && player.roads_left >= 2
                && !has_open_site(&view.board, seat);
            Some(if wants_roads { 1.0 } else { 0.1 })
        }
        (ProgressCard::ForgeHands, promoted) => {
            Some(0.4 * promoted.len() as f64 * (0.5 + arrival_chance(view)))
        }
        _ => None,
    }
}

fn others(view: &PlayerView, seat: Seat) -> impl Iterator<Item = &PublicPlayerView> {
    view.players
        .iter()
        .filter(move |player| player.seat != seat)
}

/// Each other seat gives up to 2 of the resource: worth most when the saved-for build needs it.
fn market_bell(
    view: &PlayerView,
    own: &OwnView,
    saving: Option<Purchase>,
    resource: Resource,
) -> Option<f64> {
    let held: u32 = others(view, own.seat)
        .map(|player| u32::from(player.resource_count))
        .sum();
    if held < MIN_CARDS_TO_TAKE {
        return None;
    }
    let needed = saving.map_or(0, |target| missing(&own.hand, &target.cost()).get(resource));
    Some(1.0 + 0.5 * f64::from(needed))
}

/// Giving spare resources for commodities: only resources the saved-for build does not need.
fn harbour_exchange(
    own: &OwnView,
    saving: Option<Purchase>,
    offered: &[ProgressTarget],
) -> Option<f64> {
    let mut after = own.hand;
    for target in offered {
        let ProgressTarget::Resource { resource } = target else {
            return None;
        };
        after
            .try_remove(&ResourceCounts::single(*resource, 1))
            .ok()?;
    }
    let Some(target) = saving else {
        return Some(0.4);
    };
    let before = missing(&own.hand, &target.cost()).total();
    (missing(&after, &target.cost()).total() == before).then_some(0.4)
}

/// Cards from Good Harvest or Deep Seam: 2 per matching tile next to own buildings, the robber's excluded.
fn harvest(view: &PlayerView, seat: Seat, resource: Resource) -> u32 {
    let robber = view.board.robber();
    let tiles = view.board.tile_ids().filter(|tile| {
        *tile != robber
            && view
                .board
                .tile(*tile)
                .is_some_and(|location| location.resource == Some(resource))
            && own_weight(view, seat, *tile).0 > 0
    });
    2 * tiles.count() as u32
}

/// Own pips won minus the others' pips won, in cards per roll; worth playing only when positive.
fn swap_gain(view: &PlayerView, seat: Seat, first: TileId, second: TileId) -> Option<f64> {
    let number = |tile| view.board.tile(tile).and_then(|location| location.number);
    let (first_pips, second_pips) = (
        i64::from(pips(number(first)?)),
        i64::from(pips(number(second)?)),
    );
    let (first_own, first_others) = own_weight(view, seat, first);
    let (second_own, second_others) = own_weight(view, seat, second);
    let net = |own: u32, others: u32| i64::from(own) - i64::from(others);
    let gain = net(first_own, first_others) * (second_pips - first_pips)
        + net(second_own, second_others) * (first_pips - second_pips);
    (gain > 0).then(|| gain as f64 / 5.0)
}
