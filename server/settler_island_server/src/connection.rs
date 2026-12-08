use std::net::IpAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::extract::ws::{CloseFrame, Message, WebSocket};
use futures_util::stream::{SplitSink, SplitStream};
use futures_util::{SinkExt, StreamExt};
use serde::Deserialize;
use settler_island_protocol::{
    AwayPolicy, ClientMessage, Difficulty, ErrorCode, GameError, LobbyId, RuleOptions, Ruleset,
    Scenario, ServerLimit, ServerMessage, DEFAULT_AWAY_POLICY, DEFAULT_BOT_DIFFICULTY,
    DEFAULT_TURN_SECONDS, MAX_LOBBIES_PER_PAGE, MAX_LOBBY_NAME_CHARS, MAX_MESSAGE_BYTES,
    MAX_POINTS_TO_WIN, MIN_POINTS_TO_WIN, TURN_SECONDS_CHOICES,
};
use tokio::sync::Notify;
use tracing::{debug, error};

use crate::config::Config;
use crate::identity::{Identity, IdentityStore, Player, UserId};
use crate::lobby::{LobbyCommand, LobbyHandle, LobbyRequest, SeatCount};
use crate::metrics::Metrics;
use crate::names::clean_name;
use crate::outbox::{Outbox, OutboxReceiver};
use crate::password::{self, GuessLimiter, Guesser};
use crate::rate_limit::TokenBucket;
use crate::registry::{LobbyEntry, NewLobby, RegistryHandle};

/// The unvalidated settings of a `CreateLobby` request.
struct LobbyOptions {
    seats: u8,
    points_to_win: Option<u8>,
    bot_difficulty: Option<Difficulty>,
    away_policy: Option<AwayPolicy>,
    turn_seconds: Option<u16>,
    rules: Option<RuleOptions>,
    scenario: Option<Scenario>,
    ruleset: Option<Ruleset>,
}

/// The one field `probe_request_id` reads.
#[derive(Deserialize)]
struct RequestIdProbe {
    request_id: u32,
}

struct Connection<I> {
    outbox: Outbox,
    registry: RegistryHandle,
    identity: Arc<Identity<I>>,
    user: Option<Player>,
    lobby: Option<LobbyHandle>,
    /// The client address, for the per-address password guess limit.
    address: Option<IpAddr>,
    /// Shared by every connection, so guesses spread over many connections still add up.
    guesses: Arc<GuessLimiter>,
    limiter: TokenBucket,
    metrics: Arc<Metrics>,
    /// The configured `max_seats`: the largest lobby this connection may create.
    max_seats: u8,
    /// The configured `scenarios_enabled`: whether this connection may create a lobby on a scenario map.
    scenarios_enabled: bool,
    /// The configured `tide_mode_enabled`: whether this connection may create a lobby with the Tide and Watchfires rules.
    tide_mode_enabled: bool,
}

/// How long a closing connection may take to write its queued messages.
const WRITER_FLUSH_TIMEOUT: Duration = Duration::from_secs(1);

/// WebSocket close code "policy violation": the client could not keep up with the server.
const CLOSE_CODE_TOO_SLOW: u16 = 1008;

