use std::sync::Arc;
use std::time::Duration;

use settler_island_bot::{bot_seed, create_bot, Bot, Difficulty};
use settler_island_game::{
    Action, Event, Game, GameRecord, GameSettings, Phase, RecordEntry, RuleOptions, Ruleset,
    Scenario, Seat, MAX_SEATS, MIN_SEATS,
};

use crate::store::StoredGame;
use settler_island_protocol::{
    AwayPolicy, ClockKind, ErrorCode, LobbyDetails, LobbyId, LobbyInfo, LobbySummary, SeatClock,
    SeatOccupant, ServerMessage,
};
use tokio::sync::{mpsc, oneshot};
use tokio::time::{sleep_until, Instant};
use tracing::{error, info, warn};

use crate::config::Config;
use crate::identity::{Player, UserId};
use crate::metrics::{GameInProgress, Metrics};
use crate::outbox::Outbox;
use crate::store::{wants_snapshot, GameId, GameStore, NewGame, SeatPlayer, StoreError};

const COMMAND_QUEUE: usize = 64;
/// How long to wait before retrying a store write that failed.
const STORE_RETRY: std::time::Duration = std::time::Duration::from_secs(1);
/// A side clock lasts a third of the turn limit, but never less than this many seconds.
const MIN_SIDE_SECONDS: u16 = 20;
/// A partner's build turn lasts half the turn limit, but never less than this many seconds.
const MIN_BUILD_TURN_SECONDS: u16 = 30;

pub(crate) type Reply = oneshot::Sender<Result<(), ErrorCode>>;

pub(crate) enum LobbyCommand {
    Join {
        user: Player,
        outbox: Outbox,
        request_id: u32,
        reply: Reply,
    },
    /// Ignored unless `outbox` is the member's current connection, so a replaced connection cannot evict its successor.
    Leave {
        user: UserId,
        outbox: Outbox,
        reply: Option<Reply>,
    },
    /// Refused unless `outbox` is the member's current connection, so a replaced connection cannot act for the seat.
    Request {
        user: UserId,
        outbox: Outbox,
        request_id: u32,
        request: LobbyRequest,
        reply: Reply,
    },
}

pub(crate) enum LobbyRequest {
    AddBot { difficulty: Difficulty },
    RemoveBot { seat: Seat },
    StartGame,
    Act { action: Action },
    GetState,
    GetRecord,
    GameReady,
}

/// Sent to the registry. Only `Starting` is answered; the registry never waits on a lobby, so a lobby may wait on it.
pub(crate) enum LobbyNotice {
    Updated(LobbySummary),
    Closed(LobbyId),
    Joined {
        lobby: LobbyId,
        user: UserId,
    },
    Left {
        lobby: LobbyId,
        user: UserId,
    },
    /// Who holds a seat in the lobby's running game; empty once the game ends.
    Seated {
        lobby: LobbyId,
        users: Vec<UserId>,
    },
    /// Asks to seat `users` in a new game; refused with `LimitReached` when a game cap is reached.
    Starting {
        lobby: LobbyId,
        users: Vec<UserId>,
        reply: Reply,
    },
}

/// Tells the registry that the lobby closed however its task ends, a panic included, so the registry never keeps
/// pointing at a dead task.
struct ClosedNotice {
    lobby: LobbyId,
    notices: mpsc::UnboundedSender<LobbyNotice>,
}

impl Drop for ClosedNotice {
    fn drop(&mut self) {
        info!(lobby = self.lobby.0, "lobby closed");
        // The registry is gone only during shutdown.
        let _ = self.notices.send(LobbyNotice::Closed(self.lobby));
    }
}

#[derive(Debug, Clone)]
pub(crate) struct LobbyHandle {
    sender: mpsc::Sender<LobbyCommand>,
}

impl LobbyHandle {
    /// A closed lobby answers `NotInLobby`.
    pub(crate) async fn call(
        &self,
        command: impl FnOnce(Reply) -> LobbyCommand,
    ) -> Result<(), ErrorCode> {
        let (reply, answer) = oneshot::channel();
        self.sender
            .send(command(reply))
            .await
            .map_err(|_| ErrorCode::NotInLobby)?;
        // A command that slips in while the lobby closes can stay queued, holding its reply, for as long as any handle
        // lives; the closed receiver is what ends the wait.
        let mut answer = answer;
        tokio::select! {
            result = &mut answer => result.map_err(|_| ErrorCode::NotInLobby)?,
            () = self.sender.closed() => match answer.try_recv() {
                // A lobby that replied and then closed has answered.
                Ok(result) => result,
                Err(_) => Err(ErrorCode::NotInLobby),
            },
        }
    }

    /// Fire and forget, for connections that are going away.
    pub(crate) async fn leave(&self, user: UserId, outbox: Outbox) {
        let command = LobbyCommand::Leave {
            user,
            outbox,
            reply: None,
        };
        // A closed lobby has nobody left to leave.
        let _ = self.sender.send(command).await;
    }
}

/// A lobby's number of seats, within the bounds the game supports and the server's `max_seats`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct SeatCount(u8);

impl SeatCount {
    pub(crate) fn new(seats: u8, max_seats: u8) -> Result<SeatCount, ErrorCode> {
        if !(MIN_SEATS..=MAX_SEATS.min(max_seats)).contains(&seats) {
            return Err(ErrorCode::InvalidSeatCount);
        }
        Ok(SeatCount(seats))
    }
}

pub(crate) struct LobbySetup {
    pub id: LobbyId,
    pub name: String,
    pub owner: Player,
    pub outbox: Outbox,
    pub request_id: u32,
    pub has_password: bool,
    pub seats: SeatCount,
    pub points_to_win: u8,
    pub bot_difficulty: Difficulty,
    pub away_policy: AwayPolicy,
    pub turn_seconds: u16,
    pub rules: RuleOptions,
    pub scenario: Scenario,
    pub ruleset: Ruleset,
}

struct Member {
    player: Player,
    outbox: Outbox,
}

/// A seat as the lobby tracks it, keyed by private user ids; clients see it as a `SeatOccupant`.
#[derive(Debug, Clone, PartialEq, Eq)]
enum Occupant {
    Open,
    Human {
        player: Player,
    },
    /// `reserved_for` is the player this bot stands in for until they rejoin.
    Bot {
        difficulty: Difficulty,
        reserved_for: Option<Player>,
    },
    /// Left a running game under `AwayPolicy::WaitForPlayer`.
    Away {
        player: Player,
    },
}

impl Occupant {
    fn public(&self) -> SeatOccupant {
        match self {
            Occupant::Open => SeatOccupant::Open,
            Occupant::Human { player } => SeatOccupant::Human {
                user: player.user.clone(),
            },
            Occupant::Bot {
                difficulty,
                reserved_for,
            } => SeatOccupant::Bot {
                difficulty: *difficulty,
                reserved_for: reserved_for.as_ref().map(|player| player.user.clone()),
            },
            Occupant::Away { player } => SeatOccupant::Away {
                user: player.user.clone(),
            },
        }
    }
}

struct RunningGame {
    id: GameId,
    game: Game,
    record: GameRecord,
    /// Indexed by seat; `Some` where a bot plays.
    bots: Vec<Option<Box<dyn Bot>>>,
    /// The seats humans were dealt, whoever plays them now.
    human_seats: Vec<Seat>,
    /// Human seats whose player left the game on purpose rather than losing the connection; cleared on a rejoin.
    left_for_good: Vec<Seat>,
    /// Set when neither a bot's move nor its fallback was accepted; bots stop instead of retrying forever.
    stalled: bool,
    seed: u64,
    in_progress: GameInProgress,
}

/// A seat's clock; only connected humans in a lobby with a turn limit have one that runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Clock {
    Idle,
    Running {
        kind: ClockKind,
        due: Instant,
    },
    /// Ran out: a stand-in bot plays the seat until the obligation of `kind` is over.
    Expired {
        kind: ClockKind,
    },
}

impl Clock {
    /// The clock after an action: one still timing the same obligation keeps its deadline (or its stand-in), anything
    /// else starts over from `start` for the seat's new obligation, if it has one.
    fn next(
        self,
        obligation: Option<ClockKind>,
        turn_started: bool,
        start: impl Fn(ClockKind) -> Instant,
    ) -> Clock {
        let timing = match self {
            Clock::Running { kind, .. } | Clock::Expired { kind } => Some(kind),
            Clock::Idle => None,
        };
        let restarts_turn = turn_started && obligation == Some(ClockKind::Turn);
        if timing.is_some() && timing == obligation && !restarts_turn {
            return self;
        }
        match obligation {
            Some(kind) => Clock::Running {
                kind,
                due: start(kind),
            },
            None => Clock::Idle,
        }
    }
}

