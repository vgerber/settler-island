class_name Board3D
extends Control
## The island as a 3D table filling the game screen (doc/design/3d-interaction.md). It owns all input and picking
## itself: left click acts through the `EventPlayer`, the camera answers to right drag (orbit), middle
## drag or shift + right drag (pan), wheel and pinch (zoom), Home (reset). The scene makes itself equal to
## `shown_view` on every commit and never needs an event.

## A right or middle drag shorter than this is a click, in pixels.
const DRAG_THRESHOLD := 6.0
const WHEEL_ZOOM := 0.9
const KEY_ROTATE_DEGREES := 15.0
const KEY_TILT_DEGREES := 5.0
const KEY_PAN_PIXELS := 40.0
const STILL_PULSE := 0.8
## A count chip reaches this far above its point on screen, plus a gap, in pixels.
const TRADE_CHIP_REACH := 28.0

## Emitted once, when the board is on screen and the opening deal (if one plays) is over or skipped.
signal board_shown
## A corsair tile with several seats to rob was clicked: the HUD asks whom (one `SiActionMoveCorsair` per victim).
## Without a listener the first move is sent.
signal corsair_victim_wanted(moves: Array[SiAction])
## A spot offered by `show_progress_options` was clicked: the HUD takes it as the progress card's next target
## (`Hud.choose_progress_target`).
signal progress_target_chosen(target: SiProgressTarget)

## A picked ship rides this far above its edge while its target edges show.
const PICKED_SHIP_LIFT := 0.22

var player: EventPlayer = null
## Positions in hex units; built from the first view of the game.
var geometry: BoardGeometry = null
var camera_rig := CameraRig.new()
var _sea_clock := 0.0
var scene := BoardScene.new()
## Whether the tiles are flat (`Settings.tile_style`); a change rebuilds the tiles at once, except during the opening
## deal, where the next commit does it.
var flat_tiles := false:
	set(value):
		flat_tiles = value
		if geometry != null and scene.flat_tiles != value and not motion.deal.is_playing():
			_sync()
var markers := TargetMarkers.new()
var motion := BoardMotion.new()
## What is in the air; the table shows counts and awards after the flights that change them.
var holds := CountHolds.new()
var flight_ends := FlightEnds.new()
var table_controls := TableControls.new(camera_rig)
var seat_anchors := SeatAnchors.new(scene, camera_rig)
var trade_panel := TradePanel.new()
## The owed discard, docked above the hand tray like the trade panel.
var discard_panel := DiscardPanel.new()
var table_hud := TableHud.new(table_controls, SeatStations.new(scene, seat_anchors), trade_panel)

var _container := SubViewportContainer.new()
var _viewport := SubViewport.new()
var _picking := Picking.new(camera_rig)
var _anchors := BankAnchors.new(camera_rig)
## The click targets shown: the legal board actions of the kinds in the target filter.
var _targets: Array[BoardTarget] = []
## The action variants whose targets are shown; the HUD narrows it in build mode.
var _filter: Array[Script] = BoardTarget.all_scripts
var _hovered: BoardTarget = null
## The edge of the ship picked to move, -1 when none: its moves' target edges show in place of the movable ships.
var _picked_ship := -1
## Watchfire moves and robber chases, picked in several clicks.
var _stepped := SteppedPicks.new()
## The board targets the HUD asks for while a progress card is played (`Hud.progress_pick_requested`), and its card.
var _progress_options: Array[SiProgressTarget] = []
var _progress_card := ""
var _legal: HudLegal = null
var _hovered_control: TableControl = null
var _over_dice := false
var _pulse_time := 0.0
var _drag_button := MOUSE_BUTTON_NONE
var _drag_distance := 0.0
var _render_size_pending := false
var _shown := false


func _ready() -> void:
	# Not stretched: the container's own stretch would render at the UI's virtual size (canvas_items stretch) and
	# upscale; `_match_render_size` sizes the viewport in physical pixels and scales the container back instead.
	_container.stretch = false
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_container.add_child(_viewport)
	_viewport.size_2d_override_stretch = true
	_viewport.add_child(scene)
	_viewport.add_child(motion)
	_viewport.add_child(markers)
	_viewport.add_child(table_hud)
	_viewport.add_child(camera_rig)
	trade_panel.tray_top = tray_top
	add_child(trade_panel)
	discard_panel.tray_top = tray_top
	add_child(discard_panel)
	_wire_discard_panel(table_hud.hand)
	resized.connect(_on_resized)
	get_window().size_changed.connect(_request_render_size)
	mouse_exited.connect(func() -> void:
		_set_hovered(null, null)
		table_hud.bank.rack.show_count_of(null))
	set_process(false)


