# HUD spacing and style audit

Read-only audit of the Godot 2D surfaces at `feature/expansions` (bd391e8). Shots and per-control measurement dumps
(`*.jsonl`: global rect, minimum size, theme variation, stylebox margins, font size, overrides) are in
`.build/drafts/hud-audit/`, named `<seats>p-<nn>-<surface>-<width>x<height>.png`. Layout is in base units
(1600x900 canvas, `canvas_items` stretch): the 1280x720 run is the same layout at 0.8x, the 1600x900 run at 1:1, so
every number below holds at both sizes (checked on 4 and 6 seats, both sizes; 3 and 5 seats at 1280x720).
Captured live against a local server in Tide mode through the real main scene, each surface opened by script.

Not captured (state not reachable without playing on): seeded lobby rows (`lobby_row.gd` read only), the forced
tide choice panel, lode panel, progress target panel, steal list, robber banner, roll toast, ship and piece button
columns in the main phase, game over (a 3D table menu, not 2D). Those are covered by code reading only and marked
(code) below.

## 1. The common style as it should be

Taken from `theme/main_theme.tres` and the surfaces that already agree (`UiFrame`, `UiWell`, `FramePanel`).

| Item | Value (base units) | Source |
|---|---|---|
| Spacing scale | 4, 8, 12, 16, 24, 40 | now ad hoc: separations of 0,1,2,3,4,6,8,10,12,14 occur |
| Frame border / radius | 3 px walnut border, radius 14, brass hairline and drop edge by `FrameChrome` | `FramePanel`, `frame_chrome.gd` |
| Title band | margins 18/6/12/8, title 26 px `BandTitle`, note 16 px `TitleNote`, header icon button 34x34, band height 46 | `TitleBand`, `ui_frame.gd` |
| Frame body | margins 14/10/14/12 (left/top/right/bottom), body separation 10 | `ui_frame.gd` `BODY_MARGIN` |
| Well | margins 10/6/10/8, label 15 px upper case, note 14 px | `WellPanel` |
| Card (no band) | frame border 3 + margin 8/6/8/8 for every card | now 12/6/12/8 default, 8/6/8/8 status, 8/2/8/3 compact |
| Buttons | 18 px text, margins 16/8/16/8, height 40 (primary 43 with its lip), radius 8, border 2 | `Button`, `SecondaryButton`, `PrimaryButton`, `DangerButton` |
| Inputs and dropdowns | height 40, margins 16/8/16/8, radius 8 | `OptionButton`, `LineEdit` |
| Icon buttons | 48 corner, 34 in a band, one family | `IconButton` |
| Screen edge gap | 12 for HUD parts, 40 for the menu column | `TableStatusBar.MARGIN`, `MenuColumn.MARGIN` |
| Gap between sibling buttons | 8 | |
| Gap between stacked frames or toasts | 8 | |
| Font sizes | 14 (note), 16 (small, tile name), 18 (button, notice text), 20 (body), 22 (subheading), 26 (band title), 28 (heading) | drop 12, 13, 15, 17 or make them named variations |
| Colours | ink `2e241c` text, muted `6b5a45`, danger `a3332a`, band cream `f4ebd6`; no `Color(...)` literals in HUD scripts except glyph drawing | `Palette` |
| Ink-only glyphs | all HUD strings are ASCII (checked: no emoji or symbol characters in `hud/` and `screens/`) | passes |

Rules: the left content edge of cards stacked in one column is the same; a toast and the notice use one text style;
a popup opened from a corner button right-aligns with the corner column; a button group has one height.

## 2. Findings, ranked by visibility

Count: 21 (6 high, 9 medium, 6 low).

### High

1. **Tracks and Cards buttons draw on top of open panels.** `TideButtons` is a sibling added in
   `game_screen.gd:47` above the `Board3D` that owns the trade and discard panels, and
   keeps its dock position while the trade, discard and arrival panels open: in `4p-25-trade-panel` the buttons
   (990,345 to 1206,385) cover the "YOU GET" well header; also over discard (`4p-26`) and arrival (`4p-27`).
   Fix: hide `TideButtons` while a trade, discard, choice or arrival panel is visible, or dock it clear of them
   (`game_screen.gd`, `tide_buttons.gd` `dock`).