/// What a clock times for `seat` now: its own turn, or a step in another seat's turn (a discard after a 7, a lode
/// choice, a city given to the tide, a displaced watchfire, a tied keeper's deck).
fn obligation(game: &Game, seat: Seat) -> Option<ClockKind> {
    if game.is_finished() {
        return None;
    }
    if game.current_seat() == seat {
        return Some(ClockKind::Turn);
    }
    let side_step = matches!(
        game.phase(),
        Phase::Discard { .. }
            | Phase::ChooseLode { .. }
            | Phase::Flooding { .. }
            | Phase::Displaced { .. }
            | Phase::ChooseProgressDeck { .. }
    );
    (side_step && game.pending_seats().contains(&seat)).then_some(ClockKind::Side)
}

/// A new game's pause until the humans have their board on screen.
struct OpeningWait {
    /// The connected humans that have not reported ready yet.
    pending: Vec<UserId>,
    /// The wait ends here even if someone never reports.
    due: Instant,
}

/// How a running game ends.
enum GameEnd {
    Finished { winner: Seat },
    Abandoned,
}

impl RunningGame {
    /// A human seat has moved, by its player or by the bot standing in while another human was connected.
    /// Every human seat was left on purpose, so only bots would play on.
    fn only_bots_remain(&self) -> bool {
        self.human_seats
            .iter()
            .all(|seat| self.left_for_good.contains(seat))
    }

    fn humans_played(&self) -> bool {
        self.record
            .entries
            .iter()
            .any(|entry| self.human_seats.contains(&entry.seat))
    }
}

struct Lobby<S> {
    id: LobbyId,
    name: String,
    owner: Player,
    has_password: bool,
    seats: Vec<Occupant>,
    points_to_win: u8,
    /// Plays for a player who leaves a running game under `AwayPolicy::BotTakesOver`.
    bot_difficulty: Difficulty,
    away_policy: AwayPolicy,
    members: Vec<Member>,
    game: Option<RunningGame>,
    bot_deadline: Instant,
    /// Until when a bot that offered a trade waits for the humans it asked; `None` without an open offer.
    answers_due: Option<Instant>,
    /// When a running game with no connected human is closed; `None` while a human is connected, or when the grace
    /// is too long for an `Instant`, which means never.
    abandon_at: Option<Instant>,
    /// Set once the game is abandoned in the store; the lobby task then ends.
    abandoned: bool,
    /// Seconds each human turn may take; 0 means no limit.
    turn_seconds: u16,
    rules: RuleOptions,
    scenario: Scenario,
    ruleset: Ruleset,
    /// Indexed by seat while a game runs.
    clocks: Vec<Clock>,
    /// While `Some`, a new game holds its clocks and bots until its humans are ready.
    opening: Option<OpeningWait>,
    store: Arc<S>,
    config: Arc<Config>,
    metrics: Arc<Metrics>,
    notices: mpsc::UnboundedSender<LobbyNotice>,
}

/// Starts the lobby task with the owner seated and returns its handle plus the first summary.
pub(crate) fn spawn<S: GameStore>(
    setup: LobbySetup,
    store: Arc<S>,
    config: Arc<Config>,
    metrics: Arc<Metrics>,
    notices: mpsc::UnboundedSender<LobbyNotice>,
) -> (LobbyHandle, LobbySummary) {
    let request_id = setup.request_id;
    open(setup, store, config, metrics, notices).spawn(Some(request_id))
}

/// A new lobby with the owner in the first seat and the others open.
fn open<S: GameStore>(
    setup: LobbySetup,
    store: Arc<S>,
    config: Arc<Config>,
    metrics: Arc<Metrics>,
    notices: mpsc::UnboundedSender<LobbyNotice>,
) -> Lobby<S> {
    let owner_seat = Occupant::Human {
        player: setup.owner.clone(),
    };
    let open_seats = std::iter::repeat_n(Occupant::Open, usize::from(setup.seats.0) - 1);
    let seats = std::iter::once(owner_seat).chain(open_seats).collect();
    Lobby {
        id: setup.id,
        name: setup.name,
        owner: setup.owner.clone(),
        has_password: setup.has_password,
        seats,
        points_to_win: setup.points_to_win,
        bot_difficulty: setup.bot_difficulty,
        away_policy: setup.away_policy,
        members: vec![Member {
            player: setup.owner,
            outbox: setup.outbox,
        }],
        game: None,
        bot_deadline: Instant::now(),
        answers_due: None,
        abandon_at: None,
        abandoned: false,
        turn_seconds: setup.turn_seconds,
        rules: setup.rules,
        scenario: setup.scenario,
        ruleset: setup.ruleset,
        clocks: Vec::new(),
        opening: None,
        store,
        config,
        metrics,
        notices,
    }
}

/// Recreates the lobby of a game that was running when the server stopped: every human seat is away, under a bot
/// or waiting as the lobby's policy says, and bots only move once a human is back.
pub(crate) fn restore<S: GameStore>(
    stored: &StoredGame,
    game: Game,
    record: GameRecord,
    store: Arc<S>,
    config: Arc<Config>,
    metrics: Arc<Metrics>,
    notices: mpsc::UnboundedSender<LobbyNotice>,
) -> Option<(LobbyHandle, LobbySummary)> {
    let away = stored.game.bot_difficulty;
    let seed = stored.game.settings.seed;
    let mut seats = Vec::with_capacity(stored.game.seats.len());
    let mut bots = Vec::with_capacity(stored.game.seats.len());
    let mut human_seats = Vec::new();
    for (seat, player) in stored.game.seats.iter().enumerate() {
        let occupant = match player {
            SeatPlayer::Human(user) => {
                human_seats.extend(Seat::try_from(seat).ok());
                away_occupant(stored.game.away_policy, away, user.clone())
            }
            SeatPlayer::Bot(difficulty) => Occupant::Bot {
                difficulty: *difficulty,
                reserved_for: None,
            },
        };
        bots.push(stand_in(&occupant, bot_seed(seed, seat)));
        seats.push(occupant);
    }
    let owner = stored.game.seats.iter().find_map(|player| match player {
        SeatPlayer::Human(user) => Some(user.clone()),
        SeatPlayer::Bot(_) => None,
    })?;
    let mut lobby = Lobby {
        id: stored.game.lobby,
        name: stored.game.lobby_name.clone(),
        owner,
        has_password: false,
        seats,
        points_to_win: stored.game.settings.points_to_win,
        bot_difficulty: away,
        away_policy: stored.game.away_policy,
        members: Vec::new(),
        game: Some(RunningGame {
            id: stored.id,
            game,
            record,
            bots,
            human_seats,
            left_for_good: Vec::new(),
            stalled: false,
            seed,
            in_progress: metrics.game_started(),
        }),
        bot_deadline: Instant::now(),
        answers_due: None,
        abandon_at: None,
        abandoned: false,
        turn_seconds: stored.game.turn_seconds,
        rules: stored.game.settings.rules,
        scenario: stored.game.settings.scenario,
        ruleset: stored.game.settings.ruleset,
        clocks: vec![Clock::Idle; stored.game.seats.len()],
        opening: None,
        store,
        config,
        metrics,
        notices,
    };
    // The time nobody was connected before the restart counts toward the deadline.
    let unattended_for = stored.unattended_for.unwrap_or_default();
    lobby.abandon_at =
        Instant::now().checked_add(lobby.abandon_grace().saturating_sub(unattended_for));
    Some(lobby.spawn(None))
}

impl<S: GameStore> Lobby<S> {
    fn spawn(self, request_id: Option<u32>) -> (LobbyHandle, LobbySummary) {
        let summary = self.summary();
        let (sender, receiver) = mpsc::channel(COMMAND_QUEUE);
        tokio::spawn(self.run(receiver, request_id));
        (LobbyHandle { sender }, summary)
    }

