//! A hostile client against the server: each test reproduces a bug found by attacking it over real WebSockets.

mod common;

use std::net::SocketAddr;
use std::time::Duration;

use common::{guest_session, start, start_with, test_config, Client, Dealt};
use settler_island_bot::create_bot;
use settler_island_game::{
    Action, Event, Game, GameSettings, Phase, RecordEntry, RuleOptions, Ruleset, Scenario, Seat,
    DEFAULT_POINTS_TO_WIN,
};
use settler_island_protocol::{
    ClientMessage, Difficulty, ErrorCode, GuestSessionRequest, ServerMessage,
};
use settler_island_server::{
    Config, GameId, GameStore, MemoryIdentityStore, MemoryStore, NewGame, StoreError, StoredGame,
};

/// Updates to play before giving up on seeing what a test waits for.
const MAX_UPDATES: usize = 6000;
/// Seeded games to try until a bot gives a progress card back.
const GAMES: u64 = 20;
/// How long the slow store takes per action: long enough for a takeover to arrive while an action is stored.
const STORE_LATENCY: Duration = Duration::from_millis(300);
const TAKEOVER_SEED: u64 = 3;
/// The request id of what the replaced connection sends last, so its echo cannot be mistaken for another request's.
const LATE_REQUEST_ID: u32 = 700_000;
/// Each takeover hits the race about one time in ten; forty misses in a row happen in about one run of a hundred.
const TAKEOVER_ATTEMPTS: u32 = 40;
/// More requests than the replaced connection's read loop can work through once it has been kicked.
const PENDING_REQUESTS: u32 = 20;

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

/// A memory store whose writes take as long as a slow database's, so a lobby is busy for a while with each action.
struct SlowStore(MemoryStore);

impl GameStore for SlowStore {
    async fn create_game(&self, game: NewGame) -> Result<GameId, StoreError> {
        self.0.create_game(game).await
    }

    async fn append_action(
        &self,
        game: GameId,
        action: RecordEntry,
        snapshot: Option<Game>,
    ) -> Result<(), StoreError> {
        tokio::time::sleep(STORE_LATENCY).await;
        self.0.append_action(game, action, snapshot).await
    }

    async fn load_running(&self) -> Result<Vec<StoredGame>, StoreError> {
        self.0.load_running().await
    }

    async fn finish(&self, game: GameId, winner: Seat) -> Result<(), StoreError> {
        self.0.finish(game, winner).await
    }

    async fn abandon(&self, game: GameId) -> Result<(), StoreError> {
        self.0.abandon(game).await
    }

    async fn set_attended(&self, game: GameId, attended: bool) -> Result<(), StoreError> {
        self.0.set_attended(game, attended).await
    }
}

/// The opening settlement of seat 0 in the seeded four-seat game and a road next to it.
fn opening_of_seat_zero() -> (Action, Action) {
    let settings = GameSettings {
        seats: 4,
        points_to_win: DEFAULT_POINTS_TO_WIN,
        seed: TAKEOVER_SEED,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    };
    let mut game = Game::new(settings).unwrap();
    let settlement = game.legal_actions(0)[0].clone();
    game.apply(0, settlement.clone()).unwrap();
    let road = game.legal_actions(0)[0].clone();
    (settlement, road)
}

/// A started four-seat game of a fresh guest on a server with a slow store, where the guest's first connection sends
/// its opening settlement and then `extra` without waiting; a second connection of the same guest takes the seat over
/// while the lobby still stores the settlement.
async fn take_over_while_storing(address: SocketAddr, extra: &[ClientMessage]) -> (Client, Client) {
    let session = guest_session(address, "Twin").await;
    let (mut replaced, _) = Client::authenticated(address, &session.token).await;
    let (lobby, dealt) = replaced
        .start_with_bots("Takeover", 4, None, Difficulty::Random)
        .await;
    assert_eq!(dealt.seat, 0);
    let (settlement, _) = opening_of_seat_zero();
    assert!(dealt.legal_actions.contains(&settlement));
    replaced
        .send(|request_id| ClientMessage::Act {
            request_id,
            action: settlement,
        })
        .await;
    for message in extra {
        replaced
            .send_raw(serde_json::to_string(message).unwrap())
            .await;
    }
    let (mut successor, _) = Client::authenticated(address, &session.token).await;
    let joined = successor.try_join(lobby, None).await;
    assert!(joined.is_ok(), "the takeover was refused: {joined:?}");
    (replaced, successor)
}