2. **Turn card and status cards do not share a left edge.** Turn card margin 12/6/12/8 (`ui_card.gd:6` default PADDING,
   used by `table_status_bar.gd:65`), status cards 8/6/8/8 (`player_status_card.gd:78`): chip at x=27 versus x=23 in the same
   232 wide column (`4p-10-game`). Fix: turn card passes the status card padding.
3. **Turn card has uneven vertical padding.** Prompt label reserves two lines (`table_status_bar.gd:180-181`,
   46 px) but shows one: a 4 px top gap and about 36 px of empty paper below the text; at 6 seats the card is 120
   high with an empty hidden clock row (3 px separation plus 21 px) against 82-84 for a compact status card
   (`6p-10-game`: card 12,12,232,120). Fix: reserve lines only when the prompt wraps, and collapse the clock row when hidden
   (`visible=false` on the row, not an empty label of width 1).
4. **Error toast is a different style from the info toast and the notice.** Toast text: error `DangerLabel` 20 px,
   info `SmallLabel` 16 px (`table_status_bar.gd:394`); the notice uses 20/18 (`NoticeTitle*`, `NoticeText`). At width 300 the
   error "Not enough clay to build a road." wraps with an orphan "road." (72 high card vs 41 for info,
   `4p-11-status-error-toast`, `4p-12-status-info-toast`). Fix: one `ToastText` variation 16 px, error is
   `DangerLabel` colour only, width from the tide strip (372) minus padding.
5. **Notice covers the tide strip and the toasts.** `Notice` (480 wide, top 12, centred on the window,
   `notice.gd:7,19`) occupies 560 to 1040 x 12 to 119, exactly over the tide strip (650 to 1022 x 12 to 87) and the toast
   column (`4p-13-notice-error`, `4p-14-notice-info`). Stripe has margin 0 on three sides so it touches the border
   (x=563) while text sits 14 right of it. Fix: dock the notice below the strip (`BELOW_TOASTS`) or let it replace it, give the
   stripe the card padding (8 left) and use 12 for both text margins.
   Status 2026-12-13: closed, and the notice also stands above any open docked panel (`PanelDock.GROUP`, `notice.gd`), tested in `hud_popups_test.gd`.
6. **Create-lobby form leaves Quit far below the frame.** Form frame ends at y=690 while Quit sits at 820 (browser frame
   still reserves its fill height; elsewhere the gap is 16): `4p-03-create-form`. Fix: hide or un-expand the lobby table
   frame when the form shows (`lobby_browser_screen.gd`, `fill_height()` use).

### Medium

7. **Popups right-align to different edges.** Settings right edge 1588 (aligned with corner column), history 1532, dice 1476
   (`HudCardPopup.open_below` aligns each to its own button, `hud_card_popup.gd:33`); widths 420, 420, 440 body
   minimums (`hud_settings_popup.gd:16`, `hud_ledger_popup.gd:10`, `hud_dice_stats_popup.gd:12`). Fix: anchor to the corner
   column's right edge and use one width (440).
8. **Popup gap constants disagree.** `EDGE_MARGIN` 8 (`hud_card_popup.gd:7`), `GAP_BELOW_ANCHOR` 6, screen margin 12, tide
   buttons 8, turn/ship buttons 10 (`table_turn_button.gd:6`, `table_ship_buttons.gd:8`), tide choice tiles 8
   (`tide_choice_panel.gd:9`), action list tiles 10 (`hud_action_list.gd:7`), status card column 6
   (`player_status_cards.gd:12`), toast to strip 6 (`table_status_bar.gd:13`). Fix: spacing constants (4/8/12/16) in one
   `UiSpacing` and replace.
