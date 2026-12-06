use proptest::prelude::*;
use settler_island_bot::{bot_seed, create_bot, play_game, Bot, Difficulty};
use settler_island_game::{
    replay, Event, Game, GameSettings, Resource, RuleOptions, Ruleset, Scenario, TileKind,
};

/// 19 cards per resource on the small island, 24 on the large one.
fn cards_in_play(seats: u8) -> u32 {
    if seats <= 4 {
        95
    } else {
        120
    }
}

fn bots(seats: u8, seed: u64) -> Vec<Box<dyn Bot>> {
    (0..seats)
        .map(|seat| create_bot(Difficulty::Random, bot_seed(seed, usize::from(seat))))
        .collect()
}

fn settings(seats: u8, seed: u64) -> GameSettings {
    scenario_settings(seats, seed, Scenario::Classic)
}

fn scenario_settings(seats: u8, seed: u64, scenario: Scenario) -> GameSettings {
    GameSettings {
        seats,
        points_to_win: scenario.points_to_win(),
        seed,
        rules: RuleOptions::default(),
        scenario,
        ruleset: Ruleset::Classic,
    }
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(24))]

    #[test]
    fn random_bots_never_error_and_keep_every_card(seed in any::<u64>(), seats in 3u8..=6) {
        let outcome = play_game(settings(seats, seed), bots(seats, seed), 3000)
            .map_err(|error| TestCaseError::fail(error.to_string()))?;

        let view = &outcome.final_view;
        let bank: u32 = Resource::ALL.iter().map(|resource| u32::from(view.bank.get(*resource))).sum();
        let hands: u32 = view.players.iter().map(|player| u32::from(player.resource_count)).sum();
        prop_assert_eq!(bank + hands, cards_in_play(seats));
    }
}

const SCENARIOS: [Scenario; 3] = [
    Scenario::OuterReefs,
    Scenario::MistyReach,
    Scenario::ScatteredIsles,
];

/// What random play on one scenario map did.
#[derive(Default)]
struct ScenarioOutcome {
    unfinished: Vec<u64>,
    corsair_moves: usize,
    lode_choices: usize,
    charted_tiles: usize,
}

/// Plays `games` random games per scenario map at 3 and 4 seats, alternating.
fn play_scenario(scenario: Scenario, games: u64, max_actions: u32) -> ScenarioOutcome {
    let mut played = ScenarioOutcome::default();
    for seed in 0..games {
        let seats = 3 + (seed % 2) as u8;
        let outcome = play_game(
            scenario_settings(seats, seed, scenario),
            bots(seats, seed),
            max_actions,
        )
        .unwrap_or_else(|error| panic!("{scenario:?} seed {seed}: {error}"));
        if outcome.winner.is_none() {
            played.unfinished.push(seed);
        }
        let events = outcome
            .record
            .entries
            .iter()
            .flat_map(|entry| &entry.events);
        for event in events {
            match event {
                Event::CorsairMoved { .. } => played.corsair_moves += 1,
                Event::LodeChosen { .. } => played.lode_choices += 1,
                Event::TileCharted { .. } => played.charted_tiles += 1,
                _ => {}
            }
        }
    }
    played
}

/// The corsair, the lode choice and charting never leave a seat without a legal action or reject a listed one.
#[test]
fn random_bots_play_every_scenario_map_without_stalling() {
    let mut lode_choices = 0;
    for scenario in SCENARIOS {
        let played = play_scenario(scenario, 4, 1500);
        lode_choices += played.lode_choices;
        let misty = scenario == Scenario::MistyReach;
        assert_eq!(played.corsair_moves > 0, !misty, "{scenario:?}");
        assert_eq!(played.charted_tiles > 0, misty, "{scenario:?}");
    }
    assert!(lode_choices > 0);
}

/// The record header shows the mist face down, the charting events carry what turned up, and the record replays to
/// the same final state.
#[test]
fn a_misty_reach_record_with_charted_tiles_replays() {
    let settings = scenario_settings(3, 2, Scenario::MistyReach);
    let outcome = play_game(settings.clone(), bots(3, 2), 1500).unwrap();
    let charted = outcome
        .record
        .entries
        .iter()
        .flat_map(|entry| &entry.events)
        .filter(|event| matches!(event, Event::TileCharted { .. }))
        .count();
    assert!(charted > 0);
    let header_tiles = outcome.record.header.board.tiles();
    let mist: Vec<_> = header_tiles
        .iter()
        .filter(|tile| tile.kind == TileKind::Uncharted)
        .collect();
    assert_eq!(mist.len(), 12);
    assert!(mist
        .iter()
        .all(|tile| tile.resource.is_none() && tile.number.is_none()));

    let fresh = Game::new(settings).unwrap();
    let replayed = replay(fresh, &outcome.record.entries).unwrap();
    assert_eq!(replayed.view(None), outcome.final_view);
    assert_eq!(outcome.final_view.uncharted_left as usize, 12 - charted);
}

/// Random play on a map with sea wanders long before someone reaches the goal.
const MAP_ACTION_LIMIT: u32 = 60_000;

/// Run with `cargo test --release -p settler_island_bot --test random_games -- --ignored --nocapture scenario`.
#[test]
#[ignore = "benchmark, about a minute in release: 200 random games per scenario map, every one won"]
fn random_bots_finish_two_hundred_games_on_each_scenario_map() {
    for scenario in SCENARIOS {
        let played = play_scenario(scenario, 200, MAP_ACTION_LIMIT);
        println!(
            "{scenario:?}: {} corsair moves, {} lode choices, {} charted tiles",
            played.corsair_moves, played.lode_choices, played.charted_tiles
        );
        assert_eq!(played.unfinished, Vec::<u64>::new(), "{scenario:?}");
    }
}

/// Run with `cargo test -p settler_island_bot -- --ignored --nocapture`.
#[test]
#[ignore = "benchmark, reports how many games finish"]
fn benchmark_finished_games() {
    let finished = (0..200u64)
        .filter(|seed| {
            let outcome = play_game(settings(4, *seed), bots(4, *seed), 3000).unwrap();
            outcome.winner.is_some()
        })
        .count();
    println!("finished {finished} of 200 games");
}
