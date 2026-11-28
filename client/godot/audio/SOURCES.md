# Audio sources

All files are CC0 (licence confirmed on each source page on 2026-11-27, texts in `licenses/`). Every file was
converted to Ogg Vorbis (mono, 44.1 kHz for effects), trimmed of leading silence and peak-normalised to -3 dB; the
build recipe is in the commit history of this file. `down x` means played slower by factor x (lower pitch).

Kenney packs came from OpenGameArt because kenney.nl blocks scripted downloads (the Impact Sounds pack is not used).
Cues with several files use `<hook>.ogg`, `<hook>_2.ogg`, `<hook>_3.ogg` ... as variants; `Sfx` picks one at random.
Edits of the second set (2026-11-28): mono, 44.1 kHz, leading silence trimmed (-60 dB), cut to the length noted,
short fade out, peak -3 dB; `ffmpeg` with `libvorbis -q:a 4`.
The OpenGameArt "2 dice roll (29 throws)" pack is a .7z archive and was skipped.

Trade remaster (2026-11-28, user: the trade sounds were annoying): the seven trade files were measured (peaks -3 dB,
hiss centroids of 7 to 11 kHz, 0.3 to 0.5 s tonal tails) and cut again from the files above with `ffmpeg`: high-pass
150 Hz (sent 200 Hz), low-pass 2.2 to 4 kHz, 4 ms fade in, fade out, peak -12 dB (done, bank) to -16 dB (sent),
length offer 250 ms, sent 180 ms, reject 90 ms, cancel 150 ms, bank 170 ms, done 380 ms. `sfx_trade_accept` is gone:
an accepted offer is heard as `sfx_trade_done`. Playback policy: `doc/design/sfx-inventory.md`, section Trades.

Packs (author, URL):
- Casino Audio 1.1 (Kenney): https://opengameart.org/content/54-casino-sound-effects-cards-dice-chips, `kenney_casino-audio.zip`, `Audio/`
- RPG Audio (Kenney): https://opengameart.org/content/50-rpg-sound-effects, `RPGsounds_Kenney.zip`, `OGG/`
- UI SFX Set (Kenney): https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks, `UI_SFX_Set.zip`
- 100 CC0 metal and wood SFX (rubberduck): https://opengameart.org/content/100-cc0-metal-and-wood-sfx, `100-CC0-wood-metal-SFX.zip`
- Level up, power up, Coin get (wobbleboxx): https://opengameart.org/content/level-up-power-up-coin-get-13-sounds, `SoundPack01.zip`
- Swishes Sound Pack (artisticdude): https://opengameart.org/content/swishes-sound-pack, `swishes.zip`
- Win Fanfare (gchoc): https://opengameart.org/content/win-fanfare, `winmelody.ogg`
- Boardgame Pack v2 (Kenney): https://opengameart.org/content/boardgame-pack, `boardgamePack_v2.zip`, `Bonus/`
- Interface Sounds 1.0 (Kenney): https://opengameart.org/content/interface-sounds, `kenney_interfaceSounds.zip`
- RPG Sound Pack (artisticdude): https://opengameart.org/content/rpg-sound-pack, `rpg_sound_pack.zip`
- Beach Ocean Waves (qubodup, recordings by jasinski): https://opengameart.org/content/beach-ocean-waves
- Solo Seagull Sound Effects (Rango Mango): https://opengameart.org/content/solo-seagull-sound-effects
- Snow Theme (CleytonKauffman): https://opengameart.org/content/snow-theme
- Medieval: The Old Tower Inn (RandomMind): https://opengameart.org/content/medieval-the-old-tower-inn

## Effects (Boardgame = Bonus/ of the Boardgame Pack, Interface = Audio/, RPG = RPG Sound Pack/)
| Repo file | Original file | Edit |
|---|---|---|
| sfx_dice_shake | Boardgame dieShuffle1.ogg | |
| sfx_dice_land | Boardgame dieThrow1.ogg | |
| sfx_roll_seven | Boardgame dieThrow2.ogg | down 0.8 |
| sfx_place_settlement | RPG inventory/wood-small.wav | |
| sfx_place_road | RPG inventory/wood-small.wav | up 1.25 |
| sfx_build_city | RPG world/door.wav | first 0.6 s, fade out |
| sfx_robber_move | RPG world/door.wav | down 0.7, first 0.7 s |
| sfx_card_gain | Boardgame cardSlide1.ogg | |
| sfx_pay | Boardgame cardPlace1.ogg | |
| sfx_discard | Boardgame cardSlide3.ogg | |
| sfx_steal | Boardgame cardSlide2.ogg | up 1.15 |
| sfx_stolen_from_me | Boardgame cardPlace3.ogg | down 0.8 |
| sfx_trade_bank | Boardgame chipsCollide1.ogg | trade remaster |
| sfx_trade_offer | Interface question_001.ogg | trade remaster |
| sfx_trade_reject | Interface back_002.ogg | trade remaster |
| sfx_trade_done | Boardgame chipsCollide2.ogg + RPG inventory/coin3.wav | joined, trade remaster |
| sfx_trade_cancel | Interface close_001.ogg | trade remaster |
| sfx_dev_buy | Boardgame cardPlace2.ogg | |
| sfx_dev_play_knight | RPG battle/swing2.wav | |
| sfx_dev_play_road_building | RPG inventory/wood-small.wav twice | up 1.2 |
| sfx_dev_play_year_of_plenty | RPG inventory/coin.wav | |
| sfx_dev_play_monopoly | Boardgame cardSlide2.ogg + cardPlace1.ogg | joined, down 0.9 |
| sfx_dev_play_victory_point | Interface confirmation_002.ogg | |
| sfx_monopoly | Boardgame cardSlide1.ogg + cardSlide3.ogg | joined, down 0.85 |
| sfx_dev_gain | Boardgame cardSlide1.ogg | up 1.15 |
| sfx_award_road | RPG inventory/coin2.wav | |
| sfx_award_army | RPG inventory/metal-ringing.wav | |
| sfx_turn_start | Interface bong_001.ogg | |
| sfx_attention | Interface glass_001.ogg | |
| sfx_error | Interface error_003.ogg | |
| sfx_victory | Interface confirmation_004.ogg + RPG inventory/metal-ringing.wav | joined |
| sfx_game_over | Interface confirmation_003.ogg | down 0.8 |
| sfx_ui_click | Interface click_002.ogg | |
| sfx_ui_hover | Interface tick_001.ogg | |