func _exit_tree() -> void:
	if is_instance_valid(player):
		motion.unbind()


func _process(delta: float) -> void:
	_pulse_time += delta
	var pulse := 0.775 + 0.225 * sin(_pulse_time * TAU * 0.8) if player.animated() else STILL_PULSE
	markers.set_pulse(pulse)
	scene.set_pulse(pulse)
	# The sea stands still with animations off or the window out of focus.
	if player.animated():
		_sea_clock += delta
		ClayMaterials.water().set_shader_parameter("clock", _sea_clock)


func bind(event_player: EventPlayer) -> void:
	player = event_player
	_anchors.own_seat = player.seat
	player.committed.connect(_sync)
	discard_panel.bind_clocks(player.clocks(), player.seat)
	flight_ends.player = player
	_legal = HudLegal.new(player)
	flight_ends.table = _anchors
	flight_ends.seats = seat_anchors
	flight_ends.holds = holds
	table_hud.use_holds(holds)
	motion.bind(player, scene, flight_ends)
	motion.deal.changed.connect(_on_deal_changed)
	_sync()
	_note_shown()


## The names the table says on its seats and its bank.
func show_names(seat_names: SeatNames) -> void:
	table_hud.show_names(seat_names)


func set_target_filter(kinds: Array[Script]) -> void:
	if kinds != _filter:
		_stepped.clear()
	_filter = kinds
	if geometry != null:
		_sync()


## Marks `options` (the tiles, corners and edges of a progress card's next target) in place of every other target;
## a click on one emits `progress_target_chosen`. Connected to `Hud.progress_pick_requested`.
func show_progress_options(card: String, options: Array[SiProgressTarget]) -> void:
	_progress_card = card
	_progress_options.clear()
	var seen := {}
	for option in options:
		var step := SteppedPicks.step_of_target(option)
		if step.is_empty() or seen.has(step):
			continue
		seen[step] = true
		_progress_options.append(option)
	if geometry != null:
		_sync()


## Drops the progress card's marks. Connected to `Hud.progress_pick_ended`.
func end_progress_pick() -> void:
	_progress_options.clear()
	if geometry != null:
		_sync()


## The steps picked so far of a pick in several clicks, for the HUD and tests.
func picked_steps() -> Array:
	return _stepped.prefix.duplicate()


## The targets currently shown.
func targets() -> Array[BoardTarget]:
	return _targets


## Where `target` is in viewport coordinates, the point a mouse click hits it.
func screen_point(target: BoardTarget) -> Vector2:
	return get_global_transform_with_canvas() * _picking.screen_point(target)


## Stands the table fixtures in `rect` (pixels of this control) and fits the island into it above the own side's
## strip; the status bar and the status cards keep out of that rect.
func set_fit_rect(rect: Rect2) -> void:
	_anchors.set_table_area(rect)
	camera_rig.set_fit_rect(_anchors.island_area())
	_place_fixtures()
	trade_panel.dock(rect)
	discard_panel.dock(rect)
	_update_hover()


func _wire_discard_panel(hand: OwnHand) -> void:
	var show := func() -> void: discard_panel.show_choice(hand.required(), hand.chosen_cards(), hand.held(), hand.matching() != null)
	hand.choice_changed.connect(show)
	discard_panel.choose_requested.connect(hand.choose)
	discard_panel.unchoose_requested.connect(hand.unchoose)
	discard_panel.put_all_back_requested.connect(hand.put_back_all)
	discard_panel.confirm_requested.connect(hand.confirm)


## What a player can click: every shown, enabled table control and every board target, in global pixels.
func clickables() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if motion.deal.is_playing():
		return found
	var to_global := get_global_transform_with_canvas()
	for control in table_controls.clickable():
		found.append({"label": control.label, "enabled": true, "sends": control.sends_action, "screen_point": to_global * table_controls.screen_point(control)})
	if _roll_due() and not table_controls.is_modal():
		found.append({"label": "Roll dice", "enabled": true, "sends": true, "screen_point": to_global * camera_rig.project(motion.tray_center())})
	for target in [] if table_controls.is_modal() else _targets:
		found.append({"label": "target %s" % target.action.to_dict()["type"], "enabled": true, "sends": _sends(target), "screen_point": screen_point(target)})
	return found


