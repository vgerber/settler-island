//! Per-move checker for the base game: plays seeded bot games and, after every action, recomputes what the state
//! must be from the rules and compares it with the engine.

use std::collections::BTreeSet;

use settler_island_bot::{bot_seed, create_bot, Bot, Difficulty};
use settler_island_game::{
    replay, Action, Board, BuildingKind, CornerId, DevelopmentCard, EdgeId, Event, Game,
    GameSettings, Phase, PlayerState, RecordEntry, Resource, ResourceCounts, RuleOptions, Ruleset,
    Scenario, Seat, SetupRound, TileId, DISCARD_ABOVE_CARDS, MIN_LARGEST_ARMY,
};

const ROADS: u8 = 15;
const SETTLEMENTS: u8 = 5;
const CITIES: u8 = 4;
const MIN_LONGEST_ROAD: u8 = 5;
const AWARD_POINTS: u8 = 2;

/// The engine's private state, read through its serde form.
struct Snapshot {
    players: Vec<PlayerState>,
    bank: ResourceCounts,
    deck: Vec<DevelopmentCard>,
}

fn snapshot(game: &Game) -> Snapshot {
    let value = serde_json::to_value(game).expect("game serializes");
    Snapshot {
        players: serde_json::from_value(value["players"].clone()).expect("players"),
        bank: serde_json::from_value(value["bank"].clone()).expect("bank"),
        deck: serde_json::from_value(value["deck"].clone()).expect("deck"),
    }
}

fn settings(seats: u8, seed: u64, rules: RuleOptions) -> GameSettings {
    GameSettings {
        seats,
        points_to_win: 3 + (seed % 13) as u8,
        seed,
        rules,
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    }
}

fn cost(action: &Action) -> Option<ResourceCounts> {
    // Order: clay, wood, sheep, wheat, ore.
    let counts = |clay, wood, sheep, wheat, ore| {
        ResourceCounts::EMPTY
            .with(Resource::Clay, clay)
            .with(Resource::Wood, wood)
            .with(Resource::Sheep, sheep)
            .with(Resource::Wheat, wheat)
            .with(Resource::Ore, ore)
    };
    match action {
        Action::BuildRoad { .. } => Some(counts(1, 1, 0, 0, 0)),
        Action::BuildSettlement { .. } => Some(counts(1, 1, 1, 1, 0)),
        Action::BuildCity { .. } => Some(counts(0, 0, 0, 2, 3)),
        Action::BuyDevelopmentCard => Some(counts(0, 0, 1, 1, 1)),
        _ => None,
    }
}

/// Independent longest-trail search over the seat's roads; never passes a corner with an opponent's building.
fn road_length(board: &Board, seat: Seat) -> u8 {
    let roads: Vec<EdgeId> = board
        .edge_ids()
        .filter(|edge| board.road(*edge) == Some(seat))
        .collect();
    let mut best = 0;
    for start in &roads {
        let corners = board.edge(*start).expect("edge").corners;
        // A longest trail has an end piece, so walking from each road towards either corner finds it.
        for to in corners {
            let mut used = BTreeSet::from([*start]);
            best = best.max(trail(board, seat, to, &mut used));
        }
    }
    best
}

fn trail(board: &Board, seat: Seat, corner: CornerId, used: &mut BTreeSet<EdgeId>) -> u8 {
    let here = used.len() as u8;
    if board
        .building(corner)
        .is_some_and(|building| building.seat != seat)
    {
        return here;
    }
    let mut best = here;
    for edge in &board.corner(corner).expect("corner").edges {
        if used.contains(edge) || board.road(*edge) != Some(seat) {
            continue;
        }
        let next = board
            .edge(*edge)
            .expect("edge")
            .other_end(corner)
            .expect("end");
        used.insert(*edge);
        best = best.max(trail(board, seat, next, used));
        used.remove(edge);
    }
    best
}

fn expected_longest_road(holder: Option<Seat>, lengths: &[u8]) -> Option<Seat> {
    let longest = lengths.iter().copied().max().unwrap_or(0);
    if longest < MIN_LONGEST_ROAD {
        return None;
    }
    let leaders: Vec<Seat> = (0..lengths.len() as Seat)
        .filter(|seat| lengths[usize::from(*seat)] == longest)
        .collect();
    if holder.is_some_and(|seat| leaders.contains(&seat)) {
        return holder;
    }
    (leaders.len() == 1).then(|| leaders[0])
}

fn expected_largest_army(holder: Option<Seat>, knights: &[u8]) -> Option<Seat> {
    let most = knights.iter().copied().max().unwrap_or(0);
    if most < MIN_LARGEST_ARMY {
        return holder;
    }
    if holder.is_some_and(|seat| knights[usize::from(seat)] == most) {
        return holder;
    }
    let leaders: Vec<Seat> = (0..knights.len() as Seat)
        .filter(|seat| knights[usize::from(*seat)] == most)
        .collect();
    (leaders.len() == 1).then(|| leaders[0]).or(holder)
}