/// Runs one client until it disconnects, idles out or falls behind.
pub(crate) async fn run<I: IdentityStore>(
    socket: WebSocket,
    registry: RegistryHandle,
    identity: Arc<Identity<I>>,
    config: Arc<Config>,
    metrics: Arc<Metrics>,
    address: IpAddr,
    guesses: Arc<GuessLimiter>,
) {
    metrics.connections.inc();
    let (sink, mut stream) = socket.split();
    let kick = Arc::new(Notify::new());
    let (outbox, receiver) = Outbox::channel(kick.clone());
    let stalled = outbox.stalled_flag();
    let mut writer = tokio::spawn(write_loop(
        sink,
        receiver,
        stalled.clone(),
        config.write_timeout,
    ));
    let mut connection = Connection {
        outbox,
        registry,
        identity,
        user: None,
        lobby: None,
        address: Some(address),
        guesses,
        limiter: TokenBucket::new(
            f64::from(config.messages_per_second),
            config.messages_per_second,
            Instant::now(),
        ),
        metrics: metrics.clone(),
        max_seats: config.max_seats,
        scenarios_enabled: config.scenarios_enabled,
        tide_mode_enabled: config.tide_mode_enabled,
    };
    connection.read_loop(&mut stream, &kick, &config).await;
    if let (Some(lobby), Some(user)) = (connection.lobby.take(), &connection.user) {
        lobby
            .leave(user.id.clone(), connection.outbox.clone())
            .await;
    }
    // Dropping the senders ends the writer once it has flushed what is queued, e.g. a takeover notice.
    let authenticated = connection.user.is_some();
    drop(connection);
    // A client that stopped reading gets no flush, only a short chance to see the close frame.
    let wait = if stalled.load(Ordering::Relaxed) {
        config.stalled_close_timeout
    } else {
        WRITER_FLUSH_TIMEOUT
    };
    let flushed = tokio::time::timeout(wait, &mut writer).await.is_ok();
    if !flushed {
        writer.abort();
    }
    drain(&mut stream).await;
    metrics.connections.dec();
    if authenticated {
        metrics.authenticated_connections.dec();
    }
}

/// Reads and drops what the client still sends until it answers the close frame: closing a socket with unread data
/// resets it, and the client then loses what it had not read yet, e.g. a takeover notice.
async fn drain(stream: &mut SplitStream<WebSocket>) {
    let deadline = tokio::time::Instant::now() + WRITER_FLUSH_TIMEOUT;
    while let Ok(Some(Ok(message))) = tokio::time::timeout_at(deadline, stream.next()).await {
        if matches!(message, Message::Close(_)) {
            return;
        }
    }
}

/// Stops the connection when a write fails or the client takes longer than `write_timeout` to
/// accept one message.
async fn write_loop(
    mut sink: SplitSink<WebSocket, Message>,
    mut outbox: OutboxReceiver,
    stalled: Arc<AtomicBool>,
    write_timeout: Duration,
) {
    while let Some(text) = outbox.recv().await {
        if stalled.load(Ordering::Relaxed) {
            break;
        }
        let bytes = text.len();
        let sent = tokio::time::timeout(write_timeout, sink.send(Message::Text(text.into()))).await;
        if !matches!(sent, Ok(Ok(()))) {
            debug!("write failed or stalled, disconnecting the client");
            outbox.disconnect();
            return;
        }
        outbox.written(bytes);
    }
    if !stalled.load(Ordering::Relaxed) {
        // The client answers with its own close frame, which ends `drain`; without one it waits out its timeout.
        if sink.send(Message::Close(None)).await.is_err() {
            debug!("close frame not delivered");
        }
        return;
    }
    let frame = CloseFrame {
        code: CLOSE_CODE_TOO_SLOW,
        reason: "outbox over its budget".into(),
    };
    // The caller aborts this task after the close timeout, so no timeout of its own here.
    if sink.send(Message::Close(Some(frame))).await.is_err() {
        debug!("close frame not delivered to the stalled client");
        return;
    }
    // Dropping the socket now would reset it and discard the frame before the client reads it.
    std::future::pending::<()>().await;
}

impl<I: IdentityStore> Connection<I> {
    async fn read_loop(
        &mut self,
        stream: &mut SplitStream<WebSocket>,
        kick: &Notify,
        config: &Config,
    ) {
        // Fixed at connect, so nothing but `Authenticate` keeps an anonymous socket open past it.
        let auth_deadline = tokio::time::Instant::now() + config.auth_timeout;
        loop {
            let deadline = self.read_deadline(auth_deadline, config.idle_timeout);
            let next = tokio::select! {
                // A kicked connection, e.g. one taken over, must not act on a message that arrived meanwhile.
                biased;
                () = kick.notified() => return,
                next = tokio::time::timeout_at(deadline, stream.next()) => next,
            };
            let Ok(Some(Ok(message))) = next else {
                debug!("connection closed or idle");
                return;
            };
            match message {
                Message::Text(text) => self.on_message(text.as_bytes()).await,
                Message::Binary(bytes) => self.on_message(&bytes).await,
                Message::Close(_) => return,
                // Axum answers pings itself; they still spend the message budget.
                Message::Ping(_) | Message::Pong(_) => self.on_control_frame(),
            }
        }
    }

