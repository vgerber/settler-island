class_name ProgressHandPopup
extends HudCardPopup
## The own progress cards (at most 4, a fifth during the own turn) behind the "Cards" button: the cards as a list, the
## full face of the chosen one and Play, which asks the target panel to start. Only the own seat's cards are ever listed:
## the view carries no one else's. A point card is revealed to everyone the moment it is drawn and never uses a slot.

signal play_requested(card: String)

var _player: EventPlayer = null
var _selected := 0
var _cards: Array[String] = []
var _list := HudUi.vbox(UiSpacing.SPACE_XS)
var _face := ProgressCardFace.new()
var _why := HudUi.label("", &"WellNote")
var _revealed := HudUi.label("", &"WellNote")
var _play := HudUi.button("Play", _on_play, &"PrimaryButton")
var _keep := HudUi.button("Keep", hide, &"SecondaryButton")
var _empty := HudUi.label("You hold no progress cards. A track face of the event die draws one when your level allows.", &"SmallLabel")


func _init() -> void:
	super("Progress cards")
	name = "ProgressHandPopup"
	var hint := HudUi.label("Hold up to %d. A card with a cut corner is one you play." % TideText.MAX_CARDS_IN_HAND, &"WellNote")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = UiSpacing.POPUP_WIDTH
	body.add_child(hint)
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	_list.custom_minimum_size.x = 170.0
	row.add_child(_list)
	var detail := HudUi.vbox(UiSpacing.GAP)
	detail.add_child(_face)
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_why.custom_minimum_size.x = ProgressCardFace.SIZE.x
	detail.add_child(_why)
	var buttons := HudUi.hbox(UiSpacing.GAP)
	buttons.add_child(_play)
	buttons.add_child(_keep)
	detail.add_child(buttons)
	row.add_child(detail)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.custom_minimum_size.x = UiSpacing.POPUP_WIDTH
	body.add_child(_empty)
	body.add_child(row)
	_revealed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_revealed)
	for named: Array in [["List", _list], ["Face", _face], ["Why", _why], ["Revealed", _revealed], ["PlayButton", _play], ["KeepButton", _keep], ["Empty", _empty]]:
		(named[1] as Node).name = named[0]
	row.name = "Row"


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_player.committed.connect(refresh)
	refresh()


## The cards in the list, in hand order, for tests.
func listed() -> Array[String]:
	return _cards


func selected_card() -> String:
	return _cards[_selected] if _selected < _cards.size() else ""


func select(index: int) -> void:
	_selected = clampi(index, 0, maxi(_cards.size() - 1, 0))
	refresh()


func play_button() -> Button:
	return _play


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	var view := _player.shown_view
	_cards = TideText.own_progress_cards(view)
	_selected = clampi(_selected, 0, maxi(_cards.size() - 1, 0))
	_empty.visible = _cards.is_empty()
	_face.get_parent().visible = not _cards.is_empty()
	_list.visible = not _cards.is_empty()
	HudUi.clear(_list)
	for index in _cards.size():
		var entry := HudUi.button("%s  (%s)" % [ProgressCardText.title(_cards[index]), ProgressCardText.deck(_cards[index])], select.bind(index), &"SecondaryButton")
		entry.toggle_mode = true
		entry.set_pressed_no_signal(index == _selected)
		entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_list.add_child(entry)
	_revealed.text = _revealed_text(view)
	_revealed.visible = not _revealed.text.is_empty()
	var card := selected_card()
	if card.is_empty():
		return
	_face.show_card(card)
	_play.disabled = not _playable(card)
	_why.text = "" if not _play.disabled else _reason(card, view)


func _playable(card: String) -> bool:
	return _player.legal_of(SiActionPlayProgress).any(func(action: SiAction) -> bool: return (action as SiActionPlayProgress).card == card)


func _reason(card: String, view: SiPlayerView) -> String:
	if not _player.is_my_turn():
		return "Cards are played in your own turn."
	if ProgressCardText.is_pre_roll(card):
		return "Played before your roll, while the dice wait."
	if view.phase is SiPhaseRoll:
		return "Played after your roll."
	return "No legal way to play it now."


func _revealed_text(view: SiPlayerView) -> String:
	var works := view.players[_player.seat].city_works
	if works == null or works.point_cards.is_empty():
		return ""
	var titles: Array[String] = []
	for card in works.point_cards:
		titles.append(ProgressCardText.title(card))
	return "Revealed, 1 point each: " + ", ".join(titles)


func _on_play() -> void:
	var card := selected_card()
	if card.is_empty() or not _playable(card):
		return
	hide()
	play_requested.emit(card)
