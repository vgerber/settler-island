class_name SteppedPicks
extends RefCounted
## Board actions picked in several clicks: a watchfire move (the watchfire, then the corner), a robber chase (the
## watchfire, then the tile) and a progress card's board targets (tiles, corners, edges in the card's order). Each
## action is a list of steps `[kind, id]`; the clicks so far are the prefix. The next targets are the distinct next
## steps of the actions that start with the prefix. The last picked spot stays a target: clicking it again sends the
## action the prefix already completes, or else takes the pick back.

## The action kinds picked in steps.
static var scripts: Array[Script] = [SiActionMoveWatchfire, SiActionChaseRobber, SiActionPlayProgress]

## The steps picked so far, each `[BoardTarget.Kind, id]`.
var prefix: Array = []
## The progress card whose targets show (`SiProgressCard`), "" for none.
var progress_card := ""


## The steps of `action`, or an empty list when it has a step the board cannot show (a seat, a resource, a die).
static func steps_of(action: SiAction) -> Array:
	if action is SiActionMoveWatchfire:
		return [[BoardTarget.Kind.CORNER, action.from], [BoardTarget.Kind.CORNER, action.to]]
	if action is SiActionChaseRobber:
		return [[BoardTarget.Kind.CORNER, action.corner], [BoardTarget.Kind.TILE, action.tile]]
	if not action is SiActionPlayProgress:
		return []
	var steps := []
	for target in (action as SiActionPlayProgress).targets:
		if target is SiProgressTargetTile:
			steps.append([BoardTarget.Kind.TILE, target.tile])
		elif target is SiProgressTargetCorner:
			steps.append([BoardTarget.Kind.CORNER, target.corner])
		elif target is SiProgressTargetEdge:
			steps.append([BoardTarget.Kind.EDGE, target.edge])
		else:
			return []
	return steps


## The legal actions of `script` the board can pick, with their steps: `[[action, steps], ...]`.
func candidates(actions: Array[SiAction]) -> Array:
	var found := []
	for action in actions:
		if action is SiActionPlayProgress and (action as SiActionPlayProgress).card != progress_card:
			continue
		var steps := steps_of(action)
		if steps.is_empty():
			continue
		found.append([action, steps])
	return found


## The candidates that start with the prefix; the prefix is dropped when none does (the view moved on).
func matching(found: Array) -> Array:
	var result := found.filter(func(entry: Array) -> bool: return _starts_with(entry[1], prefix))
	if result.is_empty() and not prefix.is_empty():
		prefix.clear()
		return found
	return result


## Steps every remaining candidate shares are picked at once (a displaced watchfire's only start, a lone watchfire).
func skip_shared(found: Array) -> Array:
	var remaining := matching(found)
	while not remaining.is_empty():
		var next := _next_steps(remaining)
		var complete := remaining.any(func(entry: Array) -> bool: return (entry[1] as Array).size() == prefix.size())
		if next.size() != 1 or complete:
			break
		prefix.append(next.values()[0])
		remaining = matching(found)
	return remaining


## The next step of every remaining candidate, keyed "kind id", each with the candidates through it.
static func _next_steps_with(remaining: Array, depth: int) -> Dictionary:
	var next := {}
	for entry: Array in remaining:
		var steps: Array = entry[1]
		if steps.size() <= depth:
			continue
		var key := "%d %d" % steps[depth]
		if not next.has(key):
			next[key] = {"step": steps[depth], "actions": []}
		(next[key]["actions"] as Array).append(entry[0])
	return next


func _next_steps(remaining: Array) -> Dictionary:
	var result := {}
	var with_actions := _next_steps_with(remaining, prefix.size())
	for key: String in with_actions:
		result[key] = with_actions[key]["step"]
	return result


## `[[step, actions, sends], ...]`: the next steps, and the last picked step, whose click sends the completed action
## (`sends` true) or takes the pick back.
func targets(remaining: Array) -> Array:
	var result := []
	var with_actions := _next_steps_with(remaining, prefix.size())
	for key: String in with_actions:
		var actions: Array = with_actions[key]["actions"]
		var finishes := actions.size() == 1 and (actions[0] as SiAction) != null and steps_of(actions[0]).size() == prefix.size() + 1
		result.append([with_actions[key]["step"], actions, finishes])
	if prefix.is_empty():
		return result
	var complete := remaining.filter(func(entry: Array) -> bool: return (entry[1] as Array).size() == prefix.size())
	var back: Array = complete.map(func(entry: Array) -> SiAction: return entry[0]) if not complete.is_empty() else remaining.map(func(entry: Array) -> SiAction: return entry[0])
	result.append([prefix[-1], back, not complete.is_empty()])
	return result


## A click on `step`: the last picked step takes the pick back, any other extends the prefix.
func pick(step: Array) -> void:
	if not prefix.is_empty() and prefix[-1] == step:
		prefix.pop_back()
		return
	prefix.append(step)


func clear() -> void:
	prefix.clear()


static func _starts_with(steps: Array, start: Array) -> bool:
	if steps.size() < start.size():
		return false
	for index in start.size():
		if steps[index] != start[index]:
			return false
	return true
