# UI style pass: one look in every corner

The user approved the docked trade panel mockup (`~/table-ui-drafts/trade_concept_c2_offer.png`,
`trade_concept_c2_bank.png`, source `~/table-ui-drafts/src_c/gen.py`) on 2026-11-29 and asked that the whole UI match
it. Today the screens drift: connect and lobby screens are flat cream boxes on a plain brown background with teal and
red buttons, settings and history are plain popups with teal switches, the trade mat is green felt, game over uses a
teal button. Before shots: run `tools/game_screenshots.gd` and `tools/screenshot.gd` (see their headers).

## The style ("workshop")
Every 2D surface is a **frame**: a wooden title band on top of a paper body.
- **Frame:** body `PAPER` `#F6EEDC`, 3 px walnut border `#5A3E2A`, a 2 px brass hairline `#C9A46A` outside it, radius
  14, a hard walnut drop edge (`0 10 0 #3A2717`) and a soft shadow. Small frames (status cards, toasts, the turn card)
  use the same border and paper but no band; their name row acts as the title.
- **Title band:** walnut stripes (`#6A4A30`/`#6F4E33`/`#654630`, drawn as a small tiled texture, not a gradient
  override per widget), 3 px `#3F2B1A` bottom rule, Bitter Bold title in cream `#F4EBD6` with a 2 px dark text
  shadow, an optional one-line note in Atkinson `#F0E2C2` (bold parts `#FFE7A6`), icon buttons at the right.
- **Well:** inset area `#EADFC6`, 2 px `#CDB993` border, radius 10, inner shadow look; section label in Bitter Bold
  15 px upper case `#5A3E2A` with a muted note at the right.
- **Buttons:**
  - Primary: plum `#5B3FA0`, border `#34225F`, white bold text, 3 px bottom drop (End turn, Create, Connect,
    Start game, Ask players). One primary per frame.
  - Secondary: paper `#FFF8E6`, 2 px walnut border, walnut text (Withdraw, Refresh, Leave, Back to lobbies).
  - Danger: secondary with danger text `#A3332A` and border; never a filled red button.
  - Icon: brass gradient square (`#E8C77C` to `#B08A4A`), border `#8E6A28`, 3 px drop (close, push down, settings,
    history).
- **Choice tile** (the "Trade with" partner): paper tile with avatar disc, name and a state line; states normal,
  ready (gold glow `#FFE08A`, "Click to trade" hint), waiting (yellow badge), declined (faded, red badge),
  unavailable (dashed border, grey avatar). Used for trade partners, the bank, robber victims, lobby seats.
- **Switch:** walnut track, brass knob; on = knob right and track `#5B3FA0`.
- **Slider:** walnut groove, brass grabber; fill plum.
- **Inputs:** paper `#FFF8E6`, 2 px `#CDB993` border, focus border brass dark `#8E6A28`.
- **Rate badge:** grey pill `#D9CBAE` for 4:1, teal `#2F7A8A` for port rates. Teal is reserved for the bank and ports.
- **Screen background** (connect, lobbies): the table wood (the same walnut planks as the 3D table), never a flat fill.
- Fonts: Bitter Bold for titles, counts and numbers; Atkinson Hyperlegible for everything else (unchanged).

Colours live in `Palette` (new names: `PAPER`, `WELL`, `WELL_BORDER`, `WALNUT`, `WALNUT_DARK`, `WALNUT_GROOVE`,
`BRASS`, `BRASS_LIGHT`, `BRASS_DARK`, `PLUM`, `PLUM_DARK`, `GLOW`, `PORT_TEAL`); `tools/blender/palette.json` is
regenerated. Widgets take looks only from theme type variations built in `tools/build_theme.gd`, never from overrides.

## Interfaces (wave 1 fixes them)
- Theme variations: `FramePanel` (PanelContainer, paper body, no band), `TitleBand` (PanelContainer, walnut texture),
  `TitleLabel`, `TitleNote`, `WellPanel`, `WellLabel`, `PrimaryButton`, `SecondaryButton`, `DangerButton` (restyled),
  `IconButton`, `ChoiceTile` (Button), `RateBadge`, `PortBadge`. `AccentButton` and `GhostButton` callers move to the
  new ones and the old variations go.
- `scripts/hud/ui_frame.gd`, `class_name UiFrame extends PanelContainer`: `static func create(title: String) ->
  UiFrame`; `note(text: String)` (BBCode bold allowed), `add_header_button(icon: Texture2D, tooltip: String,
  on_pressed: Callable) -> Button`, `body: VBoxContainer`. Every popup, dialog and screen box is a `UiFrame`.
- `HudUi.well(title: String, note := "") -> PanelContainer` with its content box, `HudUi.choice_tile(...)`.

## Waves
1. **Foundation** (one agent): palette names, `build_theme.gd` variations, regenerated `main_theme.tres`, `UiFrame`,
   `HudUi.well/choice_tile`, a style gallery `tools/ui_style_gallery.gd` that renders every variation and state on one
   1600x900 sheet. Existing callers keep working (old variations remain until wave 2 moves them).
2. In parallel, file-disjoint:
   - A. Screens: `connect_screen`, `lobby_browser_screen`, `lobby_room_screen` and their `.tscn`: wood background,
     `UiFrame` boxes, lobby seats as choice tiles.
   - B. In-game popups: settings, history (ledger), discard, dev cards, resource picker, dialogs, card popup, game over
     results, toasts, turn card, status cards (border and paper only), the steal choice (victims as choice tiles in
     a small frame instead of floating red labels).
   - C. Trade panel: a 2D `UiFrame` docked above the hand tray as in the mockup, replacing the 3D trade mat (flows,
     auto-decline, push down, close and the existing tests move over); bank as the first choice tile. Before the
     offer is sent, clicking a player tile limits the offer to that player (button reads "Ask Bot 2"), as today.
3. **Cleanup and review:** remove `AccentButton`, `GhostButton`, unused palette names and the trade mat code; a fresh
   review agent renders every screen and lists anything off-style; one fix agent.

## Acceptance
- No `AccentButton`/`GhostButton` left; `grep -rn "add_theme_.*_override" scripts/hud scripts/screens` finds no colour
  or stylebox overrides (sizes for layout only).
- No teal outside bank, port badges and the 3D sea; no filled red buttons.
- Every popup, dialog and screen box is a `UiFrame`; the style gallery shows every variation and state.
- Screens and states from `tools/screenshot.gd` and `tools/game_screenshots.gd` (3D), plus the gallery, on the
  review page; the user approves them.
- Trade: the docked panel shows give and get rows with held counts and rates, bank and players as choice tiles,
  accept by click; auto-decline, push down and close work; it never covers the hand tray count chips.
- Full gate green with test counts; the mouse-only 3D playtest passes with no script errors.
