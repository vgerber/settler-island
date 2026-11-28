# Sound effects inventory and sourcing

Researched 2026-11-28 for the 3D table mode. Read with `doc/design/sounds.md` (earlier pack research),
`client/godot/audio/SOURCES.md` (what is shipped) and `doc/design/3d-motion.md` (event table).

## How sound works today

- `Sfx` autoload (`scripts/feedback/sfx.gd`): 6 pooled players, one sound per hook, a duplicate window of 80 ms per hook
  (a repeat inside the window is dropped), pitch spread of +-5 %, one file per hook (`res://audio/<hook>.ogg`), no
  variants, no per-sound volume, no 3D positioning.
- Event sounds: `EventPlayer._start_event` (`feedback/event_player.gd:191`) plays `EventCues.hook(event, seat)`
  (`feedback/event_cues.gd:33-72`) once, **at the start of the event**, unless a consumer claimed that event. Only
  `DiceRolled` is claimed (`board3d/motion/board_motion.gd:46`), so `dice_tray.gd:76-79` plays shake at 0 ms and
  land/seven at contact. Every other 3D animation is silent and untimed: the sound fires while the card or piece is still
  at the start of its flight (card flights 0.37 s, pieces 0.45 s, dev buy 1.5 s, award badge 0.6 s).
- Turn cues: `EventPlayer._cue_turn` (`event_player.gd:231-244`) plays `sfx_turn_start` / `sfx_attention` when a beat
  commits (own turn start, new duty).
- Refused action: `game_screen.gd:127` plays `sfx_error`.
- Ambience: `feedback/atmosphere.gd` (waves loop, random gulls, table music). Not part of this list.
- Nothing in `scripts/table/*.gd`, `scripts/hud/*.gd`, `scripts/board3d/*` or the screens calls `Sfx`. `sfx_ui_click` and
  `sfx_ui_hover` exist as files and in `HOOKS` but are never played (grep for `sfx_ui` finds only `sfx.gd`).

## 1. Audit

"Today" is the sound in 3D table mode. Cites are the trigger.

### Card flights (`board3d/motion/card_flights.gd`)

| Interaction | Today | Trigger / notes |
|---|---|---|
| Production: cards leave the lit tile into the hand (up to 12, 0.09 s apart) | One `sfx_card_gain` at event start, before the cards have left (they depart after the dice rest, +0.4 s) | `event_cues.gd:59`; no per-card sound, no landing sound |
| Pay (build): hand to bank | One `sfx_pay` at start | `event_cues.gd:60` |
| Discard at 7 | One `sfx_discard` at start | `event_cues.gd:62` (the own-seat discard dialog confirm has no sound) |
| Steal (thief / victim / bystander) | `sfx_steal` or `sfx_stolen_from_me` at start; bystanders hear **nothing** | `event_cues.gd:48-51` |
| Bank trade (give, then receive) | One `sfx_trade_bank` for the trading seat only, at contact | `card_flights.gd` `_own_trade_cue`; the two legs get no separate sounds |
| Player trade completed (two sets cross) | One `sfx_trade_done` for the two trading seats only, at contact | `card_flights.gd` `_own_trade_cue` |
| Rate limit of all trade cues | at most one per cue per 1.5 s | `Sfx.CUES` |
| Monopoly (tokens from stands to the taker) | `sfx_monopoly` at start; the card-play sound `sfx_dev_play_monopoly` is a separate event | `event_cues.gd:68` |
| Year of plenty (2 cards bank to seat) | `sfx_dev_gain` at start | `event_cues.gd:69` |
| Dev card bought (deck, face up reveal for the buyer, lands in fresh row, 1.5 s) | One `sfx_dev_buy` at start; the reveal and the landing are silent | `event_cues.gd:67` |
| Dev card played (rise, flip, hold, drop to discard) | `sfx_dev_play_<card>` at start (5 files exist); flip and drop silent | `event_cues.gd:41-42` |
| Dev card ripens at turn end (fresh row slides into kept row) | none | `card_flights.gd` `_ripened`, no cue for `TurnEnded` |
| Any single card landing on a stack | none | `_land` (`card_flights.gd:297`) has no sound |

