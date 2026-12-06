class_name HudDiceStatsPopup
extends HudCardPopup
## The dice statistics behind the chart button: only the chart of how often each total came up against the odds.
## Follows the shown view, so it updates after every roll while open.

var chart := HudDiceChart.new()
var _player: EventPlayer = null


func _init() -> void:
	super("Dice")
	body.custom_minimum_size = Vector2(UiSpacing.POPUP_WIDTH, 0.0)
	body.add_child(chart)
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


func _on_committed() -> void:
	show_view(_player.shown_view, visible and _player.animated())
