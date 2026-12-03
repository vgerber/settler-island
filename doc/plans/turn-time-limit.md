# Turn time limit

User request 2026-12-03: "the turns need time", answered as a turn time limit: each turn has a countdown shown on
screen, and when it runs out the turn ends by itself.

## Rules
- A lobby option `turn_seconds`: off, 60, 90 (default), 120 or 180 seconds. Fixed when the lobby is created, shown in
  the lobby list and the lobby room, stored with the game.
- Only humans are timed (connected or not; an away seat under `WaitForPlayer` is not timed, the game already waits).
  Bots keep their `bot_delay`.
- **Turn clock:** when a human's turn starts (including each setup placement turn), its seat gets a deadline
  `turn_seconds` away. It does not reset within the turn; actions inside the turn (trades, building, the robber after
  a 7, playing cards) all count against it. Other seats discarding after a 7 pause nothing: the active player's clock
  keeps running.
- **Side clock:** a human who must act outside their own turn (discard after a 7) gets a deadline of
  `max(20, turn_seconds / 3)` seconds from when that obligation appears. Trade answers keep today's rule (the offerer
  may close without them; a bot offerer waits `trade_answer_time`).
- **Expiry:** the server plays for the seat with a stand-in bot of the lobby's `bot_difficulty`, as it does for an away
  player, until the timed obligation is over: for a turn clock until the turn passes to the next seat (an open trade
  offer of that seat is cancelled first), for a side clock one action. The player keeps their seat and is not marked
  away; their next turn is theirs again. Everybody gets a notice event "time ran out for X".
- A restored game (server restart) restarts the clocks of pending seats from full.
- **Ready wait** (user feedback 2026-12-03): a new game holds its clocks and bots until every human connected at the
  start has sent `GameReady` (the game screen sends it once the board is shown and the opening deal has ended, was
  skipped or did not play), or until `Config.ready_wait` (default 20 s) passes; a player who leaves stops holding it.
  Humans may act meanwhile. The client sees `GameStarted` with no clocks, then a `GameUpdate` with no events and the
  first clocks when the wait ends. A late or stray `GameReady` is ignored without a reply; restored games and rejoins
  never wait.

## Interfaces (wave 1 fixes them)
- Protocol (`settler_island_protocol`):
  - `CreateLobby.turn_seconds: Option<u16>` (`#[serde(default)]`; `None` means `DEFAULT_TURN_SECONDS` = 90; `Some(0)`
    means off); allowed values `TURN_SECONDS_CHOICES = [0, 60, 90, 120, 180]`, others are rejected with an
    `ErrorCode`.
  - `LobbyInfo.turn_seconds: u16` (0 = off).
  - Game state and game update messages carry `clocks: Vec<SeatClock>` with
    `SeatClock { seat: Seat, remaining_ms: u32, kind: ClockKind }`, `ClockKind::{Turn, Side}`. Remaining time, not a
    wall clock time, so client clocks do not need to agree. Empty when the limit is off.
  - A game event or notice for the expiry that the client log shows ("Time ran out for Anna").
- Server (`lobby.rs`): the clocks live in the lobby task beside `bot_deadline` and `answers_due`; one more
  `sleep_until` branch in `run`. No `Arc<Mutex>`.
- Store: a migration adds `turn_seconds` to the stored game/lobby row (`cargo sqlx migrate add`, then
  `cargo sqlx prepare --workspace`); old games load with 0 (off).
- Generated GDScript client regenerated in the same commit.

## Waves
1. Server, protocol, store, generated client (one agent, the most capable model: concurrency and protocol design).
   Tests: an integration test with a short limit (server config override for tests, e.g. a minimum of 1 s allowed only
   through `Config`) where a human does nothing and the turn passes; a side clock discard; restore restarts clocks;
   off means no clocks. Sabotage check for the expiry test.
2. Client (one agent, Sonnet), after wave 1 is merged: "Turn time" option in the new lobby frame and the lobby room
   note; a countdown on the turn button and on the timed seat's station (plum ring that turns danger red in the last
   10 s, a soft tick sound in the last 5 s on my own clock); the discard prompt shows its side clock; the expiry line in
   the log.

## Acceptance
- With a 60 s limit a human who does nothing loses the turn after 60 s (in tests with a short limit) and the game goes
  on; the stand-in played only that turn.
- A discard after a 7 resolves by itself after the side clock.
- Off creates no clocks; existing games restore with the limit off.
- The client shows the countdown and the lobby option; screenshots on the review page.
- Full gate green with test counts (`tools/check.sh`, plus `tools/check.sh db` for the migration); the mouse-only
  playtest passes.