### Pieces and robber (`piece_motion.gd`)

| Interaction | Today | Trigger / notes |
|---|---|---|
| Settlement placed (fly 0.45 s, dust, squash) | `sfx_place_settlement` at event start, about 0.45 s **before** the contact | `event_cues.gd:56`; the doc table says "at contact (about 230 ms)", not implemented |
| Road placed | `sfx_place_road` at start, same timing issue | `event_cues.gd:57` |
| City built (old settlement returns, tower flies up, flash) | `sfx_build_city` at start; the settlement returning to supply is silent | `event_cues.gd:58` |
| Robber lift / land | One `sfx_robber_move` at start; lift, arc and elastic landing share it | `event_cues.gd:61` |
| Robber target selection (rings on tiles), steal-victim pick | none | UI, see below |

### Dice and the seven (`dice_tray.gd`, `table_banner.gd`)

| Interaction | Today | Trigger / notes |
|---|---|---|
| Dice shake / lift | `sfx_dice_shake` at 0 ms | `dice_tray.gd:76` |
| Dice land | `sfx_dice_land` or `sfx_roll_seven` at 480 ms | `dice_tray.gd:78-79` (one contact sound for two dice, no bounce or settle sounds) |
| Producing tiles glow and hop | none | `board_pulses.gd` |
| Seven banner ("7! The robber moves") | none apart from the roll | `table_banner.gd:45` |
| Blocked tile darkens, robber shakes | none | `board_pulses.gd:95` |

### Trades, turn, awards, end (`seat_pulses.gd`, `award_badges.gd`, `win_celebration.gd`)

| Interaction | Today | Trigger / notes |
|---|---|---|
| Trade offered | Addressed seats hear `sfx_trade_offer`, the offerer `sfx_trade_sent`, everyone else nothing | `EventCues.hook` (`_offered_hook`), played by `seat_pulses.gd` |
| Trade answered | Only the offerer hears `sfx_trade_reject`, once per offer; acceptances are silent because `sfx_trade_done` follows; own answers are silent | `EventCues._answered_hook` with `EventPlayer.open_offer` |
| Trade cancelled | Only an addressee who had not answered hears `sfx_trade_cancel`; the offerer and bystanders hear nothing | `EventCues._cancelled_hook` |
| Turn start (own) | `sfx_turn_start` when the beat commits | `event_player.gd:231` |
| Turn start (others), turn end | none | by design so far |
| Duty cue (discard, answer a trade) | `sfx_attention` | `event_player.gd:231` |
| Longest road / largest army gained, changed hands | `sfx_award_road` / `sfx_award_army` at start; the badge lands 0.6 s later silently; "lost" is the same sound as "gained" | `event_cues.gd:70-71` |
| Points change / victory point counter | none | |
| Win / lose | `sfx_victory` for the winner, `sfx_game_over` for others, at start; stand rise and confetti silent | `event_cues.gd:44` |
| Status bar / banner / toast messages | none (toasts of kind `alert` and `error` too) | `hud_toasts.gd`, `event_player.gd:_announce` |

### UI and menus

| Interaction | Today | Notes |
|---|---|---|
| Table controls (`TableControl`: hover lift, press, `activated`) | none | `scripts/table/table_control.gd:79,84,7`; `sfx_ui_hover` / `sfx_ui_click` exist but unused |
| Own hand card select / deselect / play, confirm and clear discard | none | `table/own_hand.gd:71,72,142,160` |
| Bank piles, steal buttons, trade token, cancel pick | none | `table/table_bank.gd:48,54,231,239` |
| Trade mat counters (+/-), send, answer buttons | none | `table/trade_mat.gd:76,376` |
| Results button and sign open or close | none | `table/table_menus.gd` |
| Settings volume sliders (no preview tick) | none | `table/table_settings.gd:11` |
| Player status card buttons, 2D HUD buttons | none | `hud/player_status_card*.gd`, `hud/*.gd` |
| Refused action / server error | `sfx_error` | `game_screen.gd:127` |
| Lobby, join, leave, connection lost, reconnect | none | `scripts/screens/*` |
| Ambience (waves, gulls) and music | yes | `atmosphere.gd` |

