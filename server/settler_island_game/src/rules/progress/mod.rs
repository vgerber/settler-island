//! Progress cards of Tide and Watchfires: the three hidden decks, draws on a track face of the event die and for a
//! tied keeper, the hand limit, and `PlayProgress`. Each deck's effects live in its own module behind one interface:
//! `play` (validates, then applies; an `Err` leaves the game unchanged, `CardNotImplemented` for an effect that has
//! not landed) and `legal_targets` (the target lists `legal_actions` offers, empty while the card cannot be played).

mod foundry;
mod harbour;
mod lamplighters;

pub(crate) use harbour::{lower_commodity_rates, lower_resource_rates};

use crate::action::Action;
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::phase::Phase;
use crate::progress::{
    PlayedProgress, ProgressCard, ProgressTarget, PROGRESS_HAND_LIMIT, PROGRESS_HAND_LIMIT_OWN_TURN,
};
use crate::rules::{improvements, turn};
use crate::tide::{CityWorks, Track};

/// Whether a seat at `level` in a track draws when the event die shows that track and the red die shows `red_die`:
/// level 1 draws on 1–2, each level one more face, level 5 on every face. Source: the progress-card chart of
/// https://colonist.io/catan-rules/cities-and-knights (read 2026-12-06).
fn draws_on(level: u8, red_die: u8) -> bool {
    level >= 1 && red_die <= level + 1
}

/// A track face of the event die: every seat, from the roller on, whose level passes the red die draws one card.
pub(crate) fn draw_for_track_face(game: &mut Game, track: Track, red_die: u8) -> Vec<Event> {
    let seats = game.settings.seats;
    let drawers: Vec<Seat> = (0..seats)
        .map(|offset| (game.current + offset) % seats)
        .filter(|seat| draws_on(improvements::level(game, *seat, track), red_die))
        .collect();
    drawers
        .into_iter()
        .filter_map(|seat| draw(game, seat, track))
        .collect()
}

/// The seats tied for the top defence of a held tide that still draw a card of their choice, from the roller on: a
/// seat at its hand limit or facing three empty decks is skipped.
pub(crate) fn keeper_tie_drawers(game: &Game, tied: &[Seat]) -> Vec<Seat> {
    let seats = game.settings.seats;
    let any_deck = game
        .tide
        .as_ref()
        .is_some_and(|tide| Track::ALL.iter().any(|track| !tide.deck(*track).is_empty()));
    if !any_deck {
        return Vec::new();
    }
    (0..seats)
        .map(|offset| (game.current + offset) % seats)
        .filter(|seat| tied.contains(seat) && can_receive(game, *seat))
        .collect()
}

/// Whether `seat` may take one more progress card now: up to 5 during its own turn, 4 otherwise.
pub(crate) fn can_receive(game: &Game, seat: Seat) -> bool {
    let limit = if seat == game.current {
        PROGRESS_HAND_LIMIT_OWN_TURN
    } else {
        PROGRESS_HAND_LIMIT
    };
    hand(game, seat).is_some_and(|cards| cards.len() < limit)
}

fn hand(game: &Game, seat: Seat) -> Option<&[ProgressCard]> {
    let works = game.players.get(usize::from(seat))?.city_works.as_ref()?;
    Some(&works.progress_cards)
}

fn works_mut(game: &mut Game, seat: Seat) -> Option<&mut CityWorks> {
    game.players.get_mut(usize::from(seat))?.city_works.as_mut()
}

/// `seat` takes the top card of `track`'s deck, if the deck has one and the seat's hand may grow; a point card is
/// revealed and kept apart from the hand.
pub(crate) fn draw(game: &mut Game, seat: Seat, track: Track) -> Option<Event> {
    if !can_receive(game, seat) {
        return None;
    }
    let card = game.tide.as_mut()?.deck_mut(track).pop()?;
    let works = works_mut(game, seat)?;
    if card.is_point() {
        works.point_cards.push(card);
    } else {
        works.progress_cards.push(card);
    }
    Some(Event::ProgressCardDrawn {
        seat,
        track,
        card: Some(card),
    })
}

/// A played or discarded card goes under its deck.
fn put_under(game: &mut Game, card: ProgressCard) {
    if let Some(tide) = game.tide.as_mut() {
        tide.deck_mut(card.deck()).insert(0, card);
    }
}

