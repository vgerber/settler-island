//! The build turn of 5 and 6 seats on the server: the partner's reduced clock, an away partner under each policy, a
//! restart in the middle of a build turn, and whole games with humans and bots.

mod common;

use std::time::Duration;

use common::{
    guest_session, play_as, server_runtime, start, start_with, test_config, test_database, Client,
    Dealt, Play, SharedStore,
};
use settler_island_bot::create_bot;
use settler_island_game::{Action, Event, Phase, PlayerView, Seat};
use settler_island_protocol::{
    AwayPolicy, ClientMessage, ClockKind, Difficulty, LobbyId, SeatClock, ServerMessage,
};
use settler_island_server::{
    Config, GameStore, IdentityStore, MemoryIdentityStore, PoolSettings, PostgresStore,
};

const SEATS: u8 = 6;
/// Seat 3's partner in six seats, so the owner gets a build turn in the first round.
const OWNER: Seat = 0;
const TURN_SECONDS: u16 = 60;
/// `max(30, 60 / 2)`.
const PARTNER_SECONDS: u32 = 30;

fn config(second: Duration) -> Config {
    Config {
        max_seats: SEATS,
        clock_second: second,
        seed: Some(23),
        messages_per_second: 10_000,
        ..test_config()
    }
}

struct Table {
    seats: u8,
    points_to_win: Option<u8>,
    away_policy: Option<AwayPolicy>,
    turn_seconds: u16,
}

/// Creates the lobby; the creator sits in seat 0.
async fn create(client: &mut Client, table: &Table) -> LobbyId {
    let (seats, points_to_win, away_policy, turn_seconds) = (
        table.seats,
        table.points_to_win,
        table.away_policy,
        table.turn_seconds,
    );
    let lobby = client
        .expect_lobby(|request_id| ClientMessage::CreateLobby {
            request_id,
            name: "Paired".to_string(),
            password: None,
            seats,
            points_to_win,
            bot_difficulty: None,
            away_policy,
            turn_seconds: Some(turn_seconds),
            rules: None,
            scenario: None,
            ruleset: None,
        })
        .await;
    lobby.info.id
}

async fn add_bots(client: &mut Client, count: u8) {
    for _ in 0..count {
        client
            .expect_lobby(|request_id| ClientMessage::AddBot {
                request_id,
                difficulty: Difficulty::Random,
            })
            .await;
    }
}

async fn start_game(owner: &mut Client) {
    owner
        .expect_lobby(|request_id| ClientMessage::StartGame { request_id })
        .await;
}

fn in_setup(view: &PlayerView) -> bool {
    matches!(
        view.phase,
        Phase::SetupSettlement { .. } | Phase::SetupRoad { .. }
    )
}

fn build_turn_of(view: &PlayerView, seat: Seat) -> bool {
    view.current == seat && view.partner_turn
}

/// Plays `client`'s seat with a random bot until `stop`; panics when the game ends first.
async fn play_until(client: &mut Client, play: &mut Play, seed: u64, stop: impl Fn(&Play) -> bool) {
    let mut human = create_bot(Difficulty::Random, seed);
    play_as(client, human.as_mut(), play, |play| {
        play.finished() || stop(play)
    })
    .await;
    assert!(!play.finished(), "the game ended before the awaited moment");
}

/// The clocks the server reports now, through a state request.
async fn current_clocks(client: &mut Client) -> Vec<SeatClock> {
    client
        .send(|request_id| ClientMessage::GetState { request_id })
        .await;
    loop {
        if let ServerMessage::GameStarted { clocks, .. } = client.receive().await {
            return clocks;
        }
    }
}

fn owner_turn_clock(clocks: &[SeatClock]) -> u32 {
    match clocks {
        [SeatClock {
            seat: OWNER,
            remaining_ms,
            kind: ClockKind::Turn,
        }] => *remaining_ms,
        other => panic!("expected only the owner's turn clock, got {other:?}"),
    }
}

