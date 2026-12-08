mod common;

use std::net::SocketAddr;
use std::time::Duration;

use common::{eventually, play_as, start_with, test_config, Client, Dealt, Play, SharedStore};
use settler_island_bot::create_bot;
use settler_island_game::{GameSettings, RuleOptions, Ruleset, Scenario};
use settler_island_protocol::{
    AwayPolicy, ClientMessage, Difficulty, ErrorCode, LobbyId, PublicId, ServerMessage, User,
    UserKind,
};
use settler_island_server::{
    Config, GameStore, MemoryIdentityStore, NewGame, Player, SeatPlayer, UserId,
};

const ABANDON_AFTER: Duration = Duration::from_millis(400);
/// Long enough for bots with no delay to have moved many times.
const QUIET: Duration = Duration::from_millis(300);

async fn started_game(client: &mut Client, name: &str) -> LobbyId {
    client
        .start_with_bots(name, 3, None, Difficulty::Random)
        .await
        .0
}

/// Deliberate wait: the abandon timer has no event, so elapsed time is the thing under test.
async fn elapse(duration: Duration) {
    tokio::time::sleep(duration).await;
}

async fn lobby_count(client: &mut Client) -> u32 {
    let reply = client
        .request(|request_id| ClientMessage::ListLobbies {
            request_id,
            page: 0,
            per_page: 10,
        })
        .await;
    let ServerMessage::Lobbies { total, .. } = reply else {
        panic!("expected Lobbies, got {reply:?}");
    };
    total
}

async fn stored_actions(store: &SharedStore) -> Vec<u8> {
    store.load_running().await.unwrap()[0]
        .actions
        .iter()
        .map(|entry| entry.seat)
        .collect()
}

async fn running_games(address: SocketAddr) -> u64 {
    let text = reqwest::get(format!("http://{address}/metrics"))
        .await
        .unwrap()
        .text()
        .await
        .unwrap();
    text.lines()
        .find_map(|line| line.strip_prefix("settler_running_games "))
        .and_then(|value| value.parse().ok())
        .unwrap()
}

/// Waits for the seat's turn and makes one accepted move.
async fn move_once(client: &mut Client, dealt: Dealt) {
    let mut legal = dealt.legal_actions;
    loop {
        while legal.is_empty() {
            legal = client.next_game_update().await.1;
        }
        let action = legal[0].clone();
        let reply = client
            .request(|request_id| ClientMessage::Act { request_id, action })
            .await;
        match reply {
            ServerMessage::GameUpdate { .. } => return,
            // A bot moved first; the fresh deal says what is legal now.
            ServerMessage::Error {
                code: ErrorCode::Game { .. },
                ..
            } => {
                client
                    .request(|request_id| ClientMessage::GetState { request_id })
                    .await;
                legal = client.next_game_started().await.legal_actions;
            }
            other => panic!("expected GameUpdate, got {other:?}"),
        }
    }
}

fn unattended_config(unattended_abandon_after: Duration) -> Config {
    Config {
        unattended_abandon_after,
        ..test_config()
    }
}

#[tokio::test]
async fn a_game_no_human_played_is_abandoned_after_the_short_grace() {
    let store = SharedStore::default();
    let config = unattended_config(ABANDON_AFTER);
    let address = start_with(config, store.clone(), MemoryIdentityStore::default()).await;
    let (mut watcher, _) = Client::welcomed(address, "Watcher").await;
    let (mut leaver, _) = Client::welcomed(address, "Leaver").await;
    started_game(&mut leaver, "Left at once").await;
    assert_eq!(running_games(address).await, 1);

    let reply = leaver
        .request(|request_id| ClientMessage::LeaveLobby { request_id })
        .await;
    assert!(matches!(reply, ServerMessage::LobbyLeft { .. }));
    eventually("the unplayed game to be abandoned", || async {
        store.load_running().await.unwrap().is_empty().then_some(())
    })
    .await;

    eventually("the running games gauge to drop", || async {
        (running_games(address).await == 0).then_some(())
    })
    .await;
    assert_eq!(lobby_count(&mut watcher).await, 0);
    assert_eq!(lobby_count(&mut leaver).await, 0);
}

#[tokio::test]
async fn a_game_a_human_played_keeps_the_long_deadline() {
    let store = SharedStore::default();
    let config = unattended_config(ABANDON_AFTER);
    let address = start_with(config, store.clone(), MemoryIdentityStore::default()).await;
    let (mut player, _) = Client::welcomed(address, "Player").await;
    let (_, dealt) = player
        .start_with_bots("Played", 3, None, Difficulty::Random)
        .await;
    move_once(&mut player, dealt).await;

    drop(player);
    eventually("the game to be marked unattended", || async {
        store.load_running().await.unwrap()[0]
            .unattended_for
            .is_some()
            .then_some(())
    })
    .await;
    elapse(ABANDON_AFTER * 3).await;

    assert_eq!(store.load_running().await.unwrap().len(), 1);
    assert_eq!(running_games(address).await, 1);
}