/// Plays `card` from the hand. The card leaves the hand before its effect runs, so the effect sees the hand without
/// it; a rejected effect puts it back where it was.
pub(crate) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: Vec<ProgressTarget>,
) -> Result<Vec<Event>, GameError> {
    let position = check_play(game, seat, card)?;
    let works = works_mut(game, seat).ok_or(GameError::NotInRuleset)?;
    works.progress_cards.remove(position);
    let effect = match card.deck() {
        Track::Harbour => harbour::play(game, seat, card, &targets),
        Track::Lamplighters => lamplighters::play(game, seat, card, &targets),
        Track::Foundry => foundry::play(game, seat, card, &targets),
    };
    let works = works_mut(game, seat).ok_or(GameError::NotInRuleset)?;
    let effect_events = match effect {
        Ok(events) => events,
        Err(error) => {
            works.progress_cards.insert(position, card);
            return Err(error);
        }
    };
    works
        .played_this_turn
        .push(PlayedProgress { card, targets });
    put_under(game, card);
    let mut events = vec![Event::ProgressCardPlayed { seat, card }];
    events.extend(effect_events);
    Ok(events)
}

/// The card's position in the hand, if the seat may play it now: the pre-roll card in `Roll`, every other card in
/// `Main`, both only on the seat's own turn (a partner's build turn has no `Roll`).
fn check_play(game: &Game, seat: Seat, card: ProgressCard) -> Result<usize, GameError> {
    game.require_turn(seat)?;
    let cards = hand(game, seat).ok_or(GameError::NotInRuleset)?;
    let position = cards
        .iter()
        .position(|held| *held == card)
        .ok_or(GameError::NoCard)?;
    let phase = if card.is_pre_roll() {
        Phase::Roll
    } else {
        Phase::Main
    };
    if game.phase != phase {
        return Err(GameError::WrongPhase);
    }
    Ok(position)
}

/// Every play of a held card the deck modules offer now; each kind once.
pub(crate) fn legal_plays(game: &Game, seat: Seat) -> Vec<Action> {
    let Some(cards) = hand(game, seat) else {
        return Vec::new();
    };
    let mut kinds: Vec<ProgressCard> = Vec::new();
    for card in cards {
        if !kinds.contains(card) && check_play(game, seat, *card).is_ok() {
            kinds.push(*card);
        }
    }
    kinds
        .into_iter()
        .flat_map(|card| {
            legal_targets(game, seat, card)
                .into_iter()
                .map(move |targets| Action::PlayProgress { card, targets })
        })
        .collect()
}

fn legal_targets(game: &Game, seat: Seat, card: ProgressCard) -> Vec<Vec<ProgressTarget>> {
    match card.deck() {
        Track::Harbour => harbour::legal_targets(game, seat, card),
        Track::Lamplighters => lamplighters::legal_targets(game, seat, card),
        Track::Foundry => foundry::legal_targets(game, seat, card),
    }
}

/// Whether ending the turn first needs `Phase::DiscardProgress`.
pub(crate) fn above_limit(game: &Game, seat: Seat) -> bool {
    hand(game, seat).is_some_and(|cards| cards.len() > PROGRESS_HAND_LIMIT)
}

/// Effects that last until the turn ends are over.
pub(crate) fn on_turn_end(game: &mut Game, seat: Seat) {
    if let Some(works) = works_mut(game, seat) {
        works.played_this_turn.clear();
    }
}

/// In `Phase::DiscardProgress` the current seat gives `card` back; at the limit its turn ends.
pub(crate) fn discard(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
) -> Result<Vec<Event>, GameError> {
    game.require_turn(seat)?;
    if game.phase != Phase::DiscardProgress {
        return Err(GameError::WrongPhase);
    }
    let works = works_mut(game, seat).ok_or(GameError::NotInRuleset)?;
    let position = works
        .progress_cards
        .iter()
        .position(|held| *held == card)
        .ok_or(GameError::NoCard)?;
    works.progress_cards.remove(position);
    put_under(game, card);
    let mut events = vec![Event::ProgressCardDiscarded {
        seat,
        track: card.deck(),
        card: Some(card),
    }];
    if !above_limit(game, seat) {
        events.extend(turn::finish_turn(game, seat)?);
    }
    Ok(events)
}

