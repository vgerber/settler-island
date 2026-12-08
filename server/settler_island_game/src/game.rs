use rand::seq::SliceRandom;
use rand::SeedableRng;
use rand_chacha::ChaCha8Rng;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::action::Action;
use crate::board::{self, Board, BoardSize, EdgeId, HiddenTile, IslandId, Scenario};
use crate::error::GameError;
use crate::event::Event;
use crate::phase::{Phase, SetupRound};
use crate::resource::{Cards, CommodityCounts, ResourceCounts};
use crate::rules::{
    building, charting, corsair, development, improvements, lode, progress, robber, scoring, setup,
    ships, tide, trade, turn, watchfires,
};
use crate::tide::{CityWorks, TideState};
use crate::view::PlayerView;

/// Ships come with sea: a map without sea tiles gives none.
pub(crate) fn starting_ships(board: &Board) -> u8 {
    if board.has_sea() {
        SHIPS_PER_PLAYER
    } else {
        0
    }
}

/// Player index `0..seats`.
pub type Seat = u8;

pub const MIN_SEATS: u8 = 3;
pub const MAX_SEATS: u8 = 6;
/// Below this the setup settlements alone could win.
pub const MIN_POINTS_TO_WIN: u8 = 3;
pub const MAX_POINTS_TO_WIN: u8 = 15;
pub const DEFAULT_POINTS_TO_WIN: u8 = 10;
const TIDE_POINTS_TO_WIN: u8 = 13;
/// From this many seats every turn is paired: the active seat's turn, then its partner's build turn.
pub(crate) const PAIRED_TURN_SEATS: u8 = 5;
pub(crate) const PARTNER_OFFSET: u8 = 3;
const ROADS_PER_PLAYER: u8 = 15;
const SETTLEMENTS_PER_PLAYER: u8 = 5;
const CITIES_PER_PLAYER: u8 = 4;
const SHIPS_PER_PLAYER: u8 = 15;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub enum DevelopmentCard {
    Knight,
    RoadBuilding,
    YearOfPlenty,
    Monopoly,
    VictoryPoint,
}

/// Variants a lobby switches on when it is created; all off is the standard game.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub struct RuleOptions {
    /// The robber spares, and nobody steals from, seats with 2 or fewer public points before round 30.
    #[serde(default)]
    pub newcomer_shelter: bool,
    /// Rolls come from a shuffled deck of the 36 two-dice results.
    #[serde(default)]
    pub even_dice: bool,
    /// An award for the first seat with 3 port points (settlement 1, city 2).
    #[serde(default)]
    pub harbour_master: bool,
}

/// The rules a lobby plays by. `Classic` is the base game; the others replace whole subsystems, so they are not options.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub enum Ruleset {
    #[default]
    Classic,
    /// Commodities, city-improvement tracks and landmarks; the storm tide and watchfires follow.
    TideAndWatchfires,
}

