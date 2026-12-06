use settler_island_bot::{bot_seed, create_bot, play_game, Bot, Difficulty, GameOutcome};
use settler_island_game::{Event, GameSettings, RuleOptions, Ruleset, Scenario, Seat};

const MAX_ACTIONS: u32 = 3000;

/// The heuristic bot sits at `seed % 4`, so every seat position is covered.
fn heuristic_seat(seed: u64) -> Seat {
    (seed % 4) as Seat
}

fn settings(seed: u64, rules: RuleOptions) -> GameSettings {
    GameSettings {
        seats: 4,
        points_to_win: 10,
        seed,
        rules,
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    }
}

fn play(seed: u64) -> GameOutcome {
    let settings = settings(seed, RuleOptions::default());
    let bots: Vec<Box<dyn Bot>> = (0..4u8)
        .map(|seat| {
            let difficulty = if seat == heuristic_seat(seed) {
                Difficulty::Heuristic
            } else {
                Difficulty::Random
            };
            create_bot(difficulty, bot_seed(seed, usize::from(seat)))
        })
        .collect();
    // A rejected action, offers included, is an error and fails the test.
    play_game(settings, bots, MAX_ACTIONS).unwrap()
}

/// Wins of the heuristic seat and the sorted game lengths in turns.
fn wins(seeds: std::ops::Range<u64>) -> (usize, Vec<u32>) {
    let mut won = 0;
    let mut turns = Vec::new();
    for seed in seeds {
        let outcome = play(seed);
        if outcome.winner == Some(heuristic_seat(seed)) {
            won += 1;
        }
        turns.push(outcome.final_view.turn_number);
    }
    turns.sort_unstable();
    (won, turns)
}

#[test]
fn heuristic_bot_beats_three_random_bots() {
    let (won, _) = wins(0..20);

    assert!(won >= 15, "won {won} of 20");
}

#[test]
fn four_heuristic_bots_finish_their_games() {
    for seed in 0..10 {
        let outcome = play_heuristics(4, seed, RuleOptions::default(), MAX_ACTIONS);

        assert!(outcome.winner.is_some(), "seed {seed} did not finish");
    }
}

/// Five and six seats play the large island with paired turns, the build turn included.
#[test]
fn heuristic_bots_finish_five_and_six_seat_games() {
    for seats in [5, 6] {
        for seed in 0..10 {
            let outcome = play_heuristics(seats, seed, RuleOptions::default(), 2 * MAX_ACTIONS);

            assert!(outcome.winner.is_some(), "{seats} seats, seed {seed}");
            assert_eq!(outcome.final_view.players.len(), usize::from(seats));
            assert_eq!(outcome.final_view.board.tiles().len(), 30);
            let build_turns = outcome
                .record
                .entries
                .iter()
                .flat_map(|entry| &entry.events)
                .filter(|event| matches!(event, Event::PartnerTurnStarted { .. }))
                .count();
            assert!(build_turns > 10, "{seats} seats, seed {seed}");
        }
    }
}

/// Under Tide and Watchfires the heuristic plays classic-like and raises tracks; it must never stall or be refused.
#[test]
fn heuristic_bots_finish_tide_games_at_four_and_six_seats() {
    for seats in [4, 6] {
        let mut raised = 0;
        for seed in 0..6 {
            let bots = (0..u64::from(seats))
                .map(|seat| create_bot(Difficulty::Heuristic, seat))
                .collect();
            let settings = GameSettings {
                seats,
                points_to_win: Ruleset::TideAndWatchfires.default_points_to_win(),
                ruleset: Ruleset::TideAndWatchfires,
                ..settings(seed, RuleOptions::default())
            };
            let outcome = play_game(settings, bots, 4 * MAX_ACTIONS).unwrap();
            assert!(outcome.winner.is_some(), "{seats} seats, seed {seed}");
            raised += outcome
                .record
                .entries
                .iter()
                .flat_map(|entry| &entry.events)
                .filter(|event| matches!(event, Event::TrackRaised { .. }))
                .count();
        }
        assert!(raised > 0, "{seats} seats");
    }
}

fn play_heuristics(seats: u8, seed: u64, rules: RuleOptions, max_actions: u32) -> GameOutcome {
    let bots = (0..u64::from(seats))
        .map(|seat| create_bot(Difficulty::Heuristic, seat))
        .collect();
    let settings = GameSettings {
        seats,
        ..settings(seed, rules)
    };
    play_game(settings, bots, max_actions).unwrap()
}