async fn slow_store_server() -> SocketAddr {
    let config = Config {
        seed: Some(TAKEOVER_SEED),
        messages_per_second: 10_000,
        ..test_config()
    };
    let identities = MemoryIdentityStore::default();
    start_with(config, SlowStore(MemoryStore::default()), identities).await
}

/// `LobbyCommand::Leave` is "ignored unless `outbox` is the member's current connection, so a replaced connection
/// cannot evict its successor", and the newest connection takes over; but `LobbyCommand::Request` never checks the
/// connection, and the replaced connection's read loop picks at random between its kick and a message already
/// received. So an action it sent before the takeover is applied for the seat after it, and the successor gets the
/// echo of a request id it never sent.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
#[ignore = "bug: a connection replaced by the same user's new one still acts for the seat"]
async fn a_replaced_connection_cannot_act_after_the_takeover() {
    let address = slow_store_server().await;
    let (_, road) = opening_of_seat_zero();
    let late_road = ClientMessage::Act {
        request_id: LATE_REQUEST_ID,
        action: road,
    };
    for attempt in 0..TAKEOVER_ATTEMPTS {
        let (_replaced, mut successor) =
            take_over_while_storing(address, std::slice::from_ref(&late_road)).await;
        let deadline = tokio::time::Instant::now() + STORE_LATENCY * 2;
        while let Ok(message) = tokio::time::timeout_at(deadline, successor.receive()).await {
            let ServerMessage::GameUpdate { request_id, .. } = message else {
                continue;
            };
            assert_ne!(
                request_id,
                Some(LATE_REQUEST_ID),
                "attempt {attempt}: the replaced connection's road was applied after the takeover and echoed to \
                 its successor"
            );
        }
    }
}

/// The replaced connection is "closed after a notice" (`TakenOver`, which the client shows as "You signed in from
/// another window"). When that connection has sent anything the server never read, closing the socket resets it and
/// the notice is lost, so the client reports a lost connection instead.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
#[ignore = "bug: the TakenOver notice is lost to a reset when the replaced connection had sent more"]
async fn a_replaced_connection_with_unread_requests_still_gets_the_takeover_notice() {
    let address = slow_store_server().await;
    let pending: Vec<ClientMessage> = (0..PENDING_REQUESTS)
        .map(|offset| ClientMessage::GetState {
            request_id: LATE_REQUEST_ID + offset,
        })
        .collect();

    let (mut replaced, _successor) = take_over_while_storing(address, &pending).await;

    let (messages, reset) = replaced.receive_until_closed().await;
    let noticed = messages.iter().any(|message| {
        matches!(
            message,
            ServerMessage::Error {
                code: ErrorCode::TakenOver,
                ..
            }
        )
    });
    assert!(
        noticed,
        "no TakenOver notice before the connection ended (reset: {reset})"
    );
}

/// `clean_name` refuses names that render blank ("bidi overrides and zero-width characters spoof names", plus the
/// "letters and marks that render blank"), but a name of combining marks only has nothing to sit on and renders
/// blank too, so a guest, and a lobby, can still be called nothing visible.
#[tokio::test]
#[ignore = "bug: a name of combining marks only renders blank but is accepted"]
async fn names_of_combining_marks_only_are_refused() {
    let address = start(test_config()).await;
    let blank = "\u{0301}\u{0308}".to_string();
    let request = GuestSessionRequest {
        name: blank.clone(),
    };

    let response = reqwest::Client::new()
        .post(format!("http://{address}/api/v1/sessions/guest"))
        .json(&request)
        .send()
        .await
        .unwrap();
    let guest_status = response.status().as_u16();
    let (mut client, _) = Client::welcomed(address, "Visible").await;
    let lobby = client
        .request(|request_id| ClientMessage::CreateLobby {
            request_id,
            name: blank,
            password: None,
            seats: 3,
            points_to_win: None,
            bot_difficulty: None,
            away_policy: None,
            turn_seconds: None,
            rules: None,
            scenario: None,
            ruleset: None,
        })
        .await;

    assert_eq!(guest_status, 400, "the blank guest name was accepted");
    assert!(
        matches!(
            lobby,
            ServerMessage::Error {
                code: ErrorCode::InvalidLobbyName,
                ..
            }
        ),
        "the blank lobby name was accepted: {lobby:?}"
    );
}