    /// Pings keep an authenticated connection alive, but never an anonymous one past its auth deadline.
    fn read_deadline(
        &self,
        auth_deadline: tokio::time::Instant,
        idle_timeout: Duration,
    ) -> tokio::time::Instant {
        let idle_deadline = tokio::time::Instant::now() + idle_timeout;
        if self.user.is_some() {
            return idle_deadline;
        }
        idle_deadline.min(auth_deadline)
    }

    fn on_control_frame(&mut self) {
        if self.limiter.take(Instant::now()).is_err() {
            self.send_error(None, ErrorCode::RateLimited);
        }
    }

    async fn on_message(&mut self, bytes: &[u8]) {
        if self.limiter.take(Instant::now()).is_err() {
            self.send_error(probe_request_id(bytes), ErrorCode::RateLimited);
            return;
        }
        if bytes.len() > MAX_MESSAGE_BYTES {
            self.send_error(probe_request_id(bytes), ErrorCode::MessageTooLarge);
            return;
        }
        let message: ClientMessage = match serde_json::from_slice(bytes) {
            Ok(message) => message,
            Err(_) => {
                self.send_error(probe_request_id(bytes), ErrorCode::InvalidMessage);
                return;
            }
        };
        let request_id = message.request_id();
        if let Err(code) = self.dispatch(message).await {
            self.send_error(Some(request_id), code);
        }
    }

    fn send_error(&self, request_id: Option<u32>, code: ErrorCode) {
        self.metrics.error(&code);
        self.outbox.send(ServerMessage::Error {
            request_id,
            code,
            message: code.description(),
        });
    }

    async fn dispatch(&mut self, message: ClientMessage) -> Result<(), ErrorCode> {
        if let ClientMessage::Authenticate { request_id, token } = message {
            return self.authenticate(request_id, &token).await;
        }
        let user = self.user.clone().ok_or(ErrorCode::NotWelcomed)?;
        match message {
            ClientMessage::Authenticate { .. } => Err(ErrorCode::AlreadyWelcomed),
            ClientMessage::ListLobbies {
                request_id,
                page,
                per_page,
            } => self.list(user.id, request_id, page, per_page).await,
            ClientMessage::CreateLobby {
                request_id,
                name,
                password,
                seats,
                points_to_win,
                bot_difficulty,
                away_policy,
                turn_seconds,
                rules,
                scenario,
                ruleset,
            } => {
                let options = LobbyOptions {
                    seats,
                    points_to_win,
                    bot_difficulty,
                    away_policy,
                    turn_seconds,
                    rules,
                    scenario,
                    ruleset,
                };
                self.create(user, request_id, &name, password, options)
                    .await
            }
            ClientMessage::JoinLobby {
                request_id,
                lobby,
                password,
            } => self.join(user, request_id, lobby, password).await,
            ClientMessage::LeaveLobby { request_id } => self.leave(user.id, request_id).await,
            ClientMessage::AddBot {
                request_id,
                difficulty,
            } => {
                self.forward(user.id, request_id, LobbyRequest::AddBot { difficulty })
                    .await
            }
            ClientMessage::RemoveBot { request_id, seat } => {
                self.forward(user.id, request_id, LobbyRequest::RemoveBot { seat })
                    .await
            }
            ClientMessage::StartGame { request_id } => {
                self.forward(user.id, request_id, LobbyRequest::StartGame)
                    .await
            }
            ClientMessage::Act { request_id, action } => {
                self.forward(user.id, request_id, LobbyRequest::Act { action })
                    .await
            }
            ClientMessage::GetState { request_id } => {
                self.forward(user.id, request_id, LobbyRequest::GetState)
                    .await
            }
            ClientMessage::GetRecord { request_id } => {
                self.forward(user.id, request_id, LobbyRequest::GetRecord)
                    .await
            }
            // A ready that comes too late (the lobby or its wait already gone) is no client mistake.
            ClientMessage::GameReady { .. } if self.lobby.is_none() => Ok(()),
            ClientMessage::GameReady { request_id } => {
                self.forward(user.id, request_id, LobbyRequest::GameReady)
                    .await
            }
        }
    }