fn adjacent_victims(board: &Board, tile: TileId, thief: Seat, hands: &[PlayerState]) -> Vec<Seat> {
    let mut seats: Vec<Seat> = board
        .tile(tile)
        .expect("tile")
        .corners
        .iter()
        .filter_map(|corner| board.building(*corner))
        .map(|building| building.seat)
        .filter(|seat| *seat != thief && hands[usize::from(*seat)].hand.total() > 0)
        .collect();
    seats.sort_unstable();
    seats.dedup();
    seats
}

/// Production by the published rules: 1 per settlement, 2 per city, robber tile pays nothing; a resource the bank
/// cannot pay to everyone is paid to nobody, unless only one seat is owed it.
fn expected_production(game: &Game, bank: ResourceCounts, total: u8) -> Vec<ResourceCounts> {
    let board = game.board();
    let seats = game.view(None).players.len();
    let mut owed = vec![ResourceCounts::EMPTY; seats];
    for tile_id in board.tile_ids() {
        if tile_id == board.robber() {
            continue;
        }
        let tile = board.tile(tile_id).expect("tile");
        let (Some(resource), Some(number)) = (tile.resource, tile.number) else {
            continue;
        };
        if number != total {
            continue;
        }
        for corner in tile.corners {
            let Some(building) = board.building(corner) else {
                continue;
            };
            let amount = match building.kind {
                BuildingKind::Settlement => 1,
                BuildingKind::City => 2,
            };
            let counts = &mut owed[usize::from(building.seat)];
            counts.set(resource, counts.get(resource) + amount);
        }
    }
    let mut paid = vec![ResourceCounts::EMPTY; seats];
    for resource in Resource::ALL {
        let wanted: u32 = owed
            .iter()
            .map(|counts| u32::from(counts.get(resource)))
            .sum();
        let receivers = owed
            .iter()
            .filter(|counts| counts.get(resource) > 0)
            .count();
        if wanted > u32::from(bank.get(resource)) && receivers > 1 {
            continue;
        }
        for (counts, payment) in owed.iter().zip(paid.iter_mut()) {
            payment.set(resource, counts.get(resource).min(bank.get(resource)));
        }
    }
    paid
}

/// Whether the road on `edge` connects for `seat`: an own building at an end, or an own road at an end that holds no
/// opponent building.
fn road_connects(board: &Board, seat: Seat, edge: EdgeId) -> bool {
    board
        .edge(edge)
        .expect("edge")
        .corners
        .iter()
        .any(|corner| {
            if let Some(building) = board.building(*corner) {
                return building.seat == seat;
            }
            board
                .corner(*corner)
                .expect("corner")
                .edges
                .iter()
                .any(|other| *other != edge && board.road(*other) == Some(seat))
        })
}

fn distance_rule_holds(board: &Board, corner: CornerId) -> bool {
    board.building(corner).is_none()
        && board
            .corner(corner)
            .expect("corner")
            .neighbors
            .iter()
            .all(|neighbor| board.building(*neighbor).is_none())
}

/// Problems found, each with the game seed and action index.
#[derive(Default)]
struct Report {
    problems: Vec<String>,
    actions: u64,
    seen: std::collections::BTreeMap<String, u64>,
}

impl Report {
    fn fail(&mut self, context: &str, message: String) {
        if self.problems.len() < 200 {
            self.problems.push(format!("{context}: {message}"));
        }
    }
}

struct Checker {
    game: Game,
    seats: u8,
    goal: u8,
    total_per_resource: u8,
    played_cards: usize,
    development_cards: usize,
    setup_order: Vec<Seat>,
}

impl Checker {
    fn new(settings: GameSettings) -> Checker {
        let game = Game::new(settings.clone()).expect("settings");
        assert_eq!(
            snapshot(&game).deck.len(),
            if settings.seats <= 4 { 25 } else { 34 }
        );
        let total_per_resource = game.view(None).bank.get(Resource::Wood);
        let game_for_deck = game.clone();
        Checker {
            game,
            seats: settings.seats,
            goal: settings.points_to_win,
            total_per_resource,
            played_cards: 0,
            development_cards: snapshot(&game_for_deck).deck.len(),
            setup_order: Vec::new(),
        }
    }

    /// Checks the offered moves of every seat; each must be accepted, and only pending seats get any.
    fn check_offers(&self, report: &mut Report, context: &str, exhaustive: bool) {
        let pending = self.game.pending_seats();
        for seat in 0..self.seats {
            let legal = self.game.legal_actions(seat);
            if !pending.contains(&seat) {
                if !legal.is_empty() {
                    report.fail(
                        context,
                        format!("seat {seat} not pending but offered {legal:?}"),
                    );
                }
                continue;
            }
            if legal.is_empty() {
                report.fail(context, format!("pending seat {seat} offered nothing"));
            }
            if !exhaustive {
                continue;
            }
            for action in legal {
                let mut probe = self.game.clone();
                if let Err(error) = probe.apply(seat, action.clone()) {
                    report.fail(
                        context,
                        format!("offered {action:?} to {seat} rejected: {error:?}"),
                    );
                }
            }
        }
    }

