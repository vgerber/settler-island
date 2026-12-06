mod common;

use common::{echoed_request_id, guest_session, start, test_config, Client};
use settler_island_game::{Phase, PlayerView};
use settler_island_protocol::{
    ClientMessage, Difficulty, SeatOccupant, ServerMessage, MAX_POINTS_TO_WIN,
};
use settler_island_server::Config;
use std::time::Duration;

/// The server's hard cap per connection: answers to the client's own requests are never dropped, so a flood of them
/// that is never read ends up here.
const OUTBOX_HARD_CAP_BYTES: usize = 1024 * 1024;

/// The kernel's ceiling for one socket's send buffer, which autotuning grows towards while the client does not read.
fn send_buffer_ceiling_bytes() -> usize {
    const LINUX_DEFAULT_BYTES: usize = 4 * 1024 * 1024;
    std::fs::read_to_string("/proc/sys/net/ipv4/tcp_wmem")
        .ok()
        .and_then(|content| content.split_whitespace().nth(2)?.parse().ok())
        .unwrap_or(LINUX_DEFAULT_BYTES)
}

/// What the kernel may buffer between the server and a client with a 4 KiB receive buffer on top of the outbox: the
/// server's send buffer at its ceiling (about 1.7 MB measured), the client's receive buffer and requests still in
/// flight when a loaded machine delays the drop.
fn socket_buffer_slack_bytes() -> usize {
    send_buffer_ceiling_bytes() + 1024 * 1024
}

/// The default `stalled_close_timeout`, in the flood's 1 ms steps.
const CLOSE_WINDOW_MILLISECONDS: usize = 250;

fn get_state(request_id: u32) -> ClientMessage {
    ClientMessage::GetState { request_id }
}