    async fn authenticate(&mut self, request_id: u32, token: &str) -> Result<(), ErrorCode> {
        if self.user.is_some() {
            return Err(ErrorCode::AlreadyWelcomed);
        }
        let player = self.identity.authenticate(token).await?;
        let running_lobby = self.registry.running_lobby(player.id.clone()).await?;
        let user = player.user.clone();
        self.user = Some(player);
        self.metrics.authenticated_connections.inc();
        self.outbox.send(ServerMessage::Welcome {
            request_id,
            user,
            running_lobby,
        });
        Ok(())
    }

    async fn list(
        &self,
        viewer: UserId,
        request_id: u32,
        page: u32,
        per_page: u32,
    ) -> Result<(), ErrorCode> {
        if !(1..=MAX_LOBBIES_PER_PAGE).contains(&per_page) {
            return Err(ErrorCode::InvalidPage);
        }
        let listing = self.registry.list(viewer, page, per_page).await?;
        self.outbox.send(ServerMessage::Lobbies {
            request_id,
            page,
            total: listing.total,
            lobbies: listing.lobbies,
        });
        Ok(())
    }

    async fn create(
        &mut self,
        owner: Player,
        request_id: u32,
        name: &str,
        password: Option<String>,
        options: LobbyOptions,
    ) -> Result<(), ErrorCode> {
        if self.lobby.is_some() {
            return Err(ErrorCode::AlreadyInLobby);
        }
        let name = clean_name(name, MAX_LOBBY_NAME_CHARS).ok_or(ErrorCode::InvalidLobbyName)?;
        let seats = SeatCount::new(options.seats, self.max_seats)?;
        let scenario = options.scenario.unwrap_or_default();
        if scenario != Scenario::Classic && !self.scenarios_enabled {
            return Err(ErrorCode::ScenariosDisabled);
        }
        if !scenario.supports_seats(options.seats) {
            return Err(ErrorCode::InvalidSeatCount);
        }
        let ruleset = options.ruleset.unwrap_or_default();
        if ruleset != Ruleset::Classic && !self.tide_mode_enabled {
            return Err(ErrorCode::TideModeDisabled);
        }
        // No scenario map is designed for another ruleset yet; `Game::new` would refuse the first game.
        if ruleset != Ruleset::Classic && scenario != Scenario::Classic {
            return Err(ErrorCode::Game {
                error: GameError::InvalidSettings,
            });
        }
        let default_points = match ruleset {
            Ruleset::Classic => scenario.points_to_win(),
            _ => ruleset.default_points_to_win(),
        };
        let points_to_win = options.points_to_win.unwrap_or(default_points);
        if !(MIN_POINTS_TO_WIN..=MAX_POINTS_TO_WIN).contains(&points_to_win) {
            return Err(ErrorCode::InvalidPointsToWin);
        }
        let turn_seconds = options.turn_seconds.unwrap_or(DEFAULT_TURN_SECONDS);
        if !TURN_SECONDS_CHOICES.contains(&turn_seconds) {
            return Err(ErrorCode::InvalidTurnSeconds);
        }
        let password_hash = match password.filter(|password| !password.is_empty()) {
            Some(password) => Some(hash_password(password).await?),
            None => None,
        };
        let lobby = NewLobby {
            name,
            owner,
            outbox: self.outbox.clone(),
            request_id,
            password_hash,
            seats,
            points_to_win,
            bot_difficulty: options.bot_difficulty.unwrap_or(DEFAULT_BOT_DIFFICULTY),
            away_policy: options.away_policy.unwrap_or(DEFAULT_AWAY_POLICY),
            turn_seconds,
            rules: options.rules.unwrap_or_default(),
            scenario,
            ruleset,
        };
        self.lobby = Some(self.registry.create(lobby).await?);
        Ok(())
    }

