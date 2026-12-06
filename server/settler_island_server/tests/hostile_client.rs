//! A hostile client against the server: each test reproduces a bug found by attacking it over real WebSockets.

mod common;

use std::net::SocketAddr;

use common::{start, test_config, Client, Dealt};
use settler_island_bot::create_bot;
use settler_island_game::{Action, Event, Phase, Ruleset};
use settler_island_protocol::{ClientMessage, Difficulty, ServerMessage};
use settler_island_server::Config;

/// Updates to play before giving up on seeing what a test waits for.
const MAX_UPDATES: usize = 6000;
/// Seeded games to try until a bot gives a progress card back.
const GAMES: u64 = 20;

/// Creates a Tide and Watchfires lobby of four seats, fills it with random bots and starts it.
async fn start_tide_game(address: SocketAddr) -> (Client, Dealt) {
    let (mut client, _) = Client::welcomed(address, "Hostile").await;
    client
        .expect_lobby(|request_id| ClientMessage::CreateLobby {
            request_id,
            name: "Tide".to_string(),
            password: None,
            seats: 4,
            points_to_win: Some(15),
            bot_difficulty: None,
            away_policy: None,
            turn_seconds: Some(0),
            rules: None,
            scenario: None,
            ruleset: Some(Ruleset::TideAndWatchfires),
        })
        .await;
    for _ in 1..4 {
        client
            .expect_lobby(|request_id| ClientMessage::AddBot {
                request_id,
                difficulty: Difficulty::Random,
            })
            .await;
    }
    client
        .request(|request_id| ClientMessage::StartGame { request_id })
        .await;
    let dealt = client.next_game_started().await;
    (client, dealt)
}

/// Plays the own seat with a random bot until another seat gives a progress card back; `false` when the game ended or
/// ran too long first.
async fn play_until_another_seat_discards_progress(client: &mut Client, dealt: Dealt) -> bool {
    let mut bot = create_bot(Difficulty::Random, 7);
    let mut view = dealt.view;
    let mut legal = dealt.legal_actions;
    let mut outstanding = None;
    for _ in 0..MAX_UPDATES {
        if outstanding.is_none() && !legal.is_empty() {
            let action = bot.choose(&view, &legal);
            outstanding = Some(
                client
                    .send(|request_id| ClientMessage::Act { request_id, action })
                    .await,
            );
        }
        match client.receive().await {
            ServerMessage::GameUpdate {
                request_id,
                events,
                view: next_view,
                legal_actions,
                ..
            } => {
                if request_id.is_some() && request_id == outstanding {
                    outstanding = None;
                }
                if matches!(next_view.phase, Phase::Finished { .. }) {
                    return false;
                }
                view = next_view;
                legal = legal_actions;
                let discarded = events.iter().any(|event| {
                    matches!(event, Event::ProgressCardDiscarded { seat, .. } if *seat != dealt.seat)
                });
                if discarded {
                    return true;
                }
            }
            ServerMessage::Error { request_id, .. } if request_id == outstanding => {
                outstanding = None;
            }
            _ => {}
        }
    }
    false
}

/// Tide plan, progress cards: "Hidden: a seat sees its own cards; others see only the count", and the record during a
/// game is "filtered to their own view". `send_record` redacts the events but not the actions, so the
/// `DiscardProgress { card }` of another seat names the card its event hides.
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
#[ignore = "bug: a mid-game GetRecord shows the card in another seat's DiscardProgress action"]
async fn a_record_during_the_game_hides_the_progress_card_another_seat_discarded() {
    let mut found = None;
    // Seed 6 is the first whose bots give a card back; later ones cover a different interleaving of moves.
    for seed in 6..6 + GAMES {
        let config = Config {
            seed: Some(seed),
            messages_per_second: 10_000,
            ..test_config()
        };
        let address = start(config).await;
        let (mut client, dealt) = start_tide_game(address).await;
        let own_seat = dealt.seat;
        if play_until_another_seat_discards_progress(&mut client, dealt).await {
            found = Some((client, own_seat));
            break;
        }
    }
    let (mut client, own_seat) = found.expect("no other seat discarded a progress card");

    let reply = client
        .request(|request_id| ClientMessage::GetRecord { request_id })
        .await;
    let ServerMessage::Record { record, .. } = reply else {
        panic!("expected Record, got {reply:?}");
    };
    let leaked: Vec<_> = record
        .entries
        .iter()
        .filter(|entry| entry.seat != own_seat)
        .filter(|entry| matches!(entry.action, Action::DiscardProgress { .. }))
        .map(|entry| (entry.seat, entry.action.clone()))
        .collect();
    assert!(
        leaked.is_empty(),
        "the record names other seats' discarded progress cards: {leaked:?}"
    );
}
