# Animation targets audit (2026-11-28)

Question from the user: does every animation start where its object comes from and land on the right location and
card stack? Short answer: board pieces mostly yes, cards no. Input for wave 3 F of `doc/plans/godot-table-ui.md`.
Paths under `client/godot/scripts/`; cf = `board3d/motion/card_flights.gd`, ab = `award_badges.gd`, pm =
`piece_motion.gd`, tl = `table_layout.gd`, bm = `board_motion.gd`.

## Findings
- Only three generic world points exist: `layout.seat_point(seat)`, one bank `deck_point()` (tl:479), tile and
  corner points. Opponent cards, dev cards, awards land on a seat's stand point, which shows no count.
- Own hand flights land on the 2D hand slot of the resource (cf:177-182): correct per resource.
- Counts change at `committed` (`event_player.gd:217-221`, `hud.gd:298`); `EventCues.HOLD_MILLISECONDS` has no hold
  for Produced, Paid, Discarded, BankTraded, Bought, Monopoly, YearOfPlenty, so counts change before cards arrive
  (flight 0.37 s + 0.05 s per card + 0.12 s handover). Stolen, TradeCompleted (250 ms hold), DevelopmentCardPlayed
  (300 ms vs 1.04 s) and awards (250 ms vs 600 ms) are early too; the dice HUD value updates before the throw lands.

| Event | Start | End | Issue |
|---|---|---|---|
| ResourcesProduced (cf:101) | rolled tile | own: hand slot; other: stand point | opponent lands on generic point; same-resource cards from several tiles all leave one tile (cf:115); starts at 350 ms while dice land 480-700 ms |
| ResourcesPaid / CardsDiscarded (cf:73-78) | hand slot or stand | one bank deck (cf:185) | not the resource's bank pile |
| ResourceStolen (cf:160) | victim | thief | stand points unless own seat involved; victim shake missing |
| BankTraded (cf:81) | seat | deck, deck to seat | generic deck, bot trades to stand point |
| TradeCompleted (cf:85) | seat | partner | no trade mat; 12-card cap per side |
| DevelopmentCardBought (cf:96) | deck | stand point, even for the own seat | should land in the own dev row; buyer never sees the face |
| DevelopmentCardPlayed (cf:129) | stand point, even for own | show point, then bank deck | should start at the dev stack, end on a discard pile |
| MonopolyTaken (cf:147) | victims round-robin | taker | invented split: the client does not know per-victim losses (protocol limit) |
| YearOfPlentyTaken (cf:89) | deck | seat | not from the resource's bank pile |
| Settlement / City (pm:53, 86) | 0.7 above the corner | corner | spot right; should leave a supply slot |
| Road (pm:65) | network end | far corner | right; no supply origin |
| RobberMoved (pm:101) | old tile | new tile | right |
| Longest road / Largest army (ab:34) | previous holder's stand | new holder's stand | should be award slots |
| Dice (dt:94) | roller's stand | tray | right |
| TradeOffered / Answered / Cancelled, TurnStarted / Ended | none | none | doc motions missing (bm:338-361) |

Cross-cutting: `_seat_end` falls back to the stand point (cf:182), the root of the generic landings;
`seat_point` uses absolute `seat % 4` (`board_art.gd:114-122`), check the own seat sits at the front when it is not 0.

## Fixes, ranked
1. Count timing: a stack's count changes in the flight's land callback (cf:232) or a hold per event covering
   flight + stagger.
2. `TableAnchors.bank_pile(resource)` for Paid, Discarded, BankTraded, YearOfPlenty.
3. `seat_cards(seat, index)` for opponents and `hand_card(resource, index)` for the own hand instead of the stand
   fallback; face -1 steals use `seat_cards` at both ends.
4. Dev cards: bought `dev_deck()` to `seat_dev(seat)` with the face for the buyer; played from `seat_dev` to a
   discard anchor.
5. Trades through `mat_slot(side, index)`.
6. Awards to a `seat_award(seat, kind)` slot, HUD change on arrival.
7. Pieces start at `supply_slot(seat, kind, index)`.
8. Monopoly: per-victim counts need a protocol change, or flights leave the seat stacks without pretending exact
   numbers.
9. Motions for trade offer/answer/cancel and turn changes.
