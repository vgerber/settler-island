use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::action::Action;
use crate::board::{Board, Scenario};
use crate::error::GameError;
use crate::event::Event;
use crate::game::{Game, RuleOptions, Ruleset, Seat};

// 2: the open trade moved into `Phase::TradeOffered { offer }`, so phase events carry the offer.
// 3: setup rounds are `First`/`Second`, discard entries are `{ seat, cards }`, and the first turn starts with
// `TurnEnded` like every other.
// 4: `MoveRobber`, `Steal` and `RoadBuilding` carry the phase they resume (`Roll` or `Main`).
const FORMAT_VERSION: u16 = 4;
// Rules 2: rule options exist; a version-1 record replays unchanged, since all options off is the version-1 game.
// Rules 3: 5 and 6 seats on the large island with their own bank and deck; ids are u16, 3–4 seat games unchanged.
// Rules 4: paired turns for 5 and 6 seats (the partner's build turn); 3–4 seat games unchanged.
// Rules 5: ships, ship moves, the longest trade route and landfall on maps with sea; games without sea unchanged.
// Rules 6: the corsair and the lode choice on scenario maps; classic games unchanged.
// Rules 7: charting the mist of Misty Reach from a hidden stack; maps without mist unchanged.
// Rules 8: the Tide and Watchfires ruleset (commodities, improvement tracks, landmarks); classic games unchanged.
// Rules 9: the event die, storm tide, watchfires and walls of Tide and Watchfires; classic games unchanged.
// Rules 10: the progress decks of Tide and Watchfires, drawn on track faces, with the hand limit; classic games
// unchanged.
const RULES_VERSION: u16 = 10;

/// A game as header plus ordered entries; random outcomes are in the events, the seed is never stored.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct GameRecord {
    pub header: RecordHeader,
    pub entries: Vec<RecordEntry>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct RecordHeader {
    pub format_version: u16,
    pub rules_version: u16,
    pub settings_without_seed: RecordSettings,
    pub board: Board,
}

/// `GameSettings` without the seed, which would reveal future rolls.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct RecordSettings {
    pub seats: u8,
    pub points_to_win: u8,
    /// Absent in records and rows from before rule options, which were all off.
    #[serde(default)]
    pub rules: RuleOptions,
    /// Absent in records and rows from before scenarios, which were all classic.
    #[serde(default)]
    pub scenario: Scenario,
    /// Absent in records and rows from before rulesets, which were all classic.
    #[serde(default)]
    pub ruleset: Ruleset,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct RecordEntry {
    pub index: u32,
    pub seat: Seat,
    /// Absent only in a record sent during the game, for another seat's action that names a card of its hidden hand;
    /// the entry's events say what may be seen.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub action: Option<Action>,
    pub events: Vec<Event>,
}

impl RecordEntry {
    /// The entry as `viewer` may see it during the game (`None` is a spectator), like the updates it got.
    pub fn visible_to(&self, viewer: Option<Seat>) -> RecordEntry {
        let own = viewer == Some(self.seat);
        RecordEntry {
            index: self.index,
            seat: self.seat,
            action: self
                .action
                .clone()
                .filter(|action| own || !names_a_hidden_card(action)),
            events: self
                .events
                .iter()
                .map(|event| event.visible_to(viewer))
                .collect(),
        }
    }
}

/// Played cards are shown face up and robber discards go to the bank face up; a progress card given back over the
/// hand limit goes under its deck unseen.
fn names_a_hidden_card(action: &Action) -> bool {
    matches!(action, Action::DiscardProgress { .. })
}

impl GameRecord {
    /// Starts a record for a freshly created game.
    pub fn new(game: &Game) -> GameRecord {
        GameRecord {
            header: RecordHeader {
                format_version: FORMAT_VERSION,
                rules_version: RULES_VERSION,
                settings_without_seed: RecordSettings {
                    seats: game.settings.seats,
                    points_to_win: game.settings.points_to_win,
                    rules: game.settings.rules,
                    scenario: game.settings.scenario,
                    ruleset: game.settings.ruleset,
                },
                board: game.board.clone(),
            },
            entries: Vec::new(),
        }
    }