pub(crate) fn legal_discards(game: &Game, seat: Seat) -> Vec<Action> {
    if game.phase != Phase::DiscardProgress || seat != game.current {
        return Vec::new();
    }
    let mut kinds: Vec<ProgressCard> = Vec::new();
    for card in hand(game, seat).unwrap_or_default() {
        if !kinds.contains(card) {
            kinds.push(*card);
        }
    }
    kinds
        .into_iter()
        .map(|card| Action::DiscardProgress { card })
        .collect()
}

/// In `Phase::ChooseProgressDeck` an owed seat draws from the deck of `track`; after the last one the roll resolves.
pub(crate) fn choose_deck(
    game: &mut Game,
    seat: Seat,
    track: Track,
) -> Result<Vec<Event>, GameError> {
    let Phase::ChooseProgressDeck { owed, total } = &game.phase else {
        return Err(GameError::WrongPhase);
    };
    if !owed.contains(&seat) {
        return Err(GameError::NotYourTurn);
    }
    let deck_empty = game
        .tide
        .as_ref()
        .is_none_or(|tide| tide.deck(track).is_empty());
    if deck_empty {
        return Err(GameError::NoCard);
    }
    let total = *total;
    let left: Vec<Seat> = owed
        .iter()
        .copied()
        .filter(|owing| *owing != seat)
        .collect();
    let mut events: Vec<Event> = draw(game, seat, track).into_iter().collect();
    if left.is_empty() {
        events.extend(turn::resolve_roll(game, total));
    } else {
        events.push(game.enter(Phase::ChooseProgressDeck { owed: left, total }));
    }
    Ok(events)
}

pub(crate) fn legal_deck_choices(game: &Game, seat: Seat) -> Vec<Action> {
    let Phase::ChooseProgressDeck { owed, .. } = &game.phase else {
        return Vec::new();
    };
    let Some(tide) = game.tide.as_ref() else {
        return Vec::new();
    };
    if !owed.contains(&seat) {
        return Vec::new();
    }
    Track::ALL
        .into_iter()
        .filter(|track| !tide.deck(*track).is_empty())
        .map(|track| Action::ChooseProgressDeck { track })
        .collect()
}

#[cfg(test)]
mod tests {
    use rand::seq::IndexedRandom;
    use rand::SeedableRng;
    use rand_chacha::ChaCha8Rng;

    use super::*;
    use crate::phase::SetupRound;
    use crate::rules::scoring::public_points;
    use crate::rules::test_support::{give_progress, main_phase_game, tide_main};

    fn works(game: &Game, seat: Seat) -> &CityWorks {
        game.players[usize::from(seat)].city_works.as_ref().unwrap()
    }

    fn set_level(game: &mut Game, seat: Seat, track: Track, level: u8) {
        works_mut(game, seat).unwrap().levels[track.index()] = level;
    }

    fn deck_len(game: &Game, track: Track) -> usize {
        game.tide.as_ref().unwrap().deck(track).len()
    }

    /// Puts `card` on top of its deck, so the next draw takes it.
    fn stack_top(game: &mut Game, card: ProgressCard) {
        let deck = game.tide.as_mut().unwrap().deck_mut(card.deck());
        let position = deck.iter().position(|held| *held == card).unwrap();
        deck.remove(position);
        deck.push(card);
    }

    fn drawers(events: &[Event]) -> Vec<Seat> {
        events
            .iter()
            .filter_map(|event| match event {
                Event::ProgressCardDrawn { seat, .. } => Some(*seat),
                _ => None,
            })
            .collect()
    }

    fn muster() -> Action {
        Action::PlayProgress {
            card: ProgressCard::Muster,
            targets: Vec::new(),
        }
    }

    #[test]
    fn the_red_die_threshold_follows_the_published_chart() {
        for red_die in 1..=6 {
            assert!(!draws_on(0, red_die), "level 0 never draws");
        }
        let highest_face = [(1u8, 2u8), (2, 3), (3, 4), (4, 5), (5, 6)];
        for (level, highest) in highest_face {
            for red_die in 1..=6 {
                assert_eq!(
                    draws_on(level, red_die),
                    red_die <= highest,
                    "level {level}, red {red_die}"
                );
            }
        }
    }

