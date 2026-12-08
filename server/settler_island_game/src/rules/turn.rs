use rand::seq::SliceRandom;
use rand::Rng;

use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat, PAIRED_TURN_SEATS, PARTNER_OFFSET};
use crate::phase::Phase;
use crate::rules::{
    development, improvements, lode, production, progress, robber, ships, tide, watchfires,
};

const ROBBER_NUMBER: u8 = 7;
/// The deck is reshuffled when this many cards are left, so the last ones are never dealt.
const RESHUFFLE_AT: usize = 5;

fn next_dice(game: &mut Game) -> (u8, u8) {
    if !game.settings.rules.even_dice {
        return (game.rng.random_range(1..=6), game.rng.random_range(1..=6));
    }
    if game.dice_deck.len() <= RESHUFFLE_AT {
        game.dice_deck = (1..=6)
            .flat_map(|first| (1..=6).map(move |second| (first, second)))
            .collect();
        game.dice_deck.shuffle(&mut game.rng);
    }
    game.dice_deck.pop().unwrap_or((1, 1))
}

pub(crate) fn roll_dice(game: &mut Game, seat: Seat) -> Result<Vec<Event>, GameError> {
    game.require_turn(seat)?;
    if game.phase != Phase::Roll {
        return Err(GameError::WrongPhase);
    }

    let (first, second) = next_dice(game);
    Ok(roll_these(game, seat, first, second))
}

/// The roll of `first` (the red die) and `second`: the event die, the tide, then production or the 7.
pub(crate) fn roll_these(game: &mut Game, seat: Seat, first: u8, second: u8) -> Vec<Event> {
    if let Some(player) = game.players.get_mut(usize::from(seat)) {
        player.dice_totals[usize::from(first + second - 2)] += 1;
    }
    let mut events = vec![Event::DiceRolled {
        seat,
        first,
        second,
    }];
    let total = first + second;
    events.extend(tide::roll_event_die(game, seat, first, total));
    // A choice the event die raised (a city for the tide, a deck for a tied keeper) resolves the roll once made.
    if game.phase != Phase::Roll {
        return events;
    }
    events.extend(resolve_roll(game, total));
    events
}

/// The production of a rolled `total`, or the 7; after the event die and the tide.
pub(crate) fn resolve_roll(game: &mut Game, total: u8) -> Vec<Event> {
    if total == ROBBER_NUMBER {
        return robber::on_seven(game);
    }
    let mut events = production::produce(game, total);
    let aqueduct = improvements::aqueduct_owed(game, &events);
    let next = lode::phase_after_roll(game, total, &aqueduct);
    events.push(game.enter(next));
    events
}

pub(crate) fn end_turn(game: &mut Game, seat: Seat) -> Result<Vec<Event>, GameError> {
    game.require_main_turn(seat)?;
    if progress::above_limit(game, seat) {
        return Ok(vec![game.enter(Phase::DiscardProgress)]);
    }
    finish_turn(game, seat)
}

/// Ends a turn whose `Main` is over, the progress hand back within the limit.
pub(crate) fn finish_turn(game: &mut Game, seat: Seat) -> Result<Vec<Event>, GameError> {
    development::on_turn_end(game, seat)?;
    progress::on_turn_end(game, seat);
    ships::on_turn_end(game, seat)?;
    watchfires::on_turn_end(game, seat);
    let seats = game.settings.seats;
    if game.partner_turn {
        game.partner_turn = false;
        // The partner ended the build turn: the markers pass to the seat after the active one.
        let active = (seat + seats - PARTNER_OFFSET) % seats;
        return Ok(game.start_turn((active + 1) % seats));
    }
    if seats >= PAIRED_TURN_SEATS {
        return Ok(start_partner_turn(game, seat));
    }
    Ok(game.start_turn((seat + 1) % seats))
}

