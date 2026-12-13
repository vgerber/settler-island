# Rule options

User request 2026-12-05: after the expansion research (5–6 players, ships and islands, city upgrades, small
variants), start with optional rules a lobby can switch on. This plan adds the place those options live and the first
three variants. The bigger expansions reuse it later (board size, scenario).

Names and texts are our own; the variants are generic mechanics, not copies of any published expansion.

## Rules
- **Rule options** are fixed when the lobby is created, shown in the lobby list and the lobby room, stored with the
  game and its record, and restored after a server restart. All options off is today's game, exactly.
- **Newcomer shelter** (`newcomer_shelter`): the robber may not be placed on a tile where a building of a sheltered
  seat stands, and a sheltered seat cannot be stolen from. A seat is sheltered while its `public_points` are 2 or
  fewer and the game is before round 30 (a round = every seat had one turn after setup). If every tile next to
  another seat's building would be blocked, the robber may still go to the desert or any tile with no buildings; if
  none exist, the shelter is ignored for that move.
- **Even dice** (`even_dice`): rolls come from a shuffled deck of the 36 two-dice results instead of two random dice.
  The deck is reshuffled when 5 cards are left (the 5 are discarded). Shuffling uses the game RNG, so a game stays
  reproducible from seed plus action log. The number of cards left in the deck is public; the order is not. A roll
  still produces two die values, so the dice animation and `dice_totals` keep working.
- **Harbour master** (`harbour_master`): an award like longest road, worth `AWARD_POINTS`. Port points: a settlement
  on a port corner counts 1, a city 2. The first seat to reach 3 port points takes it; another seat takes it only by
  having strictly more. The same rule as longest road decides the cases where port points are lost (a flooded city
  in the tide mode): a holder below 3 gives it up; when several seats tie for the lead above the holder, nobody holds
  it until one seat leads alone with at least 3.

## Interfaces (wave 1 fixes them)
- `settler_island_game`:
  `pub struct RuleOptions { pub newcomer_shelter: bool, pub even_dice: bool, pub harbour_master: bool }`, `Default`
  = all off, `#[serde(default)]` on every field. `GameSettings` gets `#[serde(default)] pub rules: RuleOptions`;
  `RecordSettings` too. `PlayerView` gets `rules: RuleOptions` so the HUD and bots know what is on.
- Even dice state: `Game` gets `#[serde(default)] dice_deck: Vec<(u8, u8)>` (hidden: never in `PlayerView`), and
  `PlayerView` gets `dice_deck_left: Option<u8>` (`None` when the option is off).
- Harbour master: `Game` gets `#[serde(default)] harbour_master: Option<Seat>`; a new event
  `HarbourMasterChanged { seat: Option<Seat> }` next to the longest road one; public points include it.
- Protocol: `CreateLobby` gets `#[serde(default)] rules: Option<RuleOptions>` (`None` = all off); `LobbyInfo` gets
  `rules: RuleOptions`. The game crate's type is reused as `Difficulty` is. Regenerate the GDScript client in the same
  commit.
- Server: carry `rules` through `connection.rs` (create lobby), `NewLobby`, the lobby actor and both stores; the
  Postgres `games.settings` JSONB already holds `GameSettings`, so no migration. `RULES_VERSION` becomes 2.
- Each option branches only inside its own rules module's check/plan step (`robber.rs`, `turn.rs`, `scoring.rs`);
  applying stays infallible and `game.rs` stays a dispatcher.

## Waves
1. **Framework** (one agent, most capable model; touches shared files: protocol, `game.rs`, generated client):
   `RuleOptions` through settings, record, view, protocol, lobby, stores; no rule uses it yet. Tests: a lobby created
   with options shows them in `LobbyInfo`; options survive a server restart (Postgres test); an old stored game
   without `rules` still loads and replays.
2. **Variants** (three agents in sequence or file-disjoint in parallel, Sonnet): newcomer shelter (`robber.rs`), even
   dice (`turn.rs` + deck), harbour master (`scoring.rs` + event). Each with rule edge-case tests and a sabotage check.
3. **Client** (one agent, Sonnet): three switches in the create-lobby form, the active options in the lobby list and
   room, cards-left next to the dice when even dice is on, the harbour master award badge next to the other awards.
   Screenshots to the user before merge.
4. **Bots** (one agent): heuristic values harbour master; benchmark 2000 bot games per option against all-off and
   report win-rate by seat and game length.

## Acceptance
- With all options off, every existing test passes unchanged and a recorded game from before this plan replays
  identically.
- Newcomer shelter: in a game where seat A has 2 points, no legal robber move targets A's tiles and A is never offered
  as a steal victim; at 3 points or from round 30 on it is. The fallback when every tile is blocked is tested.
- Even dice: over one full deck (31 rolls before a reshuffle) each total appears exactly as often as its two-dice
  combinations, minus the 5 discarded cards; same seed and actions give the same rolls; no client view or event
  reveals the deck order.
- Harbour master: reaching 3 port points awards it with +2 public points; a tie does not take it away; a city on a
  port counts 2; a holder overtaken by several tied seats at once leaves it with nobody.
- Options are visible in the lobby list and room, persist across a server restart, and appear in the game record.
- Bot benchmark per option: no seat's win rate deviates more than 5 points from all-off, and no game stalls.
- `tools/check.sh db` green; Godot suite green; the UI playtest plays a game with all three options on without script
  errors.
