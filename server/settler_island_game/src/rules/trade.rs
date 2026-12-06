use crate::action::Action;
use crate::board::{CornerId, Port};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat, TradeOffer};
use crate::phase::Phase;
use crate::resource::{Cards, Commodity, CommodityCounts, Resource, ResourceCounts};
use crate::rules::{improvements, progress};

const BANK_RATE: u8 = 4;
const GENERIC_PORT_RATE: u8 = 3;
const SPECIFIC_PORT_RATE: u8 = 2;

/// What one card of each resource costs at the bank for `seat`: 2 with a matching specific port, 3 with any
/// generic port, else 4; Harbour cards may lower it.
pub(crate) fn bank_rates(game: &Game, seat: Seat) -> ResourceCounts {
    let mut rates = ResourceCounts::new([BANK_RATE; Resource::ALL.len()]);
    let own_corners = game.board.corner_ids().filter(|corner| {
        game.board
            .building(*corner)
            .is_some_and(|building| building.seat == seat)
    });
    for corner in own_corners {
        for resource in Resource::ALL {
            let rate = port_rate(game, corner, resource).min(rates.get(resource));
            rates.set(resource, rate);
        }
    }
    progress::lower_resource_rates(game, seat, rates)
}

fn port_rate(game: &Game, corner: CornerId, give: Resource) -> u8 {
    match game.board.corner(corner).and_then(|corner| corner.port) {
        Some(Port::Specific(resource)) if resource == give => SPECIFIC_PORT_RATE,
        Some(Port::Generic) => GENERIC_PORT_RATE,
        _ => BANK_RATE,
    }
}

/// The bank rates of resources and, under Tide and Watchfires, of commodities.
struct Rates {
    resources: ResourceCounts,
    commodities: Option<CommodityCounts>,
}

fn rates(game: &Game, seat: Seat) -> Rates {
    Rates {
        resources: bank_rates(game, seat),
        commodities: improvements::commodity_rates(game, seat),
    }
}

/// Commodities only change hands under Tide and Watchfires.
fn check_ruleset(game: &Game, cards: &[&Cards]) -> Result<(), GameError> {
    let commodities = cards.iter().any(|cards| !cards.commodities.is_empty());
    if commodities && game.tide.is_none() {
        return Err(GameError::InvalidTrade);
    }
    Ok(())
}

/// Checks a bank trade: each given kind in whole multiples of its rate, one card back per multiple, nothing on both
/// sides.
fn check_bank_trade(
    game: &Game,
    seat: Seat,
    rates: &Rates,
    give: &Cards,
    receive: &Cards,
) -> Result<(), GameError> {
    game.require_main_turn(seat)?;
    check_ruleset(game, &[give, receive])?;
    if receive.is_empty() || give.shares_a_kind(receive) {
        return Err(GameError::InvalidTrade);
    }
    if cards_paid_for(rates, give) != Some(receive.total()) {
        return Err(GameError::InvalidTrade);
    }
    if !game.cards_of(Holder::Seat(seat))?.contains(give) {
        return Err(GameError::NotEnoughResources);
    }
    if !game.cards_of(Holder::Bank)?.contains(receive) {
        return Err(GameError::BankEmpty);
    }
    Ok(())
}

/// How many cards `give` buys at `rates`; `None` when a kind is not a whole multiple of its rate.
fn cards_paid_for(rates: &Rates, give: &Cards) -> Option<u32> {
    let resources = Resource::ALL.iter().map(|resource| {
        (
            give.resources.get(*resource),
            rates.resources.get(*resource),
        )
    });
    let commodity_rates = rates.commodities.unwrap_or_default();
    let commodities = Commodity::ALL.iter().map(|commodity| {
        (
            give.commodities.get(*commodity),
            commodity_rates.get(*commodity),
        )
    });
    resources
        .chain(commodities)
        .try_fold(0, |paid_for, (given, rate)| {
            if given == 0 {
                return Some(paid_for);
            }
            (given.checked_rem(rate)? == 0).then(|| paid_for + u32::from(given / rate))
        })
}

pub(crate) fn bank_trade(
    game: &mut Game,
    seat: Seat,
    give: Cards,
    receive: Cards,
) -> Result<Vec<Event>, GameError> {
    let rates = rates(game, seat);
    check_bank_trade(game, seat, &rates, &give, &receive)?;

    exchange(game, Holder::Seat(seat), Holder::Bank, give, receive)?;
    Ok(vec![Event::BankTraded {
        seat,
        gave: give.resources,
        received: receive.resources,
        gave_commodities: give.commodities,
        received_commodities: receive.commodities,
    }])
}