## A ship pick, a step that does not finish its action and a corsair tile with several victims only arm or ask; every
## other target sends its action.
func _sends(target: BoardTarget) -> bool:
	if target.progress_target != null:
		return false
	if not target.step.is_empty():
		return target.sends
	return target.kind != BoardTarget.Kind.SHIP and target.choices.size() <= 1


## The target under a pixel of this control, null when there is none (or a menu is held up).
func target_at(pixel: Vector2) -> BoardTarget:
	if table_controls.is_modal() or motion.deal.is_playing():
		return null
	return _picking.pick(_targets, pixel, markers.outlines)


## Makes the scene equal to the shown view; running it twice on the same view changes nothing.
func _sync() -> void:
	var board := player.shown_view.board
	if geometry == null or geometry.corner_points.size() != board.corners.size():
		geometry = BoardGeometry.new(board)
		camera_rig.set_viewport_size(size)
		camera_rig.frame(geometry)
	markers.flat_tiles = flat_tiles
	var built := scene.build(board, geometry, flat_tiles)
	scene.sync(board, geometry, player.shown_view.tide)
	scene.sync_landfalls(player.shown_view, geometry)
	motion.commit(geometry)
	if built:
		motion.deal.start_if_fresh(player.shown_view)
	scene.sync_stands(player.shown_view, geometry)
	_update_dice_glow()
	_show_targets()
	_place_fixtures()
	_update_hover()


## Collects and marks the targets again, after a commit or a ship pick.
func _show_targets() -> void:
	_collect_targets()
	_lift_picked_ship()
	markers.show_targets(_targets, player.shown_view.board, geometry, player.seat)
	set_process(not _targets.is_empty() or scene.has_pulsing_stands())


## Renders the 3D view at the window's real pixels (the UI is laid out in virtual pixels); the 2D size override keeps
## the camera, fixtures and picking in the control's own pixels.
func _collect_targets() -> void:
	_targets.clear()
	if not _progress_options.is_empty():
		_collect_progress_options()
		return
	var corsair_tiles := {}
	for script: Script in _filter:
		# Progress cards are picked step by step through `show_progress_options`.
		if script == SiActionMoveShip or script == SiActionPlayProgress or SteppedPicks.scripts.has(script):
			continue
		for action in player.legal_of(script):
			if action is SiActionMoveCorsair and corsair_tiles.has(action.get("tile")):
				(corsair_tiles[action.get("tile")] as BoardTarget).choices.append(action)
				continue
			var target := _target_of(action)
			_targets.append(target)
			if action is SiActionMoveCorsair:
				corsair_tiles[action.get("tile")] = target
	_collect_stepped()
	# A movable ship is the move's own control, so it shows whenever no other build kind is armed.
	if _filter.is_empty() or _filter.has(SiActionMoveShip):
		_collect_ship_moves(player.legal_of(SiActionMoveShip))
	else:
		_picked_ship = -1


## Without a picked ship every movable ship is a SHIP target; with one, its target edges and the ship itself (a click
## on it puts it back).
func _collect_ship_moves(moves: Array[SiAction]) -> void:
	var board := player.shown_view.board
	var froms := {}
	for move in moves:
		if not froms.has(move.get("from")):
			froms[move.get("from")] = move
	if not froms.has(_picked_ship):
		_picked_ship = -1
	if _picked_ship < 0:
		for edge: int in froms:
			_targets.append(_ship_target(froms[edge], edge, board))
		return
	_targets.append(_ship_target(froms[_picked_ship], _picked_ship, board))
	for move in moves:
		if move.get("from") == _picked_ship:
			_targets.append(_target_of(move))


## The next steps of the multi-click picks in the filter; a displaced watchfire's start is picked for its owner.
func _collect_stepped() -> void:
	var actions: Array[SiAction] = []
	for script: Script in SteppedPicks.scripts:
		if _filter.has(script):
			actions.append_array(player.legal_of(script))
	var found := _stepped.candidates(actions)
	if found.is_empty():
		_stepped.clear()
		return
	var remaining := _stepped.skip_shared(found) if player.shown_view.phase is SiPhaseDisplaced else _stepped.matching(found)
	for entry: Array in _stepped.targets(remaining):
		var step: Array = entry[0]
		var choices: Array[SiAction] = []
		choices.assign(entry[1])
		var target := BoardTarget.new(choices[0], step[0], _step_point(step))
		target.choices = choices
		target.step = step
		target.sends = entry[2]
		_targets.append(target)