/// The serialized size of a `GetState` answer (lobby state and game state), which the attack below
/// multiplies.
async fn state_reply_bytes(client: &mut Client) -> usize {
    let request_id = client.send(get_state).await;
    let mut bytes = 0;
    loop {
        let message = client.receive().await;
        if echoed_request_id(&message) != Some(request_id) {
            continue;
        }
        bytes += serde_json::to_string(&message).unwrap().len();
        if matches!(message, ServerMessage::GameStarted { .. }) {
            return bytes;
        }
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_client_that_never_reads_is_dropped_while_the_rest_of_its_game_plays_on() {
    let config = Config {
        // The flood must reach the outbox, not the rate limiter.
        messages_per_second: 100_000,
        ..test_config()
    };
    let address = start(config).await;
    let session = guest_session(address, "Staller").await;
    let mut staller = Client::connect_with_receive_buffer(address, 4096).await;
    staller.authenticate(&session.token).await;
    let (mut reader, _) = Client::welcomed(address, "Reader").await;
    let lobby = staller.create_lobby("Table", 3, None).await;
    reader.try_join(lobby, None).await.unwrap();
    staller.next_lobby_state().await;
    staller
        .expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    staller
        .request(|request_id| ClientMessage::StartGame { request_id })
        .await;
    reader.next_game_started().await;
    let reply_bytes = state_reply_bytes(&mut reader).await;

    let sent = staller
        .send_unread_until_closed(5_000, get_state)
        .await
        .expect("the server never dropped the client that does not read");
    // The flood goes on (1 ms apart) until the server's close window ends and it drops the socket.
    let sent_before_drop = sent.saturating_sub(CLOSE_WINDOW_MILLISECONDS);
    let requested_bytes = sent_before_drop * reply_bytes;
    assert!(
        requested_bytes < OUTBOX_HARD_CAP_BYTES + socket_buffer_slack_bytes(),
        "dropped only after {requested_bytes} bytes of answers"
    );

    // Seat 0 moves first; the bot that replaces the dropped client must play it.
    let details = reader.next_lobby_state().await;
    assert!(matches!(details.seats[0], SeatOccupant::Bot { .. }));
    reader.next_game_update().await;
    assert!(state_reply_bytes(&mut reader).await > 0);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_dropped_slow_client_gets_a_close_frame_when_it_reads_again() {
    let config = Config {
        messages_per_second: 100_000,
        // Long enough that the test reads before the socket is dropped.
        stalled_close_timeout: Duration::from_secs(30),
        ..test_config()
    };
    let address = start(config).await;
    let session = guest_session(address, "Staller").await;
    let mut staller = Client::connect_with_receive_buffer(address, 4096).await;
    staller.authenticate(&session.token).await;
    staller.create_lobby("Table", 3, None).await;
    staller
        .expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    staller
        .expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    staller
        .request(|request_id| ClientMessage::StartGame { request_id })
        .await;
    // Paced, so the server answers while the client reads nothing and the outbox passes its hard cap.
    let closed = staller.send_unread_until_closed(2_000, get_state).await;
    assert_eq!(
        closed, None,
        "the server dropped the socket before the client read"
    );
    let frame = staller.close_frame_after_reading_again().await;
    assert_eq!(u16::from(frame.code), 1008);
}

/// Four seats with a 60 s turn limit, so with a short lobby second bots play every turn of a person who does not act.
fn timed_lobby(request_id: u32) -> ClientMessage {
    ClientMessage::CreateLobby {
        request_id,
        name: "Pause".to_string(),
        password: None,
        seats: 4,
        points_to_win: Some(MAX_POINTS_TO_WIN),
        bot_difficulty: Some(Difficulty::Random),
        away_policy: None,
        turn_seconds: Some(60),
        rules: None,
        scenario: None,
        ruleset: None,
    }
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_client_that_pauses_reading_during_a_fast_bot_game_catches_up_in_the_same_game() {
    let config = Config {
        // A lobby minute lasts 60 ms, so the person's clock runs out at once and the bots barely wait.
        clock_second: Duration::from_millis(1),
        ..test_config()
    };
    let address = start(config).await;
    let session = guest_session(address, "Pauser").await;
    let mut pauser = Client::connect_with_receive_buffer(address, 4096).await;
    pauser.authenticate(&session.token).await;
    let lobby = pauser.expect_lobby(timed_lobby).await;
    for _ in 0..3 {
        pauser
            .expect_lobby(|request_id| ClientMessage::AddBot {
                request_id,
                difficulty: Difficulty::Random,
            })
            .await;
    }
    pauser
        .request(|request_id| ClientMessage::StartGame { request_id })
        .await;
    let first_turn = pauser.next_game_started().await.view.turn_number;

    // Like a client building its table: megabytes of updates are sent while it reads nothing.
    tokio::time::sleep(Duration::from_secs(5)).await;

    let request_id = pauser.send(get_state).await;
    let mut resyncs = 0;
    let mut caught_up: Option<PlayerView> = None;
    // A game the bots finished meanwhile sends no later update.
    loop {
        let message = pauser.receive().await;
        match message {
            ServerMessage::GameStarted {
                request_id: None, ..
            } => resyncs += 1,
            ServerMessage::GameStarted { view, .. }
                if echoed_request_id(&message) == Some(request_id) =>
            {
                let finished = matches!(view.phase, Phase::Finished { .. });
                caught_up = Some(view);
                if finished {
                    break;
                }
            }
            ServerMessage::GameUpdate { view, .. } if caught_up.is_some() => {
                // The game goes on for the same connection.
                assert!(caught_up
                    .as_ref()
                    .is_some_and(|caught_up| view.turn_number >= caught_up.turn_number));
                break;
            }
            _ => {}
        }
    }
    // A second answer comes after anything the backlog still held.
    let request_id = pauser.send(get_state).await;
    let details = loop {
        let message = pauser.receive().await;
        match message {
            ServerMessage::GameStarted {
                request_id: None, ..
            } => resyncs += 1,
            ServerMessage::LobbyState { lobby, .. }
                if echoed_request_id(&message) == Some(request_id) =>
            {
                break lobby;
            }
            _ => {}
        }
    };
    assert!(resyncs > 0, "the backlog arrived without a resync");
    let caught_up = caught_up.unwrap();
    assert!(
        caught_up.turn_number > first_turn + 10,
        "the bots played only to turn {} while the client paused",
        caught_up.turn_number
    );
    assert_eq!(details.info.id, lobby.info.id);
    assert!(matches!(details.seats[0], SeatOccupant::Human { .. }));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_client_that_never_reads_a_fast_bot_game_is_dropped_after_the_write_timeout() {
    let config = Config {
        clock_second: Duration::from_millis(1),
        write_timeout: Duration::from_secs(1),
        ..test_config()
    };
    let address = start(config).await;
    let session = guest_session(address, "Staller").await;
    let mut staller = Client::connect_with_receive_buffer(address, 4096).await;
    staller.authenticate(&session.token).await;
    let (mut reader, _) = Client::welcomed(address, "Reader").await;
    let lobby = staller.expect_lobby(timed_lobby).await;
    reader.try_join(lobby.info.id, None).await.unwrap();
    for _ in 0..2 {
        staller
            .expect_lobby(|request_id| ClientMessage::AddBot {
                request_id,
                difficulty: Difficulty::Random,
            })
            .await;
    }
    staller
        .request(|request_id| ClientMessage::StartGame { request_id })
        .await;

    // The staller's outbox keeps only the newest state, so only the blocked write can end it.
    let replaced = tokio::time::timeout(Duration::from_secs(20), async {
        loop {
            let details = reader.next_lobby_state().await;
            if matches!(details.seats[0], SeatOccupant::Bot { .. }) {
                return;
            }
        }
    })
    .await;
    assert!(
        replaced.is_ok(),
        "the client that never reads was never dropped"
    );
}