    /// Probes actions the seat was not offered; any that the engine accepts must be legal by the rules.
    fn probe_unoffered(&self, report: &mut Report, context: &str, seat: Seat) {
        let legal = self.game.legal_actions(seat);
        let board = self.game.board();
        let mut candidates = vec![
            Action::RollDice,
            Action::EndTurn,
            Action::BuyDevelopmentCard,
            Action::PlayKnight,
            Action::PlayRoadBuilding,
            Action::PlayMonopoly {
                resource: Resource::Wood,
            },
            Action::PlayYearOfPlenty {
                first: Resource::Ore,
                second: Resource::Ore,
            },
            Action::AcceptTrade,
            Action::CancelTrade,
        ];
        for victim in 0..self.seats {
            candidates.push(Action::Steal { victim });
            candidates.push(Action::ConfirmTrade { with: victim });
        }
        candidates.extend(board.tile_ids().map(|tile| Action::MoveRobber { tile }));
        candidates.extend(board.edge_ids().map(|edge| Action::BuildRoad { edge }));
        candidates.extend(board.edge_ids().map(|edge| Action::PlaceRoad { edge }));
        candidates.extend(
            board
                .corner_ids()
                .map(|corner| Action::BuildSettlement { corner }),
        );
        candidates.extend(
            board
                .corner_ids()
                .map(|corner| Action::PlaceSettlement { corner }),
        );
        candidates.extend(
            board
                .corner_ids()
                .map(|corner| Action::BuildCity { corner }),
        );
        for action in candidates {
            if legal.contains(&action) {
                continue;
            }
            if self.try_apply(report, context, seat, &action) {
                report.fail(
                    context,
                    format!("seat {seat} not offered {action:?} but the engine accepted it (phase {:?})", self.game.phase()),
                );
            }
        }
        self.probe_trades(report, context, seat);
        let strange = [
            Action::MoveRobber {
                tile: TileId(u16::MAX),
            },
            Action::BuildRoad {
                edge: EdgeId(u16::MAX),
            },
            Action::PlaceRoad {
                edge: EdgeId(u16::MAX),
            },
            Action::BuildSettlement {
                corner: CornerId(u16::MAX),
            },
            Action::PlaceSettlement {
                corner: CornerId(u16::MAX),
            },
            Action::BuildCity {
                corner: CornerId(u16::MAX),
            },
            Action::Steal { victim: Seat::MAX },
            Action::ConfirmTrade { with: Seat::MAX },
        ];
        for action in strange {
            if self.try_apply(report, context, seat, &action) {
                report.fail(context, format!("accepted {action:?}"));
            }
        }
        for action in self.game.legal_actions(seat).into_iter().take(5) {
            for stranger in [self.seats, Seat::MAX] {
                if self.try_apply(report, context, stranger, &action) {
                    report.fail(
                        context,
                        format!("seat {stranger} out of range played {action:?}"),
                    );
                }
            }
        }
    }

    /// Applies on a clone; a rejected action must leave the game unchanged.
    fn try_apply(&self, report: &mut Report, context: &str, seat: Seat, action: &Action) -> bool {
        let mut probe = self.game.clone();
        let accepted = probe.apply(seat, action.clone()).is_ok();
        if !accepted && probe != self.game {
            report.fail(
                context,
                format!("rejected {action:?} by {seat} changed the game"),
            );
        }
        accepted
    }