## One target per offered progress-card spot; its action is the card played on that spot alone, for the markers.
func _collect_progress_options() -> void:
	for option in _progress_options:
		var step := SteppedPicks.step_of_target(option)
		var action := SiActionPlayProgress.new()
		action.card = _progress_card
		action.targets.append(option)
		var target := BoardTarget.new(action, step[0], _step_point(step))
		target.progress_target = option
		target.sends = false
		_targets.append(target)


func _step_point(step: Array) -> Vector2:
	match step[0]:
		BoardTarget.Kind.TILE:
			return geometry.tile_centers[step[1]]
		BoardTarget.Kind.EDGE:
			return geometry.edge_midpoints[step[1]]
	return geometry.corner_points[step[1]]


func _ship_target(move: SiAction, edge: int, board: SiBoard) -> BoardTarget:
	var pose := ShipPlacement.pose(board, geometry, edge, player.seat)
	return BoardTarget.new(move, BoardTarget.Kind.SHIP, Vector2(pose.origin.x, pose.origin.z))


func _target_of(action: SiAction) -> BoardTarget:
	if action is SiActionMoveRobber or action is SiActionMoveCorsair:
		return BoardTarget.new(action, BoardTarget.Kind.TILE, geometry.tile_centers[action.get("tile")])
	if action is SiActionPlaceRoad or action is SiActionBuildRoad:
		return BoardTarget.new(action, BoardTarget.Kind.EDGE, geometry.edge_midpoints[action.get("edge")])
	if action is SiActionBuildShip or action is SiActionMoveShip:
		var edge: int = action.get("edge") if action is SiActionBuildShip else action.get("to")
		var pose := ShipPlacement.pose(player.shown_view.board, geometry, edge, player.seat)
		return BoardTarget.new(action, BoardTarget.Kind.EDGE, Vector2(pose.origin.x, pose.origin.z))
	return BoardTarget.new(action, BoardTarget.Kind.CORNER, geometry.corner_points[action.get("corner")])


## The edge of the picked ship (-1 when none), for the HUD and tests.
func picked_ship() -> int:
	return _picked_ship


## Picks the ship on `edge` to move, or puts it back when it is the picked one.
func pick_ship(edge: int) -> void:
	_picked_ship = -1 if edge == _picked_ship else edge
	_show_targets()
	_update_hover()


func _lift_picked_ship() -> void:
	var board := player.shown_view.board
	for edge in ShipPlacement.ships_of(board).size():
		var node := scene.node_of("s%d" % edge)
		if node == null or board.ships[edge] == null:
			continue
		var rest := ShipPlacement.pose(board, geometry, edge, int(board.ships[edge])).origin.y
		node.position.y = rest + (PICKED_SHIP_LIFT if edge == _picked_ship else 0.0)


func _match_render_size() -> void:
	_render_size_pending = false
	var physical := RenderSize.of(self)
	if physical.x < 1 or physical.y < 1:
		return
	_container.scale = size / Vector2(physical)
	_container.size = Vector2(physical)
	_viewport.size = physical
	_viewport.size_2d_override = Vector2i(size.round())


## One update per frame however many window signals a maximize sends; the render size is set only from the window and
## the control's size, so applying it never triggers another request.
func _request_render_size() -> void:
	if _render_size_pending:
		return
	_render_size_pending = true
	_match_render_size.call_deferred()


## The 3D render target's size in physical pixels.
func render_size() -> Vector2i:
	return _viewport.size


func _on_resized() -> void:
	_match_render_size()
	camera_rig.set_viewport_size(size)
	_place_fixtures()
	_update_hover()


## The top edge of the own hand tray's count chips in pixels of this control, where the trade panel's bottom edge stands.
func tray_top() -> float:
	var top := size.y
	for point in table_hud.hand.chip_points():
		top = minf(top, camera_rig.project(point).y)
	return top - TRADE_CHIP_REACH


## The pixel of this control under the dice tray's front edge; infinite while the tray has no place yet.
func tray_front_pixel() -> Vector2:
	var point := motion.tray_front()
	return Vector2(INF, INF) if point == Vector3.INF else camera_rig.project(point)


