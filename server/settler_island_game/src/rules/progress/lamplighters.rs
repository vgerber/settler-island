//! Effects of the Lamplighters deck.

use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Seat};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::tide::Watchfire;

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::Muster => muster(game, seat, targets),
        _ => Err(GameError::CardNotImplemented),
    }
}

pub(super) fn legal_targets(
    _game: &Game,
    _seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::Muster => vec![Vec::new()],
        _ => Vec::new(),
    }
}

/// Lights every dark watchfire of the seat for free; like a paid light, none of them acts this turn.
fn muster(
    game: &mut Game,
    seat: Seat,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let dark: Vec<_> = game
        .board
        .watchfires()
        .filter(|(_, watchfire)| watchfire.seat == seat && !watchfire.lit)
        .collect();
    let mut events = Vec::new();
    for (corner, watchfire) in dark {
        let lit = Watchfire {
            lit: true,
            ready: false,
            ..watchfire
        };
        game.board.set_watchfire(corner, Some(lit));
        events.push(Event::WatchfireLit { seat, corner });
    }
    Ok(events)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::CornerId;
    use crate::rules::test_support::{give_progress, put_watchfire, tide_main};

    #[test]
    fn muster_lights_only_the_own_dark_watchfires_and_none_may_act_this_turn() {
        let mut game = tide_main(3, 4);
        give_progress(&mut game, 0, ProgressCard::Muster);
        let corners: Vec<CornerId> = game.board.corner_ids().step_by(7).take(3).collect();
        put_watchfire(&mut game, 0, corners[0], 1, false);
        put_watchfire(&mut game, 0, corners[1], 2, true);
        put_watchfire(&mut game, 1, corners[2], 1, false);

        let events = game
            .apply(
                0,
                Action::PlayProgress {
                    card: ProgressCard::Muster,
                    targets: Vec::new(),
                },
            )
            .unwrap();

        let lit = game.board.watchfire(corners[0]).unwrap();
        assert!(lit.lit && !lit.ready);
        assert!(game.board.watchfire(corners[1]).unwrap().ready);
        assert!(!game.board.watchfire(corners[2]).unwrap().lit);
        let lit_events = events
            .iter()
            .filter(|event| matches!(event, Event::WatchfireLit { .. }))
            .count();
        assert_eq!(lit_events, 1);
    }
}
