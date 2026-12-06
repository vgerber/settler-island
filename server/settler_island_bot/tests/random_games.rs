use proptest::prelude::*;
use settler_island_bot::{bot_seed, create_bot, play_game, Bot, Difficulty};
use settler_island_game::{Event, GameSettings, Resource, RuleOptions, Scenario};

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

/// Plays `games` random games per scenario map at 3 and 4 seats; returns the seeds without a winner and how many
/// corsair moves and lode choices were made.
fn play_scenario(scenario: Scenario, games: u64, max_actions: u32) -> (Vec<u64>, usize, usize) {
    let mut unfinished = Vec::new();
    let (mut corsair_moves, mut lode_choices) = (0, 0);
    for seed in 0..games {
        let seats = 3 + (seed % 2) as u8;
        let outcome = play_game(
            scenario_settings(seats, seed, scenario),
            bots(seats, seed),
            max_actions,
        )
        .unwrap_or_else(|error| panic!("{scenario:?} seed {seed}: {error}"));
        if outcome.winner.is_none() {
            unfinished.push(seed);
        }
        let events = outcome
            .record
            .entries
            .iter()
            .flat_map(|entry| &entry.events);
        for event in events {
            match event {
                Event::CorsairMoved { .. } => corsair_moves += 1,
                Event::LodeChosen { .. } => lode_choices += 1,
                _ => {}
            }
        }
    }
    (unfinished, corsair_moves, lode_choices)
}

/// The corsair and the lode choice never leave a seat without a legal action or reject a listed one.
#[test]
fn random_bots_play_every_scenario_map_without_stalling() {
    let mut lode_choices = 0;
    for scenario in SCENARIOS {
        let (_, corsair_moves, lodes) = play_scenario(scenario, 4, 1500);
        lode_choices += lodes;
        assert_eq!(
            corsair_moves > 0,
            scenario != Scenario::MistyReach,
            "{scenario:?}"
        );
    }
    assert!(lode_choices > 0);
}

/// Random play on a map with sea wanders long before someone reaches the goal.
const MAP_ACTION_LIMIT: u32 = 60_000;

/// Run with `cargo test --release -p settler_island_bot --test random_games -- --ignored --nocapture scenario`.
#[test]
#[ignore = "benchmark, about a minute in release: 200 random games per scenario map, every one won"]
fn random_bots_finish_two_hundred_games_on_each_scenario_map() {
    for scenario in SCENARIOS {
        let (unfinished, corsair_moves, lode_choices) =
            play_scenario(scenario, 200, MAP_ACTION_LIMIT);
        println!("{scenario:?}: {corsair_moves} corsair moves, {lode_choices} lode choices");
        assert_eq!(unfinished, Vec::<u64>::new(), "{scenario:?}");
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
