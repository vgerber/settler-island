use crate::action::Action;
use crate::board::{BuildingKind, TileKind};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::phase::{OwedLode, Phase};
use crate::resource::{Resource, ResourceCounts};
use crate::rules::production::CITY_PRODUCTION_FACTOR;

/// The phase after a roll of `number` was produced: `ChooseLode` when a building stands at a rolled lode the robber
/// does not hold, or `extra` owes cards (the Foundry perk), and the bank has a card left, else `Main`.
pub(crate) fn phase_after_roll(game: &Game, number: u8, extra: &[OwedLode]) -> Phase {
    let owed = owed_after_roll(game, number, extra);
    if owed.is_empty() || game.bank.is_empty() {
        return Phase::Main;
    }
    Phase::ChooseLode { owed }
}

/// Cards per seat at the rolled lodes, a settlement 1 and a city 2, plus `extra`, from the roller on in seat order.
fn owed_after_roll(game: &Game, number: u8, extra: &[OwedLode]) -> Vec<OwedLode> {
    let mut cards = vec![0u8; game.players.len()];
    for entry in extra {
        if let Some(count) = cards.get_mut(usize::from(entry.seat)) {
            *count = count.saturating_add(entry.cards);
        }
    }
    let lodes = game
        .board
        .tile_ids()
        .filter(|tile| *tile != game.board.robber())
        .filter_map(|tile| game.board.tile(tile))
        .filter(|tile| tile.kind == TileKind::Lode && tile.number == Some(number));
    for lode in lodes {
        let buildings = lode
            .corners
            .iter()
            .filter_map(|corner| game.board.building(*corner));
        for building in buildings {
            let amount = match building.kind {
                BuildingKind::Settlement => 1,
                BuildingKind::City => CITY_PRODUCTION_FACTOR,
            };
            if let Some(count) = cards.get_mut(usize::from(building.seat)) {
                *count = count.saturating_add(amount);
            }
        }
    }
    let seats = game.settings.seats;
    (0..seats)
        .map(|offset| (game.current + offset) % seats)
        .filter_map(|seat| {
            let cards = cards.get(usize::from(seat)).copied()?;
            (cards > 0).then_some(OwedLode { seat, cards })
        })
        .collect()
}

/// Every owed seat at once while the bank holds enough of each resource for all of them, so no choice can take a
/// card another seat wants; otherwise one seat at a time in roller order, like the bank's production shortage.
pub(crate) fn pending_seats(game: &Game, owed: &[OwedLode]) -> Vec<Seat> {
    let total: u32 = owed.iter().map(|entry| u32::from(entry.cards)).sum();
    let covers_everyone = Resource::ALL
        .iter()
        .all(|resource| u32::from(game.bank.get(*resource)) >= total);
    if covers_everyone {
        return owed.iter().map(|entry| entry.seat).collect();
    }
    owed.iter().take(1).map(|entry| entry.seat).collect()
}

/// Takes the chosen cards from the bank: the owed count, or all the bank has left when that is less.
pub(crate) fn choose(
    game: &mut Game,
    seat: Seat,
    resources: ResourceCounts,
) -> Result<Vec<Event>, GameError> {
    let Phase::ChooseLode { owed } = &game.phase else {
        return Err(GameError::WrongPhase);
    };
    if !pending_seats(game, owed).contains(&seat) {
        return Err(GameError::NotYourTurn);
    }
    let cards = cards_to_choose(game, seat).ok_or(GameError::NotYourTurn)?;
    if resources.total() != u32::from(cards) {
        return Err(GameError::InvalidLodeChoice);
    }
    if !game.bank.contains(&resources) {
        return Err(GameError::BankEmpty);
    }
    let left: Vec<OwedLode> = owed
        .iter()
        .filter(|entry| entry.seat != seat)
        .copied()
        .collect();
    game.move_resources(Holder::Bank, Holder::Seat(seat), resources)?;

    let next = if left.is_empty() || game.bank.is_empty() {
        Phase::Main
    } else {
        Phase::ChooseLode { owed: left }
    };
    Ok(vec![
        Event::LodeChosen { seat, resources },
        game.enter(next),
    ])
}

