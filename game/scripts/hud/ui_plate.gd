class_name UiPlate
extends RefCounted
## The one construction of every interactive control (doc/design/visual-style.md section 5): a raised plate with a
## rounded border and a darker lip below it; pressed, the plate sinks onto its lip. Role is carried by the fill.
## tools/build_theme.gd and tools/theme_textures.gd build every button, field, stepper, switch knob and slider grabber
## from these numbers.

const RADIUS := 8
const BORDER := 2
## The lip: how far a plate stands above the table, drawn as the extra width of its bottom border.
const LIP := 3
const PADDING_X := 16
## Above and below 18 px text (24 high), so a plate with its lip is `UiSpacing.MIN_CONTROL_HEIGHT` high.
const PADDING_TOP := 6
const PADDING_BOTTOM := 7
const FONT_SIZE := 18