/// `first` gives `first_gives` to `second` and receives `second_gives`: both legs or neither.
fn exchange(
    game: &mut Game,
    first: Holder,
    second: Holder,
    first_gives: Cards,
    second_gives: Cards,
) -> Result<(), GameError> {
    if !game.cards_of(first)?.contains(&first_gives)
        || !game.cards_of(second)?.contains(&second_gives)
    {
        return Err(GameError::NotEnoughResources);
    }
    game.move_cards(first, second, first_gives)?;
    // Both sides were checked above, so the second leg fails only on an overflow beyond the cards in play.
    let second_leg = game.move_cards(second, first, second_gives);
    debug_assert!(
        second_leg.is_ok(),
        "second exchange leg failed: {second_leg:?}"
    );
    second_leg
}

pub(crate) fn offer_trade(
    game: &mut Game,
    seat: Seat,
    give: Cards,
    receive: Cards,
    to: Option<Seat>,
) -> Result<Vec<Event>, GameError> {
    game.require_main_turn(seat)?;
    // The build turn trades with the bank and ports only.
    if game.partner_turn {
        return Err(GameError::WrongPhase);
    }
    check_ruleset(game, &[&give, &receive])?;
    // An empty `receive` is a gift; an empty `give` would be begging and is never valid.
    if give.is_empty() || give.shares_a_kind(&receive) {
        return Err(GameError::InvalidTrade);
    }
    if to.is_some_and(|addressed| addressed == seat || addressed >= game.settings.seats) {
        return Err(GameError::InvalidTrade);
    }
    if !holds(game, seat, &give) {
        return Err(GameError::NotEnoughResources);
    }

    let offer = TradeOffer {
        offerer: seat,
        give: give.resources,
        receive: receive.resources,
        give_commodities: give.commodities,
        receive_commodities: receive.commodities,
        addressed: to,
        answers: Vec::new(),
    };
    Ok(vec![
        Event::TradeOffered {
            seat,
            give: give.resources,
            receive: receive.resources,
            to,
            give_commodities: give.commodities,
            receive_commodities: receive.commodities,
        },
        game.enter(Phase::TradeOffered { offer }),
    ])
}

fn open_offer(game: &Game) -> Result<&TradeOffer, GameError> {
    game.phase.trade_offer().ok_or(GameError::NoTradeOpen)
}

pub(crate) fn answer_trade(
    game: &mut Game,
    seat: Seat,
    accepted: bool,
) -> Result<Vec<Event>, GameError> {
    let offer = open_offer(game)?;
    if !offer.asks(seat) || seat >= game.settings.seats {
        return Err(GameError::NotYourTurn);
    }
    if !offer.awaits_answer_from(seat) {
        return Err(GameError::InvalidTrade);
    }
    if accepted && !holds(game, seat, &offer.receive_cards()) {
        return Err(GameError::NotEnoughResources);
    }

    let mut answered = offer.clone();
    answered.answers.push((seat, accepted));
    // Still the same trade: the answer is announced by `TradeAnswered`, not a phase change.
    game.phase = Phase::TradeOffered { offer: answered };
    Ok(vec![Event::TradeAnswered { seat, accepted }])
}

pub(crate) fn confirm_trade(
    game: &mut Game,
    seat: Seat,
    with: Seat,
) -> Result<Vec<Event>, GameError> {
    let offer = open_offer(game)?.clone();
    if seat != offer.offerer {
        return Err(GameError::NotYourTurn);
    }
    if offer.answer_of(with) != Some(true) {
        return Err(GameError::InvalidTrade);
    }
    if !holds(game, with, &offer.receive_cards()) {
        return Err(GameError::NotEnoughResources);
    }
    if !holds(game, seat, &offer.give_cards()) {
        return Err(GameError::NotEnoughResources);
    }

    exchange(
        game,
        Holder::Seat(seat),
        Holder::Seat(with),
        offer.give_cards(),
        offer.receive_cards(),
    )?;
    Ok(vec![
        Event::TradeCompleted {
            seat,
            with,
            gave: offer.give,
            received: offer.receive,
            gave_commodities: offer.give_commodities,
            received_commodities: offer.receive_commodities,
        },
        game.enter(Phase::Main),
    ])
}

pub(crate) fn cancel_trade(game: &mut Game, seat: Seat) -> Result<Vec<Event>, GameError> {
    if open_offer(game)?.offerer != seat {
        return Err(GameError::NotYourTurn);
    }

    Ok(vec![
        Event::TradeCancelled { seat },
        game.enter(Phase::Main),
    ])
}

/// One card of a kind, to give at its rate or to receive.
#[derive(Clone, Copy)]
enum Kind {
    Resource(Resource),
    Commodity(Commodity),
}

impl Kind {
    fn cards(self, amount: u8) -> Cards {
        match self {
            Kind::Resource(resource) => Cards::new(
                ResourceCounts::single(resource, amount),
                CommodityCounts::EMPTY,
            ),
            Kind::Commodity(commodity) => Cards::new(
                ResourceCounts::EMPTY,
                CommodityCounts::single(commodity, amount),
            ),
        }
    }

    fn rate(self, rates: &Rates) -> u8 {
        match self {
            Kind::Resource(resource) => rates.resources.get(resource),
            Kind::Commodity(commodity) => rates.commodities.unwrap_or_default().get(commodity),
        }
    }
}

