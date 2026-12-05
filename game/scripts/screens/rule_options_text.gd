class_name RuleOptionsText
extends RefCounted
## The names and one-line hints of the rule options, and the short line that lists the active ones.

## Keys are the `SiRuleOptions` property names, in the order the form and every list show them.
const NAMES := {
	"newcomer_shelter": "Newcomer shelter",
	"even_dice": "Even dice",
	"harbour_master": "Harbour master",
}
const HINTS := {
	"newcomer_shelter": "Robber spares players on 2 or fewer points",
	"even_dice": "Rolls come from a shuffled deck of all 36 results",
	"harbour_master": "+2 points for the most port buildings, at least 3",
}
## Shown as the tooltip of a switch; the hint is its short form.
const DETAILS := {
	"newcomer_shelter": "The robber spares players with 2 points or fewer until round 30",
	"even_dice": "Rolls come from a shuffled deck of all 36 results",
	"harbour_master": "+2 points for the most port buildings, at least 3",
}


## "Rules: Even dice, Harbour master", empty when every option is off.
static func summary(rules: SiRuleOptions) -> String:
	var active: Array[String] = []
	for key: String in NAMES:
		if rules.get(key):
			active.append(NAMES[key])
	return "" if active.is_empty() else "Rules: " + ", ".join(active)