    async fn join(
        &mut self,
        user: Player,
        request_id: u32,
        lobby: LobbyId,
        password: Option<String>,
    ) -> Result<(), ErrorCode> {
        if self.lobby.is_some() {
            return Err(ErrorCode::AlreadyInLobby);
        }
        let claim = self.registry.claim(lobby, user.id.clone()).await?;
        let user_id = user.id.clone();
        let result = self
            .enter(user, request_id, lobby, claim.entry, password)
            .await;
        if result.is_err() && claim.claimed {
            self.registry.release(lobby, user_id).await;
        }
        result
    }

    async fn enter(
        &mut self,
        user: Player,
        request_id: u32,
        lobby: LobbyId,
        entry: LobbyEntry,
        password: Option<String>,
    ) -> Result<(), ErrorCode> {
        if let Some(hash) = entry.password_hash {
            let guesser = Guesser {
                user: user.id.clone(),
                lobby,
                address: self.address,
            };
            check_password(&self.guesses, &guesser, hash, password.unwrap_or_default()).await?;
        }
        let outbox = self.outbox.clone();
        entry
            .handle
            .call(|reply| LobbyCommand::Join {
                user,
                outbox,
                request_id,
                reply,
            })
            .await
            .map_err(|code| match code {
                // The lobby closed between lookup and join.
                ErrorCode::NotInLobby => ErrorCode::LobbyNotFound,
                other => other,
            })?;
        self.lobby = Some(entry.handle);
        Ok(())
    }

    async fn leave(&mut self, user: UserId, request_id: u32) -> Result<(), ErrorCode> {
        let lobby = self.lobby.take().ok_or(ErrorCode::NotInLobby)?;
        lobby
            .call(|reply| LobbyCommand::Leave {
                user,
                outbox: self.outbox.clone(),
                reply: Some(reply),
            })
            .await?;
        self.outbox.send(ServerMessage::LobbyLeft { request_id });
        Ok(())
    }

    async fn forward(
        &mut self,
        user: UserId,
        request_id: u32,
        request: LobbyRequest,
    ) -> Result<(), ErrorCode> {
        let lobby = self.lobby.as_ref().ok_or(ErrorCode::NotInLobby)?;
        let result = lobby
            .call(|reply| LobbyCommand::Request {
                user,
                outbox: self.outbox.clone(),
                request_id,
                request,
                reply,
            })
            .await;
        if result == Err(ErrorCode::NotInLobby) {
            self.lobby = None;
        }
        result
    }
}

/// The request id of a message that is refused or fails to parse, so the error still reaches the right request.
fn probe_request_id(bytes: &[u8]) -> Option<u32> {
    let probe = serde_json::from_slice::<RequestIdProbe>(bytes).ok()?;
    Some(probe.request_id)
}

async fn hash_password(password: String) -> Result<String, ErrorCode> {
    password::hash(password).await.map_err(|error| {
        error!(%error, "hashing a lobby password failed");
        ErrorCode::Internal
    })
}

/// Refuses a guesser over the wrong-guess limit before Argon2 runs.
async fn check_password(
    guesses: &GuessLimiter,
    guesser: &Guesser,
    hash: Arc<str>,
    password: String,
) -> Result<(), ErrorCode> {
    guesses
        .attempt(guesser, Instant::now())
        .map_err(|_| ErrorCode::LimitReached {
            limit: ServerLimit::PasswordGuesses,
        })?;
    let matches = password::verify(hash, password).await.map_err(|error| {
        error!(%error, "verifying a lobby password failed");
        ErrorCode::Internal
    })?;
    if !matches {
        return Err(ErrorCode::WrongPassword);
    }
    guesses.forgive(guesser);
    Ok(())
}