/// Lists only the single-card bank trades; `Action::BankTrade` accepts their multiples too. Commodities appear only
/// under Tide and Watchfires.
pub(crate) fn legal_main(game: &Game, seat: Seat) -> Vec<Action> {
    let rates = rates(game, seat);
    let mut kinds: Vec<Kind> = Resource::ALL.into_iter().map(Kind::Resource).collect();
    if rates.commodities.is_some() {
        kinds.extend(Commodity::ALL.into_iter().map(Kind::Commodity));
    }
    kinds
        .iter()
        .flat_map(|give| kinds.iter().map(move |receive| (*give, *receive)))
        .map(|(give, receive)| (give.cards(give.rate(&rates)), receive.cards(1)))
        .filter(|(give, receive)| check_bank_trade(game, seat, &rates, give, receive).is_ok())
        .map(|(give, receive)| Action::BankTrade {
            give: give.resources,
            receive: receive.resources,
            give_commodities: give.commodities,
            receive_commodities: receive.commodities,
        })
        .collect()
}

/// Seats still asked for an answer, plus the offerer who can confirm or cancel.
pub(crate) fn pending_seats(game: &Game, offer: &TradeOffer) -> Vec<Seat> {
    let mut seats: Vec<Seat> = (0..game.settings.seats)
        .filter(|seat| offer.awaits_answer_from(*seat))
        .collect();
    seats.push(offer.offerer);
    seats
}

pub(crate) fn legal_answers(game: &Game, offer: &TradeOffer, seat: Seat) -> Vec<Action> {
    if seat == offer.offerer {
        return offerer_choices(game, offer);
    }
    if !offer.awaits_answer_from(seat) {
        return Vec::new();
    }
    let mut actions = Vec::new();
    if holds(game, seat, &offer.receive_cards()) {
        actions.push(Action::AcceptTrade);
    }
    actions.push(Action::RejectTrade);
    actions
}

fn offerer_choices(game: &Game, offer: &TradeOffer) -> Vec<Action> {
    let mut actions: Vec<Action> = offer
        .answers
        .iter()
        .filter(|(_, accepted)| *accepted)
        .filter(|(with, _)| holds(game, *with, &offer.receive_cards()))
        .map(|(with, _)| Action::ConfirmTrade { with: *with })
        .collect();
    actions.push(Action::CancelTrade);
    actions
}

fn holds(game: &Game, seat: Seat, cards: &Cards) -> bool {
    game.cards_of(Holder::Seat(seat))
        .is_ok_and(|held| held.contains(cards))
}

#[cfg(test)]
mod tests {
    use proptest::prelude::*;
    use rand::SeedableRng;
    use rand_chacha::ChaCha8Rng;

    use super::*;
    use crate::rules::test_support::{give, main_phase_game, put_settlement};

    fn cards(resource: Resource, amount: u8) -> ResourceCounts {
        ResourceCounts::single(resource, amount)
    }

    fn corner_with(game: &Game, wanted: Option<Port>) -> CornerId {
        game.board
            .corner_ids()
            .find(|corner| game.board.corner(*corner).unwrap().port == wanted)
            .unwrap()
    }

    fn total(game: &Game) -> u32 {
        game.bank.total()
            + game
                .players
                .iter()
                .map(|player| player.hand.total())
                .sum::<u32>()
    }

    /// A main-phase game with an empty board (ports only) and seat 0 holding `hand`.
    fn bare_game(hand: ResourceCounts) -> Game {
        let mut game = main_phase_game(3, 5);
        game.board = crate::board::generate(
            crate::board::BoardSize::Small.layout(),
            &mut ChaCha8Rng::seed_from_u64(5),
        );
        give(&mut game, 0, hand);
        game
    }

    fn bank_trade_action(give: ResourceCounts, receive: ResourceCounts) -> Action {
        Action::BankTrade {
            give,
            receive,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        }
    }

    /// Takes the listed single-card trade of `paid` for a resource other than itself and returns how many cards left
    /// the hand.
    fn trade_rate(game: &mut Game, paid: Resource) -> u8 {
        let receive = if paid == Resource::Ore {
            Resource::Wood
        } else {
            Resource::Ore
        };
        let listed = game
            .legal_actions(0)
            .into_iter()
            .find(|action| {
                matches!(action, Action::BankTrade { give, receive: got, .. }
                    if give.get(paid) > 0 && *got == cards(receive, 1))
            })
            .unwrap();
        let before = game.player(0).unwrap().hand.get(paid);
        game.apply(0, listed).unwrap();
        before - game.player(0).unwrap().hand.get(paid)
    }

    /// A bare game where seat 0 holds `hand` and a settlement on a corner with `port`.
    fn game_with_port(hand: ResourceCounts, port: Option<Port>) -> Game {
        let mut game = bare_game(hand);
        let corner = corner_with(&game, port);
        put_settlement(&mut game, 0, corner);
        game
    }

