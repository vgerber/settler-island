class_name HudDiceStatsPopup
extends HudCardPopup
## The dice statistics behind the chart button: how often each total came up against the odds, the rolls so far and
## the sevens. Follows the shown view, so it updates after every roll while open.

var chart := HudDiceChart.new()
var _player: EventPlayer = null
var _well := HudUi.well("Totals")
var _rolls_label := HudUi.label("", &"CountLabel")
var _sevens_label := HudUi.label("", &"CountLabel")


func _init() -> void:
	super("Dice")
	body.custom_minimum_size = Vector2(440.0, 0.0)
	_well.content.add_child(chart)
	body.add_child(_well)
	var summary := HudUi.hbox(24)
	summary.add_child(_rolls_label)
	summary.add_child(_sevens_label)
	body.add_child(summary)
	show_view(null, false)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_player.committed.connect(_on_committed)
	show_view(_player.shown_view, false)


## Shows the totals of every seat summed; `view` may be null before the game starts.
func show_view(view: SiPlayerView, animate: bool) -> void:
	var counts: Array[int] = []
	counts.resize(HudDiceChart.TOTAL_COUNT)
	if view != null:
		for player in view.players:
			for index in mini(player.dice_totals.size(), HudDiceChart.TOTAL_COUNT):
				counts[index] += player.dice_totals[index]
	chart.show_counts(counts, animate)
	var rolls := chart.rolls()
	_well.note_label.text = "plum line: expected" if rolls > 0 else "no rolls yet"
	_rolls_label.text = "Rolls  %d" % rolls
	_sevens_label.text = "Sevens  %d  (expected %.1f)" % [counts[5], chart.expected(5)]


func _on_committed() -> void:
	show_view(_player.shown_view, visible and _player.animated())