    async fn run(mut self, mut commands: mpsc::Receiver<LobbyCommand>, request_id: Option<u32>) {
        info!(lobby = self.id.0, "lobby opened");
        let _closed = ClosedNotice {
            lobby: self.id,
            notices: self.notices.clone(),
        };
        let owner = self.owner.id.clone();
        if request_id.is_some() {
            self.send_state_to(&owner, request_id);
        }
        // A restored game starts without humans; the store keeps the time it was first left alone.
        if self.game_running() && self.members.is_empty() {
            self.save_attendance().await;
        }
        // A running game keeps its lobby open for its players to come back.
        while !self.abandoned && (!self.members.is_empty() || self.game_running()) {
            let bot_move_at = self.bot_move().map(|(_, at)| at);
            let abandon_at = self.abandon_at.filter(|_| self.game_running());
            let clock_due = self.next_clock_due();
            let opening_due = self.opening.as_ref().map(|opening| opening.due);
            tokio::select! {
                command = commands.recv() => {
                    let Some(command) = command else { break };
                    self.handle(command).await;
                }
                () = sleep_until(bot_move_at.unwrap_or_else(Instant::now)), if bot_move_at.is_some() => {
                    self.play_bot().await;
                }
                () = sleep_until(clock_due.unwrap_or_else(Instant::now)), if clock_due.is_some() => {
                    self.expire_clocks().await;
                }
                () = sleep_until(opening_due.unwrap_or_else(Instant::now)), if opening_due.is_some() => {
                    self.end_opening();
                }
                () = sleep_until(abandon_at.unwrap_or_else(Instant::now)), if abandon_at.is_some() => {
                    self.abandon().await;
                }
            }
        }
    }

    async fn handle(&mut self, command: LobbyCommand) {
        let attended_before = !self.members.is_empty();
        self.dispatch(command).await;
        if self.game_running() && attended_before == self.members.is_empty() {
            self.save_attendance().await;
        }
    }

    /// Stores whether a human is connected, so a restart keeps the abandon deadline.
    async fn save_attendance(&mut self) {
        let Some(game) = self.game.as_ref().map(|running| running.id) else {
            return;
        };
        let attended = !self.members.is_empty();
        // Losing this only moves the deadline after a restart; the game itself is unaffected.
        if let Err(error) = self.store.set_attended(game, attended).await {
            warn!(lobby = self.id.0, game = game.0, %error, "storing attendance failed");
        }
    }

    async fn dispatch(&mut self, command: LobbyCommand) {
        match command {
            LobbyCommand::Join {
                user,
                outbox,
                request_id,
                reply,
            } => {
                let result = self.join(user, outbox, request_id);
                // The connection may have closed while waiting.
                let _ = reply.send(result);
            }
            LobbyCommand::Leave {
                user,
                outbox,
                reply,
            } => {
                // Only an explicit leave waits for a reply; a closed connection may come back.
                let for_good = reply.is_some();
                if self.leave(&user, &outbox, for_good) {
                    self.abandon().await;
                }
                if let Some(reply) = reply {
                    // The connection may have closed while waiting.
                    let _ = reply.send(Ok(()));
                }
            }
            LobbyCommand::Request {
                user,
                outbox,
                request_id,
                request,
                reply,
            } => {
                let result = self.request(&user, &outbox, request_id, request).await;
                // The connection may have closed while waiting.
                let _ = reply.send(result);
            }
        }
    }

    fn join(&mut self, user: Player, outbox: Outbox, request_id: u32) -> Result<(), ErrorCode> {
        if let Some(member) = self
            .members
            .iter_mut()
            .find(|member| member.player.id == user.id)
        {
            // The same user on a new connection: the newest connection takes over.
            let displaced = std::mem::replace(&mut member.outbox, outbox);
            displaced.send_and_close(ServerMessage::Error {
                request_id: None,
                code: ErrorCode::TakenOver,
                message: ErrorCode::TakenOver.description(),
            });
            self.abandon_at = None;
            self.note_membership(LobbyNotice::Joined {
                lobby: self.id,
                user: user.id.clone(),
            });
            self.send_state_to(&user.id, Some(request_id));
            self.send_game_started(&user.id, Some(request_id));
            return Ok(());
        }
        let seat = match &self.game {
            Some(_) => self
                .reserved_seat(&user.id)
                .ok_or(ErrorCode::GameAlreadyStarted)?,
            None => self.open_seat().ok_or(ErrorCode::LobbyFull)?,
        };
        self.seats[usize::from(seat)] = Occupant::Human {
            player: user.clone(),
        };
        if let Some(running) = &mut self.game {
            running.bots[usize::from(seat)] = None;
            running.left_for_good.retain(|left| *left != seat);
        }
        let user_id = user.id.clone();
        self.members.push(Member {
            player: user,
            outbox,
        });
        self.abandon_at = None;
        self.note_membership(LobbyNotice::Joined {
            lobby: self.id,
            user: user_id.clone(),
        });
        // A player back in a running game gets a full clock for what is pending on their seat.
        let clocks_changed = self.update_clocks(&[]);
        self.broadcast_state(Some((&user_id, request_id)));
        self.send_game_started(&user_id, Some(request_id));
        if clocks_changed {
            self.broadcast_update(&[], None);
        }
        Ok(())
    }

    /// `true` when the leave was the last human's on purpose, so the game ends rather than going on with only bots.
    fn leave(&mut self, user: &UserId, outbox: &Outbox, for_good: bool) -> bool {
        let Some(index) = self
            .members
            .iter()
            .position(|member| member.player.id == *user && member.outbox.same_connection(outbox))
        else {
            return false;
        };
        let member = self.members.remove(index);
        if self.members.is_empty() {
            self.abandon_at = Instant::now().checked_add(self.abandon_grace());
        }
        self.note_membership(LobbyNotice::Left {
            lobby: self.id,
            user: user.clone(),
        });
        let Some(seat) = self.seat_of(user) else {
            return false;
        };
        let index = usize::from(seat);
        self.seats[index] = match &mut self.game {
            Some(running) => {
                if for_good {
                    running.left_for_good.push(seat);
                }
                let occupant = away_occupant(self.away_policy, self.bot_difficulty, member.player);
                running.bots[index] = stand_in(&occupant, bot_seed(running.seed, index));
                self.bot_deadline = Instant::now() + self.config.bot_delay;
                occupant
            }
            None => Occupant::Open,
        };
        if self.owner.id == *user {
            if let Some(next) = self.first_human() {
                self.owner = next;
            }
        }
        // Once the seat is no longer a connected human's, the player neither holds up the start nor gets a clock.
        self.mark_ready(user);
        // The lobby state tells the others that the seat is no longer a connected human's, so its clock is gone.
        self.update_clocks(&[]);
        if !self.members.is_empty() {
            self.broadcast_state(None);
        }
        self.game_running()
            && self
                .game
                .as_ref()
                .is_some_and(RunningGame::only_bots_remain)
    }

    async fn request(
        &mut self,
        user: &UserId,
        outbox: &Outbox,
        request_id: u32,
        request: LobbyRequest,
    ) -> Result<(), ErrorCode> {
        let current = self
            .member(user)
            .is_some_and(|member| member.outbox.same_connection(outbox));
        let Some(seat) = self.seat_of(user).filter(|_| current) else {
            // A ready that arrives after its sender left or was replaced needs no answer.
            return match request {
                LobbyRequest::GameReady => Ok(()),
                _ => Err(ErrorCode::NotInLobby),
            };
        };
        match request {
            LobbyRequest::AddBot { difficulty } => self.add_bot(user, request_id, difficulty),
            LobbyRequest::RemoveBot { seat } => self.remove_bot(user, request_id, seat),
            LobbyRequest::StartGame => self.start(user, request_id).await,
            LobbyRequest::Act { action } => self.act(seat, request_id, action).await,
            LobbyRequest::GetState => {
                self.send_state_to(user, Some(request_id));
                self.send_game_started(user, Some(request_id));
                Ok(())
            }
            LobbyRequest::GetRecord => self.send_record(seat, user, request_id),
            LobbyRequest::GameReady => {
                self.mark_ready(user);
                Ok(())
            }
        }
    }

    fn check_owner_before_start(&self, user: &UserId) -> Result<(), ErrorCode> {
        if self.owner.id != *user {
            return Err(ErrorCode::NotOwner);
        }
        if self.game.is_some() {
            return Err(ErrorCode::GameAlreadyStarted);
        }
        Ok(())
    }

