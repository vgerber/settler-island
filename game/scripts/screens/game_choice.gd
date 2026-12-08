class_name GameChoice
extends RefCounted
## The one "Game" choice of the create form: the base game, a scenario map or the Tide and Watchfires mode. Each entry is
## exactly one (scenario, ruleset) pair, because the server refuses a map in the mode. Also the single name the lobby list
## and the room show for a lobby.

const CLASSIC_NAME := "Classic island"
const CLASSIC_HINT := "The base game: one island, no ships"


## Entries in menu order: the base game and the maps (as `SiScenario.VALUES` lists them), then the mode.
static func entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for scenario: String in SiScenario.VALUES:
		result.append({
			"scenario": scenario, "ruleset": SiRuleset.CLASSIC,
			"name": name_of(scenario, SiRuleset.CLASSIC), "hint": hint_of(scenario, SiRuleset.CLASSIC),
			"points": ScenarioText.POINTS[scenario],
			"max_seats": ScenarioText.MAX_MAP_SEATS if ScenarioText.is_map(scenario) else SiLimits.MAX_SEATS,
		})
	result.append({
		"scenario": SiScenario.CLASSIC, "ruleset": SiRuleset.TIDE_AND_WATCHFIRES,
		"name": name_of(SiScenario.CLASSIC, SiRuleset.TIDE_AND_WATCHFIRES), "hint": hint_of(SiScenario.CLASSIC, SiRuleset.TIDE_AND_WATCHFIRES),
		"points": TideText.TIDE_POINTS, "max_seats": SiLimits.MAX_SEATS,
	})
	return result


static func is_tide(ruleset: String) -> bool:
	return ruleset == SiRuleset.TIDE_AND_WATCHFIRES


static func name_of(scenario: String, ruleset: String) -> String:
	if is_tide(ruleset):
		return TideText.ruleset_name(ruleset)
	return ScenarioText.name_of(scenario) if ScenarioText.is_map(scenario) else CLASSIC_NAME


static func hint_of(scenario: String, ruleset: String) -> String:
	if is_tide(ruleset):
		return TideText.RULESET_HINTS[ruleset]
	return ScenarioText.HINTS[scenario] if ScenarioText.is_map(scenario) else CLASSIC_HINT


## "Game: Outer Reefs", empty for the base game.
static func summary(scenario: String, ruleset: String) -> String:
	if not is_tide(ruleset) and not ScenarioText.is_map(scenario):
		return ""
	return "Game: " + name_of(scenario, ruleset)