impl Ruleset {
    /// The goal a lobby starts from; it may still be changed within the usual limits.
    pub fn default_points_to_win(self) -> u8 {
        match self {
            Ruleset::Classic => DEFAULT_POINTS_TO_WIN,
            Ruleset::TideAndWatchfires => TIDE_POINTS_TO_WIN,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct GameSettings {
    pub seats: u8,
    pub points_to_win: u8,
    pub seed: u64,
    /// Absent in snapshots and rows from before rule options, which were all off.
    #[serde(default)]
    pub rules: RuleOptions,
    /// Absent in snapshots and rows from before scenarios, which were all classic.
    #[serde(default)]
    pub scenario: Scenario,
    /// Absent in snapshots and rows from before rulesets, which were all classic.
    #[serde(default)]
    pub ruleset: Ruleset,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct PlayerState {
    pub hand: ResourceCounts,
    pub roads_left: u8,
    pub settlements_left: u8,
    pub cities_left: u8,
    pub development_cards: Vec<DevelopmentCard>,
    /// Bought this turn: not playable until the next turn (step 2b moves them into `development_cards`).
    pub new_development_cards: Vec<DevelopmentCard>,
    pub played_development_card_this_turn: bool,
    pub knights_played: u8,
    /// How often this seat rolled each total, index 0 is a 2; defaulted for snapshots stored before it existed.
    #[serde(default)]
    pub dice_totals: [u32; 11],
    /// 15 on maps with sea, 0 without; absent in snapshots from before ships.
    #[serde(default)]
    pub ships_left: u8,
    /// Islands this seat earned the landfall points for, in the order earned.
    #[serde(default)]
    pub landfalls: Vec<IslandId>,
    #[serde(default)]
    pub ship_moved_this_turn: bool,
    /// Ships built this turn may not move until the next turn.
    #[serde(default)]
    pub ships_built_this_turn: Vec<EdgeId>,
    /// Commodities and track levels under Tide and Watchfires; absent in classic games.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub city_works: Option<CityWorks>,
}

/// An open player trade (step 2a); it exists only inside the `TradeOffered` phase.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct TradeOffer {
    pub offerer: Seat,
    pub give: ResourceCounts,
    pub receive: ResourceCounts,
    /// Always empty in classic games, which leave it out.
    #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
    #[schemars(with = "Option<CommodityCounts>")]
    pub give_commodities: CommodityCounts,
    #[serde(default, skip_serializing_if = "CommodityCounts::is_empty")]
    #[schemars(with = "Option<CommodityCounts>")]
    pub receive_commodities: CommodityCounts,
    /// `None` asks every other seat.
    pub addressed: Option<Seat>,
    /// Who answered and whether they accepted, at most one entry per seat.
    pub answers: Vec<(Seat, bool)>,
}

impl TradeOffer {
    pub(crate) fn give_cards(&self) -> Cards {
        Cards::new(self.give, self.give_commodities)
    }

    pub(crate) fn receive_cards(&self) -> Cards {
        Cards::new(self.receive, self.receive_commodities)
    }

    /// Whether `seat` is asked: the addressed seat, or anyone but the offerer when the offer is open to all.
    pub fn asks(&self, seat: Seat) -> bool {
        seat != self.offerer && self.addressed.is_none_or(|addressed| addressed == seat)
    }

    /// `Some(accepted)` once `seat` has answered.
    pub fn answer_of(&self, seat: Seat) -> Option<bool> {
        self.answers
            .iter()
            .find(|(answered, _)| *answered == seat)
            .map(|(_, accepted)| *accepted)
    }

    /// Whether `seat` is asked and has not answered yet.
    pub fn awaits_answer_from(&self, seat: Seat) -> bool {
        self.asks(seat) && self.answer_of(seat).is_none()
    }
}

/// One side of a resource transfer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Holder {
    Bank,
    Seat(Seat),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, JsonSchema)]
pub struct Game {
    pub(crate) settings: GameSettings,
    pub(crate) board: Board,
    pub(crate) players: Vec<PlayerState>,
    pub(crate) phase: Phase,
    /// `current` plays the build turn as partner of the active seat (5–6 seats); absent in older snapshots.
    #[serde(default)]
    pub(crate) partner_turn: bool,
    pub(crate) current: Seat,
    pub(crate) bank: ResourceCounts,
    pub(crate) deck: Vec<DevelopmentCard>,
    /// The schema leaves the RNG state out: it is opaque and only snapshots carry it.
    #[schemars(skip)]
    pub(crate) rng: ChaCha8Rng,
    pub(crate) turn_number: u32,
    pub(crate) longest_road: Option<Seat>,
    pub(crate) largest_army: Option<Seat>,
    /// Award of the `harbour_master` rule option.
    #[serde(default)]
    pub(crate) harbour_master: Option<Seat>,
    /// Remaining two-dice results of the even dice option; hidden from every view and event.
    #[serde(default)]
    pub(crate) dice_deck: Vec<(u8, u8)>,
    /// The hidden stack of the mist, drawn from the end as tiles are charted; hidden from every view and event.
    #[serde(default)]
    pub(crate) uncharted: Vec<HiddenTile>,
    /// Chips for charted resource tiles, drawn from the end; hidden like `uncharted`.
    #[serde(default)]
    pub(crate) uncharted_chips: Vec<u8>,
    /// The Tide and Watchfires state; absent in classic games, so their stored form is unchanged.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) tide: Option<TideState>,
}

impl Game {
    pub fn new(settings: GameSettings) -> Result<Game, GameError> {
        let seats_supported = (MIN_SEATS..=MAX_SEATS).contains(&settings.seats);
        let points_supported =
            (MIN_POINTS_TO_WIN..=MAX_POINTS_TO_WIN).contains(&settings.points_to_win);
        if !seats_supported || !points_supported {
            return Err(GameError::InvalidSettings);
        }
        // No scenario map is designed for another ruleset yet.
        if settings.scenario != Scenario::Classic && settings.ruleset != Ruleset::Classic {
            return Err(GameError::InvalidSettings);
        }
        let layout = settings
            .scenario
            .layout(settings.seats)
            .ok_or(GameError::InvalidSettings)?;

        let mut rng = ChaCha8Rng::seed_from_u64(settings.seed);
        let board = board::generate(layout, &mut rng);
        let mut deck: Vec<DevelopmentCard> = layout
            .deck
            .iter()
            .flat_map(|(card, count)| std::iter::repeat_n(*card, *count))
            .collect();
        deck.shuffle(&mut rng);
        let tide_mode = settings.ruleset == Ruleset::TideAndWatchfires;
        // Progress cards replace the development cards in the mode; the shuffle above keeps the RNG in step anyway.
        if tide_mode {
            deck.clear();
        }
        let mut tide = tide_mode.then(|| TideState::new(BoardSize::for_seats(settings.seats)));
        // After the deck, so the board and deck of maps without mist stay as they were.
        let (uncharted, uncharted_chips) = charting::shuffled_stacks(&layout.hidden, &mut rng);
        // Last, and only in the mode, so classic games draw exactly the random numbers they always did.
        if let Some(state) = tide.as_mut() {
            for deck in &mut state.progress_decks {
                deck.shuffle(&mut rng);
            }
        }
        let player = PlayerState {
            hand: ResourceCounts::default(),
            roads_left: ROADS_PER_PLAYER,
            settlements_left: SETTLEMENTS_PER_PLAYER,
            cities_left: CITIES_PER_PLAYER,
            development_cards: Vec::new(),
            new_development_cards: Vec::new(),
            played_development_card_this_turn: false,
            knights_played: 0,
            dice_totals: [0; 11],
            ships_left: starting_ships(&board),
            landfalls: Vec::new(),
            ship_moved_this_turn: false,
            ships_built_this_turn: Vec::new(),
            city_works: tide_mode.then(CityWorks::default),
        };

        Ok(Game {
            players: vec![player; usize::from(settings.seats)],
            settings,
            board,
            phase: Phase::SetupSettlement {
                round: SetupRound::First,
            },
            partner_turn: false,
            current: 0,
            bank: ResourceCounts::new([layout.bank_per_resource; 5]),
            deck,
            rng,
            turn_number: 0,
            longest_road: None,
            largest_army: None,
            harbour_master: None,
            dice_deck: Vec::new(),
            uncharted,
            uncharted_chips,
            tide,
        })
    }

