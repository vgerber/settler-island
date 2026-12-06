use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use settler_island_protocol::{Seat, ServerMessage};
use tokio::sync::Notify;
use tracing::{debug, error, warn};

/// Queued messages per connection before superseded snapshots are dropped, and again after that before the client
/// counts as stuck; bounds the per-message overhead of many small notices, which the byte caps barely see.
pub(crate) const OUTBOX_CAPACITY: usize = 1024;

/// Serialized bytes queued or being written per connection before superseded snapshots are dropped; one state message
/// is up to about 15 KB, so a reading client never comes close.
pub(crate) const OUTBOX_BUDGET_BYTES: usize = 256 * 1024;

/// Bytes still queued after dropping superseded snapshots before the client counts as stuck: what is left are answers
/// to its own requests and notices it must not miss, so only a client that keeps asking and never reads gets here.
pub(crate) const OUTBOX_HARD_CAP_BYTES: usize = 1024 * 1024;

/// What a newer message of the same kind makes obsolete.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    /// Must arrive, in order: errors, records, answers to `GetState`, clock notices.
    Ordered,
    /// A lobby broadcast; the newest one holds everything the older ones said.
    Lobby,
    /// A game update or broadcast start; the newest view replaces the older ones, `request_id` is the echo it carries.
    Game { request_id: Option<u32> },
}

#[derive(Debug)]
struct Queued {
    text: String,
    kind: Kind,
}

#[derive(Debug, Default)]
struct Queue {
    messages: VecDeque<Queued>,
    /// Bytes queued or being written.
    bytes: usize,
    /// The seat of the latest `GameStarted`, which turns the newest update into a resync.
    seat: Option<Seat>,
    /// Every `Outbox` clone is gone: the writer ends once the queue is empty.
    closed: bool,
}

#[derive(Debug)]
struct Shared {
    queue: Mutex<Queue>,
    /// Wakes the writer for a new message or the close.
    ready: Notify,
    kick: Arc<Notify>,
    /// Set when the client was disconnected for falling behind; its queue is not worth flushing.
    stalled: Arc<AtomicBool>,
}

impl Shared {
    fn lock(&self) -> MutexGuard<'_, Queue> {
        // No code panics while holding the lock; a poisoned queue is still consistent.
        self.queue.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Held by every `Outbox` clone; the last one dropped closes the queue.
#[derive(Debug)]
struct SenderToken(Arc<Shared>);

impl Drop for SenderToken {
    fn drop(&mut self) {
        self.0.lock().closed = true;
        self.0.ready.notify_one();
    }
}

/// The sending half of one connection's writer task.
#[derive(Debug, Clone)]
pub(crate) struct Outbox {
    shared: Arc<Shared>,
    /// Never read: dropping the last clone is what closes the queue.
    _sender: Arc<SenderToken>,
}

/// The writer task's half: serialized messages in order, counted against the budget until written.
#[derive(Debug)]
pub(crate) struct OutboxReceiver {
    shared: Arc<Shared>,
}

impl Outbox {
    /// `kick` is notified when the client falls behind and must be disconnected.
    pub(crate) fn channel(kick: Arc<Notify>) -> (Outbox, OutboxReceiver) {
        let shared = Arc::new(Shared {
            queue: Mutex::new(Queue::default()),
            ready: Notify::new(),
            kick,
            stalled: Arc::new(AtomicBool::new(false)),
        });
        let outbox = Outbox {
            shared: shared.clone(),
            _sender: Arc::new(SenderToken(shared.clone())),
        };
        (outbox, OutboxReceiver { shared })
    }

    /// Shared with the connection so it can skip flushing a client that stopped reading.
    pub(crate) fn stalled_flag(&self) -> Arc<AtomicBool> {
        self.shared.stalled.clone()
    }

    pub(crate) fn same_connection(&self, other: &Outbox) -> bool {
        Arc::ptr_eq(&self.shared, &other.shared)
    }

