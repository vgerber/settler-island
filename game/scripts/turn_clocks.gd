class_name TurnClocks
extends RefCounted
## The countdowns the server runs for the seats. A message gives the time left when it was sent; the client turns that
## into a local deadline on receipt and counts down from its own clock, so no clock has to agree with the server's.
## The server sends no update when a player leaves, so a `LobbyState` that shows a seat as no longer human ends its clock.

## A seat's clock turns urgent (danger colour) at this remaining time.
const URGENT_MS := 10000
## The own clock ticks once a second from this remaining time.
const TICK_MS := 5000

## The shortest side clock the server grants.
const SIDE_MIN_MS := 20000
## The shortest clock of a build turn.
const BUILD_TURN_MIN_MS := 30000

## A clock ran out on the server; the log says so.
signal ran_out(seat: int, kind: String)

## Seat to `{"kind": String, "deadline": int}` with the deadline on the local `Time.get_ticks_msec` clock.
var _deadlines: Dictionary = {}
## The lobby's turn limit, the full length of a turn clock; 0 when unknown or off.
var _turn_ms := 0
## The seat on its build turn, whose clock is the shortened one (the server's `max(30 s, turn / 2)`); -1 otherwise.
var build_turn_seat := -1


## Replaces every clock with those of a message; a message always carries the full set.
func take(clocks: Array[SiSeatClock], now_msec: int = Time.get_ticks_msec()) -> void:
	_deadlines.clear()
	for clock in clocks:
		_deadlines[clock.seat] = {"kind": clock.kind, "deadline": now_msec + clock.remaining_ms}


## Takes the turn limit of the lobby and drops the clocks of seats that no human holds.
func take_lobby(lobby: SiLobbyDetails) -> void:
	if lobby == null:
		return
	_turn_ms = lobby.info.turn_seconds * 1000
	for seat in _deadlines.keys():
		var holder: SiSeatOccupant = lobby.seats[seat] if seat < lobby.seats.size() else null
		if not holder is SiSeatOccupantHuman:
			_deadlines.erase(seat)


func has_clock(seat: int) -> bool:
	return _deadlines.has(seat)


## `SiClockKind.TURN` or `SiClockKind.SIDE`; empty without a clock.
func kind_of(seat: int) -> String:
	return _deadlines[seat]["kind"] if has_clock(seat) else ""


## Milliseconds left, never below zero (the server's expiry follows a moment later); -1 without a clock.
func remaining_ms(seat: int, now_msec: int = Time.get_ticks_msec()) -> int:
	if not has_clock(seat):
		return -1
	return maxi(0, int(_deadlines[seat]["deadline"]) - now_msec)


## The full length of the seat's clock, for the bar to drain from; a side clock lasts a third of a turn, at least 20 s.
func total_ms(seat: int, now_msec: int = Time.get_ticks_msec()) -> int:
	if kind_of(seat) == SiClockKind.SIDE:
		return maxi(SIDE_MIN_MS, _turn_ms / 3)
	var length := maxi(BUILD_TURN_MIN_MS, _turn_ms / 2) if seat == build_turn_seat else _turn_ms
	return maxi(length, remaining_ms(seat, now_msec))


func is_urgent(seat: int, now_msec: int = Time.get_ticks_msec()) -> bool:
	var remaining := remaining_ms(seat, now_msec)
	return remaining >= 0 and remaining <= URGENT_MS


## "1:05" for the time left, rounded up so the display reaches 0:00 only when time is out.
static func format(remaining: int) -> String:
	var seconds := ceili(remaining / 1000.0)
	return "%d:%02d" % [seconds / 60, seconds % 60]
