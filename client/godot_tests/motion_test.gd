extends SceneTree
## Runs inside a copy of the game project (client/godot): the motion layer of `Board3D`. The dice land on the server's
## faces for all 36 outcomes (snapped, and after a real animated throw), `finish_all` leaves no tween, ghost or token
## behind even after a burst larger than the token pool (the collapse path), and a commit that adds a piece replaces
## its ghost in the same call.
## Usage: godot --headless --path <copy of client/godot> -s motion_test.gd -- <fixtures.json>
## The fixtures are the ones of board3d_test.gd.

var _fixtures: Dictionary = {}
var _begun := false
var _failures: PackedStringArray = []
var _board: Board3D = null
var _client := SiRecordingClient.new()


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _begun:
		return false
	_begun = true
	_run()
	return false


func _run() -> void:
	if _fixtures.is_empty():
		SiTestSupport.finish(self, 1, "MOTION_FAILED missing fixtures")
		return
	root.size = Vector2i(1600, 900)
	_build_board()
	_check_every_roll()
	await _check_animated_throw()
	_check_dice_light_the_producing_tiles()
	_check_robber_tile_shows_blocked()
	_check_robber_tile_is_dimmed()
	await _check_roll_sounds()
	await _check_contact_sounds()
	await _check_trade_contact_sounds()
	_check_seven_hold()
	await _check_production_sequence()
	_check_dev_cards_monopoly_and_awards_fly()
	await _check_win_celebration()
	_check_burst_finishes_clean()
	_check_commit_replaces_the_ghost()
	_check_nothing_animates_when_off()
	_board.player.release()
	_board.free()
	_client.free()
	if _failures.is_empty():
		SiTestSupport.finish(self, 0, "MOTION_OK")
		return
	SiTestSupport.finish(self, 1, "MOTION_FAILED %s" % "; ".join(_failures))


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _build_board() -> void:
	var started := SiServerMessage.from_dict(_fixtures["middle"]) as SiServerMessageGameStarted
	var state := GameState.new(_client, started)
	_board = Board3D.new()
	root.add_child(_board)
	_board.size = Vector2(1260.0, 676.0)
	var player := EventPlayer.new()
	_board.add_child(player)
	player.bind(state)
	_board.bind(player)
	player.speed_factor = 1.0


func _dice_event(first: int, second: int) -> SiEventDiceRolled:
	var event := SiEventDiceRolled.new()
	event.seat = _board.player.seat
	event.first = first
	event.second = second
	return event


func _check_every_roll() -> void:
	var dice := _board.motion.dice
	for first in range(1, 7):
		for second in range(1, 7):
			dice.roll(_dice_event(first, second), false)
			_expect(dice.top_value(0) == first and dice.top_value(1) == second, "snapped roll %d %d shows %d %d" % [first, second, dice.top_value(0), dice.top_value(1)])


func _check_animated_throw() -> void:
	var dice := _board.motion.dice
	dice.roll(_dice_event(3, 6), true)
	_expect(dice.running_tweens() == 1, "an animated throw runs one tween")
	await create_timer(1.0).timeout
	_expect(dice.running_tweens() == 0, "the throw ends by itself")
	_expect(dice.top_value(0) == 3 and dice.top_value(1) == 6, "the thrown dice rest on 3 and 6, got %d %d" % [dice.top_value(0), dice.top_value(1)])


## Every kind of event twice, more cards than the pool holds: the state a collapse finds.
func _check_burst_finishes_clean() -> void:
	var player := _board.player
	var view := player.shown_view
	var counts: Array[int] = [2, 2, 2, 2, 2]
	for round in 3:
		for event in _events(view, counts):
			player.event_started.emit(event)
	var motion := _board.motion
	_expect(motion.pieces.ghost_count() > 0 and motion.cards.flights_in_air() > 0, "the burst starts ghosts and flights")
	_expect(motion.cards.tokens_in_use() <= CardFlights.POOL_SIZE, "the pool is never exceeded")
	player.event_started.emit(_dice_event(2, 5))
	motion.finish_all()
	_expect_idle("after finish_all")
	_expect(_board.motion.dice.top_value(0) == 2 and _board.motion.dice.top_value(1) == 5, "finish_all lands the dice on their faces")


