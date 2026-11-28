class_name SeatPulses
extends MotionLayer
## The stand of a seat swells for a moment when something happens to it that has no card in flight: it makes or
## answers or withdraws a trade offer, or its turn starts.

const OFFER_SCALE := 1.1
const ANSWER_SCALE := 1.06
const TURN_SCALE := 1.08
const SWELL_SECONDS := 0.12

var scene: BoardScene = null
var _stands: Array[Node3D] = []


func finish_all() -> void:
	super.finish_all()
	for stand in _stands:
		if is_instance_valid(stand):
			stand.scale = Vector3.ONE
	_stands.clear()


func offered(event: SiEventTradeOffered) -> void:
	if event.seat == player.seat:
		player.play_sound(&"sfx_trade_sent")
	elif EventCues.addressed_to(event, player.seat):
		player.play_sound(&"sfx_trade_offer")
	_pulse(event.seat, OFFER_SCALE)


func answered(event: SiEventTradeAnswered) -> void:
	_pulse(event.seat, ANSWER_SCALE)


func cancelled(event: SiEventTradeCancelled) -> void:
	_pulse(event.seat, ANSWER_SCALE)


func turn_started(event: SiEventTurnStarted) -> void:
	_pulse(event.seat, TURN_SCALE)


func _pulse(seat: int, swell: float) -> void:
	var stand := scene.stand_node(seat)
	if stand == null:
		return
	_stands.append(stand)
	var tween := _tween()
	tween.tween_property(stand, "scale", Vector3.ONE * swell, SWELL_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(stand, "scale", Vector3.ONE, SWELL_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
