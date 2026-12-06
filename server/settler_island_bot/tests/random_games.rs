use proptest::prelude::*;
use settler_island_bot::{bot_seed, create_bot, play_game, Bot, Difficulty};
use settler_island_game::{
    replay, Action, Event, Game, GameSettings, Resource, RuleOptions, Ruleset, Scenario, TileKind,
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

fn tide_settings(seats: u8, seed: u64) -> GameSettings {
    GameSettings {
        points_to_win: Ruleset::TideAndWatchfires.default_points_to_win(),
        ruleset: Ruleset::TideAndWatchfires,
        ..settings(seats, seed)
    }
}

/// What random play under Tide and Watchfires did.
#[derive(Default, Debug)]
struct TideOutcome {
    /// Seats, seed, turns played and the best seat's public points of each game that ran out of actions.
    unfinished: Vec<(u8, u64, u32, u8)>,
    commodities_produced: u32,
    tracks_raised: usize,
    landmarks: usize,
    arrivals: usize,
    keepers_marks: usize,
    floods: usize,
    flood_choices: usize,
    watchfire_moves: usize,
    displaced: usize,
    chases: usize,
    walls: usize,
    progress_drawn: usize,
    progress_played: usize,
    progress_discarded: usize,
    deck_choices: usize,
}

/// Plays `games` random games at each seat count from 3 to 6; any rejected listed action or empty legal list fails.
fn play_tide(games: u64, max_actions: u32) -> TideOutcome {
    let mut played = TideOutcome::default();
    for seats in 3..=6 {
        for seed in 0..games {
            let outcome = play_game(tide_settings(seats, seed), bots(seats, seed), max_actions)
                .unwrap_or_else(|error| panic!("{seats} seats, seed {seed}: {error}"));
            if outcome.winner.is_none() {
                let view = &outcome.final_view;
                let best = view.players.iter().map(|player| player.points).max();
                played
                    .unfinished
                    .push((seats, seed, view.turn_number, best.unwrap_or(0)));
            }
            for entry in &outcome.record.entries {
                if matches!(entry.action, Some(Action::FloodCity { .. })) {
                    played.flood_choices += 1;
                }
                if matches!(entry.action, Some(Action::ChooseProgressDeck { .. })) {
                    played.deck_choices += 1;
                }
                entry
                    .events
                    .iter()
                    .for_each(|event| count(&mut played, event));
            }
        }
    }
    played
}

fn count(played: &mut TideOutcome, event: &Event) {
    match event {
        Event::ResourcesProduced { commodities, .. } => {
            played.commodities_produced += commodities.total();
        }
        Event::TrackRaised { .. } => played.tracks_raised += 1,
        Event::LandmarkChanged { .. } => played.landmarks += 1,
        Event::TideArrived { .. } => played.arrivals += 1,
        Event::KeepersMarkTaken { .. } => played.keepers_marks += 1,
        Event::CityFlooded { .. } => played.floods += 1,
        Event::WatchfireMoved { .. } => played.watchfire_moves += 1,
        Event::WatchfireDisplaced { .. } => played.displaced += 1,
        Event::RobberChased { .. } => played.chases += 1,
        Event::WallBuilt { .. } => played.walls += 1,
        Event::ProgressCardDrawn { .. } => played.progress_drawn += 1,
        Event::ProgressCardPlayed { .. } => played.progress_played += 1,
        Event::ProgressCardDiscarded { .. } => played.progress_discarded += 1,
        _ => {}
    }
}

/// Random play in the mode never stalls or is refused, and reaches commodities, tracks and landmarks.
#[test]
fn random_bots_play_the_tide_mode_at_three_to_six_seats() {
    let played = play_tide(3, 6000);
    assert!(played.commodities_produced > 0, "{played:?}");
    assert!(played.tracks_raised > 0, "{played:?}");
    assert!(played.arrivals > 0, "{played:?}");
    assert!(played.watchfire_moves > 0, "{played:?}");
    assert!(played.progress_drawn > 0, "{played:?}");
}

/// Random play to 13 points without cards takes long; this many actions finish nearly every game.
const TIDE_ACTION_LIMIT: u32 = 200_000;
/// A game that ran out of actions still played at least this many turns, so it wandered and did not stall.
const MOVING_GAME_TURNS: u32 = 2_000;

/// Run with `cargo test --release -p settler_island_bot --test random_games -- --ignored --nocapture tide`.
#[test]
#[ignore = "fuzz, several minutes in release: 2000 random games each at 3, 4, 5 and 6 seats in the tide mode"]
fn random_bots_play_two_thousand_tide_games_at_each_seat_count_without_stalling() {
    let played = play_tide(2000, TIDE_ACTION_LIMIT);
    println!(
        "{} unfinished (seats, seed, turns, best points) {:?}\n{played:?}",
        played.unfinished.len(),
        played.unfinished
    );
    let stalled: Vec<_> = played
        .unfinished
        .iter()
        .filter(|(_, _, turns, _)| *turns < MOVING_GAME_TURNS)
        .collect();
    assert!(stalled.is_empty(), "{stalled:?}");
    assert!(played.landmarks > 0);
    for reached in [
        played.keepers_marks,
        played.floods,
        played.flood_choices,
        played.displaced,
        played.chases,
        played.walls,
        played.progress_drawn,
        played.progress_played,
        played.progress_discarded,
        played.deck_choices,
    ] {
        assert!(reached > 0, "{played:?}");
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