9. **Control heights drift.** Same-role controls: LineEdit 37, SpinBox 37, OptionButton 41, Secondary 40, Primary 43, Danger
   40 (`4p-03-create-form`, `4p-05-room-full`). Points to win spin box looks like a different widget (arrows 6 px,
   text touching the left border, `PointsSpin`). Fix: theme `LineEdit` and `OptionButton` content margins to give 40, style the
   SpinBox through a `LineEdit`-like theme or replace by stepper buttons.
10. **Status card text rows mix top alignment and font sizes.** Status label 20 px (`MutedLabel`, y=202, h=25) next to
    clock 16 px (y=204, h=21) in one row (`player_status_card.gd`, `4p-10-game`): baselines differ by about 2 px; points
    label has an 22 px override (`player_status_card.gd:92`) while `CountLabel` is 20 and the turn card's "Setup" uses 20.
    Compact name and points are overridden to 18 (`:92-94`). Fix: `vertical_alignment` baseline via `ALIGNMENT_CENTER` with
    equal row heights; add `CardName`/`CardNameCompact` and `CardPoints` variations and drop the overrides.
    Status 2026-12-13: the status text and clock baseline is closed (clock is 20 px `CountLabel`, tested to half a pixel in `hud_spacing_test.gd`).
11. **Progress cards popup header is cramped.** Title and a three line note share the band (77 high, others 46-49),
    note column about 170 wide, close button inside the wrapped note (`4p-24-progress-hand`). Fix: move the note into the body
    as a `WellNote` line, as the ledger does.
12. **Frame header height varies.** 46 (discard, arrival, browser), 48 (settings, ledger, dice, tracks, create), 49 (trade), 56
    (room, wrapped note), 68 (connect, 44 px title), 77 (progress). Cause: header icon button 34 versus title 31.4 plus
    margins, and notes wrapping. Fix: fix band min height 48 and truncate the note to one line (`ui_frame.gd`).