#[tokio::test]
async fn an_unplayed_game_restored_after_its_short_grace_is_abandoned() {
    let store = SharedStore::default();
    let id = store.create_game(stored_game("Unplayed")).await.unwrap();
    store.set_attended(id, false).await.unwrap();
    let grace = Duration::from_secs(1);
    elapse(grace).await;

    start_with(
        unattended_config(grace),
        store.clone(),
        MemoryIdentityStore::default(),
    )
    .await;
    // Well before a fresh short grace would pass.
    elapse(grace / 3).await;

    assert!(store.load_running().await.unwrap().is_empty());
}

#[tokio::test]
async fn a_game_without_a_connected_human_is_abandoned_and_its_lobby_closes() {
    let store = SharedStore::default();
    let config = Config {
        abandon_after: ABANDON_AFTER,
        ..test_config()
    };
    let address = start_with(config, store.clone(), MemoryIdentityStore::default()).await;
    let (mut watcher, _) = Client::welcomed(address, "Watcher").await;
    let (mut present, _) = Client::welcomed(address, "Present").await;
    let (mut leaver, _) = Client::welcomed(address, "Leaver").await;
    started_game(&mut present, "Occupied").await;
    started_game(&mut leaver, "Deserted").await;
    assert_eq!(store.load_running().await.unwrap().len(), 2);

    drop(leaver);
    eventually("the deserted game to be abandoned", || async {
        (store.load_running().await.unwrap().len() == 1).then_some(())
    })
    .await;

    // Only the lobby that still has a human survives, and only its game stays in the store.
    assert_eq!(lobby_count(&mut watcher).await, 1);
    let running = store.load_running().await.unwrap();
    assert_eq!(running.len(), 1);
    assert_eq!(running[0].game.lobby_name, "Occupied");
}

#[tokio::test]
async fn rejoining_before_the_deadline_keeps_the_game() {
    let store = SharedStore::default();
    let config = Config {
        abandon_after: ABANDON_AFTER,
        ..test_config()
    };
    let address = start_with(config, store.clone(), MemoryIdentityStore::default()).await;
    let session = common::guest_session(address, "Ada").await;
    let (mut client, _) = Client::authenticated(address, &session.token).await;
    let lobby = started_game(&mut client, "Brief").await;
    drop(client);
    eventually("the game to be marked unattended", || async {
        store.load_running().await.unwrap()[0]
            .unattended_for
            .is_some()
            .then_some(())
    })
    .await;

    let (mut returning, _) = Client::authenticated(address, &session.token).await;
    returning.try_join(lobby, None).await.unwrap();
    assert_eq!(store.load_running().await.unwrap()[0].unattended_for, None);
    elapse(ABANDON_AFTER * 3).await;

    assert_eq!(store.load_running().await.unwrap().len(), 1);
    assert_eq!(lobby_count(&mut returning).await, 1);
}

#[tokio::test]
async fn time_unattended_before_a_restart_counts_toward_the_deadline() {
    let store = SharedStore::default();
    let id = store
        .create_game(stored_game("Left before the restart"))
        .await
        .unwrap();
    store.set_attended(id, false).await.unwrap();
    let abandon_after = Duration::from_secs(1);
    elapse(abandon_after).await;

    let config = Config {
        abandon_after,
        ..test_config()
    };
    start_with(config, store.clone(), MemoryIdentityStore::default()).await;
    // Well before a fresh deadline would pass.
    elapse(abandon_after / 3).await;

    assert!(store.load_running().await.unwrap().is_empty());
}

#[tokio::test]
async fn bots_stand_still_while_no_human_is_connected_and_go_on_when_one_returns() {
    let store = SharedStore::default();
    let address = start_with(test_config(), store.clone(), MemoryIdentityStore::default()).await;
    let session = common::guest_session(address, "Ada").await;
    let (mut client, _) = Client::authenticated(address, &session.token).await;
    let (lobby, dealt) = client
        .start_with_bots("Paused", 3, None, Difficulty::Random)
        .await;
    move_once(&mut client, dealt).await;

    // The stand-in now holds seat 0, whose road is due, so only the pause keeps the bots still.
    drop(client);
    eventually("the game to be marked unattended", || async {
        store.load_running().await.unwrap()[0]
            .unattended_for
            .is_some()
            .then_some(())
    })
    .await;
    elapse(QUIET).await;
    assert_eq!(stored_actions(&store).await, vec![0]);

    let (mut returning, _) = Client::authenticated(address, &session.token).await;
    returning.try_join(lobby, None).await.unwrap();
    let dealt = returning.next_game_started().await;
    assert_eq!(dealt.seat, 0);
    let mut play = Play::new(dealt.view, dealt.legal_actions);
    let mut bot = create_bot(Difficulty::Random, 1);
    // The returning player places the road, then the bots on seats 1 and 2 take their turns.
    play_as(&mut returning, bot.as_mut(), &mut play, |play| {
        play.updates >= 1
    })
    .await;
    eventually("the bots to move again", || async {
        let seats = stored_actions(&store).await;
        seats.iter().any(|seat| *seat != 0).then_some(seats)
    })
    .await;
}