/// The build turn of `active`'s partner: `Main` without a roll, inside the same turn number.
fn start_partner_turn(game: &mut Game, active: Seat) -> Vec<Event> {
    let partner = game.partner_of(active);
    game.partner_turn = true;
    game.current = partner;
    vec![
        Event::TurnEnded { seat: active },
        Event::PartnerTurnStarted { seat: partner },
        game.enter(Phase::Main),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::game::DevelopmentCard;
    use crate::phase::Resume;
    use crate::resource::{CommodityCounts, Resource, ResourceCounts};
    use crate::rules::scoring::{route_length, total_points};
    use crate::rules::test_support::{after_setup, give, main_phase_game};

    /// Rolls until `wanted` accepts the total, resetting the phase after each roll.
    fn roll_until(game: &Game, wanted: impl Fn(u8) -> bool) -> (Game, Vec<Event>) {
        let mut game = game.clone();
        loop {
            let seat = game.current;
            let events = game.apply(seat, Action::RollDice).unwrap();
            let total = events.iter().find_map(|event| match event {
                Event::DiceRolled { first, second, .. } => Some(first + second),
                _ => None,
            });
            if total.is_some_and(&wanted) {
                return (game, events);
            }
            game.phase = Phase::Roll;
        }
    }

    #[test]
    fn seven_moves_the_robber_without_production() {
        let game = after_setup(4, 6);
        let (game, events) = roll_until(&game, |total| total == 7);

        assert_eq!(
            game.phase,
            Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main
            }
        );
        assert!(!events
            .iter()
            .any(|event| matches!(event, Event::ResourcesProduced { .. })));
        assert_eq!(game.legal_actions(game.current).len(), 18);
    }

    #[test]
    fn other_rolls_go_to_main_and_end_turn_passes_on() {
        let game = after_setup(3, 6);
        let (mut game, _) = roll_until(&game, |total| total != 7);

        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.apply(1, Action::EndTurn), Err(GameError::NotYourTurn));
        assert_eq!(game.apply(0, Action::RollDice), Err(GameError::WrongPhase));
        let events = game.apply(0, Action::EndTurn).unwrap();

        assert_eq!(
            events,
            vec![
                Event::TurnEnded { seat: 0 },
                Event::TurnStarted { seat: 1 },
                Event::PhaseChanged { phase: Phase::Roll }
            ]
        );
        assert_eq!(game.current, 1);
    }

    /// Seat 0 has ended its active turn; seat 3 plays the build turn with a full hand.
    fn build_turn_game(seats: u8, seed: u64) -> Game {
        let mut game = main_phase_game(seats, seed);
        game.apply(0, Action::EndTurn).unwrap();
        give(&mut game, 3, ResourceCounts::new([4, 4, 4, 4, 4]));
        game
    }

    /// Ends whatever turn is running, skipping the roll, until `seat` holds it (or the game ends).
    fn end_turns_until(game: &mut Game, seat: Seat, partner_turn: bool) -> Vec<Event> {
        let mut events = Vec::new();
        for _ in 0..20 {
            if game.is_finished() || (game.current == seat && game.partner_turn == partner_turn) {
                return events;
            }
            game.phase = Phase::Main;
            events.extend(game.apply(game.current, Action::EndTurn).unwrap());
        }
        panic!("seat {seat} never got the turn");
    }

    #[test]
    fn end_turn_opens_the_build_turn_of_the_third_seat_to_the_left_only_with_five_or_six_seats() {
        for seats in [3, 4] {
            let mut game = main_phase_game(seats, 6);
            let events = game.apply(0, Action::EndTurn).unwrap();
            assert_eq!(events[1], Event::TurnStarted { seat: 1 }, "{seats} seats");
            assert!(!game.partner_turn);
        }
        for seats in [5, 6] {
            let mut game = main_phase_game(seats, 6);
            let turn_number = game.turn_number;
            let events = game.apply(0, Action::EndTurn).unwrap();

            assert_eq!(
                events,
                vec![
                    Event::TurnEnded { seat: 0 },
                    Event::PartnerTurnStarted { seat: 3 },
                    Event::PhaseChanged { phase: Phase::Main }
                ],
                "{seats} seats"
            );
            assert_eq!((game.current, game.partner_turn), (3, true));
            assert_eq!(game.pending_seats(), vec![3]);
            assert_eq!(game.turn_number, turn_number);
            assert!(game.view(None).partner_turn);
            assert!((0..seats).all(|seat| seat == 3 || game.legal_actions(seat).is_empty()));
            let restored: Game =
                serde_json::from_str(&serde_json::to_string(&game).unwrap()).unwrap();
            assert_eq!(restored, game);
        }
    }

    #[test]
    fn markers_pass_one_seat_left_after_the_build_turn() {
        for seats in [5u8, 6] {
            let mut game = main_phase_game(seats, 6);
            let mut pairs = Vec::new();
            for _ in 0..seats {
                let active = game.current;
                game.phase = Phase::Main;
                game.apply(active, Action::EndTurn).unwrap();
                let partner = game.current;
                assert_eq!(partner, game.partner_of(active));
                let events = game.apply(partner, Action::EndTurn).unwrap();
                assert_eq!(events[0], Event::TurnEnded { seat: partner });
                assert_eq!(events[2], Event::PhaseChanged { phase: Phase::Roll });
                assert!(!game.partner_turn);
                pairs.push((active, partner));
            }
            let expected: Vec<(Seat, Seat)> =
                (0..seats).map(|seat| (seat, (seat + 3) % seats)).collect();
            assert_eq!(pairs, expected, "{seats} seats");
            assert_eq!(game.current, 0);
        }
    }

    #[test]
    fn the_partner_cannot_roll_or_trade_with_players() {
        let mut game = build_turn_game(5, 6);
        let before = game.clone();

        assert_eq!(game.apply(3, Action::RollDice), Err(GameError::WrongPhase));
        let offer = Action::OfferTrade {
            give: ResourceCounts::single(Resource::Wood, 1),
            receive: ResourceCounts::single(Resource::Ore, 1),
            to: None,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };
        assert_eq!(game.apply(3, offer), Err(GameError::WrongPhase));
        assert_eq!(game, before);
        let legal = game.legal_actions(3);
        assert!(!legal.contains(&Action::RollDice));
        assert!(!legal.iter().any(|action| matches!(
            action,
            Action::OfferTrade { .. } | Action::AcceptTrade | Action::ConfirmTrade { .. }
        )));
    }

    #[test]
    fn the_partner_trades_with_the_bank_builds_buys_and_plays_a_card_bought_earlier() {
        let mut game = build_turn_game(6, 6);
        game.players[3].development_cards = vec![DevelopmentCard::Knight];
        let legal = game.legal_actions(3);
        for wanted in [
            Action::BuyDevelopmentCard,
            Action::PlayKnight,
            Action::EndTurn,
        ] {
            assert!(legal.contains(&wanted), "{wanted:?}");
        }
        let first = |game: &Game, pattern: fn(&Action) -> bool| {
            game.legal_actions(3).into_iter().find(pattern).unwrap()
        };

        let road = first(&game, |action| matches!(action, Action::BuildRoad { .. }));
        game.apply(3, road).unwrap();
        let bank_trade = first(&game, |action| matches!(action, Action::BankTrade { .. }));
        game.apply(3, bank_trade).unwrap();
        game.apply(3, Action::BuyDevelopmentCard).unwrap();
        game.apply(3, Action::PlayKnight).unwrap();
        assert_eq!(
            game.phase,
            Phase::MoveRobber {
                then_steal: true,
                resume: Resume::Main
            }
        );
        while game.phase != Phase::Main {
            let action = game.legal_actions(3)[0].clone();
            game.apply(3, action).unwrap();
        }
        assert_eq!((game.current, game.partner_turn), (3, true));
    }

    #[test]
    fn a_card_bought_on_the_build_turn_is_played_on_the_partners_next_own_turn() {
        let mut game = build_turn_game(5, 6);
        game.deck.push(DevelopmentCard::Monopoly);
        game.apply(3, Action::BuyDevelopmentCard).unwrap();
        let monopoly = Action::PlayMonopoly {
            resource: Resource::Wood,
        };
        assert_eq!(
            game.apply(3, monopoly.clone()),
            Err(GameError::CardNotPlayable)
        );

        end_turns_until(&mut game, 3, false);
        game.phase = Phase::Main;
        assert!(game.legal_actions(3).contains(&monopoly));
        assert!(game.apply(3, monopoly).is_ok());
    }

    #[test]
    fn the_active_seat_wins_at_once_and_the_build_turn_is_skipped() {
        let mut game = main_phase_game(5, 6);
        game.settings.points_to_win = total_points(&game, 0) + 1;
        give(&mut game, 0, ResourceCounts::new([0, 0, 1, 1, 1]));
        game.deck.push(DevelopmentCard::VictoryPoint);

        let events = game.apply(0, Action::BuyDevelopmentCard).unwrap();
        assert!(events.contains(&Event::PhaseChanged {
            phase: Phase::Finished { winner: 0 }
        }));
        assert!(game.pending_seats().is_empty());
        assert_eq!(game.apply(0, Action::EndTurn), Err(GameError::GameFinished));
    }

    #[test]
    fn the_partner_wins_on_its_build_turn() {
        let mut game = build_turn_game(6, 6);
        game.settings.points_to_win = total_points(&game, 3) + 1;
        game.deck.push(DevelopmentCard::VictoryPoint);

        let events = game.apply(3, Action::BuyDevelopmentCard).unwrap();
        assert!(events.contains(&Event::PhaseChanged {
            phase: Phase::Finished { winner: 3 }
        }));
    }

    #[test]
    fn a_seat_at_the_target_wins_only_when_its_own_turn_or_build_turn_starts() {
        let mut game = main_phase_game(5, 6);
        game.settings.points_to_win = total_points(&game, 2) + 1;
        game.players[2].development_cards = vec![DevelopmentCard::VictoryPoint];
        give(&mut game, 0, ResourceCounts::new([0, 4, 0, 0, 0]));
        let bank_trade = Action::BankTrade {
            give: ResourceCounts::single(Resource::Wood, 4),
            receive: ResourceCounts::single(Resource::Ore, 1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        };
        game.apply(0, bank_trade).unwrap();
        assert!(!game.is_finished());

        // Turns 0+3, 1+4, then seat 2 is active: no win before that.
        let events = end_turns_until(&mut game, 2, false);
        assert_eq!(game.winner(), Some(2));
        let won_at = events
            .iter()
            .position(|event| matches!(event, Event::GameWon { .. }))
            .unwrap();
        assert_eq!(events[won_at - 2], Event::TurnStarted { seat: 2 });
    }

    #[test]
    fn a_partner_at_the_target_wins_when_its_build_turn_starts() {
        let mut game = main_phase_game(6, 6);
        game.settings.points_to_win = total_points(&game, 3) + 1;
        game.players[3].development_cards = vec![DevelopmentCard::VictoryPoint];

        let events = game.apply(0, Action::EndTurn).unwrap();
        assert!(events.contains(&Event::PartnerTurnStarted { seat: 3 }));
        assert_eq!(game.winner(), Some(3));
    }

    #[test]
    fn awards_change_on_the_build_turn() {
        let mut game = build_turn_game(5, 6);
        give(&mut game, 3, ResourceCounts::new([12, 12, 0, 0, 0]));
        game.players[3].knights_played = 2;
        game.players[3].development_cards = vec![DevelopmentCard::Knight];
        let mut events = game.apply(3, Action::PlayKnight).unwrap();
        while game.phase != Phase::Main {
            let action = game.legal_actions(3)[0].clone();
            events.extend(game.apply(3, action).unwrap());
        }
        for _ in 0..12 {
            let longest = game
                .legal_actions(3)
                .into_iter()
                .filter(|action| matches!(action, Action::BuildRoad { .. }))
                .max_by_key(|action| {
                    let mut attempt = game.clone();
                    attempt.apply(3, action.clone()).unwrap();
                    route_length(&attempt.board, 3)
                });
            let Some(road) = longest else { break };
            events.extend(game.apply(3, road).unwrap());
        }

        assert!(events.contains(&Event::LargestArmyChanged {
            holder: Some(3),
            knights: 3
        }));
        assert!(events.iter().any(|event| matches!(
            event,
            Event::LongestRoadChanged {
                holder: Some(3),
                ..
            }
        )));
        assert_eq!((game.longest_road, game.largest_army), (Some(3), Some(3)));
        assert!(game.partner_turn);
    }

    fn even_dice_game(seed: u64) -> Game {
        let mut game = after_setup(3, seed);
        game.settings.rules.even_dice = true;
        game
    }

    fn roll_pairs(game: &mut Game, count: usize) -> Vec<(u8, u8)> {
        (0..count)
            .map(|_| {
                let seat = game.current;
                let events = game.apply(seat, Action::RollDice).unwrap();
                game.phase = Phase::Roll;
                match events[0] {
                    Event::DiceRolled { first, second, .. } => (first, second),
                    _ => panic!("a roll starts with DiceRolled"),
                }
            })
            .collect()
    }

    #[test]
    fn even_dice_deal_each_combination_at_most_once_per_deck() {
        let mut game = even_dice_game(3);
        let rolls = roll_pairs(&mut game, 31);

        let distinct: std::collections::BTreeSet<_> = rolls.iter().collect();
        assert_eq!(distinct.len(), 31);
        let mut totals = [0usize; 13];
        for (first, second) in &rolls {
            totals[usize::from(first + second)] += 1;
        }
        for (total, &count) in totals.iter().enumerate().skip(2) {
            let combinations = 6 - total.abs_diff(7);
            assert!(count <= combinations);
            assert!(count + 5 >= combinations);
        }
        assert_eq!(game.dice_deck.len(), 5);
        roll_pairs(&mut game, 1);
        assert_eq!(game.dice_deck.len(), 35);
    }

    #[test]
    fn with_the_event_die_even_dice_still_deal_the_deck_in_order() {
        let mut game = crate::rules::test_support::tide_main(3, 4);
        game.settings.rules.even_dice = true;
        game.phase = Phase::Roll;
        roll_pairs(&mut game, 1);
        let mut deck = game.dice_deck.clone();

        for _ in 0..25 {
            game.tide.as_mut().unwrap().gauge = 0;
            let events = game.apply(0, Action::RollDice).unwrap();
            game.phase = Phase::Roll;
            let Event::DiceRolled { first, second, .. } = events[0] else {
                panic!("a roll starts with DiceRolled");
            };
            assert_eq!(Some((first, second)), deck.pop());
            assert!(matches!(events[1], Event::EventDieRolled { seat: 0, .. }));
        }
    }

    #[test]
    fn even_dice_are_reproducible_and_leave_option_off_rolls_alone() {
        assert_eq!(
            roll_pairs(&mut even_dice_game(8), 40),
            roll_pairs(&mut even_dice_game(8), 40)
        );
        let mut off = after_setup(3, 8);
        assert_eq!(roll_pairs(&mut off, 5).len(), 5);
        assert!(off.dice_deck.is_empty());
        assert_eq!(off.view(None).dice_deck_left, None);
    }

    #[test]
    fn even_dice_show_only_the_cards_left() {
        let mut game = even_dice_game(4);
        roll_pairs(&mut game, 2);

        let view = serde_json::to_value(game.view(None)).unwrap();
        assert_eq!(view["dice_deck_left"], 34);
        assert!(view.get("dice_deck").is_none());
        let events = game.apply(game.current, Action::RollDice).unwrap();
        assert!(!events.is_empty());
        assert!(!format!("{events:?}").contains("dice_deck"));
    }

    #[test]
    fn dice_are_seeded_and_vary() {
        let rolls = |seed: u64| {
            let mut game = after_setup(3, seed);
            (0..30)
                .map(|_| {
                    let seat = game.current;
                    let events = game.apply(seat, Action::RollDice).unwrap();
                    game.phase = Phase::Roll;
                    events[0].clone()
                })
                .collect::<Vec<Event>>()
        };

        assert_eq!(rolls(5), rolls(5));
        assert_ne!(rolls(5), rolls(6));
        let distinct: std::collections::BTreeSet<String> =
            rolls(5).iter().map(|event| format!("{event:?}")).collect();
        assert!(distinct.len() > 5);
    }

    #[test]
    fn rolled_totals_are_counted_per_seat_and_shown_to_everyone() {
        let mut game = after_setup(3, 9);
        let mut expected = [[0u32; 11]; 3];
        for _ in 0..40 {
            let seat = game.current;
            let events = game.apply(seat, Action::RollDice).unwrap();
            let Some(Event::DiceRolled { first, second, .. }) = events.first() else {
                panic!("a roll starts with DiceRolled");
            };
            expected[usize::from(seat)][usize::from(first + second - 2)] += 1;
            game.phase = Phase::Main;
            game.apply(seat, Action::EndTurn).unwrap();
        }

        let view = game.view(None);
        for seat in 0..3 {
            assert_eq!(view.players[seat].dice_totals, expected[seat]);
        }
        let all: u32 = expected.iter().flatten().sum();
        assert_eq!(all, 40);
    }
}