    /// Never waits: a client that falls behind gets the newest state in place of the ones it has not read yet, and
    /// is disconnected only when what must still reach it outgrows the hard cap.
    pub(crate) fn send(&self, message: ServerMessage) {
        let Some(text) = serialize(&message) else {
            return;
        };
        let mut queue = self.shared.lock();
        if let ServerMessage::GameStarted { seat, .. } = &message {
            queue.seat = Some(*seat);
        }
        let entry = Queued {
            kind: kind_of(&message),
            text,
        };
        let behind = queue.bytes + entry.text.len() > OUTBOX_BUDGET_BYTES
            || queue.messages.len() >= OUTBOX_CAPACITY;
        let entry = if behind {
            queue.supersede(entry, message)
        } else {
            entry
        };
        let bytes = entry.text.len();
        // One message larger than the cap still goes out when nothing else is waiting.
        let stuck = queue.bytes > 0
            && (queue.bytes + bytes > OUTBOX_HARD_CAP_BYTES
                || queue.messages.len() >= OUTBOX_CAPACITY);
        if stuck {
            warn!(
                queued = queue.bytes,
                "outbox over its hard cap, disconnecting the client"
            );
            drop(queue);
            self.stall();
            return;
        }
        queue.bytes += bytes;
        queue.messages.push_back(entry);
        drop(queue);
        self.shared.ready.notify_one();
    }

    fn stall(&self) {
        self.shared.stalled.store(true, Ordering::Relaxed);
        self.shared.kick.notify_one();
    }

    /// Queues the last message, then asks the connection to close once it is written.
    pub(crate) fn send_and_close(&self, message: ServerMessage) {
        self.send(message);
        self.shared.kick.notify_one();
    }
}

impl Queue {
    /// Drops the queued messages `entry` makes obsolete; when that drops game updates, whose events are then lost, the
    /// newest view goes out as a `GameStarted`, which the client takes as a resync.
    fn supersede(&mut self, entry: Queued, message: ServerMessage) -> Queued {
        match entry.kind {
            Kind::Ordered => entry,
            Kind::Lobby => {
                self.remove_lobby();
                entry
            }
            Kind::Game { request_id } => {
                let Some(seat) = self.seat else {
                    return entry;
                };
                let removed = self.remove_game();
                let Some(removed_echo) = removed else {
                    return entry;
                };
                // The client's outstanding act is answered by the resync; it has at most one.
                let echo = request_id.or(removed_echo);
                resync(message, seat, echo).unwrap_or(entry)
            }
        }
    }

    fn remove_lobby(&mut self) {
        let before = self.messages.len();
        let mut freed = 0;
        self.messages.retain(|queued| {
            let keep = queued.kind != Kind::Lobby;
            if !keep {
                freed += queued.text.len();
            }
            keep
        });
        self.bytes -= freed;
        debug!(
            dropped = before - self.messages.len(),
            "superseded lobby states dropped for a client that fell behind"
        );
    }