**Exist but not wired in 3D:** `sfx_ui_click`, `sfx_ui_hover`. **Wired too early:** every piece, card and robber sound
(played at event start rather than at the landing). **Wired but wrong shape:** one sound for a burst of up to 12 cards.

## 2. Gaps

Priority: M = must, S = should, N = nice. "Variants" means 3-4 files picked at random (the `Sfx` pool needs a variants
list and a per-hook rate limit; today the fixed 80 ms window would drop most of a 90 ms-staggered burst anyway).

| # | Gap | Desired character | Pri |
|---|---|---|---|
| 1 | **Per-card landing sounds** (production, pay, discard, bank, trade, steal, monopoly, year of plenty) | Soft paper flick or felt tap, 60-150 ms, many per second; 4 variants for "lands on a stack", a "slide" for departure from a hand; random pitch +-8 %; limit to about 12 per second and duck volume as the burst grows | M |
| 2 | **Piece sounds at contact**, not at event start | Settlement: wooden thunk plus tiny tick. Road: lighter, longer knock. City: heavier double thunk plus a small bright "ting". Also a soft dust puff. 3 variants each | M |
| 3 | **Robber**: lift, land | Lift: low whoosh/creak. Land: heavy dark thud (distinct from city) with a short low hum when the tile darkens. Steal prompt: a sneaky rustle | M |
| 4 | **UI click and hover on table controls** | Click: dry wooden or leather tap (a physical table, not a modern UI blip). Hover: very quiet tick, 30-50 ms, rate limited. Disabled/refused: existing error | M |
| 5 | **Trade flow** | Offer: bell or "ahem" card slide (to the addressees only). Counter +/-: soft chip tick. Accept: warm two-note up. Decline: low soft two-note down. Complete: coin clink plus cards. Not played for the offerer's own offer, where a send "whoosh" is better | M |
| 6 | **Dice**: a real two-dice throw with bounces and a settle | Rattle, two to four contacts, quiet settle; one distinct sound for the number (low "dun" at 7). Today a single contact sound | S |
| 7 | **Dev cards**: reveal turn, ripening slide, play flip, discard-pile drop | Card flip crisp and short; buy: pack-open or deck draw plus flip; play: flip then a card-specific accent (existing five) at the reveal, not at event start | S |
| 8 | **Awards** | Gained: bright glissando plus badge landing clink at 0.6 s; lost: soft descending slide at the leaving seat. Today gain and loss sound alike and 0.6 s early | S |
| 9 | **Win / lose** | Winner: short fanfare (2-4 s, CC0) plus confetti shimmer; others: gentle low resolve, no fanfare. Optional crowd cheer under the fanfare | S |
| 10 | **Turn and duty cues** | Own turn: warm bell (exists). Opponent turn start: very soft tick, optional, off by default. Duty (discard, answer): attention chime (exists). Last 10 seconds of a timer if any: tick | S |
| 11 | **Seven banner and discard** | Banner drop: ominous low drum or gong with the sign rise; "must discard" cue for the own seat | S |
| 12 | **Production highlight**: tile glow and hop | A quiet shimmer per lit tile (60-100 ms, 3 variants), makes the "who gets cards" moment readable | S |
| 13 | **Toasts and status messages** | Info: tiny soft pop; alert (stolen, trade offered to me): attention; error: existing | S |
| 14 | **Steal / bystander** | A shortened rustle for bystanders at low volume, so a steal is not silent for the third and fourth seat | N |
| 15 | **Menu open and close, settings slider tick, lobby join/leave, connection lost/restored** | Paper/wood slide for panels, a tick at slider steps (also the preview of the new volume), a chime for a player joining, a low "thud" for a connection loss | N |
| 16 | **Game start** (shuffle and deal) and setup placement flow | Card shuffle (the Kenney pack has `card-shuffle`) at the start of the game; a first-turn bell | N |
| 17 | **Ambience extras** | Tavern murmur or light wind bed layered under the surf, a distant bell at turn start | N |

## 3. Sources

