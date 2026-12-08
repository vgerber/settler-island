//! `assets/backdrops/<entry>.json`: one board per entry of the create form's Game choice, shown behind the lobby
//! screens. Each is a short bot game on a fixed seed, so the board has a few settlements, roads and ships and is
//! exactly what the rules engine builds; the client reads it with `SiBoard.from_dict`.

use std::path::{Path, PathBuf};

use settler_island_bot::{bot_seed, create_bot, play_game, Difficulty, PlayError};
use settler_island_game::{GameSettings, RuleOptions, Ruleset, Scenario};

pub const BACKDROP_DIRECTORY: &str = "assets/backdrops";
pub const BACKDROP_EXTENSION: &str = "json";

/// The Game choice entries in menu order, by the file stem the client derives from `(scenario, ruleset)`.
const ENTRIES: [(&str, Scenario, Ruleset); 5] = [
    ("Classic", Scenario::Classic, Ruleset::Classic),
    ("OuterReefs", Scenario::OuterReefs, Ruleset::Classic),
    ("MistyReach", Scenario::MistyReach, Ruleset::Classic),
    ("ScatteredIsles", Scenario::ScatteredIsles, Ruleset::Classic),
    (
        "TideAndWatchfires",
        Scenario::Classic,
        Ruleset::TideAndWatchfires,
    ),
];
/// The 4-seat layout every map has.
const SEATS: u8 = 4;
const SEED: u64 = 20261208;
/// Enough for the setup rounds and a few turns of building, short of a crowded board.
const ACTIONS: u32 = 160;

#[derive(Debug, thiserror::Error)]
#[error("backdrop {entry}: {source}")]
pub struct BackdropError {
    entry: &'static str,
    source: PlayError,
}

/// Every backdrop file by its path relative to the client directory.
pub fn backdrops() -> Result<Vec<(PathBuf, String)>, BackdropError> {
    ENTRIES
        .iter()
        .map(|(entry, scenario, ruleset)| {
            let content = board_json(*scenario, *ruleset)
                .map_err(|source| BackdropError { entry, source })?;
            let path = Path::new(BACKDROP_DIRECTORY).join(format!("{entry}.{BACKDROP_EXTENSION}"));
            Ok((path, content))
        })
        .collect()
}

fn board_json(scenario: Scenario, ruleset: Ruleset) -> Result<String, PlayError> {
    let settings = GameSettings {
        seats: SEATS,
        points_to_win: scenario.points_to_win(),
        seed: SEED,
        rules: RuleOptions::default(),
        scenario,
        ruleset,
    };
    let bots = (0..usize::from(SEATS))
        .map(|seat| create_bot(Difficulty::Heuristic, bot_seed(SEED, seat)))
        .collect();
    let outcome = play_game(settings, bots, ACTIONS)?;
    // Serializing a board cannot fail.
    let mut text = serde_json::to_string(&outcome.final_view.board).unwrap_or_default();
    text.push('\n');
    Ok(text)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn board(path: &Path) -> Value {
        let files = backdrops().unwrap();
        let (_, content) = files.iter().find(|(relative, _)| relative == path).unwrap();
        serde_json::from_str(content).unwrap()
    }

    fn tile_count(board: &Value) -> usize {
        board["tiles"].as_array().unwrap().len()
    }

    #[test]
    fn maps_are_larger_than_the_classic_island_and_show_pieces() {
        let classic = board(&Path::new(BACKDROP_DIRECTORY).join("Classic.json"));
        let reefs = board(&Path::new(BACKDROP_DIRECTORY).join("OuterReefs.json"));
        let mist = board(&Path::new(BACKDROP_DIRECTORY).join("MistyReach.json"));

        assert_eq!(tile_count(&classic), 19);
        assert!(tile_count(&reefs) > tile_count(&classic));
        assert!(
            mist.to_string().contains("\"Uncharted\""),
            "the mist stays hidden"
        );
        let built = classic["buildings"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|building| !building.is_null())
            .count();
        assert!(built >= 8, "setup settlements of four seats, got {built}");
    }
}