## The bank, the hand and the supply as rectangles in pixels of this control moved by `offset`: what a button must not stand on.
func fixture_pixels(offset: Vector2) -> Array[Rect2]:
	var found: Array[Rect2] = []
	for footprint in _anchors.footprints():
		var corners := PackedVector2Array()
		for ground in [footprint.position, Vector2(footprint.end.x, footprint.position.y), footprint.end, Vector2(footprint.position.x, footprint.end.y)]:
			corners.append(camera_rig.project(Vector3(ground.x, 0.0, ground.y)))
		var bounds := Rect2(corners[0] + offset, Vector2.ZERO)
		for corner in corners:
			bounds = bounds.expand(corner + offset)
		found.append(bounds)
	return found


func _place_fixtures() -> void:
	seat_anchors.geometry = geometry
	_anchors.large = geometry != null and geometry.tile_centers.size() > WaterArt.SMALL_TILES
	_anchors.tide = player != null and player.shown_view != null and player.shown_view.tide != null
	table_hud.place(_anchors, geometry.bounds if geometry != null else Rect2())
	motion.keep_tray_clear(_anchors.footprints(), _anchors.tray_ground())


func _update_hover() -> void:
	var inside := is_visible_in_tree() and Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position())
	_hover_at(get_local_mouse_position() if inside else Vector2(-1.0, -1.0))


func _hover_at(pixel: Vector2) -> void:
	_over_dice = _on_dice(pixel)
	var rack := table_hud.bank.rack
	rack.show_count_of(table_controls.nearest_hit(rack.piles, pixel) as BankRack.Pile)
	if motion.deal.is_playing():
		_set_hovered(null, null)
		return
	var control := table_controls.pick(pixel)
	var target := target_at(pixel)
	if _targets_first():
		control = null if target != null else control
	else:
		target = null if control != null else target
	_set_hovered(target, control)


## Board targets win over a table control only while a build kind is armed (the Main phase shows targets then).
func _targets_first() -> bool:
	return player != null and not table_controls.is_modal() and player.shown_view.phase is SiPhaseMain and not _targets.is_empty()


func _set_hovered(target: BoardTarget, control: TableControl) -> void:
	if control != _hovered_control:
		if _hovered_control != null:
			_hovered_control.set_hovered(false)
		_hovered_control = control
		if control != null:
			control.set_hovered(true)
			if control.enabled:
				UiSounds.play(&"sfx_ui_hover")
	if target == _hovered:
		_apply_cursor()
		return
	_hovered = target
	_apply_cursor()
	markers.show_hover(target, player.seat if player != null else 0)


func _apply_cursor() -> void:
	var hot := _hovered != null or _hovered_control != null or _over_dice
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hot else Control.CURSOR_ARROW


func _reset_camera() -> void:
	camera_rig.reset(player != null and player.animated())
	_update_hover()


## While the opening deal plays the board takes no input and shows no targets; any click or key ends the deal.
func _input(event: InputEvent) -> void:
	if not motion.deal.is_playing():
		return
	var pressed := (event is InputEventKey and (event as InputEventKey).pressed) or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	motion.deal.finish_all()


func _roll_due() -> bool:
	return _legal != null and _legal.has(SiActionRollDice) and not motion.deal.is_playing()


func _update_dice_glow() -> void:
	motion.dice.show_glow(_roll_due(), player.animated())


## Whether `pixel` lies on the dice tray while a roll is due: the whole tray takes the click, not only the dice.
func _on_dice(pixel: Vector2) -> bool:
	if not _roll_due() or table_controls.is_modal():
		return false
	var half := TableLayout.TRAY_SIZE / 2.0
	var centre := motion.tray_center()
	var outline := PackedVector2Array()
	for corner in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]:
		outline.append(camera_rig.project(centre + Vector3(corner.x * half.x, 0.0, corner.y * half.y)))
	return Geometry2D.is_point_in_polygon(pixel, outline)


func _roll_dice() -> void:
	UiSounds.play(&"sfx_ui_click")
	var matching := player.legal_of(SiActionRollDice)
	if not matching.is_empty():
		player.act(matching[0])


func _on_deal_changed() -> void:
	markers.visible = not motion.deal.is_playing()
	_update_dice_glow()
	_update_hover()
	_note_shown()


func _note_shown() -> void:
	if _shown or motion.deal.is_playing():
		return
	_shown = true
	board_shown.emit()


func _gui_input(event: InputEvent) -> void:
	if motion.deal.is_playing():
		return
	if event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion)
	elif event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMagnifyGesture:
		camera_rig.zoom_by(1.0 / (event as InputEventMagnifyGesture).factor)
		_update_hover()
	elif event is InputEventPanGesture:
		_on_pan_gesture(event as InputEventPanGesture)


