mod common;

use std::time::Duration;

use common::{start, start_with, test_config, Client, SharedStore};
use settler_island_game::{Action, Event};
use settler_island_protocol::{
    ClientMessage, ClockKind, Difficulty, LobbyId, SeatClock, ServerMessage,
};
use settler_island_server::{Config, MemoryIdentityStore};

/// Longer than any test waits for, so only a ready (or a leave) ends the opening wait.
const LONG_WAIT: Duration = Duration::from_secs(30);

/// How long nothing must happen to count as "the game waits".
const QUIET: Duration = Duration::from_millis(400);

fn config(ready_wait: Duration) -> Config {
    Config {
        ready_wait,
        // A 90 s turn takes 9 s here: long enough that no clock runs out during a test.
        clock_second: Duration::from_millis(100),
        seed: Some(5),
        ..test_config()
    }
}

/// Ada opens a three-seat lobby; `bob` takes seat 1 and bots fill the rest. Ada (seat 0) opens the setup.
async fn start_game(ada: &mut Client, bob: Option<&mut Client>) -> LobbyId {
    let lobby = ada.create_lobby("Ready", 3, None).await;
    let mut bots = 2;
    if let Some(bob) = bob {
        bob.try_join(lobby, None).await.unwrap();
        ada.next_lobby_state().await;
        bots = 1;
    }
    fill_and_start(ada, bots).await;
    lobby
}

async fn fill_and_start(ada: &mut Client, bots: usize) {
    for _ in 0..bots {
        ada.expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    }
    ada.request(|request_id| ClientMessage::StartGame { request_id })
        .await;
}

/// The clocks of the next `GameStarted`.
async fn started_clocks(client: &mut Client) -> Vec<SeatClock> {
    loop {
        if let ServerMessage::GameStarted { clocks, .. } = client.receive().await {
            return clocks;
        }
    }
}

/// The events and clocks of the next `GameUpdate`.
async fn next_update(client: &mut Client) -> (Vec<Event>, Vec<SeatClock>) {
    loop {
        if let ServerMessage::GameUpdate { events, clocks, .. } = client.receive().await {
            return (events, clocks);
        }
    }
}

async fn ready(client: &mut Client) {
    client
        .send(|request_id| ClientMessage::GameReady { request_id })
        .await;
}

async fn assert_quiet(client: &mut Client, while_what: &str) {
    let next = tokio::time::timeout(QUIET, client.receive()).await;
    assert!(next.is_err(), "{while_what}, but got {next:?}");
}

fn only_seat_zero_turn(clocks: &[SeatClock]) -> bool {
    matches!(
        clocks,
        [SeatClock {
            seat: 0,
            kind: ClockKind::Turn,
            ..
        }]
    )
}

