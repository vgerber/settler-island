//! Effects of the Foundry deck.

use crate::board::TileId;
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, Holder, Seat};
use crate::progress::{ProgressCard, ProgressTarget};
use crate::resource::{CommodityCounts, Resource, ResourceCounts};

/// Cards per matching tile of Good Harvest and Deep Seam.
const HARVEST_PER_TILE: u8 = 2;

pub(super) fn play(
    game: &mut Game,
    seat: Seat,
    card: ProgressCard,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    match card {
        ProgressCard::DeepSeam => harvest(game, seat, Resource::Ore, targets),
        _ => Err(GameError::CardNotImplemented),
    }
}

pub(super) fn legal_targets(
    _game: &Game,
    _seat: Seat,
    card: ProgressCard,
) -> Vec<Vec<ProgressTarget>> {
    match card {
        ProgressCard::DeepSeam => vec![Vec::new()],
        _ => Vec::new(),
    }
}

/// Two of `resource` per tile of it next to the seat's buildings, the robber's tile excluded; a short bank pays what
/// it has.
fn harvest(
    game: &mut Game,
    seat: Seat,
    resource: Resource,
    targets: &[ProgressTarget],
) -> Result<Vec<Event>, GameError> {
    if !targets.is_empty() {
        return Err(GameError::InvalidTargets);
    }
    let tiles = harvest_tiles(game, seat, resource).len();
    let owed = u8::try_from(tiles)
        .unwrap_or(u8::MAX)
        .saturating_mul(HARVEST_PER_TILE);
    let amount = owed.min(game.bank.get(resource));
    if amount == 0 {
        return Ok(Vec::new());
    }
    let resources = ResourceCounts::single(resource, amount);
    game.move_resources(Holder::Bank, Holder::Seat(seat), resources)?;
    Ok(vec![Event::CardsTaken {
        seat,
        from: None,
        resources,
        commodities: CommodityCounts::EMPTY,
    }])
}

/// The tiles of `resource` that touch a building of `seat`, each once, without the robber's tile.
fn harvest_tiles(game: &Game, seat: Seat, resource: Resource) -> Vec<TileId> {
    let robber = game.board.robber();
    let owns = |corner: &crate::board::CornerId| {
        game.board
            .building(*corner)
            .is_some_and(|building| building.seat == seat)
    };
    game.board
        .tile_ids()
        .filter(|tile| *tile != robber)
        .filter(|tile| {
            game.board.tile(*tile).is_some_and(|data| {
                data.resource == Some(resource) && data.corners.iter().any(owns)
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::action::Action;
    use crate::board::CornerId;
    use crate::rules::test_support::{give_progress, put_settlement, tide_main};

    fn play_deep_seam(game: &mut Game) -> Vec<Event> {
        game.apply(
            0,
            Action::PlayProgress {
                card: ProgressCard::DeepSeam,
                targets: Vec::new(),
            },
        )
        .unwrap()
    }

    /// The ore tiles, each with its corners.
    fn ore_tiles(game: &Game) -> Vec<(TileId, Vec<CornerId>)> {
        game.board
            .tile_ids()
            .filter_map(|tile| {
                let data = game.board.tile(tile)?;
                (data.resource == Some(Resource::Ore)).then(|| (tile, data.corners.to_vec()))
            })
            .collect()
    }

    #[test]
    fn deep_seam_pays_two_ore_per_ore_tile_once_and_skips_the_robber_tile() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::DeepSeam);
        let ores = ore_tiles(&game);
        let (_, first_corners) = &ores[0];
        // Two buildings on one ore tile still count it once.
        put_settlement(&mut game, 0, first_corners[0]);
        put_settlement(&mut game, 0, first_corners[3]);
        let (robbed, robbed_corners) = &ores[1];
        put_settlement(&mut game, 0, robbed_corners[0]);
        game.board.set_robber(*robbed);
        let tiles = harvest_tiles(&game, 0, Resource::Ore);
        assert!(!tiles.contains(robbed));
        assert!(!tiles.is_empty());

        play_deep_seam(&mut game);

        assert_eq!(
            usize::from(game.players[0].hand.get(Resource::Ore)),
            2 * tiles.len()
        );
    }

    #[test]
    fn deep_seam_takes_what_a_short_bank_has() {
        let mut game = tide_main(3, 8);
        give_progress(&mut game, 0, ProgressCard::DeepSeam);
        let (_, corners) = ore_tiles(&game).remove(0);
        put_settlement(&mut game, 0, corners[0]);
        game.bank.set(Resource::Ore, 1);

        let events = play_deep_seam(&mut game);

        assert_eq!(game.players[0].hand.get(Resource::Ore), 1);
        assert!(events.contains(&Event::CardsTaken {
            seat: 0,
            from: None,
            resources: ResourceCounts::single(Resource::Ore, 1),
            commodities: CommodityCounts::EMPTY,
        }));
    }
}