    /// Bank trades at every amount, offers of cards not held, and discards of the wrong size; accepted ones must be
    /// legal by the rules.
    fn probe_trades(&self, report: &mut Report, context: &str, seat: Seat) {
        let state = snapshot(&self.game);
        let hand = state.players[usize::from(seat)].hand;
        let main_turn = self.game.phase() == &Phase::Main && self.game.current_seat() == seat;
        let rates = expected_rates(self.game.board(), seat);
        for give in Resource::ALL {
            for amount in 1..=8u8 {
                for receive in Resource::ALL {
                    for wanted in 1..=2u8 {
                        let action = Action::BankTrade {
                            give: ResourceCounts::single(give, amount),
                            receive: ResourceCounts::single(receive, wanted),
                            give_commodities: Default::default(),
                            receive_commodities: Default::default(),
                        };
                        let legal = main_turn
                            && give != receive
                            && amount % rates.get(give) == 0
                            && amount / rates.get(give) == wanted
                            && hand.get(give) >= amount
                            && state.bank.get(receive) >= wanted;
                        let accepted = self.try_apply(report, context, seat, &action);
                        if accepted != legal {
                            report.fail(context, format!("{action:?} accepted {accepted}, legal {legal} (hand {hand:?}, rates {rates:?})"));
                        }
                    }
                }
            }
        }
        for to in [
            None,
            Some(seat),
            Some((seat + 1) % self.seats),
            Some(self.seats),
        ] {
            for give in Resource::ALL {
                let amount = hand.get(give) + 1;
                let action = Action::OfferTrade {
                    give: ResourceCounts::single(give, amount),
                    receive: ResourceCounts::single(Resource::ALL[(give.index() + 1) % 5], 1),
                    to,
                    give_commodities: Default::default(),
                    receive_commodities: Default::default(),
                };
                if self.try_apply(report, context, seat, &action) {
                    report.fail(
                        context,
                        format!("{action:?} accepted without the cards {hand:?}"),
                    );
                }
                let begging = Action::OfferTrade {
                    give: ResourceCounts::EMPTY,
                    receive: ResourceCounts::single(give, 1),
                    to,
                    give_commodities: Default::default(),
                    receive_commodities: Default::default(),
                };
                if self.try_apply(report, context, seat, &begging) {
                    report.fail(context, format!("{begging:?} accepted"));
                }
            }
            if hand.total() > 0 && main_turn {
                let give = Resource::ALL
                    .into_iter()
                    .find(|resource| hand.get(*resource) > 0)
                    .expect("a card");
                let action = Action::OfferTrade {
                    give: ResourceCounts::single(give, 1),
                    receive: ResourceCounts::single(Resource::ALL[(give.index() + 1) % 5], 1),
                    to,
                    give_commodities: Default::default(),
                    receive_commodities: Default::default(),
                };
                let legal = to.is_none_or(|other| other != seat && other < self.seats)
                    && !self.game.is_partner_turn();
                let accepted = self.try_apply(report, context, seat, &action);
                if accepted != legal {
                    report.fail(
                        context,
                        format!("{action:?} accepted {accepted}, legal {legal}"),
                    );
                }
            }
        }
        let owed = self.game.phase().owed_discard(seat);
        for size in 0..=hand.total().min(12) {
            let mut left = size;
            let mut cards = ResourceCounts::EMPTY;
            for resource in Resource::ALL {
                let take = left.min(u32::from(hand.get(resource)));
                cards.set(resource, take as u8);
                left -= take;
            }
            let action = Action::Discard {
                resources: cards,
                commodities: Default::default(),
            };
            let legal = owed.is_some_and(|owed| u32::from(owed) == size);
            let accepted = self.try_apply(report, context, seat, &action);
            if accepted != legal {
                report.fail(
                    context,
                    format!("discard of {size} accepted {accepted}, owed {owed:?}"),
                );
            }
        }
    }