/// Run with `cargo test --release -p settler_island_bot -- --ignored --nocapture benchmark_rule_options`.
#[test]
#[ignore = "benchmark, reports win rate by seat and game length per rule option"]
fn benchmark_rule_options() {
    let off = RuleOptions::default();
    let options = [
        ("all off", off),
        (
            "newcomer shelter",
            RuleOptions {
                newcomer_shelter: true,
                ..off
            },
        ),
        (
            "even dice",
            RuleOptions {
                even_dice: true,
                ..off
            },
        ),
        (
            "harbour master",
            RuleOptions {
                harbour_master: true,
                ..off
            },
        ),
    ];
    // 2000 games: at 200 a seat's win rate swings by about the 5-point threshold from noise alone.
    let games = 2000;
    let mut stalls = 0;
    for (name, rules) in options {
        let mut wins = [0u32; 4];
        let mut turns = 0u32;
        for seed in 0..games {
            let outcome = play_heuristics(4, seed, rules, MAX_ACTIONS);
            match outcome.winner {
                Some(seat) => wins[usize::from(seat)] += 1,
                None => stalls += 1,
            }
            turns += outcome.final_view.turn_number;
        }
        let percent = wins.map(|won| 100.0 * f64::from(won) / games as f64);
        println!(
            "{name:<16} seat win % {percent:>5.1?}, mean {:.1} turns",
            f64::from(turns) / games as f64
        );
    }
    assert_eq!(
        stalls, 0,
        "games reached {MAX_ACTIONS} actions without a winner"
    );
}

/// Run with `cargo test --release -p settler_island_bot -- --ignored --nocapture`.
#[test]
#[ignore = "benchmark, reports win rate and median game length"]
fn benchmark_heuristic_against_random() {
    let (won, turns) = wins(0..200);

    println!(
        "heuristic won {won} of 200, median game length {} turns",
        turns[turns.len() / 2]
    );
    assert!(won >= 180, "won {won} of 200");
}

/// Run with `cargo test --release -p settler_island_bot -- --ignored --nocapture benchmark_seat_counts`.
#[test]
#[ignore = "benchmark, reports win rate by seat and game length at five and six seats"]
fn benchmark_seat_counts() {
    let games = 2000;
    let mut stalls = 0;
    for seats in [5u8, 6] {
        let mut wins = vec![0u32; usize::from(seats)];
        let mut turns = 0u32;
        for seed in 0..games {
            let outcome = play_heuristics(seats, seed, RuleOptions::default(), 2 * MAX_ACTIONS);
            match outcome.winner {
                Some(seat) => wins[usize::from(seat)] += 1,
                None => stalls += 1,
            }
            turns += outcome.final_view.turn_number;
        }
        let percent: Vec<f64> = wins
            .iter()
            .map(|won| 100.0 * f64::from(*won) / games as f64)
            .collect();
        println!(
            "{seats} seats win % {percent:.1?}, mean {:.1} turns, stalls so far {stalls}",
            f64::from(turns) / games as f64
        );
    }
    assert_eq!(stalls, 0, "games reached the action limit without a winner");
}

/// Run with `cargo test --release -p settler_island_bot -- --ignored --nocapture benchmark_scenarios`.
#[test]
#[ignore = "benchmark, reports win rate by seat, game length and landfall share per scenario"]
fn benchmark_scenarios() {
    // SETTLER_BENCH_GAMES shortens a tuning run; the reported numbers use the default.
    let games: u64 = std::env::var("SETTLER_BENCH_GAMES")
        .ok()
        .and_then(|text| text.parse().ok())
        .unwrap_or(1000);
    let mut stalls = 0;
    for scenario in [
        Scenario::OuterReefs,
        Scenario::MistyReach,
        Scenario::ScatteredIsles,
    ] {
        for seats in [3u8, 4] {
            let mut wins = vec![0u32; usize::from(seats)];
            let (mut turns, mut landfall_games, mut stalled) = (0u32, 0u32, 0u32);
            for seed in 0..games {
                let outcome = play_scenario(scenario, seats, seed, MAX_ACTIONS);
                match outcome.winner {
                    Some(seat) => wins[usize::from(seat)] += 1,
                    None => stalled += 1,
                }
                turns += outcome.final_view.turn_number;
                let landfall = outcome
                    .record
                    .entries
                    .iter()
                    .flat_map(|entry| &entry.events)
                    .any(|event| matches!(event, Event::LandfallEarned { .. }));
                landfall_games += u32::from(landfall);
            }
            stalls += stalled;
            let percent: Vec<f64> = wins
                .iter()
                .map(|won| 100.0 * f64::from(*won) / games as f64)
                .collect();
            println!(
                "{scenario:?} {seats} seats win % {percent:.1?}, mean {:.1} turns, stalls {stalled}, landfall in {:.1}% of games",
                f64::from(turns) / games as f64,
                100.0 * f64::from(landfall_games) / games as f64
            );
        }
    }
    assert_eq!(stalls, 0, "games reached the action limit without a winner");
}