    fn add_bot(
        &mut self,
        user: &UserId,
        request_id: u32,
        difficulty: Difficulty,
    ) -> Result<(), ErrorCode> {
        self.check_owner_before_start(user)?;
        let seat = self.open_seat().ok_or(ErrorCode::LobbyFull)?;
        self.seats[usize::from(seat)] = Occupant::Bot {
            difficulty,
            reserved_for: None,
        };
        self.broadcast_state(Some((user, request_id)));
        Ok(())
    }

    fn remove_bot(&mut self, user: &UserId, request_id: u32, seat: Seat) -> Result<(), ErrorCode> {
        self.check_owner_before_start(user)?;
        let index = usize::from(seat);
        let Some(Occupant::Bot { .. }) = self.seats.get(index) else {
            return Err(ErrorCode::NotABot);
        };
        self.seats[index] = Occupant::Open;
        self.broadcast_state(Some((user, request_id)));
        Ok(())
    }

    async fn start(&mut self, user: &UserId, request_id: u32) -> Result<(), ErrorCode> {
        self.check_owner_before_start(user)?;
        if self.open_seat().is_some() {
            return Err(ErrorCode::SeatsNotFilled);
        }
        let settings = GameSettings {
            seats: self.seat_count(),
            points_to_win: self.points_to_win,
            seed: self.config.seed.unwrap_or_else(rand::random),
            rules: self.rules,
            scenario: self.scenario,
            ruleset: self.ruleset,
        };
        let game = Game::new(settings.clone()).map_err(|error| ErrorCode::Game { error })?;
        let admission = self.ask_to_start();
        // No answer means the registry is shutting down.
        admission.await.map_err(|_| ErrorCode::Internal)??;
        let new_game = NewGame {
            settings: settings.clone(),
            seats: self
                .seats
                .iter()
                .map(|occupant| seat_player(occupant, self.bot_difficulty))
                .collect(),
            lobby: self.id,
            lobby_name: self.name.clone(),
            bot_difficulty: self.bot_difficulty,
            away_policy: self.away_policy,
            turn_seconds: self.turn_seconds,
        };
        let stored = self.store.create_game(new_game).await;
        let id = stored.inspect_err(|error| {
            error!(lobby = self.id.0, %error, "storing the new game failed");
            // Frees the seats the registry counted for this game.
            self.note_membership(LobbyNotice::Seated {
                lobby: self.id,
                users: Vec::new(),
            });
        });
        let id = id.map_err(|_| ErrorCode::Internal)?;
        let bots = self
            .seats
            .iter()
            .enumerate()
            .map(|(seat, occupant)| stand_in(occupant, bot_seed(settings.seed, seat)))
            .collect();
        let human_seats = (0..)
            .zip(&self.seats)
            .filter(|(_, occupant)| matches!(occupant, Occupant::Human { .. }))
            .map(|(seat, _)| seat)
            .collect();
        self.game = Some(RunningGame {
            id,
            record: GameRecord::new(&game),
            game,
            bots,
            human_seats,
            left_for_good: Vec::new(),
            stalled: false,
            seed: settings.seed,
            in_progress: self.metrics.game_started(),
        });
        self.bot_deadline = Instant::now() + self.config.bot_delay;
        self.clocks = vec![Clock::Idle; self.seats.len()];
        self.opening = self.opening_wait();
        self.update_clocks(&[]);
        info!(lobby = self.id.0, game = id.0, "game started");
        self.broadcast_state(Some((user, request_id)));
        for member in self.member_ids() {
            let echo = (member == *user).then_some(request_id);
            self.send_game_started(&member, echo);
        }
        Ok(())
    }

    /// The wait for every connected human to show the board; none when the server does not wait.
    fn opening_wait(&self) -> Option<OpeningWait> {
        if self.config.ready_wait.is_zero() {
            return None;
        }
        let pending: Vec<UserId> = self
            .seats
            .iter()
            .filter_map(|occupant| match occupant {
                Occupant::Human { player } => Some(player.id.clone()),
                _ => None,
            })
            .collect();
        if pending.is_empty() {
            return None;
        }
        let due = Instant::now().checked_add(self.config.ready_wait)?;
        Some(OpeningWait { pending, due })
    }

    /// `user` no longer holds up the opening wait, which ends once nobody does.
    fn mark_ready(&mut self, user: &UserId) {
        let Some(opening) = self.opening.as_mut() else {
            return;
        };
        opening.pending.retain(|pending| pending != user);
        if opening.pending.is_empty() {
            self.end_opening();
        }
    }

    /// Lets the clocks run and the bots move; the first clocks go out in an update without events.
    fn end_opening(&mut self) {
        if self.opening.take().is_none() {
            return;
        }
        self.bot_deadline = Instant::now() + self.config.bot_delay;
        if self.update_clocks(&[]) {
            self.broadcast_update(&[], None);
        }
    }

    /// Asks the registry to count the members as seated in a new game, within the server's game caps.
    fn ask_to_start(&self) -> oneshot::Receiver<Result<(), ErrorCode>> {
        let (reply, answer) = oneshot::channel();
        self.note_membership(LobbyNotice::Starting {
            lobby: self.id,
            users: self.member_ids(),
            reply,
        });
        answer
    }

    /// How long a running game may go without a connected human. A game no human has moved in was most likely started
    /// only to be left, so it gets the short `unattended_abandon_after`; one that humans played keeps `abandon_after`.
    fn abandon_grace(&self) -> Duration {
        let played = self.game.as_ref().is_some_and(RunningGame::humans_played);
        if played {
            return self.config.abandon_after;
        }
        self.config
            .abandon_after
            .min(self.config.unattended_abandon_after)
    }

    async fn act(&mut self, seat: Seat, request_id: u32, action: Action) -> Result<(), ErrorCode> {
        let running = self.game.as_mut().ok_or(ErrorCode::NoGame)?;
        let events =
            apply_and_store(running, self.store.as_ref(), &self.metrics, seat, action).await?;
        self.bot_deadline = Instant::now() + self.config.bot_delay;
        self.track_trade();
        self.update_clocks(&events);
        self.note_game_end();
        self.broadcast_update(&events, Some((seat, request_id)));
        Ok(())
    }

    /// Starts, keeps or stops every seat's clock after `events`, and takes the stand-in back from a seat whose timed
    /// obligation is over; `true` when a clock changed.
    fn update_clocks(&mut self, events: &[Event]) -> bool {
        let Some(running) = self.game.as_mut() else {
            return false;
        };
        let waiting = self.opening.is_some();
        let turn_started = events.iter().rev().find_map(|event| match event {
            Event::TurnStarted { seat } => Some(*seat),
            _ => None,
        });
        let now = Instant::now();
        let second = self.config.clock_second;
        let build_turn = running.game.is_partner_turn();
        let turn = clock_length(second, self.turn_seconds, ClockKind::Turn, build_turn);
        let side = clock_length(second, self.turn_seconds, ClockKind::Side, build_turn);
        let start = |kind| match kind {
            ClockKind::Turn => now + turn,
            ClockKind::Side => now + side,
        };
        let mut changed = false;
        for ((seat, occupant), clock) in (0..).zip(&self.seats).zip(&mut self.clocks) {
            let timed =
                !waiting && self.turn_seconds > 0 && matches!(occupant, Occupant::Human { .. });
            let obligation = timed.then(|| obligation(&running.game, seat)).flatten();
            let next = clock.next(obligation, turn_started == Some(seat), start);
            if next == *clock {
                continue;
            }
            // Only a seat its human still holds loses the stand-in; one the human left keeps the bot `leave` chose.
            if matches!(clock, Clock::Expired { .. }) && timed {
                running.bots[usize::from(seat)] = None;
            }
            *clock = next;
            changed = true;
        }
        changed
    }

    fn next_clock_due(&self) -> Option<Instant> {
        self.clocks
            .iter()
            .filter_map(|clock| match clock {
                Clock::Running { due, .. } => Some(*due),
                _ => None,
            })
            .min()
    }