    /// Validates first and mutates only on success, so an `Err` leaves the game unchanged.
    pub fn apply(&mut self, seat: Seat, action: Action) -> Result<Vec<Event>, GameError> {
        if self.is_finished() {
            return Err(GameError::GameFinished);
        }
        // In the mode a roll can flood a city off the board, which reopens the corner for other seats' routes.
        let routes_changed =
            scoring::changes_routes(&action) || (self.tide.is_some() && action == Action::RollDice);
        let mut events = match action {
            Action::PlaceSettlement { corner } => setup::place_settlement(self, seat, corner),
            Action::PlaceRoad { edge } => setup::place_road(self, seat, edge),
            Action::RollDice => turn::roll_dice(self, seat),
            Action::EndTurn => turn::end_turn(self, seat),
            Action::BuildRoad { edge } if matches!(self.phase, Phase::RoadBuilding { .. }) => {
                development::build_free_road(self, seat, edge)
            }
            Action::BuildRoad { edge } => building::build_road(self, seat, edge),
            Action::BuildSettlement { corner } => building::build_settlement(self, seat, corner),
            Action::BuildCity { corner } => building::build_city(self, seat, corner),
            Action::BuildShip { edge } if matches!(self.phase, Phase::RoadBuilding { .. }) => {
                development::build_free_ship(self, seat, edge)
            }
            Action::BuildShip { edge } => ships::build_ship(self, seat, edge),
            Action::MoveShip { from, to } => ships::move_ship(self, seat, from, to),
            Action::MoveRobber { tile } => robber::move_robber(self, seat, tile),
            Action::Steal { victim } => robber::steal(self, seat, victim),
            Action::MoveCorsair { tile, victim } => corsair::move_corsair(self, seat, tile, victim),
            Action::ChooseLode { resources } => lode::choose(self, seat, resources),
            Action::Discard {
                resources,
                commodities,
            } => robber::discard(self, seat, Cards::new(resources, commodities)),
            Action::BankTrade {
                give,
                receive,
                give_commodities,
                receive_commodities,
            } => trade::bank_trade(
                self,
                seat,
                Cards::new(give, give_commodities),
                Cards::new(receive, receive_commodities),
            ),
            Action::OfferTrade {
                give,
                receive,
                to,
                give_commodities,
                receive_commodities,
            } => trade::offer_trade(
                self,
                seat,
                Cards::new(give, give_commodities),
                Cards::new(receive, receive_commodities),
                to,
            ),
            Action::AcceptTrade => trade::answer_trade(self, seat, true),
            Action::RejectTrade => trade::answer_trade(self, seat, false),
            Action::ConfirmTrade { with } => trade::confirm_trade(self, seat, with),
            Action::CancelTrade => trade::cancel_trade(self, seat),
            Action::BuyDevelopmentCard => development::buy(self, seat),
            Action::PlayKnight => development::play_knight(self, seat),
            Action::PlayRoadBuilding => development::play_road_building(self, seat),
            Action::PlayYearOfPlenty { first, second } => {
                development::play_year_of_plenty(self, seat, first, second)
            }
            Action::PlayMonopoly { resource } => development::play_monopoly(self, seat, resource),
            Action::RaiseTrack { track } => improvements::raise_track(self, seat, track),
            Action::PlaceLandmark { corner } => improvements::place_landmark(self, seat, corner),
            Action::BuildWall { corner } => improvements::build_wall(self, seat, corner),
            Action::BuildWatchfire { corner } => watchfires::build_watchfire(self, seat, corner),
            Action::RaiseWatchfire { corner } => watchfires::raise_watchfire(self, seat, corner),
            Action::LightWatchfire { corner } => watchfires::light_watchfire(self, seat, corner),
            Action::MoveWatchfire { from, to } => watchfires::move_watchfire(self, seat, from, to),
            Action::ChaseRobber { corner, tile } => {
                watchfires::chase_robber(self, seat, corner, tile)
            }
            Action::FloodCity { corner } => tide::flood_city(self, seat, corner),
            Action::PlayProgress { card, targets } => progress::play(self, seat, card, targets),
            Action::DiscardProgress { card } => progress::discard(self, seat, card),
            Action::ChooseProgressDeck { track } => progress::choose_deck(self, seat, track),
        }?;
        events.extend(charting::after_action(self, seat));
        events.extend(scoring::after_action(self, routes_changed));
        Ok(events)
    }

