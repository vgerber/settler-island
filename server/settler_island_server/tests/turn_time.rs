mod common;

use std::time::Duration;

use common::{play_as, start, start_with, test_config, Client, Play, SharedStore};
use settler_island_bot::create_bot;
use settler_island_game::{Action, CommodityCounts, Event, Phase, Resource, ResourceCounts};
use settler_island_protocol::{
    ClientMessage, ClockKind, Difficulty, ErrorCode, LobbyDetails, LobbyId, SeatClock,
    ServerMessage,
};
use settler_island_server::{Config, MemoryIdentityStore};

/// A lobby second lasts this long here, so a 60 s turn takes 600 ms.
const SECOND: Duration = Duration::from_millis(10);

fn config(second: Duration) -> Config {
    Config {
        clock_second: second,
        seed: Some(5),
        ..test_config()
    }
}

fn create_lobby(turn_seconds: Option<u16>) -> impl FnOnce(u32) -> ClientMessage {
    move |request_id| ClientMessage::CreateLobby {
        request_id,
        name: "Clock".to_string(),
        password: None,
        seats: 3,
        points_to_win: None,
        bot_difficulty: None,
        away_policy: None,
        turn_seconds,
        rules: None,
        scenario: None,
        ruleset: None,
    }
}

/// Opens a three-seat lobby with two bots, starts it and returns it with the clocks of the deal; Ada sits in seat 0,
/// which opens the setup.
async fn start_timed(client: &mut Client, turn_seconds: Option<u16>) -> (LobbyId, Vec<SeatClock>) {
    let lobby = client.expect_lobby(create_lobby(turn_seconds)).await;
    for _ in 0..2 {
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
    (lobby.info.id, next_clocks(client).await)
}

/// The clocks of the next `GameStarted`.
async fn next_clocks(client: &mut Client) -> Vec<SeatClock> {
    loop {
        if let ServerMessage::GameStarted { clocks, .. } = client.receive().await {
            return clocks;
        }
    }
}

fn turn_clock_of_seat_zero(clocks: &[SeatClock]) -> u32 {
    match clocks {
        [SeatClock {
            seat: 0,
            remaining_ms,
            kind: ClockKind::Turn,
        }] => *remaining_ms,
        other => panic!("expected only seat 0's turn clock, got {other:?}"),
    }
}

async fn next_time_ran_out(client: &mut Client) -> (u8, ClockKind) {
    loop {
        if let ServerMessage::TimeRanOut { seat, kind } = client.receive().await {
            return (seat, kind);
        }
    }
}

fn placed_by(events: &[Event], seat: u8) -> usize {
    events
        .iter()
        .filter(|event| {
            matches!(event, Event::SettlementPlaced { seat: placer, .. }
                | Event::RoadPlaced { seat: placer, .. } if *placer == seat)
        })
        .count()
}

#[tokio::test]
async fn a_human_who_lets_the_clock_run_out_loses_only_that_turn() {
    let address = start(config(SECOND)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (_, clocks) = start_timed(&mut ada, Some(60)).await;
    let remaining = turn_clock_of_seat_zero(&clocks);
    assert!((300..=600).contains(&remaining), "{remaining} ms left");

    assert_eq!(next_time_ran_out(&mut ada).await, (0, ClockKind::Turn));

    // The stand-in places for seat 0, the bots take their setup turns (0, 1, 2, 2, 1, 0), and seat 0 is back.
    let mut stand_in_placements = 0;
    let clocks = loop {
        let ServerMessage::GameUpdate { events, clocks, .. } = ada.receive().await else {
            continue;
        };
        stand_in_placements += placed_by(&events, 0);
        if events.contains(&Event::TurnStarted { seat: 0 }) {
            break clocks;
        }
    };
    assert_eq!(stand_in_placements, 2, "the stand-in plays the whole turn");
    let remaining = turn_clock_of_seat_zero(&clocks);
    assert!(remaining > 300, "the new turn starts with a fresh clock");

    // Nothing moves for seat 0 while its own clock runs: the stand-in left with the turn.
    let quiet = tokio::time::timeout(Duration::from_millis(300), ada.receive()).await;
    assert!(quiet.is_err(), "unexpected {quiet:?}");
    assert_eq!(next_time_ran_out(&mut ada).await, (0, ClockKind::Turn));
}

#[tokio::test]
async fn a_lobby_without_a_turn_limit_runs_no_clocks() {
    let address = start(config(SECOND)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    let (_, clocks) = start_timed(&mut ada, Some(0)).await;
    assert_eq!(clocks, Vec::new());

    // Far past a 60 s turn at this speed: the game simply waits for Ada.
    let quiet = tokio::time::timeout(Duration::from_millis(1000), ada.receive()).await;
    assert!(quiet.is_err(), "unexpected {quiet:?}");
}

#[tokio::test]
async fn the_turn_limit_defaults_to_ninety_seconds_and_takes_only_the_offered_choices() {
    let address = start(config(SECOND)).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;

    assert_eq!(
        ada.expect_error(create_lobby(Some(45))).await,
        ErrorCode::InvalidTurnSeconds
    );
    let lobby: LobbyDetails = ada.expect_lobby(create_lobby(None)).await;
    assert_eq!(lobby.info.turn_seconds, 90);
}

#[tokio::test]
async fn a_restored_game_keeps_its_limit_and_restarts_the_clocks_from_full() {
    // A 60 s turn takes 6 s here.
    let second = Duration::from_millis(100);
    let store = SharedStore::default();
    let address = start_with(
        config(second),
        store.clone(),
        MemoryIdentityStore::default(),
    )
    .await;
    let session = common::guest_session(address, "Ada").await;
    let (mut ada, _) = Client::authenticated(address, &session.token).await;
    let (lobby, _) = start_timed(&mut ada, Some(60)).await;
    // Deliberate wait: the clock's own run before the restart is what must not carry over.
    tokio::time::sleep(Duration::from_secs(2)).await;

    let restarted = start_with(config(second), store, MemoryIdentityStore::default()).await;
    let (mut back, _) = Client::authenticated(restarted, &session.token).await;
    let details = back.try_join(lobby, None).await.unwrap();
    assert_eq!(details.info.turn_seconds, 60);
    let remaining = turn_clock_of_seat_zero(&next_clocks(&mut back).await);
    assert!(
        remaining > 5000,
        "only {remaining} ms left after the restart"
    );
}

#[tokio::test]
async fn an_open_offer_of_the_seat_whose_turn_ran_out_is_withdrawn() {
    // A 3 s turn leaves the human time to place and roll at test speed.
    let address = start(config(Duration::from_millis(50))).await;
    let (mut ada, _) = Client::welcomed(address, "Ada").await;
    ada.expect_lobby(create_lobby(Some(60))).await;
    for _ in 0..2 {
        ada.expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    }
    ada.request(|request_id| ClientMessage::StartGame { request_id })
        .await;
    let dealt = ada.next_game_started().await;
    let mut human = create_bot(Difficulty::Random, 7);
    let mut play = Play::new(dealt.view, dealt.legal_actions);
    play_as(&mut ada, human.as_mut(), &mut play, |play| {
        play.view.current == 0 && play.view.phase == Phase::Main
    })
    .await;

    let held = Resource::ALL
        .into_iter()
        .find(|resource| {
            play.view
                .own
                .as_ref()
                .is_some_and(|own| own.hand.get(*resource) > 0)
        })
        .expect("the human holds a card after the setup");
    let wanted = Resource::ALL
        .into_iter()
        .find(|resource| *resource != held)
        .unwrap();
    ada.send(|request_id| ClientMessage::Act {
        request_id,
        action: Action::OfferTrade {
            give: ResourceCounts::single(held, 1),
            receive: ResourceCounts::single(wanted, 9),
            to: None,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        },
    })
    .await;

    assert_eq!(next_time_ran_out(&mut ada).await, (0, ClockKind::Turn));
    // The offer is gone at once; the stand-in would also cancel it, so this guards the outcome, not who does it.
    loop {
        let ServerMessage::GameUpdate { events, view, .. } = ada.receive().await else {
            continue;
        };
        assert_eq!(events.first(), Some(&Event::TradeCancelled { seat: 0 }));
        assert!(view.phase.trade_offer().is_none());
        return;
    }
}