    /// Hands every seat whose clock ran out to a stand-in bot and tells everybody; a seat whose turn ran out withdraws
    /// its open trade offer first.
    async fn expire_clocks(&mut self) {
        let now = Instant::now();
        let expired: Vec<(Seat, ClockKind)> = (0..)
            .zip(&self.clocks)
            .filter_map(|(seat, clock)| match clock {
                Clock::Running { kind, due } if *due <= now => Some((seat, *kind)),
                _ => None,
            })
            .collect();
        for (seat, kind) in expired {
            let Some(running) = self.game.as_mut() else {
                return;
            };
            let index = usize::from(seat);
            running.bots[index] = Some(create_bot(
                self.bot_difficulty,
                bot_seed(running.seed, index),
            ));
            self.clocks[index] = Clock::Expired { kind };
            info!(lobby = self.id.0, seat, ?kind, "time ran out");
            for member in &self.members {
                member.outbox.send(ServerMessage::TimeRanOut { seat, kind });
            }
            if kind == ClockKind::Turn {
                self.withdraw_offer(seat).await;
            }
        }
        self.bot_deadline = self.bot_deadline.max(now + self.config.bot_delay);
    }

    /// Cancels the open trade offer of `seat`, if it has one.
    async fn withdraw_offer(&mut self, seat: Seat) {
        let Some(running) = self.game.as_mut() else {
            return;
        };
        let offering = running
            .game
            .phase()
            .trade_offer()
            .is_some_and(|offer| offer.offerer == seat);
        if !offering {
            return;
        }
        let store = self.store.as_ref();
        match apply_and_store(running, store, &self.metrics, seat, Action::CancelTrade).await {
            Ok(events) => {
                self.track_trade();
                self.update_clocks(&events);
                self.broadcast_update(&events, None);
            }
            // The stand-in deals with the offer instead.
            Err(code) => warn!(
                lobby = self.id.0,
                seat,
                ?code,
                "withdrawing the offer failed"
            ),
        }
    }

    /// Time left on every running clock.
    fn seat_clocks(&self) -> Vec<SeatClock> {
        let now = Instant::now();
        (0..)
            .zip(&self.clocks)
            .filter_map(|(seat, clock)| match clock {
                Clock::Running { kind, due } => Some(SeatClock {
                    seat,
                    remaining_ms: u32::try_from(due.saturating_duration_since(now).as_millis())
                        .unwrap_or(u32::MAX),
                    kind: *kind,
                }),
                _ => None,
            })
            .collect()
    }

    /// The bot seat to move next and when. Bots wait while no human is connected, so a restored or abandoned game
    /// does not play itself out, during the opening wait, and while the game waits for an away player; a bot that offered a trade waits for
    /// the connected humans it asked, up to `answers_due`.
    fn bot_move(&self) -> Option<(Seat, Instant)> {
        if self.members.is_empty() || self.opening.is_some() {
            return None;
        }
        let running = self.game.as_ref().filter(|running| !running.stalled)?;
        if self.waits_for_away_player(running) {
            return None;
        }
        let seat = running.game.pending_seats().into_iter().find(|seat| {
            running.bots[usize::from(*seat)].is_some() || self.skips_build_turn(running, *seat)
        })?;
        let offering = running
            .game
            .phase()
            .trade_offer()
            .is_some_and(|offer| offer.offerer == seat);
        let at = match self.answers_due {
            Some(due) if offering && self.human_answer_pending(running) => {
                due.max(self.bot_deadline)
            }
            _ => self.bot_deadline,
        };
        Some((seat, at))
    }

    /// An away seat is pending and the game cannot go on without it; one merely asked in another seat's trade offer
    /// does not hold the game up, as the offerer may close the trade without that answer.
    fn waits_for_away_player(&self, running: &RunningGame) -> bool {
        let offerer = running
            .game
            .phase()
            .trade_offer()
            .map(|offer| offer.offerer);
        running.game.pending_seats().into_iter().any(|seat| {
            let away = matches!(
                self.seats.get(usize::from(seat)),
                Some(Occupant::Away { .. })
            );
            away && !self.skips_build_turn(running, seat)
                && offerer.is_none_or(|offerer| offerer == seat)
        })
    }

    /// An away partner under `WaitForPlayer` is not waited for: the build turn is optional and the game waits for the
    /// player's own turn anyway, so the build turn is skipped after the bot delay.
    fn skips_build_turn(&self, running: &RunningGame, seat: Seat) -> bool {
        let away = matches!(
            self.seats.get(usize::from(seat)),
            Some(Occupant::Away { .. })
        );
        away && running.game.is_partner_turn() && running.game.current_seat() == seat
    }

    /// A connected human asked in the open trade who has not answered yet; away players cannot answer.
    fn human_answer_pending(&self, running: &RunningGame) -> bool {
        let Some(offer) = running.game.phase().trade_offer() else {
            return false;
        };
        (0..).zip(&self.seats).any(|(seat, occupant)| {
            matches!(occupant, Occupant::Human { .. }) && offer.awaits_answer_from(seat)
        })
    }

    /// Starts the answer window when a trade opens and ends it when the trade closes.
    fn track_trade(&mut self) {
        let open = self
            .game
            .as_ref()
            .is_some_and(|running| running.game.phase().trade_offer().is_some());
        self.answers_due = open.then(|| {
            self.answers_due
                .unwrap_or_else(|| Instant::now() + self.config.trade_answer_time)
        });
    }

    /// Closes the game in the store; `false` when that failed and the lobby must stay open for a retry.
    async fn abandon(&mut self) -> bool {
        let Some(running) = self
            .game
            .as_mut()
            .filter(|running| !running.game.is_finished())
        else {
            return true;
        };
        let game = running.id;
        if let Err(error) = end_game(running, self.store.as_ref(), GameEnd::Abandoned).await {
            error!(lobby = self.id.0, game = game.0, %error, "abandoning the game failed, retrying");
            self.abandon_at = Some(Instant::now() + STORE_RETRY);
            return false;
        }
        info!(lobby = self.id.0, game = game.0, "game abandoned");
        self.abandoned = true;
        true
    }

    async fn play_bot(&mut self) {
        let Some((seat, _)) = self.bot_move() else {
            return;
        };
        let skipping = self
            .game
            .as_ref()
            .is_some_and(|running| self.skips_build_turn(running, seat));
        let difficulty = self.bot_difficulty;
        let Some(running) = self.game.as_mut() else {
            return;
        };
        let index = usize::from(seat);
        let view = running.game.view(Some(seat));
        let legal = running.game.legal_actions(seat);
        if legal.is_empty() {
            error!(lobby = self.id.0, seat, "bot has no legal action");
            running.stalled = true;
            return;
        }
        let action = match running.bots[index].as_mut() {
            Some(bot) => bot.choose(&view, &legal),
            None if skipping && legal.contains(&Action::EndTurn) => Action::EndTurn,
            // The player left in the middle of a step that must end first, such as the robber move of a knight.
            None if skipping => {
                create_bot(difficulty, bot_seed(running.seed, index)).choose(&view, &legal)
            }
            None => return,
        };
        let store = self.store.as_ref();
        match apply_bot_choice(running, store, &self.metrics, seat, action, &legal).await {
            Ok(events) => {
                self.metrics.bot_actions.inc();
                self.bot_deadline = Instant::now() + self.config.bot_delay;
                self.track_trade();
                self.update_clocks(&events);
                self.note_game_end();
                self.broadcast_update(&events, None);
            }
            Err(ErrorCode::Internal) => self.bot_deadline = Instant::now() + STORE_RETRY,
            Err(code) => {
                error!(
                    lobby = self.id.0,
                    seat,
                    ?code,
                    "bot move and its fallback rejected, bots stop"
                );
                running.stalled = true;
            }
        }
    }

    fn send_record(&self, seat: Seat, user: &UserId, request_id: u32) -> Result<(), ErrorCode> {
        let running = self.game.as_ref().ok_or(ErrorCode::NoGame)?;
        let mut record = running.record.clone();
        if !running.game.is_finished() {
            record.entries = record
                .entries
                .iter()
                .map(|entry| entry.visible_to(Some(seat)))
                .collect();
        }
        if let Some(member) = self.member(user) {
            member
                .outbox
                .send(ServerMessage::Record { request_id, record });
        }
        Ok(())
    }