    /// Applies a bank trade that must succeed and checks the hand, the event and that no card was lost.
    fn assert_bank_trade(
        mut game: Game,
        give: ResourceCounts,
        receive: ResourceCounts,
        hand_after: ResourceCounts,
    ) {
        let events = game.apply(0, bank_trade_action(give, receive)).unwrap();

        assert_eq!(
            events,
            vec![Event::BankTraded {
                seat: 0,
                gave: give,
                received: receive,
                gave_commodities: CommodityCounts::EMPTY,
                received_commodities: CommodityCounts::EMPTY,
            }]
        );
        assert_eq!(game.player(0).unwrap().hand, hand_after);
        assert_eq!(total(&game), 95);
    }

    #[test]
    fn six_for_two_at_three_to_one() {
        let game = game_with_port(cards(Resource::Wood, 6), Some(Port::Generic));
        let two_ore = cards(Resource::Ore, 2);

        assert_bank_trade(game, cards(Resource::Wood, 6), two_ore, two_ore);
    }

    #[test]
    fn eight_for_two_at_four_to_one() {
        let game = game_with_port(cards(Resource::Wood, 9), None);
        let ore_and_wheat = cards(Resource::Ore, 1).with(Resource::Wheat, 1);

        assert_bank_trade(
            game,
            cards(Resource::Wood, 8),
            ore_and_wheat,
            ore_and_wheat.with(Resource::Wood, 1),
        );
    }

    #[test]
    fn mixed_multiples_buy_one_card_each() {
        let hand = cards(Resource::Wood, 3).with(Resource::Clay, 3);
        let game = game_with_port(hand, Some(Port::Generic));
        let ore_and_wheat = cards(Resource::Ore, 1).with(Resource::Wheat, 1);

        assert_bank_trade(game, hand, ore_and_wheat, ore_and_wheat);
    }

    #[test]
    fn a_two_to_one_port_counts_only_for_its_resource() {
        let hand = cards(Resource::Clay, 2).with(Resource::Wood, 4);
        let game = game_with_port(hand, Some(Port::Specific(Resource::Clay)));
        let two_ore = cards(Resource::Ore, 2);

        assert_bank_trade(game.clone(), hand, two_ore, two_ore);
        let mut at_two = game.clone();
        assert_eq!(
            at_two.apply(
                0,
                bank_trade_action(cards(Resource::Wood, 2), cards(Resource::Ore, 1))
            ),
            Err(GameError::InvalidTrade)
        );
        assert_eq!(at_two, game);
    }

    #[test]
    fn rate_is_four_without_a_port() {
        let mut game = bare_game(cards(Resource::Wood, 4));
        let corner = corner_with(&game, None);
        put_settlement(&mut game, 0, corner);

        assert_eq!(trade_rate(&mut game, Resource::Wood), 4);
        assert_eq!(game.player(0).unwrap().hand.get(Resource::Ore), 1);
        assert_eq!(total(&game), 95);
    }

    #[test]
    fn generic_port_gives_three_and_specific_port_two_only_for_its_resource() {
        let mut game = bare_game(ResourceCounts::new([4, 7, 0, 0, 0]));
        let generic = corner_with(&game, Some(Port::Generic));
        put_settlement(&mut game, 0, generic);
        assert_eq!(trade_rate(&mut game, Resource::Wood), 3);

        let specific = corner_with(&game, Some(Port::Specific(Resource::Clay)));
        put_settlement(&mut game, 0, specific);
        assert_eq!(trade_rate(&mut game, Resource::Clay), 2);
        assert_eq!(trade_rate(&mut game, Resource::Wood), 3);
    }

    #[test]
    fn the_own_view_shows_the_rate_each_trade_pays() {
        let mut game = bare_game(ResourceCounts::new([8, 8, 8, 8, 8]));
        let specific = corner_with(&game, Some(Port::Specific(Resource::Clay)));
        put_settlement(&mut game, 0, specific);
        let shown = game.view(Some(0)).own.unwrap().bank_rates;

        assert_eq!(shown, ResourceCounts::new([2, 4, 4, 4, 4]));
        for resource in Resource::ALL {
            assert_eq!(trade_rate(&mut game, resource), shown.get(resource));
        }
    }

    #[test]
    fn specific_port_of_another_resource_does_not_help() {
        let mut game = bare_game(cards(Resource::Clay, 4));
        let specific = corner_with(&game, Some(Port::Specific(Resource::Wood)));
        put_settlement(&mut game, 0, specific);

        assert_eq!(trade_rate(&mut game, Resource::Clay), 4);
    }

    #[test]
    fn a_port_of_another_player_does_not_help() {
        let mut game = bare_game(cards(Resource::Wood, 4));
        let generic = corner_with(&game, Some(Port::Generic));
        put_settlement(&mut game, 1, generic);

        assert_eq!(trade_rate(&mut game, Resource::Wood), 4);
    }

