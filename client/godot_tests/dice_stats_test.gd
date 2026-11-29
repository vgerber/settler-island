extends SceneTree
## Runs inside a copy of the game project: the dice popup sums the totals of every seat from the view, shows the
## rolls and sevens, and its expected markers grow with the rolls (rolls times the odds of each total).
## Usage: godot --headless --path <copy of client/godot> -s dice_stats_test.gd


func _initialize() -> void:
	var popup := HudDiceStatsPopup.new()
	root.add_child(popup)
	popup.show()
	await process_frame
	await process_frame
	var failure := _failure(popup)
	popup.free()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "DICE_STATS_OK" if failure.is_empty() else "DICE_STATS_FAILED " + failure)


func _failure(popup: HudDiceStatsPopup) -> String:
	var first: Array[int] = [0, 1, 2, 3, 4, 3, 2, 1, 0, 0, 0]
	var second: Array[int] = [1, 0, 0, 1, 2, 3, 1, 0, 1, 0, 2]
	popup.show_view(_view([first, second]), false)
	var expected_counts: Array[int] = [1, 1, 2, 4, 6, 6, 3, 1, 1, 0, 2]
	if popup.chart.counts != expected_counts:
		return "the chart shows %s instead of the summed %s" % [popup.chart.counts, expected_counts]
	if popup.chart.rolls() != 27:
		return "the chart counts %d rolls instead of 27" % popup.chart.rolls()
	var texts := _texts(popup)
	if not texts.has("Rolls  27") or not texts.has("Sevens  6  (expected 4.5)"):
		return "the summary reads %s" % [texts]
	var seven_marker := popup.chart.marker_height(5)
	if not is_equal_approx(popup.chart.expected(5), 4.5) or not is_equal_approx(seven_marker, popup.chart.marker_height(0) * 6.0):
		return "the expected markers do not follow the odds: %f for a 7" % seven_marker
	popup.show_view(_view([first, second, first, second]), false)
	if not is_equal_approx(popup.chart.expected(5), 9.0) or not is_equal_approx(popup.chart.expected(10), 1.5):
		return "after 54 rolls a 7 is expected %f times instead of 9" % popup.chart.expected(5)
	# Twice the rolls halve the pixels per roll, so the marker of the 7 stands where it stood.
	if not is_equal_approx(popup.chart.marker_height(5), seven_marker):
		return "the marker of the 7 moved from %f to %f with every count doubled" % [seven_marker, popup.chart.marker_height(5)]
	return ""


func _view(totals: Array) -> SiPlayerView:
	var view := SiPlayerView.new()
	for seat in totals.size():
		var player := SiPublicPlayerView.new()
		player.seat = seat
		player.dice_totals.assign(totals[seat])
		view.players.append(player)
	return view


func _texts(node: Node) -> Array:
	var result := []
	for label in node.find_children("*", "Label", true, false):
		result.append((label as Label).text)
	return result
