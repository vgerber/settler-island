extends SceneTree
## Runs inside a copy of the game project (client/godot): the turn clocks count down locally from the remaining time of
## a message, end when a `LobbyState` shows the seat is no longer human, turn urgent in the last 10 seconds and follow
## the `GameState`'s messages.
## Usage: godot --headless --path <copy of client/godot> -s turn_clocks_test.gd -- <fixture.json>
## The fixture is a GameStarted message written by Rust.


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	var started := SiServerMessage.from_dict(JSON.parse_string(text)) as SiServerMessageGameStarted
	var failure := _countdown_failure()
	if failure.is_empty():
		failure = _lobby_failure()
	if failure.is_empty():
		failure = _state_failure(started)
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "TURN_CLOCKS_OK")
	else:
		SiTestSupport.finish(self, 1, "TURN_CLOCKS_FAILED %s" % failure)


func _clock(seat: int, remaining_ms: int, kind: String) -> SiSeatClock:
	var clock := SiSeatClock.new()
	clock.seat = seat
	clock.remaining_ms = remaining_ms
	clock.kind = kind
	return clock


func _lobby(turn_seconds: int, holders: Array) -> SiLobbyDetails:
	var lobby := SiLobbyDetails.new()
	lobby.info = SiLobbyInfo.new()
	lobby.info.turn_seconds = turn_seconds
	for holder: Variant in holders:
		lobby.seats.append(holder)
	return lobby


func _countdown_failure() -> String:
	var clocks := TurnClocks.new()
	clocks.take([_clock(1, 30000, SiClockKind.TURN)] as Array[SiSeatClock], 1000)
	if clocks.remaining_ms(1, 1000) != 30000 or clocks.remaining_ms(1, 13500) != 17500:
		return "the clock does not count down from the received time"
	if clocks.remaining_ms(1, 99000) != 0:
		return "an expired clock goes below zero"
	if clocks.has_clock(0) or clocks.remaining_ms(0, 1000) != -1:
		return "a seat without a clock has one"
	if clocks.is_urgent(1, 1000 + 19999) or not clocks.is_urgent(1, 1000 + 20000):
		return "the clock is urgent outside the last 10 seconds"
	clocks.take([] as Array[SiSeatClock], 2000)
	if clocks.has_clock(1):
		return "a message without clocks keeps the old ones"
	if TurnClocks.format(65001) != "1:06" or TurnClocks.format(0) != "0:00" or TurnClocks.format(9000) != "0:09":
		return "the clock text is wrong"
	return ""


func _lobby_failure() -> String:
	var clocks := TurnClocks.new()
	clocks.take([_clock(0, 50000, SiClockKind.TURN), _clock(1, 20000, SiClockKind.SIDE)] as Array[SiSeatClock], 0)
	var human := SiSeatOccupantHuman.new()
	clocks.take_lobby(_lobby(90, [human, SiSeatOccupantBot.new()]))
	if not clocks.has_clock(0) or clocks.has_clock(1):
		return "a bot's seat keeps its clock, or a human's seat loses it"
	clocks.take_lobby(_lobby(90, [SiSeatOccupantAway.new(), SiSeatOccupantBot.new()]))
	if clocks.has_clock(0):
		return "an away seat keeps its clock"
	clocks.take([_clock(0, 90000, SiClockKind.TURN), _clock(1, 20000, SiClockKind.SIDE)] as Array[SiSeatClock], 0)
	if clocks.total_ms(0, 0) != 90000 or clocks.total_ms(1, 0) != 30000:
		return "the full lengths are %d and %d, not 90000 and 30000" % [clocks.total_ms(0, 0), clocks.total_ms(1, 0)]
	return ""


func _state_failure(started: SiServerMessageGameStarted) -> String:
	started.clocks = [_clock(2, 60000, SiClockKind.TURN)] as Array[SiSeatClock]
	var client := SiRecordingClient.new()
	var state := GameState.new(client, started)
	var failure := ""
	if not state.clocks.has_clock(2):
		failure = "GameStarted gave no clock"
	var update := SiServerMessageGameUpdate.new()
	update.view = started.view
	update.clocks = [_clock(3, 20000, SiClockKind.SIDE)] as Array[SiSeatClock]
	client.game_update_received.emit(update)
	if failure.is_empty() and (state.clocks.has_clock(2) or not state.clocks.has_clock(3)):
		failure = "GameUpdate did not replace the clocks"
	var ran_out: Array = []
	state.clocks.ran_out.connect(func(seat: int, kind: String) -> void: ran_out.append([seat, kind]))
	var notice := SiServerMessageTimeRanOut.new()
	notice.seat = 3
	notice.kind = SiClockKind.SIDE
	client.time_ran_out_received.emit(notice)
	if failure.is_empty() and ran_out != [[3, SiClockKind.SIDE]]:
		failure = "TimeRanOut was not passed on"
	var lobby_state := SiServerMessageLobbyState.new()
	lobby_state.lobby = _lobby(90, [SiSeatOccupantBot.new(), SiSeatOccupantBot.new(), SiSeatOccupantBot.new(), SiSeatOccupantBot.new()])
	client.lobby_state_received.emit(lobby_state)
	if failure.is_empty() and state.clocks.has_clock(3):
		failure = "a LobbyState without the human did not drop the clock"
	state.release()
	client.free()
	return failure