    /// Every listed action is accepted by `apply`. Leaves out `OfferTrade`, whose choices are open-ended.
    pub fn legal_actions(&self, seat: Seat) -> Vec<Action> {
        if !self.pending_seats().contains(&seat) {
            return Vec::new();
        }
        match &self.phase {
            Phase::SetupSettlement { .. } => setup::legal_settlements(self, seat),
            Phase::SetupRoad { .. } => setup::legal_roads(self, seat),
            Phase::Roll => {
                let mut actions = vec![Action::RollDice];
                actions.extend(development::legal_before_roll(self, seat));
                actions.extend(progress::legal_plays(self, seat));
                actions
            }
            Phase::Main => {
                let mut actions = building::legal_builds(self, seat);
                actions.extend(ships::legal_main(self, seat));
                actions.extend(trade::legal_main(self, seat));
                actions.extend(development::legal_main(self, seat));
                actions.extend(improvements::legal_raises(self, seat));
                actions.extend(improvements::legal_walls(self, seat));
                actions.extend(watchfires::legal_main(self, seat));
                actions.extend(progress::legal_plays(self, seat));
                actions.push(Action::EndTurn);
                actions
            }
            Phase::MoveRobber { .. } => {
                let mut actions = robber::legal_moves(self, seat);
                actions.extend(corsair::legal_moves(self, seat));
                actions
            }
            Phase::Discard { .. } => robber::legal_discards(self, seat),
            Phase::ChooseLode { .. } => lode::legal_choices(self, seat),
            Phase::Steal { .. } => robber::legal_steals(self, seat),
            Phase::RoadBuilding { .. } => development::legal_free_roads(self, seat),
            Phase::TradeOffered { offer } => trade::legal_answers(self, offer, seat),
            Phase::PlaceLandmark { .. } => improvements::legal_landmarks(self, seat),
            Phase::Flooding { .. } => tide::legal_floods(self, seat),
            Phase::Displaced { .. } => watchfires::legal_relocations(self, seat),
            Phase::DiscardProgress => progress::legal_discards(self, seat),
            Phase::ChooseProgressDeck { .. } => progress::legal_deck_choices(self, seat),
            Phase::Finished { .. } => Vec::new(),
        }
    }

    /// The seats that must act now.
    pub fn pending_seats(&self) -> Vec<Seat> {
        match &self.phase {
            Phase::Finished { .. } => Vec::new(),
            Phase::Discard { owed } => owed.iter().map(|entry| entry.seat).collect(),
            Phase::TradeOffered { offer } => trade::pending_seats(self, offer),
            Phase::ChooseLode { owed } => lode::pending_seats(self, owed),
            Phase::PlaceLandmark { seat, .. } | Phase::Displaced { seat, .. } => vec![*seat],
            Phase::Flooding { owed, .. } | Phase::ChooseProgressDeck { owed, .. } => owed.clone(),
            _ => vec![self.current],
        }
    }

    pub fn view(&self, seat: Option<Seat>) -> PlayerView {
        PlayerView::of(self, seat)
    }

    pub fn phase(&self) -> &Phase {
        &self.phase
    }

    pub fn winner(&self) -> Option<Seat> {
        match self.phase {
            Phase::Finished { winner } => Some(winner),
            _ => None,
        }
    }

    pub fn is_finished(&self) -> bool {
        self.winner().is_some()
    }

