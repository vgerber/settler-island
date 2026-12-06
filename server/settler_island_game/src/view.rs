use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::board::{Board, IslandId, Scenario};
use crate::game::{DevelopmentCard, Game, RuleOptions, Ruleset, Seat};
use crate::phase::Phase;
use crate::resource::ResourceCounts;
use crate::rules::{scoring, trade};

/// What one seat (or a spectator) may see of a game.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct PlayerView {
    pub board: Board,
    pub phase: Phase,
    pub current: Seat,
    /// `current` plays the build turn of a paired turn (5–6 seats): no roll and no player trades.
    pub partner_turn: bool,
    pub turn_number: u32,
    pub points_to_win: u8,
    /// The variants this game plays with.
    pub rules: RuleOptions,
    /// The map this game plays on.
    pub scenario: Scenario,
    /// The rules this game plays by.
    pub ruleset: Ruleset,
    pub bank: ResourceCounts,
    pub development_cards_left: u8,
    /// Cards left in the dice deck under `RuleOptions::even_dice`, `None` without it; the order stays hidden.
    pub dice_deck_left: Option<u8>,
    /// Tiles left in the hidden stack of the mist; what they are and their order stay hidden.
    pub uncharted_left: u8,
    pub longest_road: Option<Seat>,
    pub largest_army: Option<Seat>,
    /// Holder of the harbour master award; always `None` without the option.
    pub harbour_master: Option<Seat>,
    pub players: Vec<PublicPlayerView>,
    /// `None` for spectators.
    pub own: Option<OwnView>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct PublicPlayerView {
    pub seat: Seat,
    pub resource_count: u8,
    pub development_card_count: u8,
    pub roads_left: u8,
    pub settlements_left: u8,
    pub cities_left: u8,
    pub knights_played: u8,
    /// Without hidden victory point cards, except in the viewer's own entry.
    pub points: u8,
    /// How often this seat rolled each total from 2 to 12, index 0 is a 2.
    pub dice_totals: [u32; 11],
    /// Always 0 on maps without sea.
    pub ships_left: u8,
    /// Islands whose landfall points this seat holds.
    pub landfalls: Vec<IslandId>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct OwnView {
    pub seat: Seat,
    pub hand: ResourceCounts,
    pub development_cards: Vec<DevelopmentCard>,
    /// Bought this turn, playable from the next turn on.
    pub new_development_cards: Vec<DevelopmentCard>,
    /// Cards given to the bank for one card, per resource (4, or 3 and 2 with ports).
    pub bank_rates: ResourceCounts,
}

impl PlayerView {
    pub(crate) fn of(game: &Game, viewer: Option<Seat>) -> PlayerView {
        let players = game
            .players
            .iter()
            .enumerate()
            .map(|(index, player)| {
                let seat = index as Seat;
                PublicPlayerView {
                    seat,
                    resource_count: player.hand.total() as u8,
                    development_card_count: (player.development_cards.len()
                        + player.new_development_cards.len())
                        as u8,
                    roads_left: player.roads_left,
                    settlements_left: player.settlements_left,
                    cities_left: player.cities_left,
                    knights_played: player.knights_played,
                    dice_totals: player.dice_totals,
                    ships_left: player.ships_left,
                    landfalls: player.landfalls.clone(),
                    points: if viewer == Some(seat) {
                        scoring::total_points(game, seat)
                    } else {
                        scoring::public_points(game, seat)
                    },
                }
            })
            .collect();
        let own = viewer.and_then(|seat| {
            let player = game.players.get(usize::from(seat))?;
            Some(OwnView {
                seat,
                hand: player.hand,
                development_cards: player.development_cards.clone(),
                new_development_cards: player.new_development_cards.clone(),
                bank_rates: trade::bank_rates(game, seat),
            })
        });

        PlayerView {
            board: game.board.clone(),
            phase: game.phase.clone(),
            current: game.current,
            partner_turn: game.partner_turn,
            turn_number: game.turn_number,
            points_to_win: game.settings.points_to_win,
            rules: game.settings.rules,
            scenario: game.settings.scenario,
            ruleset: game.settings.ruleset,
            bank: game.bank,
            development_cards_left: game.deck.len() as u8,
            dice_deck_left: game
                .settings
                .rules
                .even_dice
                .then_some(game.dice_deck.len() as u8),
            uncharted_left: game.uncharted.len() as u8,
            longest_road: game.longest_road,
            largest_army: game.largest_army,
            harbour_master: game.harbour_master,
            players,
            own,
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::game::DevelopmentCard;
    use crate::resource::{Resource, ResourceCounts};
    use crate::rules::test_support::{after_setup, give};

    #[test]
    fn view_shows_only_the_own_hand() {
        let mut game = after_setup(3, 14);
        give(&mut game, 2, ResourceCounts::single(Resource::Ore, 3));

        let own = game.view(Some(2)).own.unwrap();
        let spectator = game.view(None);

        assert_eq!(own.hand, game.players[2].hand);
        assert_eq!(game.view(Some(1)).own.unwrap().hand, game.players[1].hand);
        assert!(spectator.own.is_none());
        assert_eq!(
            u32::from(spectator.players[2].resource_count),
            game.players[2].hand.total()
        );
        assert_eq!(spectator.players[0].points, 2);
    }

    #[test]
    fn cards_bought_this_turn_are_counted_and_shown_to_the_owner() {
        let mut game = after_setup(3, 14);
        game.players[1]
            .new_development_cards
            .push(DevelopmentCard::Knight);

        assert_eq!(game.view(None).players[1].development_card_count, 1);
        let own = game.view(Some(1)).own.unwrap();
        assert_eq!(own.new_development_cards, vec![DevelopmentCard::Knight]);
    }
}