Licences were read from each page on 2026-11-28 (OpenGameArt pages fetched with plain `curl`; `WebFetch` and the
`lpc.` mirror return 403, kenney.nl pages load with `curl` but their downloads are JavaScript-gated, so use the
OpenGameArt copies). CC0 text: https://creativecommons.org/publicdomain/zero/1.0/ . Kenney's own statement: "free to
use, even in commercial projects" on https://kenney.nl/support . No CC0 file here needs attribution; a credits line
for Kenney is polite.

### Finding: the full Kenney Casino Audio pack is on OpenGameArt

`SOURCES.md` says the Casino Audio pack was unavailable. It is: OpenGameArt hosts it as "54 Casino sound effects (cards,
dice, chips)" by Kenney, **CC0**, direct file `https://opengameart.org/sites/default/files/kenney_casino-audio.zip`
(download works with a browser User-Agent; 877 KB, I opened the zip in the scratchpad only). Page:
https://opengameart.org/content/54-casino-sound-effects-cards-dice-chips . It has a `License.txt`. Files:
`card-place-1..4`, `card-slide-1..8`, `card-shove-1..4`, `card-fan-1,2`, `card-shuffle`, `cards-pack-open-1,2`,
`cards-pack-take-out-1,2`, `chip-lay-1..3`, `chips-collide-1..4`, `chips-handle-1..6`, `chips-stack-1..6`,
`dice-grab-1,2`, `dice-shake-1..3`, `dice-throw-1..3`, `die-throw-1..4`. That is 8 slide + 4 place + 4 shove variants,
exactly the variant set gap 1 needs (the Boardgame Pack Bonus has only 3 slides and 3 places). It also holds 17 dice
files, enough for a real two-dice throw (gap 6).

### Candidates per gap (all CC0 unless marked)