func _expect_idle(when: String) -> void:
	var motion := _board.motion
	for layer: MotionLayer in [motion.dice, motion.pieces, motion.cards, motion.pulses, motion.awards, motion.celebration]:
		_expect(layer.running_tweens() == 0, "%s: %s still has tweens" % [when, layer.name])
	_expect(motion.pieces.ghost_count() == 0, "%s: ghosts left" % when)
	_expect(motion.cards.flights_in_air() == 0 and motion.cards.tokens_in_use() == 0, "%s: tokens in flight" % when)


func _events(view: SiPlayerView, counts: Array[int]) -> Array[SiEvent]:
	var seat := _board.player.seat
	var other := (seat + 1) % view.players.size()
	var board := view.board
	var events: Array[SiEvent] = []
	var settlement := SiEventSettlementPlaced.new()
	settlement.seat = seat
	settlement.corner = board.buildings.find(null)
	events.append(settlement)
	var road := SiEventRoadPlaced.new()
	road.seat = seat
	road.edge = board.roads.find(null)
	events.append(road)
	var city := SiEventCityBuilt.new()
	city.seat = seat
	city.corner = board.buildings.find(null)
	events.append(city)
	var robber := SiEventRobberMoved.new()
	robber.seat = seat
	robber.tile = (board.robber + 1) % board.tiles.size()
	events.append(robber)
	var produced := SiEventResourcesProduced.new()
	produced.seat = seat
	produced.resources = counts
	events.append(produced)
	var paid := SiEventResourcesPaid.new()
	paid.seat = other
	paid.resources = counts
	events.append(paid)
	var stolen := SiEventResourceStolen.new()
	stolen.thief = seat
	stolen.victim = other
	stolen.resource = SiResource.VALUES[0]
	events.append(stolen)
	var traded := SiEventBankTraded.new()
	traded.seat = seat
	traded.gave = counts
	traded.received = counts
	events.append(traded)
	var played := SiEventDevelopmentCardPlayed.new()
	played.seat = seat
	played.card = SiDevelopmentCard.KNIGHT
	events.append(played)
	var monopoly := SiEventMonopolyTaken.new()
	monopoly.seat = seat
	monopoly.resource = SiResource.VALUES[1]
	monopoly.amount = 3
	events.append(monopoly)
	var road_award := SiEventLongestRoadChanged.new()
	road_award.length = 5
	road_award.holder = other
	events.append(road_award)
	var army_award := SiEventLargestArmyChanged.new()
	army_award.knights = 3
	army_award.holder = seat
	events.append(army_award)
	return events


func _check_commit_replaces_the_ghost() -> void:
	var player := _board.player
	var view := player.shown_view
	var corner := view.board.buildings.find(null)
	var event := SiEventSettlementPlaced.new()
	event.seat = player.seat
	event.corner = corner
	var before := _board.scene.piece_count()
	player.event_started.emit(event)
	_expect(_board.motion.pieces.ghost_count() > 0, "a placed settlement starts a ghost")
	_expect(_board.scene.piece_count() == before, "the static set does not change while the ghost plays")
	var next := SiPlayerView.from_dict(view.to_dict())
	var building := SiBuilding.new()
	building.seat = player.seat
	building.kind = SiBuildingKind.SETTLEMENT
	next.board.buildings[corner] = building
	player.shown_view = next
	player.committed.emit()
	_expect(_board.scene.piece_count() == before + 1, "the commit adds exactly one static piece")
	_expect(_board.motion.pieces.ghost_count() == 0, "the ghost is gone in the same call")
	_expect_idle("after commit")


func _check_nothing_animates_when_off() -> void:
	var player := _board.player
	player.speed_factor = 0.0
	var counts: Array[int] = [1, 1, 1, 1, 1]
	for event in _events(player.shown_view, counts):
		player.event_started.emit(event)
	player.event_started.emit(_dice_event(4, 4))
	_expect_idle("animation off")
	_expect(_board.motion.dice.top_value(0) == 4 and _board.motion.dice.top_value(1) == 4, "animation off: dice sit on their faces")


## The first numbered tile with a building on it that the robber does not stand on.
func _producing_tile() -> int:
	var board := _board.player.shown_view.board
	for index in board.tiles.size():
		var settled: bool = board.tiles[index].corners.any(func(corner: int) -> bool: return board.buildings[corner] != null)
		if board.tiles[index].number != null and index != board.robber and settled:
			return index
	return -1