    pub fn current_seat(&self) -> Seat {
        self.current
    }

    /// The current seat plays its partner's build turn rather than its own turn.
    pub fn is_partner_turn(&self) -> bool {
        self.partner_turn
    }

    /// The seat that plays the build turn after `active`: the third seat to its left.
    pub fn partner_of(&self, active: Seat) -> Seat {
        (active + PARTNER_OFFSET) % self.settings.seats
    }

    pub fn board(&self) -> &Board {
        &self.board
    }

    pub(crate) fn player(&self, seat: Seat) -> Result<&PlayerState, GameError> {
        self.players
            .get(usize::from(seat))
            .ok_or(GameError::NotYourTurn)
    }

    pub(crate) fn player_mut(&mut self, seat: Seat) -> Result<&mut PlayerState, GameError> {
        self.players
            .get_mut(usize::from(seat))
            .ok_or(GameError::NotYourTurn)
    }

    pub(crate) fn require_turn(&self, seat: Seat) -> Result<(), GameError> {
        if seat != self.current {
            return Err(GameError::NotYourTurn);
        }
        Ok(())
    }

    pub(crate) fn require_main_turn(&self, seat: Seat) -> Result<(), GameError> {
        self.require_turn(seat)?;
        if self.phase != Phase::Main {
            return Err(GameError::WrongPhase);
        }
        Ok(())
    }

    /// Moves all of `amount` or nothing: both sides are checked before either changes.
    pub(crate) fn move_resources(
        &mut self,
        from: Holder,
        to: Holder,
        amount: ResourceCounts,
    ) -> Result<(), GameError> {
        let mut source = self.holdings(from)?;
        let target = self.holdings(to)?;
        source.try_remove(&amount)?;
        if from == to {
            return Ok(());
        }
        // Unreachable with 95 cards in play; rejected rather than saturated so no card is lost.
        let target = target.checked_add(&amount).ok_or(GameError::InvalidTrade)?;
        *self.holdings_mut(from)? = source;
        *self.holdings_mut(to)? = target;
        Ok(())
    }

    /// Moves all of `amount`, resources and commodities, or nothing. Classic games hold no commodities, so a
    /// commodity amount there is an invalid trade.
    pub(crate) fn move_cards(
        &mut self,
        from: Holder,
        to: Holder,
        amount: Cards,
    ) -> Result<(), GameError> {
        if amount.commodities.is_empty() {
            return self.move_resources(from, to, amount.resources);
        }
        let mut source = *self.commodity_holdings_mut(from)?;
        let target = *self.commodity_holdings_mut(to)?;
        source.try_remove(&amount.commodities)?;
        if !self.holdings(from)?.contains(&amount.resources) {
            return Err(GameError::NotEnoughResources);
        }
        if from == to {
            return Ok(());
        }
        let target = target
            .checked_add(&amount.commodities)
            .ok_or(GameError::InvalidTrade)?;
        self.move_resources(from, to, amount.resources)?;
        *self.commodity_holdings_mut(from)? = source;
        *self.commodity_holdings_mut(to)? = target;
        Ok(())
    }

    /// The resources and commodities `holder` has; no commodities in classic games.
    pub(crate) fn cards_of(&self, holder: Holder) -> Result<Cards, GameError> {
        let commodities = match holder {
            Holder::Bank => self.tide.as_ref().map(|tide| tide.commodity_bank),
            Holder::Seat(seat) => self
                .player(seat)?
                .city_works
                .as_ref()
                .map(|works| works.commodities),
        };
        Ok(Cards::new(
            self.holdings(holder)?,
            commodities.unwrap_or_default(),
        ))
    }

    fn commodity_holdings_mut(
        &mut self,
        holder: Holder,
    ) -> Result<&mut CommodityCounts, GameError> {
        let commodities = match holder {
            Holder::Bank => self.tide.as_mut().map(|tide| &mut tide.commodity_bank),
            Holder::Seat(seat) => self
                .player_mut(seat)?
                .city_works
                .as_mut()
                .map(|works| &mut works.commodities),
        };
        commodities.ok_or(GameError::InvalidTrade)
    }

    fn holdings(&self, holder: Holder) -> Result<ResourceCounts, GameError> {
        match holder {
            Holder::Bank => Ok(self.bank),
            Holder::Seat(seat) => Ok(self.player(seat)?.hand),
        }
    }

    fn holdings_mut(&mut self, holder: Holder) -> Result<&mut ResourceCounts, GameError> {
        match holder {
            Holder::Bank => Ok(&mut self.bank),
            Holder::Seat(seat) => Ok(&mut self.player_mut(seat)?.hand),
        }
    }