    /// Checks one accepted action against the state before it.
    fn check_transition(
        &mut self,
        report: &mut Report,
        context: &str,
        before: &Game,
        seat: Seat,
        action: &Action,
        events: &[Event],
    ) {
        let old = snapshot(before);
        let new = snapshot(&self.game);
        let board_before = before.board();
        let board = self.game.board();
        let old_hand = old.players[usize::from(seat)].hand;
        let new_hand = new.players[usize::from(seat)].hand;

        if let Some(price) = cost(action) {
            if !matches!(before.phase(), Phase::RoadBuilding { .. }) && !old_hand.contains(&price) {
                report.fail(
                    context,
                    format!("{action:?} accepted without {price:?} in {old_hand:?}"),
                );
            }
        }
        match action {
            Action::PlaceSettlement { corner } => {
                self.setup_order.push(seat);
                if !distance_rule_holds(board_before, *corner) {
                    report.fail(
                        context,
                        format!("setup settlement at {corner:?} breaks distance rule"),
                    );
                }
                let second = matches!(
                    before.phase(),
                    Phase::SetupSettlement {
                        round: SetupRound::Second
                    }
                );
                let mut expected = ResourceCounts::EMPTY;
                if second {
                    for tile in &board.corner(*corner).expect("corner").tiles {
                        if let Some(resource) = board.tile(*tile).and_then(|tile| tile.resource) {
                            expected.set(resource, expected.get(resource) + 1);
                        }
                    }
                }
                let gained = diff(new_hand, old_hand);
                if gained != expected {
                    report.fail(context, format!("setup settlement (second {second}) gave {gained:?}, expected {expected:?}"));
                }
            }
            Action::PlaceRoad { edge } => {
                let Phase::SetupRoad { settlement, .. } = before.phase() else {
                    report.fail(context, "PlaceRoad outside setup road".into());
                    return;
                };
                if !board
                    .edge(*edge)
                    .expect("edge")
                    .corners
                    .contains(settlement)
                {
                    report.fail(
                        context,
                        format!("setup road {edge:?} not at settlement {settlement:?}"),
                    );
                }
            }
            Action::BuildRoad { edge } => {
                if board_before.road(*edge).is_some() {
                    report.fail(context, format!("road on occupied edge {edge:?}"));
                }
                if !road_connects(board_before, seat, *edge) {
                    report.fail(context, format!("road {edge:?} not connected"));
                }
                if old.players[usize::from(seat)].roads_left == 0 {
                    report.fail(context, "road built with none left".into());
                }
            }
            Action::BuildSettlement { corner } => {
                if !distance_rule_holds(board_before, *corner) {
                    report.fail(
                        context,
                        format!("settlement at {corner:?} breaks distance rule"),
                    );
                }
                if !board_before.touches_road(seat, *corner) {
                    report.fail(context, format!("settlement at {corner:?} not at own road"));
                }
            }
            Action::BuildCity { corner } => {
                let wanted = board_before.building(*corner);
                if wanted.map(|building| (building.seat, building.kind))
                    != Some((seat, BuildingKind::Settlement))
                {
                    report.fail(context, format!("city on {wanted:?}"));
                }
            }
            Action::MoveRobber { tile } => {
                if *tile == board_before.robber() {
                    report.fail(context, "robber stayed on its tile".into());
                }
                if !board.tile(*tile).expect("tile").kind.is_land() {
                    report.fail(context, "robber on sea".into());
                }
                let victims = adjacent_victims(board, *tile, seat, &new.players);
                let steals = matches!(self.game.phase(), Phase::Steal { .. });
                let then_steal = matches!(
                    before.phase(),
                    Phase::MoveRobber {
                        then_steal: true,
                        ..
                    }
                );
                let shelter = before.view(None).rules.newcomer_shelter;
                if !shelter && then_steal && steals != !victims.is_empty() {
                    report.fail(
                        context,
                        format!("victims {victims:?} but steal phase {steals}"),
                    );
                }
                if steals {
                    let offered: Vec<Seat> = self
                        .game
                        .legal_actions(seat)
                        .iter()
                        .filter_map(|action| match action {
                            Action::Steal { victim } => Some(*victim),
                            _ => None,
                        })
                        .collect();
                    let subset = offered.iter().all(|victim| victims.contains(victim));
                    if !subset || (!shelter && offered != victims) {
                        report.fail(
                            context,
                            format!("steal offers {offered:?}, adjacent victims {victims:?}"),
                        );
                    }
                }
            }
            Action::Steal { victim } => {
                let Phase::Steal { tile, .. } = before.phase() else {
                    report.fail(context, "steal outside steal phase".into());
                    return;
                };
                if !adjacent_victims(board_before, *tile, seat, &old.players).contains(victim) {
                    report.fail(
                        context,
                        format!("stole from {victim} not adjacent with cards"),
                    );
                }
                let lost = old.players[usize::from(*victim)].hand.total()
                    - new.players[usize::from(*victim)].hand.total();
                let won = new_hand.total() - old_hand.total();
                if lost != 1 || won != 1 {
                    report.fail(context, format!("steal moved lost {lost} won {won}"));
                }
            }
            Action::Discard { resources, .. } => {
                let owed = before.phase().owed_discard(seat);
                let expected = old_hand.total() / 2;
                if owed.map(u32::from) != Some(expected) || resources.total() != expected {
                    report.fail(
                        context,
                        format!(
                            "discard of {} with hand {} owed {owed:?}",
                            resources.total(),
                            old_hand.total()
                        ),
                    );
                }
            }
            Action::PlayKnight
            | Action::PlayRoadBuilding
            | Action::PlayMonopoly { .. }
            | Action::PlayYearOfPlenty { .. } => {
                self.played_cards += 1;
                let card = match action {
                    Action::PlayKnight => DevelopmentCard::Knight,
                    Action::PlayRoadBuilding => DevelopmentCard::RoadBuilding,
                    Action::PlayMonopoly { .. } => DevelopmentCard::Monopoly,
                    _ => DevelopmentCard::YearOfPlenty,
                };
                let player = &old.players[usize::from(seat)];
                if !player.development_cards.contains(&card) {
                    report.fail(context, format!("{card:?} played without an old card"));
                }
                if player.played_development_card_this_turn {
                    report.fail(context, "second card in a turn".into());
                }
                if !matches!(before.phase(), Phase::Roll | Phase::Main) {
                    report.fail(context, format!("card played in {:?}", before.phase()));
                }
                if let Action::PlayMonopoly { resource } = action {
                    let others: u8 = (0..self.seats)
                        .filter(|other| *other != seat)
                        .map(|other| old.players[usize::from(other)].hand.get(*resource))
                        .sum();
                    let gained = new_hand.get(*resource) - old_hand.get(*resource);
                    let left: u8 = (0..self.seats)
                        .filter(|other| *other != seat)
                        .map(|other| new.players[usize::from(other)].hand.get(*resource))
                        .sum();
                    if gained != others || left != 0 {
                        report.fail(
                            context,
                            format!("monopoly gained {gained} of {others}, {left} left"),
                        );
                    }
                }
                if let Action::PlayYearOfPlenty { first, second } = action {
                    let wanted = ResourceCounts::single(*first, 1)
                        .checked_add(&ResourceCounts::single(*second, 1))
                        .expect("two cards");
                    if !old.bank.contains(&wanted) {
                        report.fail(context, "year of plenty beyond the bank".into());
                    }
                }
            }
            Action::RollDice => {
                if before.phase() != &Phase::Roll {
                    report.fail(context, "rolled outside Roll".into());
                }
                let Some((first, second)) = events.iter().find_map(|event| match event {
                    Event::DiceRolled { first, second, .. } => Some((*first, *second)),
                    _ => None,
                }) else {
                    report.fail(context, "roll without dice".into());
                    return;
                };
                let total = first + second;
                if total == 7 {
                    let expected: Vec<(Seat, u32)> = (0..self.seats)
                        .filter_map(|other| {
                            let held = old.players[usize::from(other)].hand.total();
                            (held > DISCARD_ABOVE_CARDS).then_some((other, held / 2))
                        })
                        .collect();
                    let actual: Vec<(Seat, u32)> = match self.game.phase() {
                        Phase::Discard { owed } => owed
                            .iter()
                            .map(|entry| (entry.seat, u32::from(entry.cards)))
                            .collect(),
                        _ => Vec::new(),
                    };
                    if expected != actual {
                        report.fail(
                            context,
                            format!("seven discards {actual:?}, expected {expected:?}"),
                        );
                    }
                    if expected.is_empty()
                        && !matches!(
                            self.game.phase(),
                            Phase::MoveRobber { .. } | Phase::Finished { .. }
                        )
                    {
                        report.fail(context, format!("seven went to {:?}", self.game.phase()));
                    }
                } else {
                    let expected = expected_production(before, old.bank, total);
                    for other in 0..self.seats {
                        let gained = diff(
                            new.players[usize::from(other)].hand,
                            old.players[usize::from(other)].hand,
                        );
                        if gained != expected[usize::from(other)] {
                            report.fail(
                                context,
                                format!(
                                    "roll {total}: seat {other} got {gained:?}, expected {:?}",
                                    expected[usize::from(other)]
                                ),
                            );
                        }
                    }
                }
            }
            Action::BankTrade { give, receive, .. } => {
                let rates = before.view(Some(seat)).own.expect("own").bank_rates;
                let mut bought = 0u32;
                for resource in Resource::ALL {
                    let rate = rates.get(resource);
                    if give.get(resource) % rate != 0 {
                        report.fail(context, format!("bank trade not a multiple of {rate}"));
                    }
                    bought += u32::from(give.get(resource) / rate);
                    if give.get(resource) > 0 && receive.get(resource) > 0 {
                        report.fail(context, "bank trade same kind on both sides".into());
                    }
                }
                if bought != receive.total() {
                    report.fail(context, "bank trade count".into());
                }
                let expected_rates = expected_rates(board_before, seat);
                if rates != expected_rates {
                    report.fail(
                        context,
                        format!("rates {rates:?}, expected {expected_rates:?}"),
                    );
                }
            }
            Action::ConfirmTrade { with } => {
                let Phase::TradeOffered { offer } = before.phase() else {
                    report.fail(context, "confirm outside trade".into());
                    return;
                };
                if !old.players[usize::from(seat)].hand.contains(&offer.give)
                    || !old.players[usize::from(*with)]
                        .hand
                        .contains(&offer.receive)
                {
                    report.fail(context, "trade without both sides holding the cards".into());
                }
            }
            _ => {}
        }
    }