    #[test]
    fn a_track_face_draws_for_the_seats_passing_the_red_die_from_the_roller_on() {
        let mut game = tide_main(4, 2);
        game.current = 2;
        set_level(&mut game, 0, Track::Harbour, 3);
        set_level(&mut game, 1, Track::Harbour, 1);
        set_level(&mut game, 3, Track::Harbour, 2);
        set_level(&mut game, 2, Track::Foundry, 5);

        let events = draw_for_track_face(&mut game, Track::Harbour, 3);

        assert_eq!(drawers(&events), vec![3, 0]);
        assert_eq!(deck_len(&game, Track::Harbour), 16);
        assert_eq!(deck_len(&game, Track::Foundry), 18);
        let held = |seat| {
            let works = works(&game, seat);
            works.progress_cards.len() + works.point_cards.len()
        };
        assert_eq!([held(0), held(1), held(2), held(3)], [1, 0, 0, 1]);
    }

    #[test]
    fn an_empty_deck_draws_nothing_and_a_played_card_refills_it_from_below() {
        let mut game = tide_main(3, 2);
        set_level(&mut game, 0, Track::Lamplighters, 5);
        set_level(&mut game, 1, Track::Lamplighters, 5);
        game.tide.as_mut().unwrap().progress_decks[Track::Lamplighters.index()] =
            vec![ProgressCard::Muster];

        let events = draw_for_track_face(&mut game, Track::Lamplighters, 6);
        assert_eq!(drawers(&events), vec![0]);
        assert_eq!(deck_len(&game, Track::Lamplighters), 0);
        assert!(draw_for_track_face(&mut game, Track::Lamplighters, 1).is_empty());

        game.apply(0, muster()).unwrap();
        assert_eq!(deck_len(&game, Track::Lamplighters), 1);
        let events = draw_for_track_face(&mut game, Track::Lamplighters, 1);
        assert_eq!(drawers(&events), vec![0]);
    }

    #[test]
    fn outside_its_turn_a_seat_holding_four_does_not_draw_and_in_its_turn_it_stops_at_five() {
        let mut game = tide_main(3, 2);
        for (seat, card) in [(0, ProgressCard::Pedlar), (1, ProgressCard::MarketBell)] {
            set_level(&mut game, seat, Track::Harbour, 5);
            for _ in 0..4 {
                give_progress(&mut game, seat, card);
            }
        }

        let events = draw_for_track_face(&mut game, Track::Harbour, 1);
        assert_eq!(drawers(&events), vec![0]);
        assert_eq!(works(&game, 0).progress_cards.len(), 5);
        assert_eq!(works(&game, 1).progress_cards.len(), 4);

        assert!(draw_for_track_face(&mut game, Track::Harbour, 1).is_empty());
    }

    #[test]
    fn a_point_card_is_revealed_scores_at_once_and_stays_out_of_the_hand() {
        let mut game = tide_main(3, 2);
        set_level(&mut game, 1, Track::Foundry, 1);
        for card in [
            ProgressCard::RoadCrew,
            ProgressCard::RoadCrew,
            ProgressCard::Hoist,
        ] {
            give_progress(&mut game, 1, card);
        }
        stack_top(&mut game, ProgressCard::Cornerstone);
        let points = public_points(&game, 1);

        let events = draw_for_track_face(&mut game, Track::Foundry, 1);

        let drawn = Event::ProgressCardDrawn {
            seat: 1,
            track: Track::Foundry,
            card: Some(ProgressCard::Cornerstone),
        };
        assert_eq!(events, vec![drawn.clone()]);
        assert_eq!(drawn.visible_to(Some(2)), drawn);
        assert_eq!(drawn.visible_to(None), drawn);
        assert_eq!(public_points(&game, 1), points + 1);
        assert_eq!(works(&game, 1).progress_cards.len(), 3);
        let public = game.view(Some(0)).players[1].city_works.clone().unwrap();
        assert_eq!(public.point_cards, vec![ProgressCard::Cornerstone]);
        assert_eq!(public.progress_card_count, 3);
        // Point cards stay out of the limit: a fourth card is still drawn outside the own turn.
        set_level(&mut game, 1, Track::Lamplighters, 1);
        let events = draw_for_track_face(&mut game, Track::Lamplighters, 1);
        assert_eq!(drawers(&events), vec![1]);
    }

