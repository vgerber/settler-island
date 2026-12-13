class_name ProgressCardText
extends RefCounted
## The face of every progress card: title, deck, medallion glyph, effect text, when it is played and how many of it
## the deck holds (doc/plans/tide-and-watchfires.md). The server's rules decide what is legal; this is only text.

const PRE_ROLL := "Before your roll"
const AFTER_ROLL := "After your roll"
const POINT := "1 point"
const DECK_THEMES := {
	SiTrack.HARBOUR: "Harbour: trade and the Pedlar",
	SiTrack.LAMPLIGHTERS: "Lamplighters: watchfires and theft",
	SiTrack.FOUNDRY: "Foundry: building and luck",
}

## Per card: [title, deck, glyph, effect, copies].
static var _faces := {
	SiProgressCard.MARKET_BELL: ["Market Bell", SiTrack.HARBOUR, "coin", "Name a resource. Every other seat gives you up to 2 of it.", 4],
	SiProgressCard.CARGO_CLAIM: ["Cargo Claim", SiTrack.HARBOUR, "bale", "Name a commodity. Every other seat holding it gives you 1.", 2],
	SiProgressCard.PEDLAR: ["Pedlar", SiTrack.HARBOUR, "pedlar", "Place or move the Pedlar next to your building.", 6],
	SiProgressCard.SAIL_BARGAIN: ["Sail Bargain", SiTrack.HARBOUR, "sail", "This turn one named resource or commodity trades 2:1 with the bank.", 2],
	SiProgressCard.GUILD_FACTOR: ["Guild Factor", SiTrack.HARBOUR, "hand", "Take 2 random cards from a seat with more public points.", 2],
	SiProgressCard.HARBOUR_EXCHANGE: ["Harbour Exchange", SiTrack.HARBOUR, "swap", "Give each other seat holding a commodity 1 resource; each gives you 1 of the commodity it holds most of.", 2],
	SiProgressCard.WATCH_PATROL: ["Watch Patrol", SiTrack.LAMPLIGHTERS, "sword", "Move the robber and steal 1 card from every seat with a building on that tile.", 2],
	SiProgressCard.SEA_CHARTER: ["Sea Charter", SiTrack.LAMPLIGHTERS, "star", "Shown the moment you draw it. It never uses a hand slot.", 1],
	SiProgressCard.TURNCOAT: ["Turncoat", SiTrack.LAMPLIGHTERS, "flame_solid", "Remove an enemy watchfire; place a free one of the same rank if you have one in supply.", 2],
	SiProgressCard.ENVOY: ["Envoy", SiTrack.LAMPLIGHTERS, "road", "Remove an open-ended road of any seat, or move one of yours.", 2],
	SiProgressCard.WHISPER: ["Whisper", SiTrack.LAMPLIGHTERS, "flame", "Displace an enemy watchfire next to one of your roads, as if moving onto it.", 2],
	SiProgressCard.SAPPER: ["Sapper", SiTrack.LAMPLIGHTERS, "hammer", "Every other seat with at least your public points discards half its hand, drawn at random.", 2],
	SiProgressCard.LOOKOUT: ["Lookout", SiTrack.LAMPLIGHTERS, "eye", "Take one random progress card from a seat.", 3],
	SiProgressCard.MUSTER: ["Muster", SiTrack.LAMPLIGHTERS, "flame", "Light all your watchfires for free.", 2],
	SiProgressCard.BANQUET: ["Banquet", SiTrack.LAMPLIGHTERS, "feast", "Every seat with more public points gives you 2 random cards.", 2],
	SiProgressCard.SET_THE_DICE: ["Set the Dice", SiTrack.FOUNDRY, "dice", "Choose both production dice. The event die still rolls.", 2],
	SiProgressCard.HOIST: ["Hoist", SiTrack.FOUNDRY, "check", "Raise one track by one level for 1 commodity less.", 2],
	SiProgressCard.STONE_MASON: ["Stone Mason", SiTrack.FOUNDRY, "wall", "Build a wall for free.", 1],
	SiProgressCard.SWAP_CHIPS: ["Swap Chips", SiTrack.FOUNDRY, "swap", "Swap two number chips, neither a 2, 12, 6 or 8.", 2],
	SiProgressCard.GOOD_HARVEST: ["Good Harvest", SiTrack.FOUNDRY, "wheat", "Take 2 wheat per wheat tile next to your buildings (the robber's tile excluded).", 2],
	SiProgressCard.RAISE_THE_BEAMS: ["Raise the Beams", SiTrack.FOUNDRY, "city", "Upgrade one of your settlements to a city at once for 2 ore and 1 wheat.", 2],
	SiProgressCard.DEEP_SEAM: ["Deep Seam", SiTrack.FOUNDRY, "anvil", "Take 2 ore per ore tile next to your buildings (the robber's tile excluded).", 2],
	SiProgressCard.CORNERSTONE: ["Cornerstone", SiTrack.FOUNDRY, "star", "Shown the moment you draw it. It never uses a hand slot.", 1],
	SiProgressCard.ROAD_CREW: ["Road Crew", SiTrack.FOUNDRY, "road", "Build 2 roads for free.", 2],
	SiProgressCard.FORGE_HANDS: ["Forge Hands", SiTrack.FOUNDRY, "flame_solid", "Promote up to 2 of your watchfires by one rank for free.", 2],
}


static func title(card: String) -> String:
	return _faces[card][0] if _faces.has(card) else card


static func deck(card: String) -> String:
	return _faces[card][1] if _faces.has(card) else SiTrack.HARBOUR


static func glyph(card: String) -> String:
	return _faces[card][2] if _faces.has(card) else "pcard"


static func effect(card: String) -> String:
	return _faces[card][3] if _faces.has(card) else ""


static func copies(card: String) -> int:
	return _faces[card][4] if _faces.has(card) else 0


static func is_point_card(card: String) -> bool:
	return card == SiProgressCard.SEA_CHARTER or card == SiProgressCard.CORNERSTONE


## The pre-roll card is the only one played before the roll.
static func is_pre_roll(card: String) -> bool:
	return card == SiProgressCard.SET_THE_DICE


static func timing(card: String) -> String:
	if is_point_card(card):
		return POINT
	return PRE_ROLL if is_pre_roll(card) else AFTER_ROLL


## The sentence asking for the next target of a card, by the kind of the target.
static func ask(target: SiProgressTarget) -> String:
	if target is SiProgressTargetSeat:
		return "Choose a seat"
	if target is SiProgressTargetResource:
		return "Name a resource"
	if target is SiProgressTargetCommodity:
		return "Name a commodity"
	if target is SiProgressTargetTrack:
		return "Choose a track"
	if target is SiProgressTargetDie:
		return "Choose a die value"
	if target is SiProgressTargetTile:
		return "Pick a tile on the board"
	if target is SiProgressTargetCorner:
		return "Pick a corner on the board"
	if target is SiProgressTargetEdge:
		return "Pick a road on the board"
	return "Choose"


## Whether a target is picked on the board by the 3D table, not in the HUD.
static func is_board_target(target: SiProgressTarget) -> bool:
	return target is SiProgressTargetTile or target is SiProgressTargetCorner or target is SiProgressTargetEdge


## A stable text of a target, to compare sequences.
static func key(target: SiProgressTarget) -> String:
	return JSON.stringify(target.to_dict())