fn play_scenario(scenario: Scenario, seats: u8, seed: u64, max_actions: u32) -> GameOutcome {
    let bots = (0..u64::from(seats))
        .map(|seat| create_bot(Difficulty::Heuristic, seat))
        .collect();
    let settings = GameSettings {
        seats,
        scenario,
        ..settings(seed, RuleOptions::default())
    };
    play_game(settings, bots, max_actions).unwrap()
}

fn tide_settings(seats: u8, seed: u64) -> GameSettings {
    GameSettings {
        seats,
        points_to_win: Ruleset::TideAndWatchfires.default_points_to_win(),
        ruleset: Ruleset::TideAndWatchfires,
        ..settings(seed, RuleOptions::default())
    }
}

/// `heuristic` lists the seats the heuristic bot plays; the others play random.
fn play_tide(seats: u8, seed: u64, heuristic: &[Seat]) -> GameOutcome {
    let bots = (0..seats)
        .map(|seat| {
            let difficulty = if heuristic.contains(&seat) {
                Difficulty::Heuristic
            } else {
                Difficulty::Random
            };
            create_bot(difficulty, bot_seed(seed, usize::from(seat)))
        })
        .collect();
    play_game(tide_settings(seats, seed), bots, 4 * MAX_ACTIONS).unwrap()
}

/// What a run of mode games did.
#[derive(Default)]
struct TideTally {
    wins: Vec<u32>,
    turns: u32,
    stalls: u32,
    held: u32,
    breached: u32,
    landmarks: u32,
}

impl TideTally {
    fn add(&mut self, outcome: &GameOutcome) {
        match outcome.winner {
            Some(seat) => self.wins[usize::from(seat)] += 1,
            None => self.stalls += 1,
        }
        self.turns += outcome.final_view.turn_number;
        for event in outcome
            .record
            .entries
            .iter()
            .flat_map(|entry| &entry.events)
        {
            match event {
                Event::TideArrived { held: true, .. } => self.held += 1,
                Event::TideArrived { held: false, .. } => self.breached += 1,
                Event::LandmarkChanged { .. } => self.landmarks += 1,
                _ => {}
            }
        }
    }
}

/// Run with `cargo test --release -p settler_island_bot -- --ignored --nocapture benchmark_tide_mode`.
#[test]
#[ignore = "benchmark, reports win rate by seat, game length, tide outcomes and landmarks in the mode"]
fn benchmark_tide_mode() {
    // SETTLER_BENCH_GAMES shortens a tuning run; the reported numbers use the default.
    let games: u64 = std::env::var("SETTLER_BENCH_GAMES")
        .ok()
        .and_then(|text| text.parse().ok())
        .unwrap_or(1000);
    let mut stalls = 0;
    for seats in [3u8, 4, 6] {
        let mut tally = TideTally {
            wins: vec![0; usize::from(seats)],
            ..TideTally::default()
        };
        let every_seat: Vec<Seat> = (0..seats).collect();
        for seed in 0..games {
            tally.add(&play_tide(seats, seed, &every_seat));
        }
        stalls += tally.stalls;
        let percent: Vec<f64> = tally
            .wins
            .iter()
            .map(|won| 100.0 * f64::from(*won) / games as f64)
            .collect();
        let arrivals = f64::from((tally.held + tally.breached).max(1));
        println!(
            "{seats} seats win % {percent:.1?}, mean {:.1} turns, stalls {}, held {:.0}% of {} arrivals, {:.2} landmarks per game",
            f64::from(tally.turns) / games as f64,
            tally.stalls,
            100.0 * f64::from(tally.held) / arrivals,
            tally.held + tally.breached,
            f64::from(tally.landmarks) / games as f64
        );
    }
    let mut won = 0;
    for seed in 0..games {
        let seat = (seed % 4) as Seat;
        won += u32::from(play_tide(4, seed, &[seat]).winner == Some(seat));
    }
    println!("one heuristic against three random bots won {won} of {games}");
    assert_eq!(stalls, 0, "games reached the action limit without a winner");
    assert!(f64::from(won) >= 0.9 * games as f64, "won {won} of {games}");
}