    /// State invariants that hold after every action.
    fn check_state(&self, report: &mut Report, context: &str) {
        let state = snapshot(&self.game);
        let board = self.game.board();
        for resource in Resource::ALL {
            let held: u32 = state
                .players
                .iter()
                .map(|player| u32::from(player.hand.get(resource)))
                .sum();
            let total = held + u32::from(state.bank.get(resource));
            if total != u32::from(self.total_per_resource) {
                report.fail(context, format!("{resource:?}: {total} in play"));
            }
        }
        let held_cards: usize = state
            .players
            .iter()
            .map(|player| player.development_cards.len() + player.new_development_cards.len())
            .sum();
        if state.deck.len() + held_cards + self.played_cards != self.development_cards {
            report.fail(
                context,
                format!(
                    "development cards: deck {} held {held_cards} played {}",
                    state.deck.len(),
                    self.played_cards
                ),
            );
        }
        let corners: Vec<CornerId> = board.corner_ids().collect();
        for corner in &corners {
            if board.building(*corner).is_some()
                && board
                    .corner(*corner)
                    .expect("corner")
                    .neighbors
                    .iter()
                    .any(|neighbor| board.building(*neighbor).is_some())
            {
                report.fail(context, format!("distance rule broken at {corner:?}"));
            }
        }
        let view = self.game.view(None);
        for seat in 0..self.seats {
            let player = &state.players[usize::from(seat)];
            let roads = board
                .edge_ids()
                .filter(|edge| board.road(*edge) == Some(seat))
                .count();
            let settlements = board
                .buildings_of(seat)
                .filter(|(_, building)| building.kind == BuildingKind::Settlement)
                .count();
            let cities = board
                .buildings_of(seat)
                .filter(|(_, building)| building.kind == BuildingKind::City)
                .count();
            if roads + usize::from(player.roads_left) != usize::from(ROADS)
                || settlements + usize::from(player.settlements_left) != usize::from(SETTLEMENTS)
                || cities + usize::from(player.cities_left) != usize::from(CITIES)
            {
                report.fail(context, format!("seat {seat} pieces: roads {roads}+{}, settlements {settlements}+{}, cities {cities}+{}", player.roads_left, player.settlements_left, player.cities_left));
            }
            let awards = [view.longest_road, view.largest_army, view.harbour_master]
                .iter()
                .filter(|holder| **holder == Some(seat))
                .count() as u8;
            let public = settlements as u8 + 2 * cities as u8 + awards * AWARD_POINTS;
            let hidden = player
                .development_cards
                .iter()
                .chain(&player.new_development_cards)
                .filter(|card| **card == DevelopmentCard::VictoryPoint)
                .count() as u8;
            if view.players[usize::from(seat)].points != public {
                report.fail(
                    context,
                    format!(
                        "seat {seat} public points {} expected {public}",
                        view.players[usize::from(seat)].points
                    ),
                );
            }
            let own = self.game.view(Some(seat));
            if own.players[usize::from(seat)].points != public + hidden {
                report.fail(
                    context,
                    format!(
                        "seat {seat} own points {} expected {}",
                        own.players[usize::from(seat)].points,
                        public + hidden
                    ),
                );
            }
            for other in 0..self.seats {
                if other != seat
                    && own.players[usize::from(other)].points
                        != view.players[usize::from(other)].points
                {
                    report.fail(
                        context,
                        format!("seat {seat} sees hidden points of {other}"),
                    );
                }
            }
            if own.own.as_ref().map(|own| own.seat) != Some(seat) {
                report.fail(context, "own view of the wrong seat".into());
            }
            let winning = public + hidden >= self.goal;
            let finished = self.game.winner();
            let current = self.game.current_seat();
            let in_setup = matches!(
                self.game.phase(),
                Phase::SetupSettlement { .. } | Phase::SetupRoad { .. }
            );
            if winning
                && seat == current
                && finished.is_none()
                && !in_setup
                && !self.game.is_partner_turn()
            {
                report.fail(
                    context,
                    format!(
                        "current seat {seat} at {} points did not win",
                        public + hidden
                    ),
                );
            }
            if finished == Some(seat) && !winning {
                report.fail(context, format!("seat {seat} won with {}", public + hidden));
            }
        }
        if let Some(winner) = self.game.winner() {
            if winner != self.game.current_seat() {
                report.fail(
                    context,
                    format!(
                        "seat {winner} won on the turn of {}",
                        self.game.current_seat()
                    ),
                );
            }
        }
    }