    #[test]
    fn ending_the_turn_with_five_cards_asks_for_a_discard_that_goes_under_its_deck() {
        let mut game = tide_main(3, 2);
        for card in [
            ProgressCard::Pedlar,
            ProgressCard::Pedlar,
            ProgressCard::Envoy,
            ProgressCard::Hoist,
            ProgressCard::Lookout,
        ] {
            give_progress(&mut game, 0, card);
        }

        let events = game.apply(0, Action::EndTurn).unwrap();
        assert_eq!(
            events,
            vec![Event::PhaseChanged {
                phase: Phase::DiscardProgress
            }]
        );
        assert_eq!(game.pending_seats(), vec![0]);
        assert_eq!(game.legal_actions(0).len(), 4);
        assert_eq!(game.apply(0, Action::EndTurn), Err(GameError::WrongPhase));
        let absent = Action::DiscardProgress {
            card: ProgressCard::Muster,
        };
        assert_eq!(game.apply(0, absent), Err(GameError::NoCard));

        let envoy = Action::DiscardProgress {
            card: ProgressCard::Envoy,
        };
        let events = game.apply(0, envoy).unwrap();

        let discarded = Event::ProgressCardDiscarded {
            seat: 0,
            track: Track::Lamplighters,
            card: Some(ProgressCard::Envoy),
        };
        assert_eq!(events[0], discarded);
        assert!(events.contains(&Event::TurnStarted { seat: 1 }));
        assert_eq!(game.current, 1);
        assert_eq!(works(&game, 0).progress_cards.len(), 4);
        let lamplighters = game.tide.as_ref().unwrap().deck(Track::Lamplighters);
        assert_eq!(lamplighters.first(), Some(&ProgressCard::Envoy));
        // Envoy and Lookout left the deck for the hand; Envoy came back.
        assert_eq!(lamplighters.len(), 17);
    }

    #[test]
    fn four_cards_end_the_turn_without_a_discard() {
        let mut game = tide_main(3, 2);
        for _ in 0..4 {
            give_progress(&mut game, 0, ProgressCard::Pedlar);
        }
        game.apply(0, Action::EndTurn).unwrap();
        assert_eq!(game.current, 1);
    }

    #[test]
    fn a_rejected_effect_leaves_the_card_in_the_hand_and_is_not_offered() {
        let mut game = tide_main(3, 2);
        give_progress(&mut game, 0, ProgressCard::MarketBell);
        let before = game.clone();

        let play = Action::PlayProgress {
            card: ProgressCard::MarketBell,
            targets: Vec::new(),
        };
        assert_eq!(game.apply(0, play.clone()), Err(GameError::InvalidTargets));
        assert_eq!(game, before);
        assert!(!legal_plays(&game, 0).contains(&play));
    }

    #[test]
    fn a_played_card_goes_under_its_deck_and_is_remembered_until_the_turn_ends() {
        let mut game = tide_main(3, 2);
        give_progress(&mut game, 0, ProgressCard::Muster);

        let events = game.apply(0, muster()).unwrap();

        assert_eq!(
            events[0],
            Event::ProgressCardPlayed {
                seat: 0,
                card: ProgressCard::Muster
            }
        );
        assert!(works(&game, 0).progress_cards.is_empty());
        let deck = game.tide.as_ref().unwrap().deck(Track::Lamplighters);
        assert_eq!(deck.first(), Some(&ProgressCard::Muster));
        assert_eq!(works(&game, 0).played_this_turn.len(), 1);
        game.apply(0, Action::EndTurn).unwrap();
        assert!(works(&game, 0).played_this_turn.is_empty());
    }

    #[test]
    fn cards_wait_for_the_roll_except_the_pre_roll_card_and_only_their_holder_plays() {
        let mut game = tide_main(3, 2);
        give_progress(&mut game, 0, ProgressCard::Muster);
        give_progress(&mut game, 0, ProgressCard::SetTheDice);
        give_progress(&mut game, 1, ProgressCard::Muster);
        let dice = Action::PlayProgress {
            card: ProgressCard::SetTheDice,
            targets: Vec::new(),
        };

        assert_eq!(game.apply(1, muster()), Err(GameError::NotYourTurn));
        assert_eq!(game.apply(0, dice.clone()), Err(GameError::WrongPhase));
        game.phase = Phase::Roll;
        assert_eq!(game.apply(0, muster()), Err(GameError::WrongPhase));
        assert_eq!(game.apply(0, dice), Err(GameError::InvalidTargets));
        assert!(game.legal_actions(0).iter().all(|action| !matches!(
            action,
            Action::PlayProgress { card, .. } if *card != ProgressCard::SetTheDice
        )));
        game.phase = Phase::Main;
        assert!(game.legal_actions(0).contains(&muster()));
    }