/// Every pick of the owed count from the bank.
pub(crate) fn legal_choices(game: &Game, seat: Seat) -> Vec<Action> {
    let Some(cards) = cards_to_choose(game, seat) else {
        return Vec::new();
    };
    game.bank
        .selections(cards)
        .into_iter()
        .map(|resources| Action::ChooseLode { resources })
        .collect()
}

/// The seat's owed cards capped at what the bank holds; `None` when the seat owes nothing.
fn cards_to_choose(game: &Game, seat: Seat) -> Option<u8> {
    let Phase::ChooseLode { owed } = &game.phase else {
        return None;
    };
    let entry = owed.iter().find(|entry| entry.seat == seat)?;
    let bank = u8::try_from(game.bank.total()).unwrap_or(u8::MAX);
    Some(entry.cards.min(bank))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::board::{Building, BuildingKind, CornerId, TileId, TileKind};
    use crate::resource::Resource;
    use crate::rules::test_support::{outer_reefs_main, put_settlement};

    fn lode(game: &Game) -> (TileId, [CornerId; 6], u8) {
        let tile = game
            .board
            .tile_ids()
            .find(|tile| game.board.tile(*tile).unwrap().kind == TileKind::Lode)
            .unwrap();
        let location = game.board.tile(tile).unwrap();
        (tile, location.corners, location.number.unwrap())
    }

    fn put_city(game: &mut Game, seat: Seat, corner: CornerId) {
        let city = Building {
            seat,
            kind: BuildingKind::City,
        };
        game.board.set_building(corner, city);
    }

    /// Outer Reefs in `Main` for seat 0, a settlement of seat 1 and a city of seat 2 at the lode.
    fn lode_game() -> (Game, u8) {
        let mut game = outer_reefs_main(4, 3);
        let (_, corners, number) = lode(&game);
        put_settlement(&mut game, 1, corners[0]);
        put_city(&mut game, 2, corners[3]);
        (game, number)
    }

    fn owed(entries: &[(Seat, u8)]) -> Phase {
        Phase::ChooseLode {
            owed: entries
                .iter()
                .map(|(seat, cards)| OwedLode {
                    seat: *seat,
                    cards: *cards,
                })
                .collect(),
        }
    }

    fn choice(counts: [u8; 5]) -> Action {
        Action::ChooseLode {
            resources: ResourceCounts::new(counts),
        }
    }

    #[test]
    fn a_settlement_takes_one_card_and_a_city_two_from_the_roller_on() {
        let (mut game, number) = lode_game();
        assert_eq!(
            phase_after_roll(&game, number, &[]),
            owed(&[(1, 1), (2, 2)])
        );
        game.current = 2;
        assert_eq!(
            phase_after_roll(&game, number, &[]),
            owed(&[(2, 2), (1, 1)])
        );
        assert_eq!(phase_after_roll(&game, number % 12 + 1, &[]), Phase::Main);
    }

    #[test]
    fn the_robber_blocks_the_lode() {
        let (mut game, number) = lode_game();
        let (tile, _, _) = lode(&game);
        game.board.set_robber(tile);
        assert_eq!(phase_after_roll(&game, number, &[]), Phase::Main);
    }

    #[test]
    fn a_rolled_lode_opens_the_choice_and_main_follows() {
        let (mut game, number) = lode_game();
        loop {
            game.phase = Phase::Roll;
            let events = game.apply(0, Action::RollDice).unwrap();
            let rolled = events.iter().any(|event| {
                matches!(event, Event::DiceRolled { first, second, .. } if first + second == number)
            });
            if rolled {
                break;
            }
        }
        assert_eq!(game.phase, owed(&[(1, 1), (2, 2)]));
    }

    #[test]
    fn owed_seats_choose_together_in_any_order_then_main_resumes() {
        let (mut game, number) = lode_game();
        game.phase = phase_after_roll(&game, number, &[]);
        let bank = game.bank;

        assert_eq!(game.pending_seats(), vec![1, 2]);
        assert_eq!(game.legal_actions(0), Vec::new());
        assert_eq!(game.legal_actions(1).len(), 5);
        assert_eq!(game.legal_actions(2).len(), 15);
        assert_eq!(
            game.clone().apply(2, choice([1, 0, 0, 0, 0])),
            Err(GameError::InvalidLodeChoice)
        );
        assert_eq!(
            game.clone().apply(0, choice([1, 0, 0, 0, 0])),
            Err(GameError::NotYourTurn)
        );

        let events = game.apply(2, choice([0, 0, 0, 1, 1])).unwrap();
        assert_eq!(
            events[0],
            Event::LodeChosen {
                seat: 2,
                resources: ResourceCounts::new([0, 0, 0, 1, 1]),
            }
        );
        assert_eq!(game.pending_seats(), vec![1]);
        game.apply(1, choice([0, 0, 1, 0, 0])).unwrap();

        assert_eq!(game.phase, Phase::Main);
        assert_eq!(game.players[1].hand, ResourceCounts::new([0, 0, 1, 0, 0]));
        assert_eq!(game.players[2].hand, ResourceCounts::new([0, 0, 0, 1, 1]));
        assert_eq!(game.bank.total(), bank.total() - 3);
    }

    #[test]
    fn every_listed_choice_is_accepted() {
        let (mut game, number) = lode_game();
        game.phase = phase_after_roll(&game, number, &[]);
        for action in game.legal_actions(2) {
            let mut trial = game.clone();
            trial.apply(2, action.clone()).unwrap();
            assert_eq!(trial.players[2].hand.total(), 2, "{action:?}");
        }
    }

    #[test]
    fn a_short_bank_lets_the_seats_choose_one_by_one_from_what_is_left() {
        let (mut game, _) = lode_game();
        game.bank = ResourceCounts::new([0, 0, 1, 0, 1]);
        game.phase = owed(&[(1, 1), (2, 2)]);

        assert_eq!(game.pending_seats(), vec![1]);
        assert_eq!(game.legal_actions(2), Vec::new());
        assert_eq!(
            game.legal_actions(1),
            vec![choice([0, 0, 0, 0, 1]), choice([0, 0, 1, 0, 0])]
        );
        assert_eq!(
            game.clone().apply(1, choice([1, 0, 0, 0, 0])),
            Err(GameError::BankEmpty)
        );
        game.apply(1, choice([0, 0, 0, 0, 1])).unwrap();

        assert_eq!(game.pending_seats(), vec![2]);
        assert_eq!(game.legal_actions(2), vec![choice([0, 0, 1, 0, 0])]);
        assert_eq!(
            game.clone().apply(2, choice([0, 0, 1, 0, 1])),
            Err(GameError::InvalidLodeChoice)
        );
        game.apply(2, choice([0, 0, 1, 0, 0])).unwrap();
        assert_eq!(game.phase, Phase::Main);
        assert!(game.bank.is_empty());
    }

    #[test]
    fn a_bank_emptied_by_one_seat_ends_the_choice_for_the_rest() {
        let (mut game, number) = lode_game();
        game.bank = ResourceCounts::single(Resource::Clay, 2);
        game.phase = owed(&[(2, 2), (1, 1)]);
        game.apply(2, choice([2, 0, 0, 0, 0])).unwrap();
        assert_eq!(game.phase, Phase::Main);

        game.bank = ResourceCounts::default();
        assert_eq!(phase_after_roll(&game, number, &[]), Phase::Main);
    }

    #[test]
    fn a_full_bank_short_of_one_resource_still_lets_everyone_choose_but_not_together() {
        let (mut game, _) = lode_game();
        game.bank.set(Resource::Ore, 2);
        game.phase = owed(&[(1, 1), (2, 2)]);
        assert_eq!(game.pending_seats(), vec![1]);
        game.bank.set(Resource::Ore, 3);
        assert_eq!(game.pending_seats(), vec![1, 2]);
    }
}