| Gap | Candidate | URL | Licence | Notes |
|---|---|---|---|---|
| 1 cards | Kenney Casino Audio: `card-place-1..4` (landing), `card-slide-1..8` (departure), `card-shove-1..4` (steal, discard) | https://opengameart.org/content/54-casino-sound-effects-cards-dice-chips | CC0 | Best match; see above |
| 1 cards | Cardsounds (HaelDB, Cockatrice set): `draw`, `playcard`, `shuffle`, `tap`, `untap` | https://opengameart.org/content/card-game-sounds | CC0 | `draw` and `playcard` as extra variants; the zip also has `error`, `Passturn`, `cuckoo`, `rolldie` |
| 1, 16 cards | Playing Card Sounds (BMacZero): `shuffle`, `contact1` | https://opengameart.org/content/playing-card-sounds | CC0 per search result, not re-verified | Optional |
| 2, 3 pieces | 100 CC0 metal and wood SFX: `wood_hit_01..09`, `wood_slam_*`, `wood_falling_01..06`, `wood_misc_01..09`, `wood_close_01,02`, `hammer_*` | https://opengameart.org/content/100-cc0-metal-and-wood-sfx | CC0 | 100 ogg files; audition for the knock (road) and thunk (settlement, robber) |
| 2, 3 pieces | RPG Sound Pack (HaelDB) is already shipped (`inventory/wood-small`, `world/door`) | https://opengameart.org/content/rpg-sound-pack | CC0 | Source of today's placement sounds; too few variants |
| 2, 3 pieces | 35 wooden cracks/hits/destructions | https://opengameart.org/content/35-wooden-crackshitsdestructions | CC0 | Only a `.7z`; heavy hits for the robber landing |
| 2, 3, 11 pieces, creak | Kenney RPG Audio (OpenGameArt copy "50 RPG sound effects", `RPGsounds_Kenney.zip`): `dropLeather`, `creak1..3`, `cloth1..4`, `bookPlace1..3`, `bookFlip1..3`, `doorClose_*`, `handleCoins`, `handleCoins2`, `metalClick` | https://opengameart.org/content/50-rpg-sound-effects | CC0 | `creak` for the robber lift, `cloth` for the steal rustle, `book*` as dev card reveal, `handleCoins` for trade complete |
| 2, 3 pieces | Kenney Impact Sounds (kenney.nl page says CC0) | https://kenney.nl/assets/impact-sounds | CC0 (kenney.nl page) | No OpenGameArt copy found; needs a manual browser download |
| 4 UI | 51 UI sound effects: `click1..5`, `mouseclick1`, `mouserelease1`, `rollover1..6`, `switch1..38` | https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks | CC0 | `rollover*` for hover, `click*`/`mouseclick` for press; very short wavs |
| 4, 13, 15 UI | Kenney Interface Sounds (already shipped: only 8 of its 100 used) | https://opengameart.org/content/interface-sounds | CC0 | `tick`, `drop`, `switch`, `toggle`, `select`, `open`, `close` for menus, sliders, toasts |
| 4, 15 UI | GUI Sound Effects (Lokif) | https://opengameart.org/content/gui-sound-effects | CC0 | `.7z` archive |
| 5, 8 trade, awards | Kenney RPG Audio `handleCoins*`; Level up, power up, Coin get (13 sounds, joaquinton): `Coin01`, `Upper01`, `Downer01`, `Rise01..07`, `Alarm` | https://opengameart.org/content/level-up-power-up-coin-get-13-sounds | CC0 | `.aif` files; `Upper`/`Downer` for accept/decline and award gained/lost |
| 5, 8 trade, awards | Plingy Coin (Fupi) | https://opengameart.org/content/plingy-coin | CC0 | One sparkly coin ping for "trade done" |
| 5 trade | 12 Coin Sound Effects (Timattack) | https://opengameart.org/content/12-coin-sound-effects | CC0 | Real coin handling |
| 6 dice | Kenney Casino `dice-grab`, `dice-shake`, `dice-throw`, `die-throw` | see gap 1 | CC0 | Layer 2-3 throws with offsets for bounces |
| 6 dice | "2 dice roll (29 throws)" (already known, `.7z`) | https://lpc.opengameart.org/content/2-dice-roll-29-throws | CC0 per `doc/design/sounds.md`; not re-verified | |
| 7 dev cards | Kenney Casino `card-fan`, `cards-pack-open`, `cards-pack-take-out` | see gap 1 | CC0 | Buy (pack open), reveal (take out), ripening (fan) |
| 8, 11 whoosh | Swishes Sound Pack (artisticdude): 13 wav | https://opengameart.org/content/swishes-sound-pack | CC0 | Robber lift, piece fly, badge flight, send-offer whoosh |
| 9 win | Victory Fanfare Short (cynicmusic) | https://opengameart.org/content/victory-fanfare-short | CC0 | Several-bar fanfare, `Heavy_ConceptB.wav` |
| 9 win | Win Fanfare (gchoc) | https://opengameart.org/content/win-fanfare | CC0 | `winmelody.ogg`, short melody |
| 9 win | Just a random fanfare (Spring Spring) | https://opengameart.org/content/just-a-random-fanfare | CC0 | `fanfare_0.ogg`, brass |
| 9 win | Win Jingle (Fupi) | https://opengameart.org/content/win-jingle | CC0 | `winfretless_0.ogg` and a zip of variants; small |
| 9 win | Well Done (looneybits): applause and congratulations | https://opengameart.org/content/well-done | Page says CC0 (changed from CC-BY 3.0 on 2024-10-05); the downloadable file is **named `Well Done CCBY3.ogg`** | Verify the page licence again when downloading, or skip |
| 11 gong | Magic Spell SFX (Arcanorum) | https://opengameart.org/content/magic-spell-sfx | CC0 | Three `magical_*.ogg` shimmers for gap 12 (tile shimmer) |

### Checked and rejected or conditional