    #[test]
    fn the_partner_plays_cards_on_its_build_turn_but_not_the_pre_roll_card() {
        let mut game = tide_main(5, 2);
        game.apply(0, Action::EndTurn).unwrap();
        assert!(game.partner_turn);
        let partner = game.current;
        give_progress(&mut game, partner, ProgressCard::Muster);
        give_progress(&mut game, partner, ProgressCard::SetTheDice);

        assert!(game.legal_actions(partner).contains(&muster()));
        let dice = Action::PlayProgress {
            card: ProgressCard::SetTheDice,
            targets: Vec::new(),
        };
        assert_eq!(game.apply(partner, dice), Err(GameError::WrongPhase));
        game.apply(partner, muster()).unwrap();
    }

    #[test]
    fn classic_games_have_no_progress_cards() {
        let mut game = main_phase_game(3, 2);
        assert!(game.tide.is_none());
        assert!(game.view(Some(0)).own.unwrap().progress_cards.is_none());
        assert_eq!(game.apply(0, muster()), Err(GameError::NotInRuleset));
    }

    /// Asserts that `viewer`'s view shows its own progress hand only and no deck order.
    fn assert_view_hidden_from(game: &Game, viewer: Option<Seat>) {
        let view = game.view(viewer);
        let json = serde_json::to_value(&view).unwrap();
        match viewer {
            Some(seat) => {
                let own = view.own.as_ref().unwrap();
                assert_eq!(own.seat, seat);
                let hand = own.progress_cards.as_ref().unwrap();
                assert_eq!(hand, &works(game, seat).progress_cards);
            }
            None => assert!(view.own.is_none()),
        }
        for player in json["players"].as_array().unwrap() {
            let public = player["city_works"].as_object().unwrap();
            assert!(!public.contains_key("progress_cards"));
            assert!(!public.contains_key("played_this_turn"));
        }
        assert!(json["tide"].get("progress_decks").is_none());
    }

    /// Asserts that no event shows `viewer` a card another seat drew or discarded, point cards aside.
    fn assert_events_hidden_from(events: &[Event], viewer: Option<Seat>) {
        for event in events {
            let (seat, card) = match event.visible_to(viewer) {
                Event::ProgressCardDrawn { seat, card, .. } => (seat, card),
                Event::ProgressCardDiscarded { seat, card, .. } => (seat, card),
                _ => continue,
            };
            if viewer == Some(seat) {
                continue;
            }
            assert!(
                card.is_none_or(ProgressCard::is_point),
                "{viewer:?} saw {event:?}"
            );
        }
    }

    #[test]
    fn random_games_never_show_a_hand_or_a_deck_to_another_seat() {
        let mut draws = 0;
        for seed in 0..40u64 {
            let seats = 3 + (seed % 4) as u8;
            let mut game = tide_main(seats, seed);
            game.phase = Phase::SetupSettlement {
                round: SetupRound::First,
            };
            let mut rng = ChaCha8Rng::seed_from_u64(seed);
            for _ in 0..3000 {
                let Some(seat) = game.pending_seats().first().copied() else {
                    break;
                };
                let legal = game.legal_actions(seat);
                let Some(action) = legal.choose(&mut rng).cloned() else {
                    break;
                };
                let events = game.apply(seat, action).unwrap();
                draws += drawers(&events).len();
                // Views are checked where a hand changed; only these events touch one.
                let hand_changed = events.iter().any(|event| {
                    matches!(
                        event,
                        Event::ProgressCardDrawn { .. }
                            | Event::ProgressCardPlayed { .. }
                            | Event::ProgressCardDiscarded { .. }
                    )
                });
                for viewer in (0..seats).map(Some).chain([None]) {
                    assert_events_hidden_from(&events, viewer);
                    if hand_changed {
                        assert_view_hidden_from(&game, viewer);
                    }
                }
            }
        }
        assert!(draws > 0, "the random games drew no progress card");
    }
}