    pub fn push_entry(&mut self, entry: RecordEntry) {
        self.entries.push(entry);
    }
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum ReplayError {
    #[error(transparent)]
    Game(#[from] GameError),
    #[error("replaying entry {0} produced other events than recorded")]
    Diverged(u32),
    #[error("entry {0} has no action, as in a record filtered for one seat during the game")]
    HiddenAction(u32),
}

/// Applies `entries` to `game` in order and checks each one yields exactly its recorded events.
pub fn replay(mut game: Game, entries: &[RecordEntry]) -> Result<Game, ReplayError> {
    for entry in entries {
        let action = entry
            .action
            .clone()
            .ok_or(ReplayError::HiddenAction(entry.index))?;
        let events = game.apply(entry.seat, action)?;
        if events != entry.events {
            return Err(ReplayError::Diverged(entry.index));
        }
    }
    Ok(game)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::game::GameSettings;

    fn settings() -> GameSettings {
        GameSettings {
            seats: 4,
            points_to_win: 10,
            seed: 99,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        }
    }

    /// Plays `count` actions, always the last legal one so that turns end and dice are rolled often.
    fn play(count: usize) -> (Game, GameRecord) {
        play_with(settings(), count)
    }

    fn play_with(settings: GameSettings, count: usize) -> (Game, GameRecord) {
        let mut game = Game::new(settings).unwrap();
        let mut record = GameRecord::new(&game);
        for _ in 0..count {
            let seat = game.pending_seats()[0];
            let action = game.legal_actions(seat).pop().unwrap();
            let events = game.apply(seat, action.clone()).unwrap();
            record.push_entry(RecordEntry {
                index: record.entries.len() as u32,
                seat,
                action: Some(action),
                events,
            });
        }
        (game, record)
    }

    #[test]
    fn replay_reproduces_every_event_and_the_final_state() {
        let (game, record) = play(300);
        let fresh = Game::new(settings()).unwrap();
        assert_eq!(record.header.board, fresh.board);
        assert_eq!(replay(fresh, &record.entries), Ok(game));
    }

    /// The discarded card is in the action as well as the event; both must be hidden from the other seats.
    #[test]
    fn an_entry_hides_a_progress_discard_from_other_seats_but_not_a_played_card() {
        let card = crate::progress::ProgressCard::Hoist;
        let discarded = Event::ProgressCardDiscarded {
            seat: 1,
            track: crate::tide::Track::Foundry,
            card: Some(card),
        };
        let discard = RecordEntry {
            index: 5,
            seat: 1,
            action: Some(Action::DiscardProgress { card }),
            events: vec![discarded.clone()],
        };

        assert_eq!(discard.visible_to(Some(1)), discard);
        for viewer in [Some(0), None] {
            let seen = discard.visible_to(viewer);
            assert_eq!(seen.action, None, "{viewer:?}");
            assert_eq!(seen.events, vec![discarded.visible_to(viewer)]);
        }
        let played = RecordEntry {
            action: Some(Action::PlayProgress {
                card,
                targets: Vec::new(),
            }),
            events: Vec::new(),
            ..discard
        };
        assert_eq!(played.visible_to(Some(0)), played);
    }

    #[test]
    fn replay_stops_at_an_entry_without_its_action() {
        let (_, mut record) = play(40);
        record.entries[9].action = None;

        let fresh = Game::new(settings()).unwrap();
        assert_eq!(
            replay(fresh, &record.entries),
            Err(ReplayError::HiddenAction(9))
        );
    }

    #[test]
    fn replay_reports_the_entry_whose_events_differ() {
        let (_, mut record) = play(40);
        record.entries[17].events.clear();

        let fresh = Game::new(settings()).unwrap();
        assert_eq!(
            replay(fresh, &record.entries),
            Err(ReplayError::Diverged(17))
        );
    }

    #[test]
    fn json_snapshot_mid_game_continues_identically() {
        let (mut game, _) = play(150);
        let json = serde_json::to_string(&game).unwrap();
        let mut restored: Game = serde_json::from_str(&json).unwrap();
        assert_eq!(restored, game);

        for _ in 0..200 {
            let seat = game.pending_seats()[0];
            let action = game.legal_actions(seat).pop().unwrap();
            assert_eq!(
                game.apply(seat, action.clone()),
                restored.apply(seat, action)
            );
        }
        assert_eq!(restored, game);
    }

    #[test]
    fn snapshot_stored_before_dice_totals_still_loads() {
        let (game, _) = play(150);
        let mut value = serde_json::to_value(&game).unwrap();
        for player in value["players"].as_array_mut().unwrap() {
            player.as_object_mut().unwrap().remove("dice_totals");
        }

        let restored: Game = serde_json::from_value(value).unwrap();
        assert!(game
            .players
            .iter()
            .any(|player| player.dice_totals != [0; 11]));
        assert!(restored
            .players
            .iter()
            .all(|player| player.dice_totals == [0; 11]));
    }

    #[test]
    fn record_round_trips_through_json() {
        let (_, record) = play(80);
        let json = serde_json::to_string(&record).unwrap();

        assert_eq!(serde_json::from_str::<GameRecord>(&json).unwrap(), record);
    }

    #[test]
    fn a_record_from_rules_version_1_replays_with_every_option_off() {
        let fixture: serde_json::Value =
            serde_json::from_str(include_str!("../fixtures/record_rules_version_1.json")).unwrap();
        let record: GameRecord = serde_json::from_value(fixture["record"].clone()).unwrap();
        assert_eq!(record.header.rules_version, 1);
        let header_settings = &record.header.settings_without_seed;
        assert_eq!(header_settings.rules, RuleOptions::default());

        let fresh = Game::new(GameSettings {
            seats: header_settings.seats,
            points_to_win: header_settings.points_to_win,
            seed: fixture["seed"].as_u64().unwrap(),
            rules: header_settings.rules,
            scenario: header_settings.scenario,
            ruleset: header_settings.ruleset,
        })
        .unwrap();
        assert_eq!(record.header.board, fresh.board);
        let (live, _) = play(record.entries.len());
        assert_eq!(replay(fresh, &record.entries), Ok(live));
    }

    /// Version 2 with every rule option on: seed 2026, three seats, recorded before board layouts existed.
    #[test]
    fn a_record_from_rules_version_2_replays_to_the_recorded_final_state() {
        let fixture: serde_json::Value =
            serde_json::from_str(include_str!("../fixtures/record_rules_version_2.json")).unwrap();
        let record: GameRecord = serde_json::from_value(fixture["record"].clone()).unwrap();
        let final_game: Game = serde_json::from_value(fixture["final_game"].clone()).unwrap();
        assert_eq!(record.header.rules_version, 2);
        let header_settings = &record.header.settings_without_seed;

        let fresh = Game::new(GameSettings {
            seats: header_settings.seats,
            points_to_win: header_settings.points_to_win,
            seed: fixture["seed"].as_u64().unwrap(),
            rules: header_settings.rules,
            scenario: header_settings.scenario,
            ruleset: header_settings.ruleset,
        })
        .unwrap();
        assert_eq!(record.header.board, fresh.board);
        assert_eq!(replay(fresh, &record.entries), Ok(final_game));
    }

    /// FNV-1a, so the golden digests never depend on the standard library's hasher.
    fn digest(text: &str) -> u64 {
        text.bytes().fold(0xcbf2_9ce4_8422_2325, |hash, byte| {
            (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3)
        })
    }

    /// Board, deck, bank and RNG state after `Game::new` for 3 and 4 seats, seeds 0 to 499, as before board layouts
    /// existed (first pinned over the whole game); only these parts, so later fields of `Game` leave the digests alone.
    #[test]
    fn small_games_start_exactly_as_before_board_layouts() {
        let golden = include_str!("../fixtures/small_games_golden.txt");
        let mut checked = 0;
        for line in golden.lines() {
            let fields: Vec<&str> = line.split(' ').collect();
            let game = Game::new(GameSettings {
                seats: fields[0].parse().unwrap(),
                points_to_win: 10,
                seed: fields[1].parse().unwrap(),
                rules: RuleOptions::default(),
                scenario: Scenario::Classic,
                ruleset: Ruleset::Classic,
            })
            .unwrap();
            let start = (&game.board, &game.deck, &game.bank, &game.rng);
            let json = serde_json::to_string(&start).unwrap();
            assert_eq!(format!("{:016x}", digest(&json)), fields[2], "{line}");
            checked += 1;
        }
        assert_eq!(checked, 1000);
    }

    #[test]
    fn settings_and_snapshots_stored_before_rule_options_load_with_every_option_off() {
        let (game, _) = play(40);
        let mut value = serde_json::to_value(&game).unwrap();
        value["settings"].as_object_mut().unwrap().remove("rules");

        let restored: Game = serde_json::from_value(value).unwrap();
        assert_eq!(restored.settings.rules, RuleOptions::default());
        assert_eq!(restored, game);
    }

    #[test]
    fn settings_and_records_stored_before_scenarios_load_as_classic() {
        let (game, record) = play(40);
        let mut value = serde_json::to_value(&game).unwrap();
        value["settings"]
            .as_object_mut()
            .unwrap()
            .remove("scenario");
        let restored: Game = serde_json::from_value(value).unwrap();
        assert_eq!(restored, game);

        let mut value = serde_json::to_value(&record.header.settings_without_seed).unwrap();
        value.as_object_mut().unwrap().remove("scenario");
        let restored: RecordSettings = serde_json::from_value(value).unwrap();
        assert_eq!(restored.scenario, Scenario::Classic);
    }

    #[test]
    fn settings_and_records_stored_before_rulesets_load_as_classic() {
        let (game, record) = play(40);
        let mut value = serde_json::to_value(&game).unwrap();
        value["settings"].as_object_mut().unwrap().remove("ruleset");
        let restored: Game = serde_json::from_value(value).unwrap();
        assert_eq!(restored, game);

        let mut value = serde_json::to_value(&record.header.settings_without_seed).unwrap();
        value.as_object_mut().unwrap().remove("ruleset");
        let restored: RecordSettings = serde_json::from_value(value).unwrap();
        assert_eq!(restored.ruleset, Ruleset::Classic);
    }

    /// A scenario game's record names its map and replays from the header's settings and the same seed.
    #[test]
    fn a_scenario_record_names_its_map_and_replays() {
        let settings = GameSettings {
            points_to_win: 13,
            scenario: Scenario::OuterReefs,
            ..settings()
        };
        let (game, record) = play_with(settings.clone(), 300);

        let header = &record.header.settings_without_seed;
        assert_eq!(header.scenario, Scenario::OuterReefs);
        let fresh = Game::new(GameSettings {
            seats: header.seats,
            points_to_win: header.points_to_win,
            seed: settings.seed,
            rules: header.rules,
            scenario: header.scenario,
            ruleset: header.ruleset,
        })
        .unwrap();
        assert_eq!(record.header.board, fresh.board);
        assert_eq!(replay(fresh, &record.entries), Ok(game));
    }

    /// A Tide and Watchfires record names its ruleset and replays from the header's settings and the same seed.
    #[test]
    fn a_tide_record_names_its_ruleset_and_replays() {
        for seats in [4, 6] {
            let settings = GameSettings {
                seats,
                points_to_win: 13,
                ruleset: Ruleset::TideAndWatchfires,
                ..settings()
            };
            let (game, record) = play_with(settings.clone(), 600);
            assert_eq!(record.header.rules_version, RULES_VERSION);
            let header = &record.header.settings_without_seed;
            assert_eq!(header.ruleset, Ruleset::TideAndWatchfires);
            let fresh = Game::new(GameSettings {
                seats: header.seats,
                points_to_win: header.points_to_win,
                seed: settings.seed,
                rules: header.rules,
                scenario: header.scenario,
                ruleset: header.ruleset,
            })
            .unwrap();
            assert_eq!(replay(fresh, &record.entries), Ok(game.clone()));
            let json = serde_json::to_string(&game).unwrap();
            assert_eq!(serde_json::from_str::<Game>(&json).unwrap(), game);
        }
    }

    #[test]
    fn a_record_carries_the_rule_options_of_its_game() {
        let rules = RuleOptions {
            newcomer_shelter: true,
            even_dice: false,
            harbour_master: true,
        };
        let game = Game::new(GameSettings {
            rules,
            ..settings()
        })
        .unwrap();

        let header = GameRecord::new(&game).header;
        assert_eq!(header.settings_without_seed.rules, rules);
        assert_eq!(header.rules_version, RULES_VERSION);
        assert_eq!(game.view(Some(0)).rules, rules);
        assert_eq!(game.view(None).dice_deck_left, None);
    }
}