| Source | Result |
|---|---|
| Free Crowd Cheering Sounds (Gregor Quendel) | **CC-BY 4.0**, attribution needed, avoid unless credits are accepted |
| Wierd Whooshes (MedicineStorm) | Page lists CC-BY, OGA-BY, GPL, CC-BY-SA and CC0 per file; skip |
| UI Sound effects pack (qubodup) | **CC-BY 3.0** |
| Applause (yofrankie) | CC-BY 3.0 (from search) |
| Win music 1, Fanfare 01, Victory! (jkfite01) | CC-BY-SA or CC-BY (from search results); skip |
| Pixabay sound effects | Pixabay Content License forbids selling or distributing content "on a Standalone basis"; the repo is public, so raw files in it would be redistribution. CC0 only for items published before 2019-01-09. Terms: https://pixabay.com/service/terms/ . Not for the repo |
| Sonniss GameAudioGDC bundles | Royalty-free, no attribution, but the licence bars selling the sounds as-is and the 2024 bundle added limits (no AI training); the full text was not retrievable and redistribution in a public repo is unclear. Do not ship in the repo without reading https://sonniss.com/gdc-bundle-license |
| Freesound | CC0 is one of three licences (CC0, CC-BY, CC-BY-NC), https://freesound.org/help/faq/ ; downloads need a login and search results do not show the licence, so I verified no specific file. Use the CC0 filter manually for "wood knock" or "chess piece", and record the licence per file |
| V8 Studio "Card Game Sound Effects" (itch.io) | Paid, not CC0 |

## 4. Recommended first set

Take the Kenney Casino zip (new), the 100 CC0 wood pack and the 51 UI set; they cover the five musts with CC0 only.
Rename into the existing naming scheme (`SOURCES.md` records the edits).

| New or changed cue | Files (picked at random) | Source | Fired from |
|---|---|---|---|
| `sfx_card_land` (4 variants) | `card-place-1,3`, `card-slide-4`, `card-shove-2`, onset to 90-100 ms, high-passed 250 Hz, peak -13 dB | Casino | `card_flights.gd:_landed`: every third card of a burst, at most 4, 2 dB softer each; window 110 ms, pitch +-3% |
| `sfx_card_flip` (new) | `card-fan-1` or `card-slide-7` | Casino | dev reveal and play flip |
| `sfx_card_gain`, `sfx_pay`, `sfx_discard`, `sfx_steal`, `sfx_dev_gain`, `sfx_monopoly` | kept as an optional single "event" accent; drop these from `EventCues` when landing sounds ship, so a 5-card burst is not 6 sounds | | `event_cues.gd` |
| `sfx_place_settlement`, `sfx_place_road`, `sfx_build_city` (3 variants each) | `wood_hit_*`, `wood_slam_*`, `wood_misc_*` auditioned; city = `wood_slam` plus `Coin`/`ting` | 100 CC0 wood | `piece_motion.gd` at the `_dust` or `_flash` callback (add a `sound` argument), claim `SettlementPlaced`, `RoadPlaced`, `CityBuilt` in `register_consumer` |
| `sfx_robber_lift` (new), `sfx_robber_move` (land) | `creak2`, `swish-*`, heavy `wood_slam` | RPG Audio, Swishes, 100 wood | `piece_motion.gd` at lift start and after the arc; claim `RobberMoved` |
| `sfx_ui_click`, `sfx_ui_hover` (wire), `sfx_ui_disabled` (new) | `mouseclick1`/`click*`, `rollover3`, the `error` file | 51 UI | `TableControl.set_hovered` and `activated` (one place for all table buttons), plus the HUD buttons in 2D |
| `sfx_trade_offer`, `_accept`, `_reject` (keep) + `sfx_trade_sent` (new) | keep; sent = `swish-*` | existing, Swishes | `EventCues`: play offer only for `addressed_to`, sent for the offerer |
| `sfx_dice_roll` (replace shake+land) | `dice-shake-*`, `dice-throw-*`, 2 contacts 120 ms apart | Casino | `dice_tray.gd` |
| `sfx_victory` (fanfare), `sfx_game_over` (soft) | `fanfare_0.ogg` or `winmelody.ogg`, trimmed | OpenGameArt | `win_celebration.gd`, claim `GameWon` |
| `sfx_award_gain`, `sfx_award_loss` | `Upper01`, `Downer01` | Level up pack | `award_badges.gd:_land` and the departure leg |

Order of work: (1) `Sfx` variants and per-hook limits, then card landing sounds (biggest audible change); (2) piece and
robber sounds at contact via `register_consumer` claims; (3) UI click and hover in `TableControl`; (4) trade
addressing, awards, win; (5) dice, dev cards, banner, toasts, nice-to-haves. After adding files extend
`audio/SOURCES.md`, copy the pack licence texts to `audio/licenses/`, and add the hook names to `Sfx.HOOKS`.
