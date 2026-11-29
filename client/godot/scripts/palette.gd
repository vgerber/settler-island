class_name Palette
extends RefCounted
## The colours of doc/design/visual-style.md section 1, shared by the board, the HUD and the theme.

## Terrain fills by `SiResource` value.
const RESOURCE_COLORS := {
	SiResource.CLAY: Color("#B5653D"),
	SiResource.WOOD: Color("#33603D"),
	SiResource.SHEEP: Color("#A2C46A"),
	SiResource.WHEAT: Color("#EDC24F"),
	SiResource.ORE: Color("#7A8492"),
}
## Motif colours drawn on top of each terrain, same keys.
const RESOURCE_PATTERN_COLORS := {
	SiResource.CLAY: Color("#8E4A2A"),
	SiResource.WOOD: Color("#244A2D"),
	SiResource.SHEEP: Color("#86A852"),
	SiResource.WHEAT: Color("#C99A2E"),
	SiResource.ORE: Color("#4C474D"),
}
const DESERT := Color("#EADDB6")
const DESERT_PATTERN := Color("#D3C291")
const FLEECE := Color("#F6F1E4")

## Crimson, Cobalt, Rose, Plum: hues the terrain does not use, with a light (Rose) and a dark (Plum) seat for the lightness spread.
const SEAT_COLORS: Array[Color] = [Color("#D41F3A"), Color("#2F4FE0"), Color("#FF8AC0"), Color("#4A2680")]
const SEAT_NAMES: Array[String] = ["Crimson", "Cobalt", "Rose", "Plum"]
const OUTLINE := Color("#231C17")
const KEYLINE := Color("#F4EFE3")
const LIGHT_SEAT := 2
const DARK_SEAT := 3

const TABLE := Color("#2A1F19")
const PARCHMENT := Color("#F2E8D2")
const PARCHMENT_DEEP := Color("#E6D8BA")
const CARD_STOCK := Color("#FBF5E6")
const INK := Color("#2E241C")
const INK_MUTED := Color("#6B5A45")
const CREAM := Color("#F3EADB")
const CREAM_MUTED := Color("#BFAE95")
## The hover rim and "you can act" glow of the 3D table fixtures, nothing else.
const LANTERN := Color("#FFF1C9")
const BORDER := Color("#8A6A44")
const ACCENT := Color("#1E6B63")
const DANGER := Color("#A3332A")
## Danger text on the dark bars, where DANGER is too dim.
const DANGER_ON_DARK := Color("#F08A78")
const FOCUS_ON_DARK := Color("#E8A93A")
const FOCUS_ON_LIGHT := Color("#8C5A0E")
const HOT_NUMBER := Color("#B5281F")

