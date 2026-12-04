class_name TurnTimeText
extends RefCounted
## How the lobby screens name a turn limit in seconds (0 is off).


## The create form's choice, read after "Turn time".
static func choice(seconds: int) -> String:
	if seconds == 0:
		return "Off"
	return "%s min" % ("%.1f" % (seconds / 60.0)).trim_suffix(".0")


## A short note for the lobby list and the lobby room.
static func summary(seconds: int) -> String:
	return "no turn limit" if seconds == 0 else "%s per turn" % choice(seconds)