## A roll of the number of a built-on tile lights that tile (glow, hop, chip); a 7 lights nothing.
func _check_dice_light_the_producing_tiles() -> void:
	var board := _board.player.shown_view.board
	var pulses := _board.motion.pulses
	var lit := _producing_tile()
	_expect(lit >= 0, "the fixture has a numbered tile with a building")
	var sum := int(board.tiles[lit].number)
	_board.player.event_started.emit(_dice_event(1, 6))
	_expect(pulses.running_tweens() == 0 and pulses.glow_count() == 0, "a 7 lights nothing")
	_board.motion.finish_all()
	_board.player.event_started.emit(_dice_event(sum / 2, sum - sum / 2))
	_expect(pulses.running_tweens() >= 3, "a roll of %d lights the tile, the chip and the hop" % sum)
	_expect(pulses.glow_count() >= 1, "a roll of %d puts a glow on a tile" % sum)
	var glow_blend := _board.scene.tile_node(lit).find_children("*", "MeshInstance3D", false, false).filter(func(node: Node) -> bool: return (node as MeshInstance3D).mesh == TileGlowArt.glow())
	_expect(glow_blend.size() == 1, "the lit tile carries one glow")
	_board.motion.finish_all()
	_expect(pulses.glow_count() == 0, "finish_all removes the glows")
	for index in board.tiles.size():
		var tile := _board.scene.tile_node(index)
		_expect(is_zero_approx(tile.position.y), "finish_all puts tile %d back" % index)
		var chip := tile.get_node_or_null("Chip") as Node3D
		_expect(chip == null or chip.scale.is_equal_approx(Vector3.ONE), "finish_all resets chip %d" % index)
	_expect_idle("after the pulses")


## The robber's tile of the rolled number shows blocked: a darkening glow, not the light of the others.
func _check_robber_tile_shows_blocked() -> void:
	var board := _board.player.shown_view.board
	var kept := board.robber
	var blocked := _producing_tile()
	var sum := int(board.tiles[blocked].number)
	board.robber = blocked
	_board.player.event_started.emit(_dice_event(sum / 2, sum - sum / 2))
	var modes: Array[int] = []
	for glow in _board.scene.tile_node(blocked).find_children("*", "MeshInstance3D", false, false):
		if (glow as MeshInstance3D).mesh == TileGlowArt.glow():
			modes.append(((glow as MeshInstance3D).material_override as StandardMaterial3D).blend_mode)
	_expect(modes == [BaseMaterial3D.BLEND_MODE_MIX], "the tile under the robber glows dark, got %s" % [modes])
	_board.motion.finish_all()
	board.robber = kept


## The sound of the roll plays from the 3D dice at their landing: shake first, then the 7 (or the land) cue.
func _check_roll_sounds() -> void:
	var player := _board.player
	var sound := SoundStub.new()
	player.sfx = sound
	player.event_started.emit(_dice_event(3, 4))
	await create_timer(0.9).timeout
	_expect(sound.played == [&"sfx_dice_shake", &"sfx_roll_seven"], "a 7 plays shake then roll_seven, got %s" % [sound.played])
	sound.played.clear()
	player.event_started.emit(_dice_event(1, 2))
	await create_timer(0.9).timeout
	_expect(sound.played == [&"sfx_dice_shake", &"sfx_dice_land"], "another roll plays shake then land, got %s" % [sound.played])
	player.sfx = null
	sound.free()