#[tokio::test]
async fn a_restored_game_waits_for_a_human_before_any_seat_moves() {
    let store = SharedStore::default();
    store.create_game(stored_game("Restored")).await.unwrap();

    start_with(test_config(), store.clone(), MemoryIdentityStore::default()).await;
    elapse(QUIET).await;

    assert!(stored_actions(&store).await.is_empty());
}

async fn leave(client: &mut Client) {
    let reply = client
        .request(|request_id| ClientMessage::LeaveLobby { request_id })
        .await;
    assert!(
        matches!(reply, ServerMessage::LobbyLeft { .. }),
        "{reply:?}"
    );
}

/// Owner and guest share a started game with one bot; returns the lobby.
async fn started_for_two(owner: &mut Client, guest: &mut Client) -> LobbyId {
    let lobby = owner.create_lobby("Shared", 3, None).await;
    guest.try_join(lobby, None).await.unwrap();
    owner
        .expect_lobby(|request_id| ClientMessage::AddBot {
            request_id,
            difficulty: Difficulty::Random,
        })
        .await;
    owner
        .expect_lobby(|request_id| ClientMessage::StartGame { request_id })
        .await;
    guest.next_game_started().await;
    lobby
}

#[tokio::test]
async fn the_last_human_leaving_a_bot_game_ends_it_at_once() {
    let store = SharedStore::default();
    let address = start_with(test_config(), store.clone(), MemoryIdentityStore::default()).await;
    let (watcher, _) = Client::welcomed(address, "Watcher").await;
    let (mut leaver, _) = Client::welcomed(address, "Leaver").await;
    let (_, dealt) = leaver
        .start_with_bots("Left to the bots", 3, None, Difficulty::Random)
        .await;
    move_once(&mut leaver, dealt).await;

    leave(&mut leaver).await;

    // Abandoned before the leave is answered, long before any grace.
    assert!(store.load_running().await.unwrap().is_empty());
    let watcher = &tokio::sync::Mutex::new(watcher);
    eventually("the lobby to close", || async move {
        (lobby_count(&mut *watcher.lock().await).await == 0).then_some(())
    })
    .await;
    assert_eq!(lobby_count(&mut leaver).await, 0);
    assert_eq!(running_games(address).await, 0);
}

#[tokio::test]
async fn a_game_ends_only_once_every_human_has_left_it() {
    let store = SharedStore::default();
    let address = start_with(test_config(), store.clone(), MemoryIdentityStore::default()).await;
    let (mut owner, _) = Client::welcomed(address, "Owner").await;
    let (mut guest, _) = Client::welcomed(address, "Guest").await;
    started_for_two(&mut owner, &mut guest).await;

    leave(&mut owner).await;
    assert_eq!(store.load_running().await.unwrap().len(), 1);
    // The game goes on for the guest.
    guest.next_game_update().await;

    leave(&mut guest).await;
    assert!(store.load_running().await.unwrap().is_empty());
}

#[tokio::test]
async fn a_leaver_who_came_back_and_then_lost_the_connection_keeps_the_game() {
    let store = SharedStore::default();
    let address = start_with(test_config(), store.clone(), MemoryIdentityStore::default()).await;
    let session = common::guest_session(address, "Ada").await;
    let (mut owner, _) = Client::authenticated(address, &session.token).await;
    let (mut guest, _) = Client::welcomed(address, "Guest").await;
    let lobby = started_for_two(&mut owner, &mut guest).await;
    leave(&mut owner).await;
    owner.try_join(lobby, None).await.unwrap();
    drop(owner);
    guest.next_lobby_state().await;

    leave(&mut guest).await;

    assert_eq!(store.load_running().await.unwrap().len(), 1);
    let (mut returning, _) = Client::authenticated(address, &session.token).await;
    returning.try_join(lobby, None).await.unwrap();
}

/// A game with one human seat and no moves yet.
fn stored_game(name: &str) -> NewGame {
    let human = Player {
        id: UserId("guest:ada".to_string()),
        user: User {
            id: PublicId("public-ada".to_string()),
            name: "Ada".to_string(),
            kind: UserKind::Guest,
        },
    };
    NewGame {
        settings: GameSettings {
            seats: 3,
            points_to_win: 10,
            seed: 7,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        },
        seats: vec![
            SeatPlayer::Human(human),
            SeatPlayer::Bot(Difficulty::Random),
            SeatPlayer::Bot(Difficulty::Random),
        ],
        lobby: LobbyId(1),
        lobby_name: name.to_string(),
        bot_difficulty: Difficulty::Random,
        away_policy: AwayPolicy::BotTakesOver,
        turn_seconds: 0,
    }
}