    /// Drops every queued game snapshot; `None` when there was none, else the newest echo among them.
    fn remove_game(&mut self) -> Option<Option<u32>> {
        let mut removed = None;
        let mut freed = 0;
        self.messages.retain(|queued| {
            let Kind::Game { request_id } = queued.kind else {
                return true;
            };
            freed += queued.text.len();
            removed = Some(request_id.or(removed.flatten()));
            false
        });
        self.bytes -= freed;
        if removed.is_some() {
            debug!(
                "superseded game states dropped for a client that fell behind; it gets a resync"
            );
        }
        removed
    }
}

fn kind_of(message: &ServerMessage) -> Kind {
    match message {
        ServerMessage::GameUpdate { request_id, .. } => Kind::Game {
            request_id: *request_id,
        },
        ServerMessage::GameStarted {
            request_id: None, ..
        } => Kind::Game { request_id: None },
        ServerMessage::LobbyState {
            request_id: None, ..
        } => Kind::Lobby,
        _ => Kind::Ordered,
    }
}

/// The newest game view as a `GameStarted`, the message a reconnecting client starts from.
fn resync(message: ServerMessage, seat: Seat, echo: Option<u32>) -> Option<Queued> {
    let (view, legal_actions, clocks) = match message {
        ServerMessage::GameUpdate {
            view,
            legal_actions,
            clocks,
            ..
        }
        | ServerMessage::GameStarted {
            view,
            legal_actions,
            clocks,
            ..
        } => (view, legal_actions, clocks),
        _ => return None,
    };
    let started = ServerMessage::GameStarted {
        request_id: echo,
        seat,
        view,
        legal_actions,
        clocks,
    };
    let text = serialize(&started)?;
    Some(Queued {
        text,
        kind: Kind::Game { request_id: echo },
    })
}

fn serialize(message: &ServerMessage) -> Option<String> {
    match serde_json::to_string(message) {
        Ok(text) => Some(text),
        Err(error) => {
            error!(%error, "serializing a server message failed");
            None
        }
    }
}

impl OutboxReceiver {
    /// The next serialized message; call `written` with its length once it is on the socket. `None` once every
    /// `Outbox` is dropped and the queue is empty.
    pub(crate) async fn recv(&mut self) -> Option<String> {
        loop {
            let notified = self.shared.ready.notified();
            {
                let mut queue = self.shared.lock();
                if let Some(queued) = queue.messages.pop_front() {
                    return Some(queued.text);
                }
                if queue.closed {
                    return None;
                }
            }
            notified.await;
        }
    }

    pub(crate) fn written(&self, bytes: usize) {
        let mut queue = self.shared.lock();
        queue.bytes = queue.bytes.saturating_sub(bytes);
    }