func _on_motion(motion: InputEventMouseMotion) -> void:
	if _drag_button == MOUSE_BUTTON_NONE:
		_hover_at(motion.position)
		return
	_drag_distance += motion.relative.length()
	if _drag_distance <= DRAG_THRESHOLD:
		return
	if _drag_button == MOUSE_BUTTON_MIDDLE or motion.shift_pressed:
		camera_rig.pan_by(motion.relative)
	else:
		camera_rig.orbit(motion.relative)
	_update_hover()


func _on_button(button: InputEventMouseButton) -> void:
	if not button.pressed:
		if button.button_index == _drag_button:
			_drag_button = MOUSE_BUTTON_NONE
		return
	match button.button_index:
		MOUSE_BUTTON_LEFT:
			_click(button.position)
		MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			_drag_button = button.button_index
			_drag_distance = 0.0
		MOUSE_BUTTON_WHEEL_UP:
			camera_rig.zoom_by(WHEEL_ZOOM)
			_update_hover()
		MOUSE_BUTTON_WHEEL_DOWN:
			camera_rig.zoom_by(1.0 / WHEEL_ZOOM)
			_update_hover()


func _click(pixel: Vector2) -> void:
	if player == null or geometry == null or motion.deal.is_playing():
		return
	var control := table_controls.pick(pixel)
	var target := target_at(pixel)
	if _targets_first() and target != null:
		control = null
	if control != null:
		accept_event()
		UiSounds.play(&"sfx_ui_click")
		control.activated.emit()
		_update_hover()
		return
	if target == null and _on_dice(pixel):
		accept_event()
		_roll_dice()
		return
	if target == null:
		if _picked_ship >= 0:
			pick_ship(_picked_ship)
		elif table_controls.pick_disabled(pixel) != null:
			UiSounds.play(&"sfx_ui_disabled")
		return
	accept_event()
	_activate(target)


## A movable ship is picked (or put back); a corsair tile with several victims asks whom; anything else is sent.
func _activate(target: BoardTarget) -> void:
	if target.progress_target != null:
		UiSounds.play(&"sfx_ui_click")
		progress_target_chosen.emit(target.progress_target)
		return
	if not target.step.is_empty():
		_activate_step(target)
		return
	if target.kind == BoardTarget.Kind.SHIP:
		UiSounds.play(&"sfx_ui_click")
		pick_ship(int(target.action.get("from")))
		return
	if target.choices.size() > 1 and not corsair_victim_wanted.get_connections().is_empty():
		corsair_victim_wanted.emit(target.choices)
		return
	_picked_ship = -1
	player.act(target.action)


## A finishing step sends its action; any other step extends the pick (or takes the last one back).
func _activate_step(target: BoardTarget) -> void:
	UiSounds.play(&"sfx_ui_click")
	if target.sends:
		_stepped.clear()
		player.act(target.choices[0])
		return
	_stepped.pick(target.step)
	_show_targets()
	_update_hover()


func _on_pan_gesture(gesture: InputEventPanGesture) -> void:
	if gesture.shift_pressed:
		camera_rig.pan_by(-gesture.delta * KEY_PAN_PIXELS)
	else:
		camera_rig.orbit(gesture.delta * KEY_PAN_PIXELS)
	_update_hover()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or not is_visible_in_tree() or _typing():
		return
	if not _camera_key(key):
		return
	get_viewport().set_input_as_handled()
	_update_hover()


func _typing() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit


## Applies the camera shortcut of `key`; false when the key is none.
func _camera_key(key: InputEventKey) -> bool:
	if key.shift_pressed and _pan_key(key):
		return true
	match key.keycode:
		KEY_HOME:
			_reset_camera()
		KEY_Q:
			camera_rig.rotate_by(-KEY_ROTATE_DEGREES)
		KEY_E:
			camera_rig.rotate_by(KEY_ROTATE_DEGREES)
		KEY_PAGEUP:
			camera_rig.tilt_by(KEY_TILT_DEGREES)
		KEY_PAGEDOWN:
			camera_rig.tilt_by(-KEY_TILT_DEGREES)
		KEY_EQUAL, KEY_PLUS:
			camera_rig.zoom_by(WHEEL_ZOOM)
		KEY_MINUS:
			camera_rig.zoom_by(1.0 / WHEEL_ZOOM)
		_:
			return false
	return true


func _pan_key(key: InputEventKey) -> bool:
	var step := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
	if not step.has(key.keycode):
		return false
	camera_rig.pan_by(step[key.keycode] * KEY_PAN_PIXELS)
	return true