    fn check_awards(&self, report: &mut Report, context: &str, before: &Game) {
        let state = snapshot(&self.game);
        let board = self.game.board();
        let lengths: Vec<u8> = (0..self.seats)
            .map(|seat| road_length(board, seat))
            .collect();
        let knights: Vec<u8> = state
            .players
            .iter()
            .map(|player| player.knights_played)
            .collect();
        let old_view = before.view(None);
        let view = self.game.view(None);
        let longest = expected_longest_road(old_view.longest_road, &lengths);
        if longest != view.longest_road {
            report.fail(
                context,
                format!(
                    "longest road {:?}, expected {longest:?} (lengths {lengths:?}, was {:?})",
                    view.longest_road, old_view.longest_road
                ),
            );
        }
        if view.rules.harbour_master {
            let ports: Vec<u8> = (0..self.seats)
                .map(|seat| port_points(board, seat))
                .collect();
            let harbour = expected_largest_army_like(old_view.harbour_master, &ports, 3);
            if harbour != view.harbour_master {
                report.fail(
                    context,
                    format!(
                        "harbour master {:?}, expected {harbour:?} (ports {ports:?})",
                        view.harbour_master
                    ),
                );
            }
        } else if view.harbour_master.is_some() {
            report.fail(context, "harbour master without the option".into());
        }
        let army = expected_largest_army(old_view.largest_army, &knights);
        if army != view.largest_army {
            report.fail(
                context,
                format!(
                    "largest army {:?}, expected {army:?} (knights {knights:?})",
                    view.largest_army
                ),
            );
        }
    }
}

fn port_points(board: &Board, seat: Seat) -> u8 {
    board
        .buildings_of(seat)
        .filter(|(corner, _)| board.corner(*corner).expect("corner").port.is_some())
        .map(|(_, building)| match building.kind {
            BuildingKind::Settlement => 1,
            BuildingKind::City => 2,
        })
        .sum()
}

/// The holder keeps the award unless another seat has strictly more; a newcomer needs `minimum`.
fn expected_largest_army_like(holder: Option<Seat>, counts: &[u8], minimum: u8) -> Option<Seat> {
    let most = counts.iter().copied().max().unwrap_or(0);
    if most < minimum || holder.is_some_and(|seat| counts[usize::from(seat)] == most) {
        return holder;
    }
    let leaders: Vec<Seat> = (0..counts.len() as Seat)
        .filter(|seat| counts[usize::from(*seat)] == most)
        .collect();
    (leaders.len() == 1).then(|| leaders[0]).or(holder)
}

fn diff(after: ResourceCounts, before: ResourceCounts) -> ResourceCounts {
    let mut counts = ResourceCounts::EMPTY;
    for resource in Resource::ALL {
        counts.set(
            resource,
            after.get(resource).saturating_sub(before.get(resource)),
        );
    }
    counts
}

fn expected_rates(board: &Board, seat: Seat) -> ResourceCounts {
    use settler_island_game::Port;
    let mut rates = ResourceCounts::new([4; 5]);
    for (corner, _) in board.buildings_of(seat) {
        match board.corner(corner).expect("corner").port {
            Some(Port::Generic) => {
                for resource in Resource::ALL {
                    rates.set(resource, rates.get(resource).min(3));
                }
            }
            Some(Port::Specific(resource)) => rates.set(resource, 2),
            None => {}
        }
    }
    rates
}