    fn broadcast_update(&self, events: &[Event], cause: Option<(Seat, u32)>) {
        let Some(running) = &self.game else {
            return;
        };
        let clocks = self.seat_clocks();
        for member in &self.members {
            let Some(seat) = self.seat_of(&member.player.id) else {
                continue;
            };
            let request_id = cause
                .filter(|(cause_seat, _)| *cause_seat == seat)
                .map(|(_, request_id)| request_id);
            member.outbox.send(ServerMessage::GameUpdate {
                request_id,
                events: events
                    .iter()
                    .map(|event| event.visible_to(Some(seat)))
                    .collect(),
                view: running.game.view(Some(seat)),
                legal_actions: running.game.legal_actions(seat),
                clocks: clocks.clone(),
            });
        }
    }

    /// Sends the lobby to every member, echoing the request id to its sender, and tells the registry.
    fn broadcast_state(&self, cause: Option<(&UserId, u32)>) {
        for member in &self.members {
            let echo = cause
                .filter(|(requester, _)| **requester == member.player.id)
                .map(|(_, request_id)| request_id);
            member.outbox.send(ServerMessage::LobbyState {
                request_id: echo,
                lobby: self.details(),
            });
        }
        // The registry is gone only during shutdown.
        let _ = self.notices.send(LobbyNotice::Updated(self.summary()));
    }

    fn send_state_to(&self, user: &UserId, request_id: Option<u32>) {
        if let Some(member) = self.member(user) {
            member.outbox.send(ServerMessage::LobbyState {
                request_id,
                lobby: self.details(),
            });
        }
    }

    fn send_game_started(&self, user: &UserId, request_id: Option<u32>) {
        let (Some(running), Some(member), Some(seat)) =
            (&self.game, self.member(user), self.seat_of(user))
        else {
            return;
        };
        member.outbox.send(ServerMessage::GameStarted {
            request_id,
            seat,
            view: running.game.view(Some(seat)),
            legal_actions: running.game.legal_actions(seat),
            clocks: self.seat_clocks(),
        });
    }

    fn game_running(&self) -> bool {
        self.game
            .as_ref()
            .is_some_and(|running| !running.game.is_finished())
    }

    /// Tells the registry that nobody holds a seat any more once the game has ended.
    fn note_game_end(&self) {
        if self.game.is_some() && !self.game_running() {
            self.note_membership(LobbyNotice::Seated {
                lobby: self.id,
                users: Vec::new(),
            });
        }
    }

    fn note_membership(&self, notice: LobbyNotice) {
        // The registry is gone only during shutdown.
        let _ = self.notices.send(notice);
    }

    fn member_ids(&self) -> Vec<UserId> {
        self.members
            .iter()
            .map(|member| member.player.id.clone())
            .collect()
    }

    fn member(&self, user: &UserId) -> Option<&Member> {
        self.members.iter().find(|member| member.player.id == *user)
    }

    fn seat_of(&self, user: &UserId) -> Option<Seat> {
        self.find_seat(
            |occupant| matches!(occupant, Occupant::Human { player: seated } if seated.id == *user),
        )
    }

    /// The seat a player who left the running game comes back to.
    fn reserved_seat(&self, user: &UserId) -> Option<Seat> {
        self.find_seat(|occupant| match occupant {
            Occupant::Bot {
                reserved_for: Some(reserved),
                ..
            }
            | Occupant::Away { player: reserved } => reserved.id == *user,
            _ => false,
        })
    }

    fn open_seat(&self) -> Option<Seat> {
        self.find_seat(|occupant| *occupant == Occupant::Open)
    }

    fn find_seat(&self, wanted: impl Fn(&Occupant) -> bool) -> Option<Seat> {
        let index = self.seats.iter().position(wanted)?;
        Seat::try_from(index).ok()
    }

    /// The seats were built from a `SeatCount`, so they always fit.
    fn seat_count(&self) -> u8 {
        u8::try_from(self.seats.len()).unwrap_or(MAX_SEATS)
    }

    fn first_human(&self) -> Option<Player> {
        self.seats.iter().find_map(|occupant| match occupant {
            Occupant::Human { player } => Some(player.clone()),
            _ => None,
        })
    }

    fn info(&self) -> LobbyInfo {
        LobbyInfo {
            id: self.id,
            name: self.name.clone(),
            owner: self.owner.user.clone(),
            has_password: self.has_password,
            started: self.game.is_some(),
            points_to_win: self.points_to_win,
            bot_difficulty: self.bot_difficulty,
            away_policy: self.away_policy,
            turn_seconds: self.turn_seconds,
            rules: self.rules,
            scenario: self.scenario,
            ruleset: self.ruleset,
        }
    }

    fn details(&self) -> LobbyDetails {
        LobbyDetails {
            info: self.info(),
            seats: self.seats.iter().map(Occupant::public).collect(),
        }
    }

    fn summary(&self) -> LobbySummary {
        let count = |wanted: fn(&Occupant) -> bool| {
            let found = self
                .seats
                .iter()
                .filter(|occupant| wanted(occupant))
                .count();
            u8::try_from(found).unwrap_or(MAX_SEATS)
        };
        LobbySummary {
            info: self.info(),
            seats: self.seat_count(),
            open_seats: count(|occupant| *occupant == Occupant::Open),
            bots: count(|occupant| matches!(occupant, Occupant::Bot { .. })),
        }
    }
}

/// Validates on a copy, stores the action, then commits, so a store failure leaves the game unchanged.
async fn apply_and_store<S: GameStore>(
    running: &mut RunningGame,
    store: &S,
    metrics: &Metrics,
    seat: Seat,
    action: Action,
) -> Result<Vec<Event>, ErrorCode> {
    let mut next = running.game.clone();
    let events = next
        .apply(seat, action.clone())
        .map_err(|error| ErrorCode::Game { error })?;
    let index = running.record.entries.len() as u32;
    let snapshot = wants_snapshot(index).then(|| next.clone());
    let entry = RecordEntry {
        index,
        seat,
        action: Some(action),
        events: events.clone(),
    };
    store
        .append_action(running.id, entry.clone(), snapshot)
        .await
        .map_err(|error| {
            error!(game = running.id.0, %error, "storing an action failed");
            ErrorCode::Internal
        })?;
    metrics.actions_applied.inc();
    running.game = next;
    running.record.push_entry(entry);
    if let Some(winner) = running.game.winner() {
        info!(game = running.id.0, winner, "game finished");
        if let Err(error) = end_game(running, store, GameEnd::Finished { winner }).await {
            error!(game = running.id.0, %error, "marking the game finished failed");
        }
    }
    Ok(events)
}

/// Applies a bot's choice; one the game rejects is replaced by ending the turn, or else the first legal action, so a
/// bot's mistake does not stall the game.
async fn apply_bot_choice<S: GameStore>(
    running: &mut RunningGame,
    store: &S,
    metrics: &Metrics,
    seat: Seat,
    action: Action,
    legal: &[Action],
) -> Result<Vec<Event>, ErrorCode> {
    let error = match apply_and_store(running, store, metrics, seat, action).await {
        Err(ErrorCode::Game { error }) => error,
        result => return result,
    };
    warn!(
        game = running.id.0,
        seat,
        ?error,
        "bot move rejected, falling back"
    );
    let fallback = legal
        .iter()
        .find(|candidate| **candidate == Action::EndTurn)
        .or_else(|| legal.first())
        .cloned()
        .ok_or(ErrorCode::Game { error })?;
    apply_and_store(running, store, metrics, seat, fallback).await
}

/// The one way a running game ends: stores the end and stops counting the game as running, at most once. A finished
/// game stops counting even when the store fails; an abandoned one only once the store has it, as the lobby retries.
async fn end_game<S: GameStore>(
    running: &mut RunningGame,
    store: &S,
    end: GameEnd,
) -> Result<(), StoreError> {
    match end {
        GameEnd::Finished { winner } => {
            running.in_progress.end();
            store.finish(running.id, winner).await
        }
        GameEnd::Abandoned => {
            store.abandon(running.id).await?;
            running.in_progress.end();
            Ok(())
        }
    }
}

/// The seat of a human who is away from a running game, as the lobby's policy says.
fn away_occupant(policy: AwayPolicy, difficulty: Difficulty, user: Player) -> Occupant {
    match policy {
        AwayPolicy::BotTakesOver => Occupant::Bot {
            difficulty,
            reserved_for: Some(user),
        },
        AwayPolicy::WaitForPlayer => Occupant::Away { player: user },
    }
}