## Sounds sit at the contact: a burst plays a few `sfx_card_land` and no departure sound, a piece plays at its landing,
## the robber at its lift and its landing, an award by who gains or loses it, a win by who won.
func _check_contact_sounds() -> void:
	var player := _board.player
	var sound := SoundStub.new()
	player.sfx = sound
	var counts: Array[int] = [1, 1, 0, 0, 1]
	var events := _events(player.shown_view, counts)
	player.event_started.emit(events.filter(func(event: SiEvent) -> bool: return event is SiEventResourcesPaid)[0])
	_expect(player._sound_claimed(events[5]), "the 3D layer claims the payment sound, so EventCues stays silent")
	_expect(sound.played.count(&"sfx_card_land") == 0, "no card has landed at the start of a payment")
	await create_timer(1.0).timeout
	# Cards are frequent, so a burst clicks on every third card (cap 4) and nothing marks a departure.
	_expect(sound.played.count(&"sfx_card_land") == 1, "3 paid cards play 1 landing, got %s" % [sound.played])
	_expect(not sound.played.has(&"sfx_card_leave"), "a departure plays no sound, got %s" % [sound.played])
	_board.motion.finish_all()
	sound.played.clear()
	var big: Array[int] = [3, 3, 3, 3, 0]
	player.event_started.emit(_events(player.shown_view, big).filter(func(event: SiEvent) -> bool: return event is SiEventResourcesPaid)[0])
	await create_timer(1.5).timeout
	_expect(sound.played.count(&"sfx_card_land") == 4, "12 paid cards play at most 4 landings, got %s" % [sound.played])
	_board.motion.finish_all()
	sound.played.clear()
	player.event_started.emit(events.filter(func(event: SiEvent) -> bool: return event is SiEventSettlementPlaced)[0])
	_expect(not sound.played.has(&"sfx_place_settlement"), "the settlement is silent while it flies")
	await create_timer(0.7).timeout
	_expect(sound.played == [&"sfx_place_settlement"], "the settlement sounds once it lands, got %s" % [sound.played])
	_board.motion.finish_all()
	sound.played.clear()
	player.event_started.emit(events.filter(func(event: SiEvent) -> bool: return event is SiEventRobberMoved)[0])
	await create_timer(0.8).timeout
	_expect(sound.played == [&"sfx_robber_lift", &"sfx_robber_move"], "the robber lifts then lands, got %s" % [sound.played])
	_board.motion.finish_all()
	sound.played.clear()
	var army := events.filter(func(event: SiEvent) -> bool: return event is SiEventLargestArmyChanged)[0] as SiEvent
	player.event_started.emit(army)
	await create_timer(0.9).timeout
	_expect(sound.played == [&"sfx_award_gain"], "the own seat hears a gained award, got %s" % [sound.played])
	_board.motion.finish_all()
	player.sfx = null
	sound.free()


## The 3D layer plays the trade cues only for the seats that trade (bots trade all game and the sound wears).
func _check_trade_contact_sounds() -> void:
	var player := _board.player
	var sound := SoundStub.new()
	player.sfx = sound
	var counts: Array[int] = [1, 0, 0, 0, 0]
	var me := player.seat
	var other := (me + 1) % player.shown_view.players.size()
	var third := (me + 2) % player.shown_view.players.size()
	for pair: Array in [[other, third], [me, other], [other, me]]:
		var done := SiEventTradeCompleted.new()
		done.seat = pair[0]
		done.with = pair[1]
		done.gave = counts
		done.received = counts
		player.event_started.emit(done)
		await create_timer(1.0).timeout
		_board.motion.finish_all()
	_expect(sound.played.count(&"sfx_trade_done") == 2, "a trade plays its done cue only for its two seats, got %s" % [sound.played])
	sound.played.clear()
	for seat in [other, me]:
		var bank := SiEventBankTraded.new()
		bank.seat = seat
		bank.gave = counts
		bank.received = counts
		player.event_started.emit(bank)
		await create_timer(1.0).timeout
		_board.motion.finish_all()
	_expect(sound.played.count(&"sfx_trade_bank") == 1, "only the own bank trade plays its cue, got %s" % [sound.played])
	sound.played.clear()
	var offered := SiEventTradeOffered.new()
	offered.seat = other
	player.event_started.emit(offered)
	offered = SiEventTradeOffered.new()
	offered.seat = me
	player.event_started.emit(offered)
	_expect(sound.played == [&"sfx_trade_offer", &"sfx_trade_sent"], "an offer to the own seat and the own offer sound, got %s" % [sound.played])
	sound.played.clear()
	offered = SiEventTradeOffered.new()
	offered.seat = other
	offered.to = third
	player.event_started.emit(offered)
	_expect(sound.played.is_empty(), "an offer to another seat is silent, got %s" % [sound.played])
	player.sfx = null
	sound.free()


## A 7 holds the beat so its status bar message can be read before the robber moves; nothing of it stands in the 3D view.
func _check_seven_hold() -> void:
	var player := _board.player
	_expect(EventCues.hold_milliseconds(_dice_event(2, 5)) >= 2000, "a 7 holds the beat while its message stands")
	_expect(EventCues.hold_milliseconds(_dice_event(2, 3)) < 1000, "a roll of 5 holds the beat only briefly")
	player.event_started.emit(_dice_event(2, 5))
	var road_award := SiEventLongestRoadChanged.new()
	road_award.length = 5
	road_award.holder = (player.seat + 1) % player.shown_view.players.size()
	player.event_started.emit(road_award)
	_board.motion.finish_all()
	_expect(_board.find_children("*", "Label3D", true, false).filter(func(node: Node) -> bool: return (node as Label3D).text.begins_with("7")).is_empty(), "a 7 shows no text in the 3D view")
	_expect_idle("after the 7 and the award")


