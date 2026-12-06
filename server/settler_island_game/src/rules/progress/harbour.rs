//! Effects of the Harbour deck.

use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::resource::{Cards, Commodity, CommodityCounts, ResourceCounts};

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::CargoClaim => cargo_claim(game, seat, targets),
        _ => Err(GameError::CardNotImplemented),
    }
}

pub(super) fn legal_targets(
    _game: &Game,
    _seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::CargoClaim => Commodity::ALL
            .into_iter()
            .map(|commodity| vec![ProgressTarget::Commodity { commodity }])
            .collect(),
        _ => Vec::new(),
    }
}

/// Every other seat holding the named commodity gives one of it.
fn cargo_claim(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    let [ProgressTarget::Commodity { commodity }] = targets else {
        return Err(GameError::InvalidTargets);
    };
    let one = CommodityCounts::single(*commodity, 1);
    let amount = Cards::new(ResourceCounts::default(), one);
    let seats = game.settings.seats;
    let mut events = Vec::new();
    for giver in (1..seats).map(|offset| (seat + offset) % seats) {
        if !game.cards_of(Holder::Seat(giver))?.contains(&amount) {
            continue;
        }
        game.move_cards(Holder::Seat(giver), Holder::Seat(seat), amount)?;
        events.push(Event::CardsTaken {
            seat,
            from: Some(giver),
            resources: ResourceCounts::default(),
            commodities: one,
        });
    }
    Ok(events)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::rules::test_support::{give_progress, tide_main};

    fn sailcloth(game: &Game, seat: usize) -> u8 {
        game.players[seat]
            .city_works
            .as_ref()
            .unwrap()
            .commodities
            .get(Commodity::Sailcloth)
    }

    #[test]
    fn cargo_claim_takes_one_named_commodity_from_every_other_seat_holding_it() {
        let mut game = tide_main(4, 3);
        give_progress(&mut game, 0, ProgressCard::CargoClaim);
        for (seat, amount) in [(1usize, 2u8), (2, 0), (3, 1)] {
            game.players[seat].city_works.as_mut().unwrap().commodities =
                CommodityCounts::single(Commodity::Sailcloth, amount);
        }

        let events = game
            .apply(
                0,
                Action::PlayProgress {
                    card: ProgressCard::CargoClaim,
                    targets: vec![ProgressTarget::Commodity {
                        commodity: Commodity::Sailcloth,
                    }],
                },
            )
            .unwrap();

        let held: Vec<u8> = (0..4).map(|seat| sailcloth(&game, seat)).collect();
        assert_eq!(held, vec![2, 1, 0, 0]);
        let givers: Vec<Option<Seat>> = events
            .iter()
            .filter_map(|event| match event {
                Event::CardsTaken { from, .. } => Some(*from),
                _ => None,
            })
            .collect();
        assert_eq!(givers, vec![Some(1), Some(3)]);
    }

    #[test]
    fn cargo_claim_without_a_commodity_is_rejected_and_the_card_stays() {
        let mut game = tide_main(3, 3);
        give_progress(&mut game, 0, ProgressCard::CargoClaim);
        let before = game.clone();

        let result = game.apply(
            0,
            Action::PlayProgress {
                card: ProgressCard::CargoClaim,
                targets: Vec::new(),
            },
        );

        assert_eq!(result, Err(GameError::InvalidTargets));
        assert_eq!(game, before);
    }
}