    /// Moves `cost` from the seat's hand to the bank, all or nothing; the event exists only when it was paid.
    pub(crate) fn pay_to_bank(
        &mut self,
        seat: Seat,
        cost: ResourceCounts,
    ) -> Result<Event, GameError> {
        self.move_resources(Holder::Seat(seat), Holder::Bank, cost)?;
        Ok(Event::ResourcesPaid {
            seat,
            resources: cost,
        })
    }

    /// Begins a regular turn: the one place the turn number advances.
    pub(crate) fn start_turn(&mut self, seat: Seat) -> Vec<Event> {
        self.turn_number += 1;
        let mut events = vec![
            Event::TurnEnded { seat: self.current },
            Event::TurnStarted { seat },
        ];
        self.current = seat;
        events.push(self.enter(Phase::Roll));
        events
    }

    /// Hands a setup turn to `seat` (if it changes) and enters `phase`.
    pub(crate) fn pass_to(&mut self, seat: Seat, phase: Phase) -> Vec<Event> {
        let mut events = Vec::new();
        if seat != self.current {
            events.push(Event::TurnEnded { seat: self.current });
            self.current = seat;
            events.push(Event::TurnStarted { seat });
        }
        events.push(self.enter(phase));
        events
    }

    pub(crate) fn enter(&mut self, phase: Phase) -> Event {
        self.phase = phase.clone();
        Event::PhaseChanged { phase }
    }
}

#[cfg(test)]
mod tests {
    use proptest::prelude::*;

    use super::*;
    use crate::board::{BoardSize, CornerId, EdgeId, TileId};
    use crate::phase::Resume;
    use crate::resource::Resource;
    use crate::rules::test_support::{after_setup, give, main_phase_game, new_game};

    const ACTION_LIMIT: usize = 2000;

    fn resource_total(game: &Game) -> u32 {
        game.bank.total()
            + game
                .players
                .iter()
                .map(|player| player.hand.total())
                .sum::<u32>()
    }

    /// Every step-1 action kind with a few arguments, valid or not.
    fn probe_actions() -> Vec<Action> {
        let mut actions = vec![
            Action::RollDice,
            Action::EndTurn,
            Action::BuildRoad { edge: EdgeId(71) },
            Action::BuildSettlement {
                corner: CornerId(53),
            },
            Action::BuildCity {
                corner: CornerId(0),
            },
        ];
        for index in [0, 7, 30, 200] {
            actions.push(Action::PlaceSettlement {
                corner: CornerId(index),
            });
            actions.push(Action::PlaceRoad {
                edge: EdgeId(index),
            });
            actions.push(Action::BuildRoad {
                edge: EdgeId(index),
            });
            actions.push(Action::BuildSettlement {
                corner: CornerId(index),
            });
            actions.push(Action::BuildCity {
                corner: CornerId(index),
            });
            actions.push(Action::MoveRobber {
                tile: TileId(index),
            });
        }
        actions
    }

    #[test]
    fn new_rejects_unsupported_settings() {
        for (seats, points_to_win) in [(2, 10), (7, 10), (4, 2), (4, 16)] {
            let settings = GameSettings {
                seats,
                points_to_win,
                seed: 1,
                rules: RuleOptions::default(),
                scenario: Scenario::Classic,
                ruleset: Ruleset::Classic,
            };
            assert_eq!(Game::new(settings), Err(GameError::InvalidSettings));
        }
    }

    const SCENARIO_MAPS: [(Scenario, usize); 3] = [
        (Scenario::OuterReefs, 99),
        (Scenario::MistyReach, 77),
        (Scenario::ScatteredIsles, 117),
    ];

    fn scenario_settings(seats: u8, scenario: Scenario) -> GameSettings {
        GameSettings {
            seats,
            points_to_win: scenario.points_to_win(),
            seed: 3,
            rules: RuleOptions::default(),
            scenario,
            ruleset: Ruleset::Classic,
        }
    }

    #[test]
    fn new_rejects_the_tide_mode_on_a_scenario_map() {
        for (scenario, _) in SCENARIO_MAPS {
            let settings = GameSettings {
                ruleset: Ruleset::TideAndWatchfires,
                ..scenario_settings(3, scenario)
            };
            assert_eq!(Game::new(settings), Err(GameError::InvalidSettings));
        }
        let classic_map = GameSettings {
            ruleset: Ruleset::TideAndWatchfires,
            ..scenario_settings(3, Scenario::Classic)
        };
        assert!(Game::new(classic_map).is_ok());
    }

    #[test]
    fn new_rejects_a_scenario_map_at_five_and_six_seats() {
        for (scenario, _) in SCENARIO_MAPS {
            for seats in [5, 6] {
                let settings = scenario_settings(seats, scenario);
                assert_eq!(
                    Game::new(settings),
                    Err(GameError::InvalidSettings),
                    "{scenario:?}"
                );
            }
        }
    }