    #[test]
    fn bank_trade_failures_leave_the_game_unchanged() {
        let game = bare_game(cards(Resource::Wood, 8));
        let mut short_bank = game.clone();
        short_bank.bank.set(Resource::Ore, 1);
        let short_hand = bare_game(cards(Resource::Wood, 7));
        let mut wrong_phase = game.clone();
        wrong_phase.phase = Phase::Roll;
        let wood = |amount| cards(Resource::Wood, amount);
        let ore = |amount| cards(Resource::Ore, amount);
        let trade = bank_trade_action;
        let cases = [
            (
                game.clone(),
                0,
                trade(wood(4), wood(1)),
                GameError::InvalidTrade,
            ),
            // Wood on both sides even though the count works out.
            (
                game.clone(),
                0,
                trade(wood(4), ore(1).with(Resource::Wood, 1)),
                GameError::InvalidTrade,
            ),
            (
                game.clone(),
                0,
                trade(wood(5), ore(1)),
                GameError::InvalidTrade,
            ),
            (
                game.clone(),
                0,
                trade(wood(8), ore(1)),
                GameError::InvalidTrade,
            ),
            (
                game.clone(),
                0,
                trade(wood(4), ore(2)),
                GameError::InvalidTrade,
            ),
            (
                game.clone(),
                0,
                trade(ResourceCounts::EMPTY, ResourceCounts::EMPTY),
                GameError::InvalidTrade,
            ),
            (
                short_hand,
                0,
                trade(wood(8), ore(2)),
                GameError::NotEnoughResources,
            ),
            (short_bank, 0, trade(wood(8), ore(2)), GameError::BankEmpty),
            (game, 1, trade(wood(4), ore(1)), GameError::NotYourTurn),
            (
                wrong_phase,
                0,
                trade(wood(4), ore(1)),
                GameError::WrongPhase,
            ),
        ];

        for (mut attempt, seat, action, error) in cases {
            let before = attempt.clone();
            assert_eq!(attempt.apply(seat, action), Err(error));
            assert_eq!(attempt, before);
        }
    }

    #[test]
    fn legal_bank_trades_are_exactly_the_affordable_ones() {
        let mut game = bare_game(cards(Resource::Wood, 4));
        game.bank.set(Resource::Ore, 0);
        let corner = corner_with(&game, Some(Port::Specific(Resource::Wood)));
        put_settlement(&mut game, 0, corner);
        give(&mut game, 0, cards(Resource::Sheep, 3));

        let legal = legal_main(&game, 0);

        // Wood (rate 2) for 3 resources other than the empty ore; sheep (3 < rate 4) is unaffordable.
        assert_eq!(legal.len(), 3);
        assert!(!legal.contains(&bank_trade_action(
            cards(Resource::Wood, 2),
            cards(Resource::Ore, 1)
        )));
        for action in legal {
            game.clone().apply(0, action).unwrap();
        }
    }

    fn open_trade(to: Option<Seat>) -> Game {
        let mut game = bare_game(cards(Resource::Wood, 2));
        give(&mut game, 1, cards(Resource::Ore, 1));
        give(&mut game, 2, cards(Resource::Ore, 1));
        game.apply(
            0,
            Action::OfferTrade {
                give: cards(Resource::Wood, 2),
                receive: cards(Resource::Ore, 1),
                to,
                give_commodities: CommodityCounts::EMPTY,
                receive_commodities: CommodityCounts::EMPTY,
            },
        )
        .unwrap();
        game
    }

    #[test]
    fn full_player_trade_moves_cards_and_returns_to_main() {
        let mut game = open_trade(None);
        assert!(matches!(game.phase, Phase::TradeOffered { .. }));
        game.apply(1, Action::AcceptTrade).unwrap();
        game.apply(2, Action::RejectTrade).unwrap();
        let events = game.apply(0, Action::ConfirmTrade { with: 1 }).unwrap();

        assert_eq!(game.phase, Phase::Main);
        assert!(events.contains(&Event::TradeCompleted {
            seat: 0,
            with: 1,
            gave: cards(Resource::Wood, 2),
            received: cards(Resource::Ore, 1),
            gave_commodities: CommodityCounts::EMPTY,
            received_commodities: CommodityCounts::EMPTY,
        }));
        assert_eq!(game.player(0).unwrap().hand, cards(Resource::Ore, 1));
        assert_eq!(game.player(1).unwrap().hand, cards(Resource::Wood, 2));
        assert_eq!(game.player(2).unwrap().hand, cards(Resource::Ore, 1));
        assert_eq!(total(&game), 95);
    }

