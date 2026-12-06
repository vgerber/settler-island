class_name PlayerStatusCards
extends VBoxContainer
## The column of player status cards on the left of the 3D table: the own player first, then the others in seat
## order. Bound to the `EventPlayer`, so counts change when the shown view changes and never earlier.

var _player: EventPlayer = null
var _names := SeatNames.new()
var _cards: Array[PlayerStatusCard] = []


func _init() -> void:
	add_theme_constant_override("separation", UiSpacing.GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(refresh)
	refresh()


## Takes the seats of a newer `LobbyState`.
func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	refresh()


func refresh() -> void:
	var view := _player.shown_view
	if _cards.is_empty():
		_create_cards(view.players.size())
	var playing := not view.phase is SiPhaseFinished
	var pending := HudText.pending_seats(view)
	var next := HudText.builds_next(view)
	_player.clocks().build_turn_seat = view.current if view.partner_turn else -1
	for card in _cards:
		card.show_builds_next(card.seat == next)
		var player := view.players[card.seat]
		card.show_player(player, view, _names, _status(view, card.seat))
		card.mark(playing and view.current == card.seat, playing and pending.has(card.seat), _names.is_bot(card.seat), _player.animated())


func _status(view: SiPlayerView, seat: int) -> String:
	var status := HudText.status_text(view, seat, _names)
	if view.phase is SiPhaseTradeOffered and (view.phase as SiPhaseTradeOffered).offer.offerer == seat:
		return "offering a trade"
	if status == "playing" and seat == _player.seat:
		return "your turn"
	return status


func _create_cards(seat_count: int) -> void:
	for offset in seat_count:
		var card := PlayerStatusCard.new((_player.seat + offset) % seat_count, seat_count >= HudText.PAIRED_TURN_SEATS)
		card.bind_clocks(_player.clocks())
		_cards.append(card)
		add_child(card)


## The own card flashes gold once: the own turn has started.
func pulse_own() -> void:
	HudGlow.pulse(_cards[0])