/// Plays one game, checking every step. `exhaustive` applies every offered action on a clone.
fn check_game(
    seats: u8,
    seed: u64,
    rules: RuleOptions,
    difficulty: Difficulty,
    max_actions: u32,
    exhaustive: bool,
    report: &mut Report,
) {
    let mut checker = Checker::new(settings(seats, seed, rules));
    let start = checker.game.clone();
    let mut entries: Vec<RecordEntry> = Vec::new();
    let mut bots: Vec<Box<dyn Bot>> = (0..seats)
        .map(|seat| create_bot(difficulty, bot_seed(seed, usize::from(seat))))
        .collect();
    for index in 0..max_actions {
        let context = format!("seats {seats} seed {seed} {difficulty:?} {rules:?} action {index}");
        let pending = checker.game.pending_seats();
        if pending.is_empty() {
            break;
        }
        checker.check_offers(report, &context, exhaustive);
        // Rotate through the pending seats so every discard and trade answer order is exercised.
        let seat = pending[index as usize % pending.len()];
        if exhaustive {
            checker.probe_unoffered(report, &context, seat);
        }
        let legal = checker.game.legal_actions(seat);
        if legal.is_empty() {
            return;
        }
        let view = checker.game.view(Some(seat));
        let action = bots[usize::from(seat)].choose(&view, &legal);
        let before = checker.game.clone();
        let events = match checker.game.apply(seat, action.clone()) {
            Ok(events) => events,
            Err(error) => {
                report.fail(
                    &context,
                    format!("bot action {action:?} rejected: {error:?}"),
                );
                return;
            }
        };
        report.actions += 1;
        for event in &events {
            let name = format!("{event:?}");
            let name = name
                .split([' ', '{'])
                .next()
                .unwrap_or_default()
                .to_string();
            *report.seen.entry(name).or_default() += 1;
        }
        checker.check_transition(report, &context, &before, seat, &action, &events);
        entries.push(RecordEntry {
            index: entries.len() as u32,
            seat,
            action: Some(action.clone()),
            events: events.clone(),
        });
        checker.check_state(report, &context);
        checker.check_awards(report, &context, &before);
        // A restart reloads the stored game: it must be the same game and play on identically.
        if index % 37 == 0 {
            let stored = serde_json::to_string(&checker.game).expect("serialize");
            let restored: Game = serde_json::from_str(&stored).expect("deserialize");
            if restored != checker.game {
                report.fail(&context, "game changed in a JSON round trip".into());
            }
            checker.game = restored;
        }
    }
    match replay(start, &entries) {
        Ok(replayed) if replayed == checker.game => {}
        Ok(_) => report.fail(
            &format!("seats {seats} seed {seed}"),
            "replay ends in another state".into(),
        ),
        Err(error) => report.fail(
            &format!("seats {seats} seed {seed}"),
            format!("replay failed: {error}"),
        ),
    }
    let expected_setup: Vec<Seat> = (0..seats).chain((0..seats).rev()).collect();
    let setup: Vec<Seat> = checker
        .setup_order
        .iter()
        .copied()
        .take(expected_setup.len())
        .collect();
    if setup != expected_setup {
        report.fail(
            &format!("seats {seats} seed {seed}"),
            format!("setup order {setup:?}"),
        );
    }
}

fn run(seeds: std::ops::Range<u64>, exhaustive: bool, seat_counts: &[u8]) -> Report {
    let mut report = Report::default();
    let options = [
        RuleOptions::default(),
        RuleOptions {
            newcomer_shelter: true,
            even_dice: true,
            harbour_master: true,
        },
    ];
    for seed in seeds {
        for seats in seat_counts {
            for difficulty in [Difficulty::Random, Difficulty::Heuristic] {
                let rules = options[(seed % 2) as usize];
                let limit = if difficulty == Difficulty::Random {
                    3000
                } else {
                    1500
                };
                check_game(
                    *seats,
                    seed,
                    rules,
                    difficulty,
                    limit,
                    exhaustive,
                    &mut report,
                );
            }
        }
    }
    report
}

fn assert_clean(report: Report) {
    println!(
        "{} actions checked, events {:?}",
        report.actions, report.seen
    );
    assert!(
        report.problems.is_empty(),
        "{} problems:\n{}",
        report.problems.len(),
        report.problems.join("\n")
    );
}

#[test]
fn every_move_of_a_few_base_games_follows_the_rules() {
    // Seed 7 plays to 10 points.
    assert_clean(run(7..8, true, &[3, 4]));
}

/// Run with `cargo test --release -p settler_island_bot --test move_checker -- --ignored --nocapture`.
#[test]
#[ignore = "fuzz, minutes in release: per-move check of many base games"]
fn every_move_of_many_base_games_follows_the_rules() {
    assert_clean(run(0..60, false, &[3, 4]));
    assert_clean(run(0..8, true, &[3, 4]));
    assert_clean(run(0..30, false, &[5, 6]));
}