    #[test]
    fn offer_is_validated() {
        let game = bare_game(ResourceCounts::new([0, 2, 0, 0, 1]));
        let offer = |give: ResourceCounts, receive: ResourceCounts, to| Action::OfferTrade {
            give,
            receive,
            to,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };
        let wood = cards(Resource::Wood, 1);
        let ore = cards(Resource::Ore, 1);
        let cases = [
            (
                offer(ResourceCounts::default(), ore, None),
                GameError::InvalidTrade,
            ),
            (
                offer(ResourceCounts::default(), ResourceCounts::default(), None),
                GameError::InvalidTrade,
            ),
            (
                offer(cards(Resource::Wood, 3), ResourceCounts::default(), None),
                GameError::NotEnoughResources,
            ),
            // Wood on both sides.
            (
                offer(ResourceCounts::new([0, 1, 0, 0, 1]), wood, None),
                GameError::InvalidTrade,
            ),
            (offer(wood, ore, Some(0)), GameError::InvalidTrade),
            (offer(wood, ore, Some(3)), GameError::InvalidTrade),
            (
                offer(cards(Resource::Wood, 3), ore, None),
                GameError::NotEnoughResources,
            ),
        ];

        for (action, error) in cases {
            let mut attempt = game.clone();
            assert_eq!(attempt.apply(0, action), Err(error));
            assert_eq!(attempt, game);
        }
    }

    #[test]
    fn accepted_gift_moves_cards_one_way() {
        let mut game = bare_game(cards(Resource::Wood, 2));
        game.apply(
            0,
            Action::OfferTrade {
                give: cards(Resource::Wood, 1),
                receive: ResourceCounts::default(),
                to: Some(1),
                give_commodities: CommodityCounts::EMPTY,
                receive_commodities: CommodityCounts::EMPTY,
            },
        )
        .unwrap();
        assert_eq!(
            game.legal_actions(1),
            vec![Action::AcceptTrade, Action::RejectTrade]
        );
        game.apply(1, Action::AcceptTrade).unwrap();
        let events = game.apply(0, Action::ConfirmTrade { with: 1 }).unwrap();

        assert!(events.contains(&Event::TradeCompleted {
            seat: 0,
            with: 1,
            gave: cards(Resource::Wood, 1),
            received: ResourceCounts::default(),
            gave_commodities: CommodityCounts::EMPTY,
            received_commodities: CommodityCounts::EMPTY,
        }));
        assert_eq!(game.player(0).unwrap().hand, cards(Resource::Wood, 1));
        assert_eq!(game.player(1).unwrap().hand, cards(Resource::Wood, 1));
        assert_eq!(total(&game), 95);
    }

    #[test]
    fn only_addressed_seats_answer_and_only_once() {
        let mut game = open_trade(Some(1));

        assert_eq!(
            game.apply(2, Action::AcceptTrade),
            Err(GameError::NotYourTurn)
        );
        assert_eq!(
            game.apply(0, Action::AcceptTrade),
            Err(GameError::NotYourTurn)
        );
        assert_eq!(game.pending_seats(), vec![1, 0]);
        game.apply(1, Action::RejectTrade).unwrap();
        assert_eq!(
            game.apply(1, Action::AcceptTrade),
            Err(GameError::InvalidTrade)
        );
        assert_eq!(game.pending_seats(), vec![0]);
    }

    #[test]
    fn accepting_without_the_cards_fails() {
        let mut game = open_trade(None);
        let held = game.player(1).unwrap().hand;
        game.player_mut(1).unwrap().hand = ResourceCounts::default();
        game.bank.deposit(&held);
        let before = game.clone();

        assert_eq!(
            game.apply(1, Action::AcceptTrade),
            Err(GameError::NotEnoughResources)
        );
        assert_eq!(game, before);
        assert_eq!(game.legal_actions(1), vec![Action::RejectTrade]);
    }

    #[test]
    fn confirm_needs_an_accepting_seat_who_still_holds_the_cards() {
        let mut game = open_trade(None);
        game.apply(1, Action::AcceptTrade).unwrap();
        game.apply(2, Action::RejectTrade).unwrap();

        assert_eq!(
            game.apply(0, Action::ConfirmTrade { with: 2 }),
            Err(GameError::InvalidTrade)
        );
        assert_eq!(
            game.apply(1, Action::ConfirmTrade { with: 1 }),
            Err(GameError::NotYourTurn)
        );
        assert_eq!(
            game.legal_actions(0),
            vec![Action::ConfirmTrade { with: 1 }, Action::CancelTrade]
        );
        let held = game.player(1).unwrap().hand;
        game.bank.deposit(&held);
        game.player_mut(1).unwrap().hand = ResourceCounts::default();
        assert_eq!(
            game.apply(0, Action::ConfirmTrade { with: 1 }),
            Err(GameError::NotEnoughResources)
        );
        assert_eq!(game.legal_actions(0), vec![Action::CancelTrade]);
    }

    #[test]
    fn a_failed_trade_swap_leaves_both_hands_unchanged() {
        let mut game = open_trade(Some(1));
        let offer = game.phase.trade_offer().unwrap().clone();
        game.player_mut(1).unwrap().hand = ResourceCounts::default();
        let before = game.clone();

        assert_eq!(
            exchange(
                &mut game,
                Holder::Seat(offer.offerer),
                Holder::Seat(1),
                offer.give_cards(),
                offer.receive_cards()
            ),
            Err(GameError::NotEnoughResources)
        );
        assert_eq!(game, before);
    }