    /// Ends the connection, for a writer that failed or stalled.
    pub(crate) fn disconnect(&self) {
        self.shared.kick.notify_one();
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use futures_util::FutureExt;
    use settler_island_game::{Game, GameSettings, PlayerView, RuleOptions, Ruleset, Scenario};
    use settler_island_protocol::{ErrorCode, ServerMessage};
    use tokio::sync::Notify;

    use super::{Outbox, OutboxReceiver, OUTBOX_BUDGET_BYTES, OUTBOX_HARD_CAP_BYTES};

    fn error_of(text_bytes: usize) -> ServerMessage {
        ServerMessage::Error {
            request_id: None,
            code: ErrorCode::InvalidMessage,
            message: "x".repeat(text_bytes),
        }
    }

    fn view(turn_number: u32) -> PlayerView {
        let game = Game::new(GameSettings {
            seats: 4,
            points_to_win: 10,
            seed: 1,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        })
        .unwrap();
        PlayerView {
            turn_number,
            ..game.view(Some(0))
        }
    }

    fn started(request_id: Option<u32>) -> ServerMessage {
        ServerMessage::GameStarted {
            request_id,
            seat: 0,
            view: view(0),
            legal_actions: Vec::new(),
            clocks: Vec::new(),
        }
    }

    fn update(turn_number: u32, request_id: Option<u32>) -> ServerMessage {
        ServerMessage::GameUpdate {
            request_id,
            events: Vec::new(),
            view: view(turn_number),
            legal_actions: Vec::new(),
            clocks: Vec::new(),
        }
    }

    /// How many updates fill the budget.
    fn updates_per_budget() -> u32 {
        let bytes = serde_json::to_string(&update(0, None)).unwrap().len();
        u32::try_from(OUTBOX_BUDGET_BYTES / bytes).unwrap()
    }

    fn drain(receiver: &mut OutboxReceiver) -> Vec<ServerMessage> {
        let mut messages = Vec::new();
        while let Some(Some(text)) = receiver.recv().now_or_never() {
            receiver.written(text.len());
            messages.push(serde_json::from_str(&text).unwrap());
        }
        messages
    }

    fn kicked(kick: &Notify) -> bool {
        kick.notified().now_or_never().is_some()
    }

    fn turns(messages: &[ServerMessage]) -> Vec<u32> {
        messages
            .iter()
            .filter_map(|message| match message {
                ServerMessage::GameUpdate { view, .. }
                | ServerMessage::GameStarted { view, .. } => Some(view.turn_number),
                _ => None,
            })
            .collect()
    }

    #[tokio::test]
    async fn a_client_behind_its_budget_keeps_its_ordered_messages_and_resyncs_to_the_newest_view()
    {
        let kick = Arc::new(Notify::new());
        let (outbox, mut receiver) = Outbox::channel(kick.clone());
        outbox.send(started(Some(1)));
        outbox.send(update(1, None));
        outbox.send(error_of(10));
        let last = 3 * updates_per_budget();
        for turn_number in 2..=last {
            outbox.send(update(turn_number, None));
        }
        assert!(!kicked(&kick));

        let messages = drain(&mut receiver);
        assert!(messages.len() < usize::try_from(last).unwrap());
        assert!(matches!(
            messages[0],
            ServerMessage::GameStarted {
                request_id: Some(1),
                ..
            }
        ));
        assert!(messages
            .iter()
            .any(|message| matches!(message, ServerMessage::Error { .. })));
        assert!(messages.iter().any(|message| matches!(
            message,
            ServerMessage::GameStarted {
                request_id: None,
                ..
            }
        )));
        let turns = turns(&messages);
        assert!(turns.is_sorted(), "views out of order: {turns:?}");
        assert_eq!(turns.last(), Some(&last));
    }

    #[tokio::test]
    async fn the_resync_answers_a_dropped_act() {
        let (outbox, mut receiver) = Outbox::channel(Arc::new(Notify::new()));
        outbox.send(started(None));
        outbox.send(update(1, Some(7)));
        // Passes the budget once, so the answer is dropped with the updates before it.
        for turn_number in 2..updates_per_budget() + 2 {
            outbox.send(update(turn_number, None));
        }
        let messages = drain(&mut receiver);
        assert!(!messages.iter().any(|message| matches!(
            message,
            ServerMessage::GameUpdate {
                request_id: Some(7),
                ..
            }
        )));
        assert!(messages.iter().any(|message| matches!(
            message,
            ServerMessage::GameStarted {
                request_id: Some(7),
                ..
            }
        )));
    }

    #[tokio::test]
    async fn ordered_messages_past_the_hard_cap_kick_the_client_and_written_bytes_free_it() {
        let kick = Arc::new(Notify::new());
        let (outbox, mut receiver) = Outbox::channel(kick.clone());
        // 20 KiB messages: the cap is reached far below the message capacity.
        let bytes = serde_json::to_string(&error_of(20 * 1024)).unwrap().len();
        let fits = OUTBOX_HARD_CAP_BYTES / bytes;
        for _ in 0..fits {
            outbox.send(error_of(20 * 1024));
        }
        assert!(!kicked(&kick));

        let text = receiver.recv().await.unwrap();
        receiver.written(text.len());
        outbox.send(error_of(20 * 1024));
        assert!(!kicked(&kick));

        outbox.send(error_of(20 * 1024));
        assert!(kicked(&kick));
    }

    #[tokio::test]
    async fn one_message_above_the_hard_cap_goes_out_when_nothing_else_waits() {
        let kick = Arc::new(Notify::new());
        let (outbox, mut receiver) = Outbox::channel(kick.clone());
        outbox.send(error_of(OUTBOX_HARD_CAP_BYTES));
        assert!(!kicked(&kick));
        assert!(receiver.recv().await.is_some());
    }

    #[tokio::test]
    async fn the_writer_ends_once_every_outbox_is_dropped_and_the_queue_is_flushed() {
        let (outbox, mut receiver) = Outbox::channel(Arc::new(Notify::new()));
        let clone = outbox.clone();
        outbox.send(error_of(10));
        drop(outbox);
        drop(clone);
        assert!(receiver.recv().await.is_some());
        assert!(receiver.recv().await.is_none());
    }
}