/// How long a clock of `kind` runs in a lobby with `turn_seconds`, counted in `second`s; `build_turn` while a partner
/// plays its build turn.
fn clock_length(
    second: Duration,
    turn_seconds: u16,
    kind: ClockKind,
    build_turn: bool,
) -> Duration {
    let seconds = match kind {
        ClockKind::Turn if build_turn => (turn_seconds / 2).max(MIN_BUILD_TURN_SECONDS),
        ClockKind::Turn => turn_seconds,
        ClockKind::Side => (turn_seconds / 3).max(MIN_SIDE_SECONDS),
    };
    second.saturating_mul(u32::from(seconds))
}

/// The bot that plays the seat, where a bot does.
fn stand_in(occupant: &Occupant, seed: u64) -> Option<Box<dyn Bot>> {
    match occupant {
        Occupant::Bot { difficulty, .. } => Some(create_bot(*difficulty, seed)),
        _ => None,
    }
}

fn seat_player(occupant: &Occupant, fallback: Difficulty) -> SeatPlayer {
    match occupant {
        Occupant::Human { player } | Occupant::Away { player } => SeatPlayer::Human(player.clone()),
        Occupant::Bot { difficulty, .. } => SeatPlayer::Bot(*difficulty),
        // Start requires every seat filled.
        Occupant::Open => SeatPlayer::Bot(fallback),
    }
}

#[cfg(test)]
mod tests {
    #[tokio::test]
    async fn a_call_ends_when_the_lobby_closes_with_its_command_still_queued() {
        let (sender, mut commands) = mpsc::channel(4);
        let handle = super::LobbyHandle { sender };
        let (outbox, _) = Outbox::channel(Arc::new(Notify::new()));
        let call = tokio::spawn(async move {
            handle
                .call(|reply| super::LobbyCommand::Leave {
                    user: UserId("ada".to_string()),
                    outbox,
                    reply: Some(reply),
                })
                .await
        });
        // Holding the command keeps its reply alive, as a command stranded in a closed channel does.
        let stranded = commands.recv().await.unwrap();
        drop(commands);

        let result = tokio::time::timeout(Duration::from_secs(2), call)
            .await
            .expect("the call hung on a closed lobby")
            .unwrap();

        assert_eq!(result, Err(ErrorCode::NotInLobby));
        drop(stranded);
    }

    use std::sync::Arc;
    use std::time::Duration;

    use settler_island_bot::{create_bot, Bot, Difficulty};
    use settler_island_game::{
        Action, CommodityCounts, Game, GameSettings, Phase, PlayerView, Resource, ResourceCounts,
        RuleOptions, Ruleset, Scenario, Seat,
    };
    use settler_island_protocol::{
        AwayPolicy, ClockKind, ErrorCode, LobbyId, PublicId, User, UserKind,
    };
    use tokio::sync::{mpsc, Notify};
    use tokio::time::Instant;

    use super::{
        obligation, open, Clock, Lobby, LobbyNotice, LobbyRequest, LobbySetup, Member, Occupant,
        SeatCount,
    };
    use crate::config::{Config, SessionSecret};
    use crate::identity::{Player, UserId};
    use crate::metrics::Metrics;
    use crate::outbox::Outbox;
    use crate::store::MemoryStore;

    /// Always asks for something the game never accepts from it.
    struct IllegalBot;

    impl Bot for IllegalBot {
        fn choose(&mut self, _view: &PlayerView, _legal: &[Action]) -> Action {
            Action::Discard {
                resources: ResourceCounts::default(),
                commodities: CommodityCounts::EMPTY,
            }
        }
    }

    fn config() -> Config {
        let mut config = Config::new(Some(
            SessionSecret::new((0..64).collect::<Vec<u8>>()).unwrap(),
        ));
        config.seed = Some(5);
        // These tests drive the lobby by hand from its first move; the opening wait has its own integration tests.
        config.ready_wait = Duration::ZERO;
        config
    }

    async fn started_lobby(metrics: Arc<Metrics>, config: Config) -> Lobby<MemoryStore> {
        let owner = Player {
            id: UserId("ada".to_string()),
            user: User {
                id: PublicId("public-ada".to_string()),
                name: "Ada".to_string(),
                kind: UserKind::Guest,
            },
        };
        let (outbox, _) = Outbox::channel(Arc::new(Notify::new()));
        let (notices, mut registry) = mpsc::unbounded_channel();
        // Stands in for the registry, which admits every start.
        tokio::spawn(async move {
            while let Some(notice) = registry.recv().await {
                if let LobbyNotice::Starting { reply, .. } = notice {
                    let _ = reply.send(Ok(()));
                }
            }
        });
        let setup = LobbySetup {
            id: LobbyId(1),
            name: "Table".to_string(),
            owner: owner.clone(),
            outbox,
            request_id: 1,
            has_password: false,
            seats: SeatCount::new(3, settler_island_game::MAX_SEATS).unwrap(),
            points_to_win: 10,
            bot_difficulty: Difficulty::Random,
            away_policy: AwayPolicy::BotTakesOver,
            turn_seconds: 0,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        };
        let store = Arc::new(MemoryStore::default());
        let mut lobby = open(setup, store, Arc::new(config), metrics, notices);
        for _ in 0..2 {
            lobby.add_bot(&owner.id, 1, Difficulty::Random).unwrap();
        }
        lobby.start(&owner.id, 1).await.unwrap();
        lobby
    }

    fn running_games(metrics: &Metrics) -> String {
        let text = metrics.render().unwrap();
        let line = text
            .lines()
            .find(|line| line.starts_with("settler_running_games "));
        line.unwrap().to_string()
    }

    #[tokio::test]
    async fn a_rejected_bot_move_falls_back_instead_of_stalling_the_game() {
        let mut lobby = started_lobby(Arc::new(Metrics::new().unwrap()), config()).await;
        let running = lobby.game.as_mut().unwrap();
        running.bots = (0..3)
            .map(|_| Some(Box::new(IllegalBot) as Box<dyn Bot>))
            .collect();
        let moves = 40;
        for _ in 0..moves {
            lobby.play_bot().await;
        }
        let running = lobby.game.as_ref().unwrap();
        assert!(!running.stalled);
        assert_eq!(running.record.entries.len(), moves);
    }

    #[tokio::test]
    async fn an_abandoned_game_is_counted_down_once_when_its_lobby_closes() {
        let metrics = Arc::new(Metrics::new().unwrap());
        let mut lobby = started_lobby(metrics.clone(), config()).await;
        assert_eq!(running_games(&metrics), "settler_running_games 1");
        assert!(lobby.abandon().await);
        drop(lobby);
        assert_eq!(running_games(&metrics), "settler_running_games 0");
    }

    #[tokio::test]
    async fn a_grace_too_long_for_an_instant_never_comes_instead_of_panicking() {
        let config = Config {
            abandon_after: Duration::MAX,
            unattended_abandon_after: Duration::MAX,
            ..config()
        };
        let mut lobby = started_lobby(Arc::new(Metrics::new().unwrap()), config).await;
        let member = &lobby.members[0];
        let (owner, outbox) = (member.player.id.clone(), member.outbox.clone());

        lobby.leave(&owner, &outbox, false);

        assert!(lobby.members.is_empty());
        assert_eq!(lobby.abandon_at, None);
    }

    /// The lobby handles one command at a time, so a request the replaced connection had already sent arrives after
    /// the takeover and must be refused there, whatever its read loop did.
    #[tokio::test]
    async fn a_request_from_a_replaced_connection_is_refused() {
        let mut lobby = started_lobby(Arc::new(Metrics::new().unwrap()), config()).await;
        let member = &lobby.members[0];
        let (owner, replaced) = (member.player.clone(), member.outbox.clone());
        let (successor, _) = Outbox::channel(Arc::new(Notify::new()));
        lobby.join(owner.clone(), successor.clone(), 2).unwrap();
        let action = lobby.game.as_ref().unwrap().game.legal_actions(0)[0].clone();

        let late = LobbyRequest::Act {
            action: action.clone(),
        };
        let refused = lobby.request(&owner.id, &replaced, 3, late).await;

        assert_eq!(refused, Err(ErrorCode::NotInLobby));
        assert!(lobby.game.as_ref().unwrap().record.entries.is_empty());
        let current = lobby
            .request(&owner.id, &successor, 4, LobbyRequest::Act { action })
            .await;
        assert_eq!(current, Ok(()));
    }