    #[test]
    fn everyone_rejecting_keeps_the_offer_open_until_cancel() {
        let mut game = open_trade(None);
        game.apply(1, Action::RejectTrade).unwrap();
        game.apply(2, Action::RejectTrade).unwrap();

        assert!(game.phase.trade_offer().is_some());
        assert_eq!(game.pending_seats(), vec![0]);
        assert_eq!(game.legal_actions(0), vec![Action::CancelTrade]);
        let events = game.apply(0, Action::CancelTrade).unwrap();
        assert!(events.contains(&Event::TradeCancelled { seat: 0 }));
        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.player(0).unwrap().hand, cards(Resource::Wood, 2));
    }

    #[test]
    fn every_seat_sees_the_offer_and_its_answers_in_the_phase() {
        let mut game = open_trade(None);
        game.apply(2, Action::RejectTrade).unwrap();
        let expected = TradeOffer {
            offerer: 0,
            give: cards(Resource::Wood, 2),
            receive: cards(Resource::Ore, 1),
            addressed: None,
            answers: vec![(2, false)],
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };

        for viewer in [Some(1), None] {
            assert_eq!(game.view(viewer).phase.trade_offer(), Some(&expected));
        }
        assert!(expected.awaits_answer_from(1));
        assert!(!expected.awaits_answer_from(2));
        assert!(!expected.awaits_answer_from(0));
    }

    #[test]
    fn answers_without_an_open_trade_fail() {
        let mut game = bare_game(ResourceCounts::default());

        assert_eq!(
            game.apply(1, Action::AcceptTrade),
            Err(GameError::NoTradeOpen)
        );
        assert_eq!(
            game.apply(0, Action::CancelTrade),
            Err(GameError::NoTradeOpen)
        );
        assert_eq!(
            game.apply(0, Action::ConfirmTrade { with: 1 }),
            Err(GameError::NoTradeOpen)
        );
    }

    #[test]
    fn nothing_else_is_legal_while_a_trade_is_open() {
        let mut game = open_trade(None);

        assert_eq!(game.apply(0, Action::EndTurn), Err(GameError::WrongPhase));
        assert_eq!(
            game.apply(
                0,
                bank_trade_action(cards(Resource::Wood, 4), cards(Resource::Ore, 1))
            ),
            Err(GameError::WrongPhase)
        );
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(64))]

        #[test]
        fn trades_never_create_or_destroy_cards(
            hands in proptest::collection::vec(proptest::array::uniform5(0u8..4), 3),
            steps in proptest::collection::vec((0u8..3, 0usize..6, proptest::array::uniform5(0u8..3), proptest::array::uniform5(0u8..3)), 40),
        ) {
            let mut game = bare_game(ResourceCounts::default());
            for (seat, hand) in hands.into_iter().enumerate() {
                give(&mut game, seat as Seat, ResourceCounts::new(hand));
            }
            for (seat, choice, offered, wanted) in steps {
                let offer = Action::OfferTrade {
                    give: ResourceCounts::new(offered),
                    receive: ResourceCounts::new(wanted),
                    to: None,
                    give_commodities: CommodityCounts::EMPTY,
                    receive_commodities: CommodityCounts::EMPTY,
                };
                let mut actions = game.legal_actions(seat);
                actions.push(offer);
                let action = actions[choice % actions.len()].clone();
                // Rejections are fine; only the invariants matter.
                let _ = game.apply(seat, action);
                prop_assert_eq!(total(&game), 95);
            }
        }
    }

    /// A Tide and Watchfires game with an empty board in `Main`, seat 0 holding `commodities` and a settlement on a
    /// corner with `port`.
    fn tide_trader(commodities: [u8; 3], port: Option<Port>) -> Game {
        let mut game = crate::rules::test_support::tide_main(3, 5);
        let corner = corner_with(&game, port);
        put_settlement(&mut game, 0, corner);
        let wanted = CommodityCounts::new(commodities);
        game.tide
            .as_mut()
            .unwrap()
            .commodity_bank
            .try_remove(&wanted)
            .unwrap();
        game.players[0].city_works.as_mut().unwrap().commodities = wanted;
        game
    }

    fn commodity_trade(give: CommodityCounts, receive: Cards) -> Action {
        Action::BankTrade {
            give: ResourceCounts::EMPTY,
            receive: receive.resources,
            give_commodities: give,
            receive_commodities: receive.commodities,
        }
    }

    fn one(commodity: Commodity) -> CommodityCounts {
        CommodityCounts::single(commodity, 1)
    }

    fn card_total(game: &Game) -> u32 {
        let commodities: u32 = game
            .players
            .iter()
            .filter_map(|player| player.city_works.as_ref())
            .map(|works| works.commodities.total())
            .sum();
        total(game)
            + commodities
            + game
                .tide
                .as_ref()
                .map_or(0, |tide| tide.commodity_bank.total())
    }

    #[test]
    fn commodities_trade_four_to_one_for_a_resource_or_a_commodity_and_ports_never_apply() {
        for port in [Some(Port::Generic), Some(Port::Specific(Resource::Wood))] {
            let mut game = tide_trader([8, 0, 0], port);
            let before = card_total(&game);
            let resin = |amount| CommodityCounts::single(Commodity::Resin, amount);
            let wood = Cards::new(cards(Resource::Wood, 1), CommodityCounts::EMPTY);
            assert_eq!(
                game.apply(0, commodity_trade(resin(3), wood)),
                Err(GameError::InvalidTrade),
                "{port:?}"
            );
            game.apply(0, commodity_trade(resin(4), wood)).unwrap();
            let ironware = Cards::new(ResourceCounts::EMPTY, one(Commodity::Ironware));
            game.apply(0, commodity_trade(resin(4), ironware)).unwrap();
            let works = game.players[0].city_works.as_ref().unwrap();
            assert_eq!(works.commodities, one(Commodity::Ironware));
            assert_eq!(game.players[0].hand, cards(Resource::Wood, 1));
            assert_eq!(card_total(&game), before);
        }
    }

    #[test]
    fn resources_buy_commodities_at_their_port_rate_and_harbour_three_halves_the_commodity_rate() {
        let mut game = tide_trader([0, 2, 0], Some(Port::Generic));
        give(&mut game, 0, cards(Resource::Clay, 3));
        let legal = game.legal_actions(0);
        let clay_for_resin = Action::BankTrade {
            give: cards(Resource::Clay, 3),
            receive: ResourceCounts::EMPTY,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: one(Commodity::Resin),
        };
        assert!(legal.contains(&clay_for_resin));
        let wood = Cards::new(cards(Resource::Wood, 1), CommodityCounts::EMPTY);
        let two_sailcloth = commodity_trade(CommodityCounts::single(Commodity::Sailcloth, 2), wood);
        assert!(!legal.contains(&two_sailcloth));
        assert_eq!(
            game.clone().apply(0, two_sailcloth.clone()),
            Err(GameError::InvalidTrade)
        );

        game.players[0].city_works.as_mut().unwrap().levels[crate::tide::Track::Harbour.index()] =
            3;
        assert!(game.legal_actions(0).contains(&two_sailcloth));
        game.apply(0, clay_for_resin).unwrap();
        game.apply(0, two_sailcloth).unwrap();
        assert_eq!(
            game.view(Some(0)).own.unwrap().commodity_rates,
            Some(CommodityCounts::new([2; 3]))
        );
    }

    #[test]
    fn classic_games_refuse_commodities_in_bank_and_player_trades() {
        let mut game = bare_game(cards(Resource::Wood, 4));
        let resin = Action::BankTrade {
            give: cards(Resource::Wood, 4),
            receive: ResourceCounts::EMPTY,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: one(Commodity::Resin),
        };
        assert_eq!(game.apply(0, resin), Err(GameError::InvalidTrade));
        let offer = Action::OfferTrade {
            give: cards(Resource::Wood, 1),
            receive: ResourceCounts::EMPTY,
            to: None,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: one(Commodity::Resin),
        };
        assert_eq!(game.apply(0, offer), Err(GameError::InvalidTrade));
    }

    #[test]
    fn players_trade_commodities_for_resources() {
        let mut game = tide_trader([0, 0, 2], None);
        give(&mut game, 1, cards(Resource::Ore, 1));
        let before = card_total(&game);
        let ironware = CommodityCounts::single(Commodity::Ironware, 2);
        let offer = Action::OfferTrade {
            give: ResourceCounts::EMPTY,
            receive: cards(Resource::Ore, 1),
            to: Some(1),
            give_commodities: ironware,
            receive_commodities: CommodityCounts::EMPTY,
        };
        let shares = Action::OfferTrade {
            give: ResourceCounts::EMPTY,
            receive: ResourceCounts::EMPTY,
            to: Some(1),
            give_commodities: ironware,
            receive_commodities: one(Commodity::Ironware),
        };
        assert_eq!(game.apply(0, shares), Err(GameError::InvalidTrade));
        game.apply(0, offer).unwrap();
        assert_eq!(
            game.legal_actions(1),
            vec![Action::AcceptTrade, Action::RejectTrade]
        );
        game.apply(1, Action::AcceptTrade).unwrap();
        let events = game.apply(0, Action::ConfirmTrade { with: 1 }).unwrap();
        assert!(
            matches!(&events[0], Event::TradeCompleted { gave_commodities, .. } if *gave_commodities == ironware)
        );
        let works = game.players[1].city_works.as_ref().unwrap();
        assert_eq!(works.commodities, ironware);
        assert_eq!(game.players[0].hand, cards(Resource::Ore, 1));
        assert_eq!(card_total(&game), before);
    }
}