fn milliseconds(second: Duration, seconds: u32) -> u32 {
    u32::try_from((second * seconds).as_millis()).unwrap()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_partner_gets_the_reduced_turn_clock_and_a_stand_in_ends_the_build_turn_when_it_runs_out(
) {
    // A 60 s turn takes 1.2 s here, the build turn 0.6 s.
    let second = Duration::from_millis(20);
    // Bots without a delay queue about 15 KB per move faster than a starved debug client reads; a dozen moves exceed
    // the outbox budget and the server rightly drops the reader.
    let address = start(Config {
        bot_delay: Duration::from_millis(5),
        ..config(second)
    })
    .await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let table = Table {
        seats: SEATS,
        points_to_win: None,
        away_policy: None,
        turn_seconds: TURN_SECONDS,
    };
    create(&mut ada, &table).await;
    add_bots(&mut ada, SEATS - 1).await;
    start_game(&mut ada).await;
    let dealt = ada.next_game_started().await;
    let mut play = Play::new(dealt.view, dealt.legal_actions);
    play_until(&mut ada, &mut play, 1, |play| {
        build_turn_of(&play.view, OWNER)
    })
    .await;
    assert!(!play.legal.contains(&Action::RollDice));

    let remaining = owner_turn_clock(&current_clocks(&mut ada).await);
    let partner = milliseconds(second, PARTNER_SECONDS);
    assert!(
        (partner / 2..=partner).contains(&remaining),
        "{remaining} ms left of a {partner} ms build turn"
    );

    // The stand-in ends the build turn, the markers pass to seat 4, and the owner's clock is gone with the turn.
    loop {
        if let ServerMessage::TimeRanOut { seat, kind } = ada.receive().await {
            assert_eq!((seat, kind), (OWNER, ClockKind::Turn));
            break;
        }
    }
    loop {
        let ServerMessage::GameUpdate { events, clocks, .. } = ada.receive().await else {
            continue;
        };
        if events.contains(&Event::TurnStarted { seat: 4 }) {
            assert!(clocks.iter().all(|clock| clock.seat != OWNER), "{clocks:?}");
            return;
        }
    }
}

/// Ada (seat 0) and Bob (seat 1) play with four bots until Ada ended her first turn; Ada then leaves, and Bob plays on
/// until seat 4's turn, after seat 3's turn and Ada's build turn. Returns Bob's client.
async fn away_partner_game(policy: AwayPolicy) -> Client {
    let address = start(config(Duration::from_secs(1))).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (mut bob, _) = Client::welcomed(address, "Bob").await;
    let table = Table {
        seats: SEATS,
        points_to_win: None,
        away_policy: Some(policy),
        turn_seconds: 0,
    };
    let lobby = create(&mut ada, &table).await;
    bob.try_join(lobby, None).await.unwrap();
    add_bots(&mut ada, SEATS - 2).await;
    start_game(&mut ada).await;
    let ada_dealt = ada.next_game_started().await;
    let bob_dealt = bob.next_game_started().await;
    assert_eq!((ada_dealt.seat, bob_dealt.seat), (OWNER, 1));

    let ada_plays = async {
        let mut play = Play::new(ada_dealt.view, ada_dealt.legal_actions);
        play_until(&mut ada, &mut play, 2, |play| {
            play.view.current == OWNER && !play.view.partner_turn && play.view.phase == Phase::Main
        })
        .await;
        let ended = ada
            .request(|request_id| ClientMessage::Act {
                request_id,
                action: Action::EndTurn,
            })
            .await;
        assert!(
            matches!(ended, ServerMessage::GameUpdate { .. }),
            "{ended:?}"
        );
        ada.request(|request_id| ClientMessage::LeaveLobby { request_id })
            .await;
    };
    let bob_plays = async {
        let mut play = Play::new(bob_dealt.view, bob_dealt.legal_actions);
        let mut saw_build_turn = false;
        let stop = |play: &Play| {
            let view = &play.view;
            if build_turn_of(view, OWNER) {
                saw_build_turn = true;
            }
            !in_setup(view) && view.current == 4 && !view.partner_turn
        };
        let mut human = create_bot(Difficulty::Random, 3);
        play_as(&mut bob, human.as_mut(), &mut play, stop).await;
        assert!(saw_build_turn, "Bob never saw Ada's build turn");
    };
    tokio::join!(ada_plays, bob_plays);
    bob
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_stand_in_of_an_away_partner_plays_its_build_turn() {
    away_partner_game(AwayPolicy::BotTakesOver).await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn an_away_partner_under_wait_for_player_has_its_build_turn_skipped() {
    let mut bob = away_partner_game(AwayPolicy::WaitForPlayer).await;
    let reply = bob
        .request(|request_id| ClientMessage::GetRecord { request_id })
        .await;
    let ServerMessage::Record { record, .. } = reply else {
        panic!("expected Record, got {reply:?}");
    };
    // Ada's own `EndTurn`, then the skip of her build turn; nobody built for her.
    let ada_actions: Vec<&Action> = record
        .entries
        .iter()
        .filter(|entry| entry.seat == OWNER)
        .filter_map(|entry| entry.action.as_ref())
        .collect();
    assert_eq!(
        ada_actions[ada_actions.len() - 2..],
        [&Action::EndTurn, &Action::EndTurn]
    );
}

fn pool_settings() -> PoolSettings {
    PoolSettings {
        max_connections: 4,
        acquire_timeout: Duration::from_secs(2),
    }
}

/// Ada plays with five bots into her build turn, the server stops, and after the restart she is back in the build
/// turn with a fresh, reduced clock.
/// `connect_store` gives each server its store, connected on that server's own runtime: a pooled connection is
/// bound to the runtime that opened it and fails once that runtime, the crashed server, is gone.
fn restart_in_a_build_turn<I: IdentityStore, S: GameStore>(
    connect_store: impl Fn(&tokio::runtime::Runtime) -> S,
    identities: impl Fn() -> I,
) {
    // A 60 s turn takes 6 s here, the build turn 3 s.
    let second = Duration::from_millis(100);
    let client_runtime = server_runtime();
    let server_a = server_runtime();
    let address_a = server_a.block_on(start_with(
        config(second),
        connect_store(&server_a),
        identities(),
    ));
    let (token, lobby) = client_runtime.block_on(async {
        let session = guest_session(address_a, "Ada").await;
        let (mut ada, _) = Client::authenticated(address_a, &session.token).await;
        let table = Table {
            seats: SEATS,
            points_to_win: None,
            away_policy: None,
            turn_seconds: TURN_SECONDS,
        };
        let lobby = create(&mut ada, &table).await;
        add_bots(&mut ada, SEATS - 1).await;
        start_game(&mut ada).await;
        let dealt = ada.next_game_started().await;
        let mut play = Play::new(dealt.view, dealt.legal_actions);
        play_until(&mut ada, &mut play, 4, |play| {
            build_turn_of(&play.view, OWNER)
        })
        .await;
        // Deliberate wait: the clock's run before the restart must not carry over.
        tokio::time::sleep(Duration::from_secs(1)).await;
        (session.token, lobby)
    });
    drop(server_a);

    let server_b = server_runtime();
    let address_b = server_b.block_on(start_with(
        config(second),
        connect_store(&server_b),
        identities(),
    ));
    client_runtime.block_on(async {
        let (mut ada, _) = Client::authenticated(address_b, &token).await;
        ada.try_join(lobby, None).await.unwrap();
        let (view, legal, clocks) = loop {
            if let ServerMessage::GameStarted {
                view,
                legal_actions,
                clocks,
                ..
            } = ada.receive().await
            {
                break (view, legal_actions, clocks);
            }
        };
        assert!(build_turn_of(&view, OWNER), "{:?}", view.phase);
        assert!(legal.contains(&Action::EndTurn));
        assert!(!legal.contains(&Action::RollDice));
        let remaining = owner_turn_clock(&clocks);
        let partner = milliseconds(second, PARTNER_SECONDS);
        // A clock carried over from before the restart would have lost the deliberate 1 s wait; anything above that
        // is fresh, however long a loaded machine took to answer.
        assert!(
            (partner - 999..=partner).contains(&remaining),
            "{remaining} ms left of a fresh {partner} ms build turn"
        );
    });
}

#[test]
fn a_restored_build_turn_continues_with_a_fresh_reduced_clock() {
    let store = SharedStore::default();
    restart_in_a_build_turn(|_| store.clone(), MemoryIdentityStore::default);
}

#[test]
fn postgres_a_restored_build_turn_continues_with_a_fresh_reduced_clock() {
    let setup_runtime = server_runtime();
    let Some(database) = setup_runtime.block_on(test_database()) else {
        return;
    };
    restart_in_a_build_turn(
        |runtime| {
            runtime
                .block_on(PostgresStore::connect(database.options(), pool_settings()))
                .unwrap()
        },
        MemoryIdentityStore::default,
    );
}

/// The lowest goal the rules allow, so random play finishes quickly.
const POINTS_TO_WIN: u8 = 3;
const ATTEMPTS: u64 = 6;
const MAX_UPDATES_PER_ATTEMPT: usize = 4000;

/// Ada (seat 0) and Bob (seat 3) play a game of `seats` with bots in the other seats; `true` when it finished and both
/// had a build turn on the way.
async fn play_full_game(address: std::net::SocketAddr, seats: u8, attempt: u64) -> bool {
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (mut bob, _) = Client::welcomed(address, "Bob").await;
    let table = Table {
        seats,
        points_to_win: Some(POINTS_TO_WIN),
        away_policy: None,
        turn_seconds: 0,
    };
    let lobby = create(&mut ada, &table).await;
    add_bots(&mut ada, 2).await;
    bob.try_join(lobby, None).await.unwrap();
    add_bots(&mut ada, seats - 4).await;
    start_game(&mut ada).await;
    let ada_dealt = ada.next_game_started().await;
    let bob_dealt = bob.next_game_started().await;
    assert_eq!((ada_dealt.seat, bob_dealt.seat), (0, 3));

    let (ada_done, bob_done) = tokio::join!(
        play_to_the_end(&mut ada, ada_dealt, 100 + attempt),
        play_to_the_end(&mut bob, bob_dealt, 200 + attempt)
    );
    if ada_done && bob_done {
        return true;
    }
    for client in [&mut ada, &mut bob] {
        client
            .request(|request_id| ClientMessage::LeaveLobby { request_id })
            .await;
    }
    false
}

/// `true` when the game finished and the seat had a build turn on the way.
async fn play_to_the_end(client: &mut Client, dealt: Dealt, seed: u64) -> bool {
    let mut play = Play::new(dealt.view, dealt.legal_actions);
    let mut built = false;
    let mut human = create_bot(Difficulty::Random, seed);
    play_as(client, human.as_mut(), &mut play, |play| {
        built |= build_turn_of(&play.view, dealt.seat);
        play.finished() || play.updates >= MAX_UPDATES_PER_ATTEMPT
    })
    .await;
    play.finished() && built
}

/// Two humans and bots play games of `seats` until one runs to the end without a stall.
async fn humans_and_bots_finish(seats: u8) {
    let address = start(config(Duration::from_secs(1))).await;
    let games = async {
        for attempt in 0..ATTEMPTS {
            if play_full_game(address, seats, attempt).await {
                return;
            }
        }
        panic!("no game of {seats} seats finished in {ATTEMPTS} attempts");
    };
    tokio::time::timeout(Duration::from_secs(120), games)
        .await
        .expect("the games did not finish in time");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_five_seat_game_with_two_humans_and_three_bots_runs_to_the_end() {
    humans_and_bots_finish(5).await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_six_seat_game_with_two_humans_and_four_bots_runs_to_the_end() {
    humans_and_bots_finish(6).await;
}
