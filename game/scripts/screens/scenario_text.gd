class_name ScenarioText
extends RefCounted
## The scenario maps of the create form, the lobby table and the lobby room: names, one-line hints and the seat limit.
## The points to win of a map are the server's `Scenario::points_to_win`.

## The maps take 3 or 4 seats; 5 and 6 seat maps follow later.
const MAX_MAP_SEATS := 4
const NAMES := {
	SiScenario.CLASSIC: "Classic",
	SiScenario.OUTER_REEFS: "Outer Reefs",
	SiScenario.MISTY_REACH: "Misty Reach",
	SiScenario.SCATTERED_ISLES: "Scattered Isles",
}
const HINTS := {
	SiScenario.CLASSIC: "One island, no ships",
	SiScenario.OUTER_REEFS: "A home island and four islets: ships, landfall, a lode, the corsair",
	SiScenario.MISTY_REACH: "A home island and a misty sea to chart; no corsair",
	SiScenario.SCATTERED_ISLES: "Three or four islands, two lodes, the corsair",
}
const POINTS := {
	SiScenario.CLASSIC: SiLimits.DEFAULT_POINTS_TO_WIN,
	SiScenario.OUTER_REEFS: 13,
	SiScenario.MISTY_REACH: 13,
	SiScenario.SCATTERED_ISLES: 14,
}


static func name_of(scenario: String) -> String:
	return str(NAMES.get(scenario, NAMES[SiScenario.CLASSIC]))


## False for the classic map and for lobbies that predate scenarios (an empty value).
static func is_map(scenario: String) -> bool:
	return NAMES.has(scenario) and scenario != SiScenario.CLASSIC


## "Map: Outer Reefs", empty for the classic map.
static func summary(scenario: String) -> String:
	return "Map: " + name_of(scenario) if is_map(scenario) else ""