    /// Each map at 3 and 4 seats: its board, 15 ships each, and a setup that plays out on the start islands only.
    #[test]
    fn a_scenario_game_deals_its_map_and_sets_up_on_the_start_islands() {
        for (scenario, tiles) in SCENARIO_MAPS {
            for seats in [3, 4] {
                let mut game = Game::new(scenario_settings(seats, scenario)).unwrap();
                assert_eq!(game.board.tiles().len(), tiles, "{scenario:?}");
                assert!(game.players.iter().all(|player| player.ships_left == 15));
                let view = game.view(None);
                assert_eq!(view.scenario, scenario);
                assert_eq!(view.points_to_win, scenario.points_to_win());
                while game.phase != Phase::Roll {
                    let seat = game.current;
                    let action = game.legal_actions(seat)[0].clone();
                    game.apply(seat, action).unwrap();
                }
                for corner in game.board.corner_ids() {
                    if game.board.building(corner).is_none() {
                        continue;
                    }
                    let on_start_island =
                        game.board.corner(corner).unwrap().tiles.iter().any(|tile| {
                            game.board
                                .island_of(*tile)
                                .is_some_and(|island| game.board.is_start_island(island))
                        });
                    assert!(on_start_island, "{scenario:?} {seats} seats");
                }
            }
        }
    }

    /// 19 per resource and 25 cards (14 knights) for 3–4 seats, 24 and 34 (20 knights) for 5–6.
    #[test]
    fn bank_deck_and_board_follow_the_seat_count() {
        for (seats, bank, deck, knights, tiles) in [
            (3, 19, 25, 14, 19),
            (4, 19, 25, 14, 19),
            (5, 24, 34, 20, 30),
            (6, 24, 34, 20, 30),
        ] {
            let game = new_game(seats, 11);
            let count = |card: DevelopmentCard| {
                game.deck
                    .iter()
                    .filter(|candidate| **candidate == card)
                    .count()
            };

            assert_eq!(game.bank, ResourceCounts::new([bank; 5]), "{seats} seats");
            assert_eq!(game.deck.len(), deck, "{seats} seats");
            assert_eq!(count(DevelopmentCard::Knight), knights, "{seats} seats");
            assert_eq!(count(DevelopmentCard::VictoryPoint), 5, "{seats} seats");
            assert_eq!(game.board.tiles().len(), tiles, "{seats} seats");
            assert_eq!(game.players.len(), usize::from(seats));
        }
    }

    #[test]
    fn errors_leave_the_game_unchanged() {
        let mut robber = main_phase_game(3, 8);
        robber.phase = Phase::MoveRobber {
            then_steal: true,
            resume: Resume::Main,
        };
        // Full hands, so a rule that pays before validating would show up.
        let mut rich = main_phase_game(4, 8);
        for seat in 0..4 {
            give(&mut rich, seat, ResourceCounts::new([3, 3, 3, 3, 3]));
        }
        let states = vec![new_game(3, 8), after_setup(4, 8), rich, robber];

        let mut rejected = 0;
        for game in states {
            for seat in 0..5 {
                for action in probe_actions() {
                    let mut attempt = game.clone();
                    if attempt.apply(seat, action.clone()).is_err() {
                        rejected += 1;
                        assert_eq!(attempt, game, "seat {seat} {action:?}");
                    }
                }
            }
        }
        assert!(rejected > 400);
    }

    #[test]
    fn paying_more_than_the_hand_reports_nothing_paid() {
        let mut game = main_phase_game(3, 8);
        give(&mut game, 0, ResourceCounts::new([1, 0, 0, 0, 0]));
        let before = game.clone();

        assert_eq!(
            game.pay_to_bank(0, ResourceCounts::new([2, 0, 0, 0, 0])),
            Err(GameError::NotEnoughResources)
        );
        assert_eq!(game, before);
    }

