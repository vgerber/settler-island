use rand::seq::SliceRandom;
use rand::Rng;

use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::Phase;
use crate::rules::{development, production, robber};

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
    if let Some(player) = game.players.get_mut(usize::from(seat)) {
        player.dice_totals[usize::from(first + second - 2)] += 1;
    }
    let mut events = vec![Event::DiceRolled {
        seat,
        first,
        second,
    }];
    if first + second == ROBBER_NUMBER {
        events.extend(robber::on_seven(game, seat));
        return Ok(events);
    }
    events.extend(production::produce(game, first + second));
    events.push(game.enter(Phase::Main));
    Ok(events)
}

pub(crate) fn end_turn(game: &mut Game, seat: Seat) -> Result<Vec<Event>, GameError> {
    game.require_main_turn(seat)?;

    development::on_turn_end(game, seat)?;
    Ok(game.start_turn((seat + 1) % game.settings.seats))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::phase::Resume;
    use crate::rules::test_support::after_setup;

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