## Dice land, then the tile lights, then the cards leave it: no card is in the air before the glow is up.
func _check_production_sequence() -> void:
	var player := _board.player
	var lit := _producing_tile()
	var board := player.shown_view.board
	var sum := int(board.tiles[lit].number)
	var resource := SiResource.VALUES.find(board.tiles[lit].resource)
	var counts: Array[int] = [0, 0, 0, 0, 0]
	var seat := -1
	for corner: int in board.tiles[lit].corners:
		if board.buildings[corner] != null:
			seat = board.buildings[corner].seat
	counts[resource] = 1
	player.event_started.emit(_dice_event(sum / 2, sum - sum / 2))
	player.event_started.emit(_resource_event(seat, counts))
	await create_timer(0.9).timeout
	_expect(_visible_tokens() == 0, "no card flies while the dice roll and the tile lights up")
	_expect(_board.motion.pulses.glow_count() >= 1, "the tile is lit before its card leaves")
	await create_timer(0.35).timeout
	_expect(_visible_tokens() >= 1, "the card flies once the tile is lit")
	_board.motion.finish_all()


func _visible_tokens() -> int:
	return _board.motion.cards.get_children().filter(func(node: Node) -> bool: return node is CardToken3D and node.visible).size()


func _resource_event(seat: int, counts: Array[int]) -> SiEventResourcesProduced:
	var event := SiEventResourcesProduced.new()
	event.seat = seat
	event.resources = counts
	return event


class SoundStub extends Node:
	var played: Array[StringName] = []

	func play(hook: StringName, _volume_offset_db := 0.0) -> bool:
		played.append(hook)
		return true


func _check_robber_tile_is_dimmed() -> void:
	var board := _board.player.shown_view.board
	for index in board.tiles.size():
		var dimmed: bool = _board.scene.tile_node(index).material_override == ClayMaterials.dimmed_terrain()
		_expect(dimmed == (index == board.robber), "tile %d dimmed=%s with the robber on %d" % [index, dimmed, board.robber])


func _check_dev_cards_monopoly_and_awards_fly() -> void:
	var player := _board.player
	var counts: Array[int] = [0, 0, 0, 0, 0]
	var events := _events(player.shown_view, counts)
	var played := events.filter(func(event: SiEvent) -> bool: return event is SiEventDevelopmentCardPlayed)[0] as SiEvent
	player.event_started.emit(played)
	_expect(_board.motion.cards.flights_in_air() == 1, "a played development card is one flight")
	_board.motion.finish_all()
	var monopoly := events.filter(func(event: SiEvent) -> bool: return event is SiEventMonopolyTaken)[0] as SiEvent
	player.event_started.emit(monopoly)
	_expect(_board.motion.cards.flights_in_air() == 3, "a monopoly of 3 cards is 3 flights, got %d" % _board.motion.cards.flights_in_air())
	_board.motion.finish_all()
	var road := events.filter(func(event: SiEvent) -> bool: return event is SiEventLongestRoadChanged)[0] as SiEvent
	player.event_started.emit(road)
	_expect(_board.motion.awards.badges_in_air() == 1, "a new holder of the longest road makes the badge fly")
	_board.motion.finish_all()
	_expect_idle("after dev cards and awards")


func _check_win_celebration() -> void:
	var winner := SiEventGameWon.new()
	winner.seat = (_board.player.seat + 1) % _board.player.shown_view.players.size()
	winner.points = 10
	_board.player.event_started.emit(winner)
	await create_timer(0.7).timeout
	_expect(_board.motion.celebration.confetti_in_air() > 0, "confetti flies after the win")
	_expect(is_equal_approx(_board.scene.stand_height(winner.seat), BoardScene.WIN_RAISE), "the stand of the winner has risen")
	_board.motion.finish_all()
	_expect(_board.motion.celebration.confetti_in_air() == 0, "finish_all clears the confetti")
	_expect_idle("after the win")