    #[test]
    fn move_resources_is_all_or_nothing() {
        let mut game = main_phase_game(3, 8);
        give(&mut game, 0, ResourceCounts::new([2, 1, 0, 0, 0]));
        game.players[1].hand.set(Resource::Ore, u8::MAX);
        game.bank.set(Resource::Wheat, 0);
        let before = game.clone();

        let failures = [
            (
                Holder::Seat(0),
                Holder::Bank,
                ResourceCounts::new([3, 0, 0, 0, 0]),
            ),
            (
                Holder::Bank,
                Holder::Seat(0),
                ResourceCounts::new([1, 0, 0, 1, 0]),
            ),
            (
                Holder::Seat(0),
                Holder::Seat(1),
                ResourceCounts::new([1, 0, 0, 0, 1]),
            ),
            (
                Holder::Bank,
                Holder::Seat(1),
                ResourceCounts::new([0, 0, 0, 0, 1]),
            ),
            (
                Holder::Seat(0),
                Holder::Seat(7),
                ResourceCounts::new([1, 0, 0, 0, 0]),
            ),
            (Holder::Seat(7), Holder::Seat(0), ResourceCounts::default()),
        ];
        for (from, to, amount) in failures {
            assert!(
                game.move_resources(from, to, amount).is_err(),
                "{from:?} -> {to:?}"
            );
            assert_eq!(game, before, "{from:?} -> {to:?}");
        }

        let pair = ResourceCounts::new([1, 1, 0, 0, 0]);
        assert_eq!(
            game.move_resources(Holder::Seat(0), Holder::Seat(2), pair),
            Ok(())
        );
        assert_eq!(game.players[0].hand, ResourceCounts::new([1, 0, 0, 0, 0]));
        assert_eq!(game.players[2].hand, pair);
        assert_eq!(resource_total(&game), resource_total(&before));
    }

    #[test]
    fn finished_game_rejects_everything() {
        let mut game = main_phase_game(3, 3);
        assert_eq!((game.winner(), game.is_finished()), (None, false));
        game.phase = Phase::Finished { winner: 1 };
        assert_eq!((game.winner(), game.is_finished()), (Some(1), true));

        assert_eq!(game.pending_seats(), Vec::<Seat>::new());
        assert!(game.legal_actions(0).is_empty());
        assert_eq!(game.apply(0, Action::EndTurn), Err(GameError::GameFinished));
    }

    #[test]
    fn first_legal_action_game_is_deterministic() {
        let run = || {
            let mut game = Game::new(GameSettings {
                seats: 4,
                points_to_win: 10,
                seed: 2024,
                rules: RuleOptions::default(),
                scenario: Scenario::Classic,
                ruleset: Ruleset::Classic,
            })
            .unwrap();
            let mut log = Vec::new();
            for _ in 0..ACTION_LIMIT {
                let Some(seat) = game.pending_seats().first().copied() else {
                    break;
                };
                let action = game.legal_actions(seat)[0].clone();
                log.push(game.apply(seat, action).unwrap());
            }
            (game, log)
        };

        let (game, log) = run();
        assert!(matches!(game.phase, Phase::Finished { .. }) || log.len() == ACTION_LIMIT);
        assert_eq!(run(), (game, log));
    }

    fn commodity_total(game: &Game) -> u32 {
        let held: u32 = game
            .players
            .iter()
            .filter_map(|player| player.city_works.as_ref())
            .map(|works| works.commodities.total())
            .sum();
        held + game
            .tide
            .as_ref()
            .map_or(0, |tide| tide.commodity_bank.total())
    }

    #[test]
    fn the_tide_mode_defaults_to_thirteen_points_and_classic_to_ten() {
        assert_eq!(Ruleset::TideAndWatchfires.default_points_to_win(), 13);
        assert_eq!(
            Ruleset::Classic.default_points_to_win(),
            DEFAULT_POINTS_TO_WIN
        );
    }

    proptest! {
        #![proptest_config(ProptestConfig::with_cases(64))]

        #[test]
        fn random_legal_play_never_fails(
            seed in any::<u64>(),
            seats in 3u8..=6,
            tide in any::<bool>(),
            choices in proptest::collection::vec(any::<usize>(), ACTION_LIMIT),
        ) {
            let ruleset = if tide { Ruleset::TideAndWatchfires } else { Ruleset::Classic };
            let mut game = Game::new(GameSettings {
                seats,
                points_to_win: ruleset.default_points_to_win(),
                seed,
                rules: RuleOptions::default(),
                scenario: Scenario::Classic,
                ruleset,
            }).unwrap();
            let cards_in_play = u32::from(BoardSize::for_seats(seats).layout().bank_per_resource) * 5;
            let commodities_in_play = commodity_total(&game);
            prop_assert_eq!(commodities_in_play > 0, tide);
            for choice in choices {
                let pending = game.pending_seats();
                if pending.is_empty() {
                    prop_assert!(matches!(game.phase, Phase::Finished { .. }), "nobody pending before the end");
                    break;
                }
                for seat in (0..seats).filter(|seat| !pending.contains(seat)) {
                    prop_assert!(game.legal_actions(seat).is_empty());
                }
                let seat = pending[choice % pending.len()];
                let legal = game.legal_actions(seat);
                prop_assert!(!legal.is_empty(), "no legal action in {:?}", game.phase);
                let action = legal[choice % legal.len()].clone();
                prop_assert!(game.apply(seat, action.clone()).is_ok(), "{:?} rejected", action);
                prop_assert_eq!(resource_total(&game), cards_in_play);
                prop_assert_eq!(commodity_total(&game), commodities_in_play);
            }
        }
    }
}
