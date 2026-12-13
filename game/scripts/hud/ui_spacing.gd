class_name UiSpacing
extends RefCounted
## The one spacing scale of the HUD (base units of the 1600x900 canvas). Surfaces use these names, not literals.

const SCALE := [4, 8, 12, 16, 24, 40]
const SPACE_XS := 4
const SPACE_S := 8
const SPACE_M := 12
const SPACE_L := 16
const SPACE_XL := 24
const SPACE_XXL := 40
## Distance of HUD parts from the screen edge; the menu column keeps its wider one.
const SCREEN_MARGIN := 12
const MENU_MARGIN := 40
## Gap between sibling buttons, stacked frames and toasts.
const GAP := 8
## Body width of the popups opened from the corner buttons.
const POPUP_WIDTH := 440
## Height of buttons, inputs and dropdowns.
const MIN_CONTROL_HEIGHT := 40
## The button sizes: one standard (End turn, ships, tide actions, trade actions), one wide for the longest text
## ("End build turn" with its clock), the prominent roll button, and the two icon buttons (corner, title band).
const BUTTON_SIZE := Vector2(120.0, MIN_CONTROL_HEIGHT)
const BUTTON_WIDE_SIZE := Vector2(190.0, MIN_CONTROL_HEIGHT)
const BUTTON_ROLL_SIZE := Vector2(170.0, 54.0)
const ICON_BUTTON := 48.0
const ICON_BUTTON_SMALL := 34.0
## Height of the title band of every frame.
const BAND_MIN_HEIGHT := 48