    /// A card `seat` holds while it is in its main turn.
    fn card_to_offer(lobby: &Lobby<MemoryStore>, seat: Seat) -> Option<Resource> {
        let game = &lobby.game.as_ref()?.game;
        if *game.phase() != Phase::Main || game.current_seat() != seat {
            return None;
        }
        let hand = game.view(Some(seat)).own?.hand;
        Resource::ALL
            .into_iter()
            .find(|resource| hand.get(*resource) > 0)
    }

    /// A started `WaitForPlayer` lobby whose bots (one standing in for Ada on seat 0) played until `seat` has its main
    /// turn with a card in hand; returns that card.
    async fn lobby_where_seat_can_offer(seat: Seat) -> (Lobby<MemoryStore>, Resource) {
        let mut lobby = started_lobby(Arc::new(Metrics::new().unwrap()), config()).await;
        lobby.away_policy = AwayPolicy::WaitForPlayer;
        lobby.game.as_mut().unwrap().bots[0] = Some(create_bot(Difficulty::Random, 1));
        for _ in 0..2000 {
            if let Some(card) = card_to_offer(&lobby, seat) {
                return (lobby, card);
            }
            lobby.play_bot().await;
        }
        panic!("seat {seat} never had a main turn with cards");
    }

    /// Ada leaves seat 0 while Bob stays connected, so only the away seat can hold the bots back.
    fn ada_leaves_while_bob_stays(lobby: &mut Lobby<MemoryStore>) {
        let member = &lobby.members[0];
        let (owner, outbox) = (member.player.id.clone(), member.outbox.clone());
        lobby.leave(&owner, &outbox, false);
        assert!(matches!(lobby.seats[0], Occupant::Away { .. }));
        let (bob_outbox, _) = Outbox::channel(Arc::new(Notify::new()));
        let bob = Player {
            id: UserId("bob".to_string()),
            user: User {
                id: PublicId("public-bob".to_string()),
                name: "Bob".to_string(),
                kind: UserKind::Guest,
            },
        };
        lobby.members.push(Member {
            player: bob,
            outbox: bob_outbox,
        });
    }

    fn offer_one(give: Resource, to: Option<Seat>) -> Action {
        let receive = Resource::ALL
            .into_iter()
            .find(|resource| *resource != give)
            .unwrap();
        let mut gives = ResourceCounts::default();
        gives.set(give, 1);
        let mut receives = ResourceCounts::default();
        receives.set(receive, 1);
        Action::OfferTrade {
            give: gives,
            receive: receives,
            to,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        }
    }

    #[tokio::test]
    async fn an_away_player_asked_in_a_bot_trade_neither_holds_up_nor_delays_the_offerer() {
        let (mut lobby, card) = lobby_where_seat_can_offer(1).await;
        ada_leaves_while_bob_stays(&mut lobby);
        let offer = offer_one(card, Some(0));
        lobby.game.as_mut().unwrap().game.apply(1, offer).unwrap();
        lobby.answers_due = Some(Instant::now() + Duration::from_secs(3600));

        assert_eq!(lobby.bot_move(), Some((1, lobby.bot_deadline)));
    }

    #[tokio::test]
    async fn bots_asked_in_the_trade_of_an_away_player_wait_for_them() {
        let (mut lobby, card) = lobby_where_seat_can_offer(0).await;
        let offer = offer_one(card, None);
        lobby.game.as_mut().unwrap().game.apply(0, offer).unwrap();
        ada_leaves_while_bob_stays(&mut lobby);

        assert_eq!(lobby.bot_move(), None);
    }

    /// Rolls whenever it may and otherwise ends the turn, so hands grow until a 7 makes someone discard.
    struct Hoarder;

    impl Bot for Hoarder {
        fn choose(&mut self, _view: &PlayerView, legal: &[Action]) -> Action {
            [Action::RollDice, Action::EndTurn]
                .into_iter()
                .find(|action| legal.contains(action))
                .unwrap_or_else(|| legal[0].clone())
        }
    }

    #[test]
    fn a_lode_choice_is_timed_on_the_side_clock_for_each_seat_that_owes_one() {
        let game = Game::new(GameSettings {
            seats: 3,
            points_to_win: 13,
            seed: 1,
            rules: RuleOptions::default(),
            scenario: Scenario::OuterReefs,
            ruleset: Ruleset::Classic,
        })
        .unwrap();
        let mut stored = serde_json::to_value(&game).unwrap();
        stored["phase"] = serde_json::json!({
            "type": "ChooseLode",
            "owed": [{ "seat": 2, "cards": 2 }],
        });
        let game: Game = serde_json::from_value(stored).unwrap();

        assert_eq!(obligation(&game, 0), Some(ClockKind::Turn));
        assert_eq!(obligation(&game, 1), None);
        assert_eq!(obligation(&game, 2), Some(ClockKind::Side));
    }

    #[test]
    fn a_flooded_city_and_a_displaced_watchfire_are_timed_on_the_side_clock() {
        let game = Game::new(GameSettings {
            seats: 4,
            points_to_win: 13,
            seed: 1,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::TideAndWatchfires,
        })
        .unwrap();
        let with_phase = |phase: serde_json::Value| {
            let mut stored = serde_json::to_value(&game).unwrap();
            stored["phase"] = phase;
            serde_json::from_value::<Game>(stored).unwrap()
        };
        let flooding = with_phase(serde_json::json!({
            "type": "Flooding",
            "owed": [0, 2],
            "total": 8,
        }));
        let displaced = with_phase(serde_json::json!({
            "type": "Displaced",
            "seat": 3,
            "watchfire": { "seat": 3, "rank": 1, "lit": true, "ready": true },
            "from": 4,
            "resume": "Main",
        }));

        assert_eq!(obligation(&flooding, 0), Some(ClockKind::Turn));
        assert_eq!(obligation(&flooding, 1), None);
        assert_eq!(obligation(&flooding, 2), Some(ClockKind::Side));
        assert_eq!(obligation(&displaced, 3), Some(ClockKind::Side));
        assert_eq!(obligation(&displaced, 1), None);
    }

    /// Seat 0 (Ada) owes a discard after another seat rolled a 7.
    fn ada_owes_a_discard(lobby: &Lobby<MemoryStore>) -> bool {
        let game = &lobby.game.as_ref().unwrap().game;
        game.current_seat() != 0 && game.phase().owed_discard(0).is_some()
    }

    #[tokio::test]
    async fn a_discard_left_alone_is_made_by_a_stand_in_once_the_side_clock_runs_out() {
        let config = Config {
            clock_second: Duration::from_millis(1),
            ..config()
        };
        let mut lobby = started_lobby(Arc::new(Metrics::new().unwrap()), config).await;
        lobby.turn_seconds = 90;
        lobby.game.as_mut().unwrap().bots = (0..3)
            .map(|_| Some(Box::new(Hoarder) as Box<dyn Bot>))
            .collect();
        for _ in 0..5000 {
            if ada_owes_a_discard(&lobby) {
                break;
            }
            lobby.play_bot().await;
        }
        assert!(
            ada_owes_a_discard(&lobby),
            "no 7 caught Ada with a full hand"
        );
        lobby.game.as_mut().unwrap().bots[0] = None;

        // A third of 90 s, at a millisecond per second.
        let Clock::Running { kind, due } = lobby.clocks[0] else {
            panic!("expected a running clock, got {:?}", lobby.clocks[0]);
        };
        assert_eq!(kind, ClockKind::Side);
        let left = due.saturating_duration_since(Instant::now());
        assert!(left <= Duration::from_millis(30), "{left:?} left");
        tokio::time::sleep_until(due).await;
        lobby.expire_clocks().await;
        assert_eq!(
            lobby.clocks[0],
            Clock::Expired {
                kind: ClockKind::Side
            }
        );

        for _ in 0..10 {
            if !ada_owes_a_discard(&lobby) {
                break;
            }
            lobby.play_bot().await;
        }
        let running = lobby.game.as_ref().unwrap();
        assert!(!ada_owes_a_discard(&lobby));
        assert!(
            running.bots[0].is_none(),
            "the stand-in made one discard only"
        );
        assert_eq!(lobby.clocks[0], Clock::Idle);
        let last_of_ada = running
            .record
            .entries
            .iter()
            .rev()
            .find(|entry| entry.seat == 0);
        assert!(matches!(
            last_of_ada.and_then(|entry| entry.action.as_ref()),
            Some(Action::Discard { .. })
        ));
    }
}