## Theme-only shades: buttons, disabled states, rules, overlays.
const BUTTON := Color("#E2D3B2")
const BUTTON_HOVER := Color("#EADDBE")
const BUTTON_PRESSED := Color("#D3C29C")
const BUTTON_HOVER_BORDER := Color("#6E5233")
const DISABLED_FILL := Color("#D9CDB5")
const DISABLED_BORDER := Color("#C2B597")
const DISABLED_TEXT := Color("#7A6E5E")
const RULE := Color("#C9B48E")
const RULE_FAINT := Color("#C9B48E66")
const ACCENT_HOVER := Color("#26807A")
const ACCENT_PRESSED := Color("#15524C")
const ACCENT_SELECTION := Color("#1E6B6366")
const DANGER_HOVER := Color("#B8443A")
const DANGER_PRESSED := Color("#86271F")
const GHOST_HOVER := Color("#FFFFFF1A")
const GHOST_PRESSED := Color("#FFFFFF26")
const CREAM_DISABLED := Color("#BFAE9599")
const TABLE_PANEL := Color("#3A2C23")
const TABLE_PANEL_BORDER := Color("#4E3B2E")
const LOG_CUT := Color("#C9A46A")
const LOG_BARK := Color("#7A4E2B")
## The workshop style of doc/plans/ui-style-pass.md: a walnut title band over a paper body, wells, brass icon buttons.
const PAPER := Color("#F6EEDC")
const PAPER_LIGHT := Color("#FFF8E6")
const WELL := Color("#EADFC6")
const WELL_BORDER := Color("#CDB993")
const WELL_FAINT := Color("#F1E8D4")
const WELL_MUTED := Color("#6E5A44")
const WALNUT := Color("#5A3E2A")
const WALNUT_DARK := Color("#3A2717")
const WALNUT_GROOVE := Color("#3F2B1A")
const BAND_STRIPE_A := Color("#6A4A30")
const BAND_STRIPE_B := Color("#6F4E33")
const BAND_STRIPE_C := Color("#654630")
const BAND_HIGHLIGHT := Color("#8A6540")
const BAND_TEXT := Color("#F4EBD6")
const BAND_NOTE := Color("#F0E2C2")
const BAND_BOLD := Color("#FFE7A6")
const BAND_TEXT_SHADOW := Color("#2E1E10")
const BRASS := Color("#C9A46A")
const BRASS_LIGHT := Color("#E8C77C")
const BRASS_DARK := Color("#8E6A28")
const BRASS_HIGHLIGHT := Color("#F3DDA6")
const BRASS_SHADOW := Color("#6D4F1C")
const BRASS_LOW := Color("#B08A4A")
const PLUM := Color("#5B3FA0")
const PLUM_HOVER := Color("#6B4FB8")
const PLUM_PRESSED := Color("#4C3390")
const PLUM_DARK := Color("#34225F")
const GLOW := Color("#FFE08A")
const GLOW_FILL := Color("#FFF3C9")
const PORT_TEAL := Color("#2F7A8A")
const RATE_GREY := Color("#D9CBAE")
const BADGE_YES := Color("#5DAA5B")
const BADGE_NO := Color("#C24B3E")
const ANSWER_YES_TEXT := Color("#2F6B2E")
const ANSWER_NO_TEXT := Color("#9B3A2F")
## Board-only colours: sea, props, targets.
const SEA := Color("#2A6672")
const WAVE := Color("#357A86")
const SHOAL := Color("#3E8790")
const SAND := Color("#D9C48F")
const CHIP_RIM := Color("#7A5E3A")
const PIER := Color("#7B5634")
const PIER_TIE := Color("#5C3F26")
const TARGET := Color("#F3C54A")
const TARGET_HALO := Color("#231C17", 0.45)
const ROBBER := Color("#3A3036")
const SHADOW := Color(0.0, 0.0, 0.0, 0.28)
const SHADOW_SOFT := Color(0.0, 0.0, 0.0, 0.3)
const PINE_LIGHT := Color("#4F8457")
const DESERT_ROCK := Color("#B9A777")
const PEAK_SNOW := Color("#DCE0E5")
const CLEAR := Color(0, 0, 0, 0)


## WCAG contrast ratio of two colours, 1 to 21.
static func contrast(first: Color, second: Color) -> float:
	var lighter := maxf(_relative_luminance(first), _relative_luminance(second))
	var darker := minf(_relative_luminance(first), _relative_luminance(second))
	return (lighter + 0.05) / (darker + 0.05)


## Dark ink or white, whichever reads better on `fill`.
static func readable_on(fill: Color) -> Color:
	return INK if contrast(INK, fill) > contrast(Color.WHITE, fill) else Color.WHITE


static func _relative_luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


static func seat_color(seat: int) -> Color:
	return SEAT_COLORS[seat % SEAT_COLORS.size()]


## The dark line around a piece; Plum inverts it so its dark fill still separates.
static func seat_outline(seat: int) -> Color:
	return KEYLINE if seat % SEAT_COLORS.size() == DARK_SEAT else OUTLINE


## The outer halo around the outline.
static func seat_keyline(seat: int) -> Color:
	var wrapped := seat % SEAT_COLORS.size()
	if wrapped == DARK_SEAT:
		return OUTLINE
	return KEYLINE


static func resource_color(resource: String) -> Color:
	if not RESOURCE_COLORS.has(resource):
		push_error("Palette: unknown resource '%s'" % resource)
		return Color.MAGENTA
	return RESOURCE_COLORS[resource]


static func resource_pattern_color(resource: String) -> Color:
	if not RESOURCE_PATTERN_COLORS.has(resource):
		push_error("Palette: unknown resource '%s'" % resource)
		return Color.MAGENTA
	return RESOURCE_PATTERN_COLORS[resource]