13. **Title note baseline.** Note is vertically centred, not baseline-aligned with the 26 px title ("Settler Island - Join a
    table", "Mouse's table", `4p-01-connect`, `4p-05-room-full`). Fix: bottom-align the note in the band.
14. **Empty and chart-only popups have no well.** Dice stats body is a bare chart with empty area when no rolls exist
    (`4p-22-dice-stats`), history has a well titled "LEDGER" under the title "History" (redundant); settings has two wells. Fix:
    same body structure: well with a meaningful label, empty state text.
15. **Arrival, trade, discard are centred on three different centres.** Arrival centre x=896, trade 800, discard 800
    (`tide_arrival_panel.gd:102`, `trade_panel.gd:237`, `discard_panel.gd:123`; arrival uses the table area, the others the
    window). Fix: one `dock_centered(area)` helper for the three.

### Low

16. **Micro fonts.** 12 (`PortBadge`, `RateBadge`), 13 (`TileLine`, `HintTag`), 14 (`WellNote`, card effect
    `progress_card_face.gd:19`), 15 (`WellLabel`, lobby table header). Seat tile "Seat 1" and lobby header read about 10 px
    at 1280x720. Fix: floor at 14 and name the sizes.
17. **Hard-coded margins bypass the theme.** `choice_tile.gd:26-28` (8/8/3), `builds_next_tag.gd:12-13` (6), `lobby_table.gd:42`
    (12 each side), `notice.gd:32-33` (12), `ui_card.gd:14-17` (per instance), `menu_column.gd:16` (40), `lobby_row.gd:108,112`
    (`LOCK_WIDTH + GAP`, 14, 2), `table_turn_sweep.gd:25-27` (font, size and colour overridden), `progress_card_face.gd:19-20`,
    `hud_stat_icon.gd:28` (3). Fix: theme constants or `UiSpacing`.
18. **Vertical separations have no scale.** `HudUi.vbox(...)` argument counts: 8 x16, 12 x11, 10 x5, 14 x4, 6 x6, 0 x4,
    plus 1, 2, 3, 4. Fix: only 4, 8, 12 (convert 6 to 8, 10 to 8 or 12, 14 to 12, 1-3 to 4 inside cards).
19. **Button sizes by hand.** Turn 170x54 (roll) and 120x40, build end 190x40, ship 116x40, tide 104x40, icon 48 and 34,
    trade action width (`trade_panel.gd`), `DevCardButton` 17 px. Fix: two sizes (40 high; 54 only for roll) and 18 px.
    Status 2026-12-13: closed except the 18 px of the unused `DevCardButton` variation; named sizes `UiSpacing.BUTTON_SIZE` (120x40), `BUTTON_WIDE_SIZE`, `BUTTON_ROLL_SIZE`, `ICON_BUTTON`, `ICON_BUTTON_SMALL`.
20. **Resource names inconsistent in case.** Trade panel "Clay, Wood" but "resin, sailcloth, ironware" (`4p-25-trade-panel`);
    Tide arrival text "You takes the Keeper's mark" for the own seat (`tide_arrival_panel.gd:84-95`; seen with the scratch fixture, the sentence builder takes
    a name, check the "You" case). Fix: one name function with capitalisation, verb agreement for "You".
    Status 2026-12-13: the capitalisation is closed (every resource and commodity name is capitalised, as `HudText.counts` writes it); the "You takes" agreement stays open.
21. **Disabled text contrast.** Disabled Connect and Add bot read faint on tan (`4p-05-room-full`, `4p-01-connect`); eyeballed, contrast ratio not
    measured. Fix: measure against the theme's disabled colours and raise to 4.5:1.

(code) items not seen on screen: lobby row details margin `LOCK_WIDTH + GAP` (`lobby_row.gd:108`) versus header columns
(`lobby_table.gd:38-44`, 12 pad) must stay equal; progress target chips separation 8 (`progress_target_panel.gd:34`) and
trade partner row 10 or `COMPACT_GAP` 6 (`trade_panel.gd:443`); tide choice tiles gap 8 against action list 10.

## 3. Fix plan, file-disjoint batches

Batch 0 (lead, shared first): add `game/scripts/hud/ui_spacing.gd` (scale constants, screen margin, gap, popup width),
theme variations `ToastText`, `CardName`, `CardNameCompact`, `CardPoints`, a 40 px minimum for `LineEdit`, `OptionButton`
(`tools/build_theme.gd`, regenerate `main_theme.tres`), `UiCard.CARD_PADDING` 8/6/8/8. Touches `ui_card.gd`,
`ui_frame.gd` (band min height 48, one line note), theme tooling.

Batch 1 (status column, parallel with 2 to 4): `table_status_bar.gd`, `player_status_card.gd`, `player_status_cards.gd`
(findings 2, 3, 4, 10, 17 parts there).

Batch 2 (notices and popups): `notice.gd`, `hud_card_popup.gd`, `hud_settings_popup.gd`, `hud_ledger_popup.gd`,
`hud_dice_stats_popup.gd`, `progress_hand_popup.gd`, `tracks_popup.gd` (findings 5, 7, 11, 13, 14).

Batch 3 (docked panels and buttons): `tide_buttons.gd`, `table_turn_button.gd`, `table_ship_buttons.gd`,
`table_corner_buttons.gd`, `trade_panel.gd`, `discard_panel.gd`, `tide_arrival_panel.gd`, `tide_choice_panel.gd`,
`lode_panel.gd`, `game_screen.gd` (findings 1, 8, 15, 19, 20).

Batch 4 (screens): `lobby_browser_screen.gd`, `lobby_room_screen.gd`, `lobby_table.gd`, `lobby_row.gd`, `connect_screen.gd`,
`menu_column.gd`, `choice_tile.gd` (findings 6, 9, 16, 17, 18, 21).

Acceptance: re-run the capture (same fixtures, 4 and 6 seats, both sizes) and require turn and status card content
edges equal, header band height equal, no overlap of Notice, toasts and the tide strip, popup right edges equal, no
font size below 14 outside badges, `tools/check.sh` green, `screen_limits.gd` and `table_menus_test.gd` unchanged.