#[tokio::test]
async fn clocks_start_only_once_every_connected_human_is_ready() {
    let address = start(config(LONG_WAIT)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (mut bob, _) = Client::welcomed(address, "Bob").await;
    start_game(&mut ada, Some(&mut bob)).await;
    assert_eq!(started_clocks(&mut ada).await, Vec::new());
    assert_eq!(started_clocks(&mut bob).await, Vec::new());

    ready(&mut ada).await;
    assert_quiet(&mut ada, "Bob is not ready yet").await;

    ready(&mut bob).await;
    for client in [&mut ada, &mut bob] {
        let (events, clocks) = next_update(client).await;
        assert_eq!(events, Vec::new());
        assert!(only_seat_zero_turn(&clocks), "{clocks:?}");
    }
}

#[tokio::test]
async fn bots_do_not_move_until_the_humans_are_ready() {
    let address = start(config(LONG_WAIT)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    start_game(&mut ada, None).await;
    let dealt = ada.next_game_started().await;
    // Ada may place before she is ready; the turn then passes to the bot in seat 1.
    let settlement = dealt.legal_actions[0].clone();
    let placed = ada
        .request(|request_id| ClientMessage::Act {
            request_id,
            action: settlement,
        })
        .await;
    let ServerMessage::GameUpdate { legal_actions, .. } = placed else {
        panic!("expected GameUpdate, got {placed:?}");
    };
    let road = legal_actions
        .into_iter()
        .find(|action| matches!(action, Action::PlaceRoad { .. }))
        .unwrap();
    ada.request(|request_id| ClientMessage::Act {
        request_id,
        action: road,
    })
    .await;
    assert_quiet(&mut ada, "the bot waits for Ada").await;

    ready(&mut ada).await;
    let (events, _) = next_update(&mut ada).await;
    assert!(
        events
            .iter()
            .any(|event| matches!(event, Event::SettlementPlaced { seat: 1, .. })),
        "{events:?}"
    );
}

#[tokio::test]
async fn the_wait_ends_by_itself_for_a_client_that_never_says_ready() {
    let ready_wait = Duration::from_millis(500);
    let address = start(config(ready_wait)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    start_game(&mut ada, None).await;
    let started = tokio::time::Instant::now();
    assert_eq!(started_clocks(&mut ada).await, Vec::new());

    let (events, clocks) = next_update(&mut ada).await;
    assert!(started.elapsed() >= ready_wait - Duration::from_millis(50));
    assert_eq!(events, Vec::new());
    assert!(only_seat_zero_turn(&clocks), "{clocks:?}");
}

#[tokio::test]
async fn a_player_who_left_does_not_hold_up_the_start() {
    let address = start(config(LONG_WAIT)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (mut bob, _) = Client::welcomed(address, "Bob").await;
    start_game(&mut ada, Some(&mut bob)).await;
    started_clocks(&mut ada).await;
    ready(&mut ada).await;
    assert_quiet(&mut ada, "Bob is not ready yet").await;

    drop(bob);
    let (events, clocks) = next_update(&mut ada).await;
    assert_eq!(events, Vec::new());
    assert!(only_seat_zero_turn(&clocks), "{clocks:?}");
}

/// Sends a ready, then a lobby list as a probe; nothing up to the probe's answer may be an error.
async fn ready_without_error(client: &mut Client) {
    ready(client).await;
    let probe = client
        .send(|request_id| ClientMessage::ListLobbies {
            request_id,
            page: 0,
            per_page: 1,
        })
        .await;
    loop {
        let message = client.receive().await;
        assert!(
            !matches!(message, ServerMessage::Error { .. }),
            "{message:?}"
        );
        if common::echoed_request_id(&message) == Some(probe) {
            return;
        }
    }
}

#[tokio::test]
async fn a_late_or_stray_ready_is_ignored_without_an_error() {
    let address = start(config(Duration::ZERO)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    // Outside any lobby, in a lobby before its game, and in a game that does not wait.
    ready_without_error(&mut ada).await;
    ada.create_lobby("Ready", 3, None).await;
    ready_without_error(&mut ada).await;
    fill_and_start(&mut ada, 2).await;
    started_clocks(&mut ada).await;
    ready_without_error(&mut ada).await;
}

#[tokio::test]
async fn a_restored_game_does_not_wait_for_ready() {
    let store = SharedStore::default();
    let address = start_with(
        config(LONG_WAIT),
        store.clone(),
        MemoryIdentityStore::default(),
    )
    .await;
    let session = common::guest_session(address, "Ada").await;
    let (mut ada, _) = Client::authenticated(address, &session.token).await;
    let lobby = start_game(&mut ada, None).await;
    started_clocks(&mut ada).await;

    let restarted = start_with(config(LONG_WAIT), store, MemoryIdentityStore::default()).await;
    let (mut back, _) = Client::authenticated(restarted, &session.token).await;
    back.try_join(lobby, None).await.unwrap();
    let clocks = started_clocks(&mut back).await;
    assert!(only_seat_zero_turn(&clocks), "{clocks:?}");
}