## Effects, second set (Casino = Casino Audio Audio/, Wood = 100 CC0 metal and wood SFX, UI = UI SFX Set, Level = SoundPack01)
| Repo file | Original file | Edit |
|---|---|---|
| sfx_card_land_1 | Casino card-place-1.ogg | onset to 0.1 s, high-pass 250 Hz x2, fade out, peak -13 dB |
| sfx_card_land_2 | Casino card-place-3.ogg | onset to 0.1 s, high-pass 250 Hz x2, fade out, peak -13 dB |
| sfx_card_land_3 | Casino card-slide-4.ogg | onset to 0.1 s, high-pass 250 Hz x2, fade out, peak -13 dB |
| sfx_card_land_4 | Casino card-shove-2.ogg | onset to 0.09 s, high-pass 250 Hz x2, fade out, peak -13 dB |
| sfx_card_flip | Casino card-fan-1.ogg | first 0.35 s |
| sfx_place_settlement_2 | Wood wood_hit_01.ogg | first 0.3 s |
| sfx_place_settlement_3 | Wood wood_hit_05.ogg | first 0.3 s |
| sfx_place_road_2 | Wood wood_misc_05.ogg | first 0.3 s |
| sfx_place_road_3 | Wood wood_hit_09.ogg | first 0.25 s |
| sfx_build_city_2 | Wood wood_slam_01.ogg | first 0.45 s |
| sfx_build_city_3 | Wood wood_slam_04.ogg | first 0.45 s |
| sfx_robber_lift | RPG creak1.ogg | first 0.6 s |
| sfx_robber_move_2 | Wood wood_slam_02.ogg | down 1.33 (0.75 speed), first 0.6 s |
| sfx_trade_sent | Swishes swish-7.wav | first 0.2 s, trade remaster |
| sfx_award_gain | Level Upper01.aif | first 1.2 s |
| sfx_award_loss | Level Downer01.aif | up 1.15, first 0.9 s |
| sfx_lose_sting | Level Downer01.aif | down 0.8, first 1.4 s |
| sfx_win_fanfare | Win Fanfare winmelody.ogg | first 4 s |
| sfx_ui_click_2 | UI mouseclick1.wav | first 0.1 s |
| sfx_ui_click_3 | UI click3.wav | first 0.1 s |
| sfx_ui_hover_2 | UI rollover3.wav | first 0.1 s |
| sfx_ui_hover_3 | UI rollover5.wav | first 0.1 s |
| sfx_ui_disabled | UI click5.wav | down 0.7, first 0.15 s |
| sfx_status_tick | UI rollover1.wav | first 0.1 s |

Skipped: "Well Done" (looneybits) because its file is named `CCBY3`, and the CC-BY crowd and applause packs.

## Ambience and music
| Repo file | Original file | Edit |
|---|---|---|
| ambience/waves_loop | Beach Ocean Waves wave_01..04_cc0-18363__jasinski__alkaibeach.flac | joined with 0.4 s crossfades, tail mixed into the head for a seamless loop |
| ambience/gull_1 | Solo Seagull `Seagull Ambient 1.wav` | mono, loudness-normalised |
| ambience/gull_2 | Solo Seagull `Seagull Ambient 2.wav` | mono, loudness-normalised |
| ambience/gull_3 | Solo Seagull `Seagull Ambient 3.wav` | mono, loudness-normalised |
| ambience/gull_4 | Solo Seagull `Seagull Ambient 4.wav` | mono, loudness-normalised |
| ambience/gull_5 | Solo Seagull `Seagull Big Ambient.wav` | mono, loudness-normalised |
| music/menu_snow_theme | Snow Theme `bgm_snow_theme_loop.ogg` | re-encoded |
| music/table_old_tower_inn | Old Tower Inn `Loop_The_Old_Tower_Inn.wav` | re-encoded |
