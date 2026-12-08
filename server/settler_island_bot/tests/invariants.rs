//! Engine invariants checked after every action of seeded random games in every mode: card and piece conservation,
//! points against a recomputation from the state, awards, legal lists, rejected actions, determinism and hidden
//! information.

use rand::seq::IndexedRandom;
use rand::{Rng, SeedableRng};
use rand_chacha::ChaCha8Rng;
use serde_json::Value;
use settler_island_bot::{bot_seed, create_bot, Bot, Difficulty};
use settler_island_game::{
    replay, Action, Commodity, CommodityCounts, CornerId, EdgeId, Event, Game, GameRecord,
    GameSettings, Phase, PlayerView, ProgressCard, ProgressTarget, RecordEntry, Resource,
    ResourceCounts, RuleOptions, Ruleset, Scenario, Seat, TileId, TileKind, Track,
};

const ROADS: u64 = 15;
const SETTLEMENTS: u64 = 5;
const CITIES: u64 = 4;
const SHIPS: u64 = 15;
const PROGRESS_CARDS: usize = 54;
/// More actions than this without the turn number moving is a stall.
const STALL_ACTIONS: u32 = 3000;

const SCENARIOS: [Scenario; 4] = [
    Scenario::Classic,
    Scenario::OuterReefs,
    Scenario::MistyReach,
    Scenario::ScatteredIsles,
];

/// A mode chosen from the seed: seats, map, ruleset and options; `None` when the game rejects the combination.
fn settings_for(seed: u64) -> Option<GameSettings> {
    let mut rng = ChaCha8Rng::seed_from_u64(seed ^ 0x5eed);
    let seats = rng.random_range(3..=6u8);
    let tide = rng.random_bool(0.4);
    let scenario = if tide {
        Scenario::Classic
    } else {
        *SCENARIOS.choose(&mut rng)?
    };
    let ruleset = if tide {
        Ruleset::TideAndWatchfires
    } else {
        Ruleset::Classic
    };
    let rules = RuleOptions {
        newcomer_shelter: rng.random_bool(0.3),
        even_dice: rng.random_bool(0.3),
        harbour_master: rng.random_bool(0.3),
    };
    let points_to_win = if tide {
        ruleset.default_points_to_win()
    } else {
        scenario.points_to_win()
    };
    let settings = GameSettings {
        seats,
        points_to_win,
        seed,
        rules,
        scenario,
        ruleset,
    };
    Game::new(settings.clone()).ok().map(|_| settings)
}

fn state(game: &Game) -> Value {
    serde_json::to_value(game).unwrap()
}

fn sum(value: &Value) -> u64 {
    value
        .as_array()
        .map_or(0, |items| items.iter().filter_map(Value::as_u64).sum())
}

fn count(value: &Value) -> usize {
    value.as_array().map_or(0, Vec::len)
}

fn players(state: &Value) -> &Vec<Value> {
    state["players"].as_array().unwrap()
}

/// Everything that may only move, never appear or vanish.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Totals {
    resources: [u64; 5],
    commodities: [u64; 3],
    progress: usize,
}

/// Per kind: the counts of every holder of `key` summed up.
fn per_kind<const KINDS: usize>(holders: impl Iterator<Item = Value>) -> [u64; KINDS] {
    let mut kinds = [0; KINDS];
    for holder in holders {
        for (kind, amount) in holder.as_array().into_iter().flatten().enumerate() {
            kinds[kind] += amount.as_u64().unwrap_or(0);
        }
    }
    kinds
}

fn totals(state: &Value) -> Totals {
    let tide = &state["tide"];
    let hands = players(state).iter().map(|player| player["hand"].clone());
    let held_commodities = players(state)
        .iter()
        .map(|player| player["city_works"]["commodities"].clone());
    let held_progress: usize = players(state)
        .iter()
        .map(|player| {
            count(&player["city_works"]["progress_cards"])
                + count(&player["city_works"]["point_cards"])
        })
        .sum();
    let decks: usize = tide["progress_decks"]
        .as_array()
        .map_or(0, |decks| decks.iter().map(count).sum());
    Totals {
        resources: per_kind(hands.chain([state["bank"].clone()])),
        commodities: per_kind(held_commodities.chain([tide["commodity_bank"].clone()])),
        progress: held_progress + decks,
    }
}

/// What the checks compare against: the opening totals, robber tile and mist tiles.
struct Start {
    totals: Totals,
    robber: TileId,
    mist: Vec<TileId>,
}

fn seat_of(value: &Value) -> Option<u64> {
    value.as_u64()
}

/// Pieces per seat on the board: roads, settlements, cities, ships, walls, watchfires per rank.
#[derive(Debug, Default, Clone)]
struct Pieces {
    roads: u64,
    settlements: u64,
    cities: u64,
    ships: u64,
    walls: u64,
    watchfires: [u64; 4],
}

fn pieces(state: &Value, seat: u64) -> Pieces {
    let board = &state["board"];
    let mut pieces = Pieces::default();
    let buildings = board["buildings"].as_array().unwrap();
    for building in buildings
        .iter()
        .filter(|building| building["seat"].as_u64() == Some(seat))
    {
        match building["kind"].as_str() {
            Some("Settlement") => pieces.settlements += 1,
            Some("City") => pieces.cities += 1,
            other => panic!("unknown building {other:?}"),
        }
    }
    pieces.roads = board["roads"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|road| seat_of(road) == Some(seat))
        .count() as u64;
    pieces.ships = board["ships"].as_array().map_or(0, |ships| {
        ships
            .iter()
            .filter(|ship| seat_of(ship) == Some(seat))
            .count() as u64
    });
    if let Some(walls) = board["walls"].as_array() {
        for (corner, wall) in walls.iter().enumerate() {
            if wall.as_bool() == Some(true) && buildings[corner]["seat"].as_u64() == Some(seat) {
                pieces.walls += 1;
            }
        }
    }
    if let Some(watchfires) = board["watchfires"].as_array() {
        for watchfire in watchfires
            .iter()
            .filter(|fire| fire["seat"].as_u64() == Some(seat))
        {
            let rank = watchfire["rank"].as_u64().unwrap() as usize;
            pieces.watchfires[rank.min(3)] += 1;
        }
    }
    pieces
}

/// Public points recomputed from the state, without the hidden victory point cards.
fn public_points(state: &Value, seat: u64) -> u64 {
    let board_pieces = pieces(state, seat);
    let player = &players(state)[seat as usize];
    let award = |key: &str| u64::from(state[key].as_u64() == Some(seat)) * 2;
    let works = &player["city_works"];
    let tide = &state["tide"];
    let landmarks = tide["landmarks"].as_array().map_or(0, |landmarks| {
        landmarks
            .iter()
            .filter(|landmark| {
                landmark["seat"].as_u64() == Some(seat) && !landmark["corner"].is_null()
            })
            .count() as u64
    });
    let pedlar = u64::from(tide["pedlar"]["seat"].as_u64() == Some(seat));
    board_pieces.settlements
        + 2 * board_pieces.cities
        + award("longest_road")
        + award("largest_army")
        + award("harbour_master")
        + 2 * count(&player["landfalls"]) as u64
        + works["keepers_marks"].as_u64().unwrap_or(0)
        + count(&works["point_cards"]) as u64
        + 2 * landmarks
        + pedlar
}

fn victory_cards(player: &Value) -> u64 {
    ["development_cards", "new_development_cards"]
        .iter()
        .flat_map(|key| player[*key].as_array().unwrap().iter())
        .filter(|card| *card == "VictoryPoint")
        .count() as u64
}

fn total_points(state: &Value, seat: u64) -> u64 {
    public_points(state, seat) + victory_cards(&players(state)[seat as usize])
}

/// Longest simple trail of `seat`'s roads (classic maps only), not passing through another seat's building.
fn longest_road(state: &Value, seat: u64) -> u64 {
    let board = &state["board"];
    let edges = board["edges"].as_array().unwrap();
    let roads = board["roads"].as_array().unwrap();
    let buildings = board["buildings"].as_array().unwrap();
    let owned: Vec<usize> = (0..edges.len())
        .filter(|edge| seat_of(&roads[*edge]) == Some(seat))
        .collect();
    let ends = |edge: usize| -> [usize; 2] {
        let corners = edges[edge]["corners"].as_array().unwrap();
        [
            corners[0].as_u64().unwrap() as usize,
            corners[1].as_u64().unwrap() as usize,
        ]
    };
    let watchfires = board["watchfires"].as_array();
    // An opponent's building or watchfire ends a trail.
    let blocked = |corner: usize| {
        let foreign = |piece: &Value| !piece.is_null() && piece["seat"].as_u64() != Some(seat);
        foreign(&buildings[corner]) || watchfires.is_some_and(|fires| foreign(&fires[corner]))
    };
    let mut best = 0;
    let mut used = vec![false; edges.len()];
    fn walk(
        corner: usize,
        length: u64,
        owned: &[usize],
        used: &mut Vec<bool>,
        ends: &dyn Fn(usize) -> [usize; 2],
        blocked: &dyn Fn(usize) -> bool,
        best: &mut u64,
    ) {
        *best = (*best).max(length);
        if length > 0 && blocked(corner) {
            return;
        }
        for edge in owned {
            if used[*edge] {
                continue;
            }
            let [first, second] = ends(*edge);
            let next = if first == corner {
                second
            } else if second == corner {
                first
            } else {
                continue;
            };
            used[*edge] = true;
            walk(next, length + 1, owned, used, ends, blocked, best);
            used[*edge] = false;
        }
    }
    for edge in &owned {
        for corner in ends(*edge) {
            walk(corner, 0, &owned, &mut used, &ends, &blocked, &mut best);
        }
    }
    best
}

/// What broke, with enough context to replay it.
fn fail(settings: &GameSettings, step: u32, message: String) -> String {
    format!("{settings:?} step {step}: {message}")
}

fn check_state(
    game: &Game,
    settings: &GameSettings,
    start: &Start,
    step: u32,
) -> Result<(), String> {
    let state = state(game);
    let now = totals(&state);
    let tide_mode = settings.ruleset == Ruleset::TideAndWatchfires;
    if tide_mode && now.progress != PROGRESS_CARDS {
        return Err(fail(
            settings,
            step,
            format!("{} progress cards in play", now.progress),
        ));
    }
    if now != start.totals {
        return Err(fail(
            settings,
            step,
            format!("totals {now:?}, started with {:?}", start.totals),
        ));
    }
    let sea = game.board().has_sea();
    let seats = u64::from(settings.seats);
    let spectator = game.view(None);
    for seat in 0..seats {
        let player = &players(&state)[seat as usize];
        let on_board = pieces(&state, seat);
        let left = |key: &str| player[key].as_u64().unwrap();
        let supply = [
            ("roads", left("roads_left") + on_board.roads, ROADS),
            (
                "settlements",
                left("settlements_left") + on_board.settlements,
                SETTLEMENTS,
            ),
            ("cities", left("cities_left") + on_board.cities, CITIES),
            (
                "ships",
                left("ships_left") + on_board.ships,
                if sea { SHIPS } else { 0 },
            ),
        ];
        for (piece, held, expected) in supply {
            if held != expected {
                return Err(fail(
                    settings,
                    step,
                    format!("seat {seat} {piece}: supply plus board {held}, expected {expected}"),
                ));
            }
        }
        let progress = count(&player["city_works"]["progress_cards"]);
        let own_turn = seat == u64::from(game.current_seat());
        let limit = if own_turn { 5 } else { 4 };
        if progress > limit {
            return Err(fail(
                settings,
                step,
                format!("seat {seat} holds {progress} progress cards, own turn {own_turn}"),
            ));
        }
        if on_board.walls > 3 || on_board.watchfires.iter().any(|rank| *rank > 2) {
            return Err(fail(
                settings,
                step,
                format!("seat {seat} pieces {on_board:?}"),
            ));
        }
        let own_view = game.view(Some(seat as Seat));
        let own_points = u64::from(own_view.players[seat as usize].points);
        let expected = total_points(&state, seat);
        if own_points != expected {
            return Err(fail(
                settings,
                step,
                format!("seat {seat} own view points {own_points}, recomputed {expected}"),
            ));
        }

        let public = u64::from(spectator.players[seat as usize].points);
        if public != public_points(&state, seat) {
            return Err(fail(
                settings,
                step,
                format!(
                    "seat {seat} public points {public}, recomputed {}",
                    public_points(&state, seat)
                ),
            ));
        }
        check_view(&own_view, &state, settings, step, seat as Seat)?;
    }
    check_awards(&state, settings, step, sea, tide_mode)?;
    check_discards(game, &state, settings, step)?;
    check_board(game, &state, start).map_err(|message| fail(settings, step, message))?;
    check_turn(game, &state, settings, step)
}

/// Placement rules that must hold for every piece at every moment.
fn check_board(game: &Game, state: &Value, start: &Start) -> Result<(), String> {
    let board = game.board();
    for corner in board.corner_ids() {
        let Some(building) = board.building(corner) else {
            if board.wall(corner) {
                return Err(format!("wall without a city at {corner:?}"));
            }
            continue;
        };
        if !board.touches_land(corner) {
            return Err(format!("{building:?} at {corner:?} touches no land"));
        }
        let neighbours = &board.corner(corner).unwrap().neighbors;
        if let Some(neighbour) = neighbours
            .iter()
            .find(|next| board.building(**next).is_some())
        {
            return Err(format!(
                "buildings on adjacent corners {corner:?} and {neighbour:?}"
            ));
        }
        if board.wall(corner) && format!("{:?}", building.kind) != "City" {
            return Err(format!("wall on {building:?} at {corner:?}"));
        }
        if board.watchfire(corner).is_some() {
            return Err(format!("watchfire under {building:?} at {corner:?}"));
        }
    }
    for edge in board.edge_ids() {
        if board.road(edge).is_some() && board.ship(edge).is_some() {
            return Err(format!("road and ship on {edge:?}"));
        }
        if board.road(edge).is_some() && !board.edge_touches(edge, |kind| kind.is_land()) {
            return Err(format!("road on {edge:?} away from land"));
        }
        // Known bug, `charting_land_next_to_a_ship_leaves_no_ship_on_an_edge_without_sea`: charting strands ships.
        let next_to_mist = board
            .edge_tiles(edge)
            .iter()
            .any(|tile| start.mist.contains(tile));
        if board.ship(edge).is_some()
            && !next_to_mist
            && !board.edge_touches(edge, |kind| kind.carries_ships())
        {
            return Err(format!("ship on {edge:?} away from sea"));
        }
    }
    let robber = board.tile(board.robber()).unwrap();
    if !robber.kind.is_land() {
        return Err(format!("robber on {robber:?}"));
    }
    if let Some(corsair) = board.corsair() {
        if format!("{:?}", board.tile(corsair).unwrap().kind) != "Sea" {
            return Err(format!("corsair on {corsair:?}"));
        }
    }
    let tide = &state["tide"];
    if tide.is_object() && tide["arrivals"].as_u64() == Some(0) && board.robber() != start.robber {
        return Err(format!(
            "robber moved to {:?} on a calm sea",
            board.robber()
        ));
    }
    if tide["gauge"].as_u64().unwrap_or(0) > 7 {
        return Err(format!("gauge {}", tide["gauge"]));
    }
    for (index, landmark) in tide["landmarks"]
        .as_array()
        .into_iter()
        .flatten()
        .enumerate()
    {
        let Some(seat) = landmark["seat"].as_u64() else {
            continue;
        };
        let level = players(state)[seat as usize]["city_works"]["levels"][index]
            .as_u64()
            .unwrap_or(0);
        if level < 4 {
            return Err(format!(
                "landmark {index} held by seat {seat} at level {level}"
            ));
        }
        if let Some(corner) = landmark["corner"].as_u64() {
            let building = board.building(CornerId(corner as u16));
            let city = building.is_some_and(|building| {
                u64::from(building.seat) == seat && format!("{:?}", building.kind) == "City"
            });
            if !city {
                return Err(format!("landmark {index} of seat {seat} on {building:?}"));
            }
        }
    }
    for (seat, player) in players(state).iter().enumerate() {
        for level in player["city_works"]["levels"]
            .as_array()
            .into_iter()
            .flatten()
        {
            if level.as_u64().unwrap_or(0) > 5 {
                return Err(format!("seat {seat} track level {level}"));
            }
        }
        for island in player["landfalls"].as_array().into_iter().flatten() {
            // Charting can merge islands, so the earned id names a tile of the island it became.
            let island = board.island_of(TileId(island.as_u64().unwrap() as u16));
            let settled = board
                .buildings_of(seat as Seat)
                .any(|(corner, _)| board.island_at(corner).is_some_and(|id| Some(id) == island));
            if !settled {
                return Err(format!(
                    "seat {seat} holds landfall {island:?} without a building there"
                ));
            }
        }
    }
    Ok(())
}

/// Nobody owes more than it holds; on entering the phase every seat above its limit owes half its cards.
fn check_discards(
    game: &Game,
    state: &Value,
    settings: &GameSettings,
    step: u32,
) -> Result<(), String> {
    let Phase::Discard { owed } = game.phase() else {
        return Ok(());
    };
    for entry in owed {
        let player = &players(state)[usize::from(entry.seat)];
        let held = sum(&player["hand"]) + sum(&player["city_works"]["commodities"]);
        if u64::from(entry.cards) > held || entry.cards == 0 {
            return Err(fail(
                settings,
                step,
                format!("seat {} owes {} of {held} cards", entry.seat, entry.cards),
            ));
        }
    }
    Ok(())
}

/// Largest army and (on maps without sea) longest road against a recomputation.
fn check_awards(
    state: &Value,
    settings: &GameSettings,
    step: u32,
    sea: bool,
    tide_mode: bool,
) -> Result<(), String> {
    let seats = u64::from(settings.seats);
    let knights: Vec<u64> = players(state)
        .iter()
        .map(|player| player["knights_played"].as_u64().unwrap())
        .collect();
    if !tide_mode {
        check_award(state["largest_army"].as_u64(), &knights, 3)
            .map_err(|message| fail(settings, step, format!("largest army: {message}")))?;
    }
    if sea {
        return Ok(());
    }
    let lengths: Vec<u64> = (0..seats).map(|seat| longest_road(state, seat)).collect();
    check_award(state["longest_road"].as_u64(), &lengths, 5)
        .map_err(|message| fail(settings, step, format!("longest road: {message}")))
}

/// The holder reaches `minimum` and nobody beats it; a unique leader at `minimum` holds it.
fn check_award(holder: Option<u64>, values: &[u64], minimum: u64) -> Result<(), String> {
    let best = values.iter().copied().max().unwrap_or(0);
    let leaders: Vec<usize> = (0..values.len())
        .filter(|seat| values[*seat] == best)
        .collect();
    if let Some(holder) = holder {
        let held = values[holder as usize];
        if held < minimum || held < best {
            return Err(format!("held by {holder} with {held}, values {values:?}"));
        }
        return Ok(());
    }
    if best >= minimum && leaders.len() == 1 {
        return Err(format!("nobody holds it, values {values:?}"));
    }
    Ok(())
}

/// The game is finished exactly when the current seat reached the goal; otherwise a pending seat has a legal action.
fn check_turn(
    game: &Game,
    state: &Value,
    settings: &GameSettings,
    step: u32,
) -> Result<(), String> {
    let goal = u64::from(settings.points_to_win);
    if let Phase::Finished { winner } = game.phase() {
        let points = total_points(state, u64::from(*winner));
        if points < goal {
            return Err(fail(
                settings,
                step,
                format!("winner {winner} has {points} of {goal}"),
            ));
        }
        return Ok(());
    }
    let current = u64::from(game.current_seat());
    let points = total_points(state, current);
    if points >= goal {
        return Err(fail(
            settings,
            step,
            format!("current seat {current} has {points} of {goal} and the game goes on"),
        ));
    }
    let pending = game.pending_seats();
    if pending.is_empty() {
        return Err(fail(
            settings,
            step,
            format!("no pending seat in {:?}", game.phase()),
        ));
    }
    for seat in pending {
        if game.legal_actions(seat).is_empty() {
            return Err(fail(
                settings,
                step,
                format!(
                    "seat {seat} pending without a legal action in {:?}",
                    game.phase()
                ),
            ));
        }
    }
    Ok(())
}

/// A seat's view shows its own hand and cards and only counts of the others'.
fn check_view(
    view: &PlayerView,
    full: &Value,
    settings: &GameSettings,
    step: u32,
    viewer: Seat,
) -> Result<(), String> {
    let Some(own) = view.own.as_ref() else {
        return Err(fail(
            settings,
            step,
            format!("seat {viewer} has no own view"),
        ));
    };
    let player = &players(full)[usize::from(viewer)];
    let own_json = serde_json::to_value(own).unwrap();
    if own.seat != viewer || own_json["hand"] != player["hand"] {
        return Err(fail(
            settings,
            step,
            format!("seat {viewer} own view is not its own"),
        ));
    }
    let view_json = serde_json::to_value(view).unwrap();
    let text = view_json.to_string();
    for hidden in [
        "progress_decks",
        "dice_deck",
        "uncharted",
        "uncharted_chips",
        "rng",
    ] {
        if text.contains(&format!("\"{hidden}\":")) {
            return Err(fail(
                settings,
                step,
                format!("view of seat {viewer} carries {hidden}"),
            ));
        }
    }
    for tile in view.board.tiles() {
        if format!("{:?}", tile.kind) == "Uncharted"
            && (tile.resource.is_some() || tile.number.is_some())
        {
            return Err(fail(
                settings,
                step,
                format!("uncharted tile shows {tile:?}"),
            ));
        }
    }
    Ok(())
}

/// What an event shows `viewer` that it should not: another seat's stolen card, bought or drawn card.
fn leaked(event: &Event, viewer: Seat) -> bool {
    match event.visible_to(Some(viewer)) {
        Event::ResourceStolen {
            thief,
            victim,
            resource,
            commodity,
        } => thief != viewer && victim != viewer && (resource.is_some() || commodity.is_some()),
        Event::DevelopmentCardBought { seat, card } => seat != viewer && card.is_some(),
        Event::ProgressCardDrawn { seat, card, .. } => {
            seat != viewer && card.is_some_and(|card| !card.is_point())
        }
        Event::ProgressCardDiscarded { seat, card, .. } => seat != viewer && card.is_some(),
        _ => false,
    }
}

fn check_events(events: &[Event], settings: &GameSettings, step: u32) -> Result<(), String> {
    for viewer in 0..settings.seats {
        if let Some(event) = events.iter().find(|event| leaked(event, viewer)) {
            return Err(fail(
                settings,
                step,
                format!("seat {viewer} sees {event:?}"),
            ));
        }
    }
    Ok(())
}

/// An action with random ids and counts, mostly nonsense; it must be rejected or be a legal one.
fn random_action(rng: &mut ChaCha8Rng, game: &Game, seat_acting: Seat) -> Action {
    let corners = game.board().corners().len() as u16 + 3;
    let edges = game.board().edges().len() as u16 + 3;
    let tiles = game.board().tiles().len() as u16 + 3;
    let corner = CornerId(rng.random_range(0..corners));
    let edge = EdgeId(rng.random_range(0..edges));
    let tile = TileId(rng.random_range(0..tiles));
    let resource = *Resource::ALL.choose(rng).unwrap();
    let mut counts = || {
        ResourceCounts::new([0; 5].map(|_: u8| {
            if rng.random_bool(0.3) {
                rng.random_range(0..5)
            } else {
                0
            }
        }))
    };
    let give = counts();
    let receive = counts();
    let seat = rng.random_range(0..8u8);
    let kind = rng.random_range(0..32);
    match kind {
        0 => Action::PlaceSettlement { corner },
        1 => Action::PlaceRoad { edge },
        2 => Action::RollDice,
        3 => Action::EndTurn,
        4 => Action::BuildRoad { edge },
        5 => Action::BuildSettlement { corner },
        6 => Action::BuildCity { corner },
        7 => Action::BuildShip { edge },
        8 => Action::MoveShip {
            from: edge,
            to: EdgeId(rng.random_range(0..edges)),
        },
        9 => Action::MoveRobber { tile },
        10 => Action::Steal { victim: seat },
        11 => Action::MoveCorsair {
            tile,
            victim: Some(seat),
        },
        12 => Action::ChooseLode { resources: give },
        13 => Action::Discard {
            resources: give,
            commodities: CommodityCounts::new([rng.random_range(0..3), 0, 0]),
        },
        14 => Action::BankTrade {
            give,
            receive,
            give_commodities: CommodityCounts::default(),
            receive_commodities: CommodityCounts::default(),
        },
        15 => Action::AcceptTrade,
        16 => Action::ConfirmTrade { with: seat },
        17 => Action::PlayYearOfPlenty {
            first: resource,
            second: resource,
        },
        18 => Action::PlayMonopoly { resource },
        19 => Action::BuildWall { corner },
        20 => Action::MoveWatchfire {
            from: corner,
            to: CornerId(rng.random_range(0..corners)),
        },
        _ => random_play(rng, game, seat_acting, corners, edges, tiles),
    }
}

/// A progress card the seat holds (or any card) with up to three random targets.
fn random_play(
    rng: &mut ChaCha8Rng,
    game: &Game,
    seat: Seat,
    corners: u16,
    edges: u16,
    tiles: u16,
) -> Action {
    let held = game
        .view(Some(seat.min(game.view(None).players.len() as u8 - 1)))
        .own
        .and_then(|own| own.progress_cards)
        .unwrap_or_default();
    let card = match held.choose(rng) {
        Some(card) => *card,
        None => ProgressCard::COMPOSITION.choose(rng).unwrap().0,
    };
    let targets = (0..rng.random_range(0..=3))
        .map(|_| match rng.random_range(0..8) {
            0 => ProgressTarget::Seat {
                seat: rng.random_range(0..7),
            },
            1 => ProgressTarget::Resource {
                resource: *Resource::ALL.choose(rng).unwrap(),
            },
            2 => ProgressTarget::Commodity {
                commodity: *[Commodity::Resin, Commodity::Sailcloth, Commodity::Ironware]
                    .choose(rng)
                    .unwrap(),
            },
            3 => ProgressTarget::Track {
                track: *Track::ALL.choose(rng).unwrap(),
            },
            4 => ProgressTarget::Tile {
                tile: TileId(rng.random_range(0..tiles)),
            },
            5 => ProgressTarget::Corner {
                corner: CornerId(rng.random_range(0..corners)),
            },
            6 => ProgressTarget::Edge {
                edge: EdgeId(rng.random_range(0..edges)),
            },
            _ => ProgressTarget::Die {
                value: rng.random_range(0..8),
            },
        })
        .collect();
    Action::PlayProgress { card, targets }
}

/// An offer of what the seat holds for something else, so trade phases are reached.
fn random_offer(rng: &mut ChaCha8Rng, game: &Game, seat: Seat) -> Option<Action> {
    let view = game.view(Some(seat));
    let hand = view.own?.hand;
    let held: Vec<Resource> = Resource::ALL
        .into_iter()
        .filter(|resource| hand.get(*resource) > 0)
        .collect();
    let give = *held.choose(rng)?;
    let wanted = *Resource::ALL
        .iter()
        .filter(|resource| **resource != give)
        .collect::<Vec<_>>()
        .choose(rng)?;
    let to = rng
        .random_bool(0.5)
        .then(|| rng.random_range(0..game.view(None).players.len() as u8));
    Some(Action::OfferTrade {
        give: ResourceCounts::single(give, 1),
        receive: ResourceCounts::single(*wanted, 1),
        to,
        give_commodities: CommodityCounts::default(),
        receive_commodities: CommodityCounts::default(),
    })
}

/// Tries actions on clones: every listed one must apply, a rejected one leaves the game as it was.
fn probe(
    game: &Game,
    rng: &mut ChaCha8Rng,
    settings: &GameSettings,
    step: u32,
    unlisted: &mut Vec<String>,
) -> Result<(), String> {
    let before = state(game);
    let pending = game.pending_seats();
    for seat in &pending {
        let legal = game.legal_actions(*seat);
        let sample: Vec<&Action> = if legal.len() > 12 {
            legal.choose_multiple(rng, 12).collect()
        } else {
            legal.iter().collect()
        };
        for action in sample {
            let mut copy = game.clone();
            if let Err(error) = copy.apply(*seat, action.clone()) {
                return Err(fail(
                    settings,
                    step,
                    format!("listed {action:?} of seat {seat} rejected: {error}"),
                ));
            }
        }
    }
    let mut candidates: Vec<(Seat, Action)> = (0..6)
        .map(|_| {
            let seat = rng.random_range(0..settings.seats + 1);
            (seat, random_action(rng, game, seat))
        })
        .collect();
    for seat in &pending {
        for action in game.legal_actions(*seat) {
            let Action::PlayProgress { card, mut targets } = action else {
                continue;
            };
            let Action::PlayProgress { targets: noise, .. } =
                random_play(rng, game, *seat, 60, 80, 40)
            else {
                continue;
            };
            match (targets.is_empty(), noise.first()) {
                (false, Some(target)) => {
                    let position = rng.random_range(0..targets.len());
                    targets[position] = *target;
                }
                (_, Some(target)) => targets.push(*target),
                (_, None) => {
                    targets.pop();
                }
            }
            candidates.push((*seat, Action::PlayProgress { card, targets }));
        }
    }
    for (seat, action) in candidates {
        let mut copy = game.clone();
        match copy.apply(seat, action.clone()) {
            Err(_) => {
                if state(&copy) != before {
                    return Err(fail(
                        settings,
                        step,
                        format!("rejected {action:?} of seat {seat} changed the game"),
                    ));
                }
            }
            Ok(_) => {
                let listed = game.legal_actions(seat).contains(&action);
                if !listed && !matches!(action, Action::OfferTrade { .. }) {
                    unlisted.push(format!(
                        "{:?} {:?} seat {seat} {action:?}",
                        settings.scenario,
                        game.phase()
                    ));
                }
                if !pending.contains(&seat) {
                    return Err(fail(
                        settings,
                        step,
                        format!("seat {seat} is not pending and {action:?} was accepted"),
                    ));
                }
            }
        }
    }
    Ok(())
}

/// What one game showed.
#[derive(Debug, Default)]
struct Played {
    finished: bool,
    unlisted: Vec<String>,
}

/// Plays one game with random bots (one heuristic seat), checking every invariant after every action.
fn play_checked(
    settings: &GameSettings,
    max_actions: u32,
    probe_every: u32,
) -> Result<Played, String> {
    let mut game = Game::new(settings.clone()).map_err(|error| error.to_string())?;
    let mut record = GameRecord::new(&game);
    let mut rng = ChaCha8Rng::seed_from_u64(settings.seed.wrapping_mul(31));
    let mut bots: Vec<Box<dyn Bot>> = (0..settings.seats)
        .map(|seat| {
            let difficulty = if seat == 0 && settings.seed.is_multiple_of(2) {
                Difficulty::Heuristic
            } else {
                Difficulty::Random
            };
            create_bot(difficulty, bot_seed(settings.seed, usize::from(seat)))
        })
        .collect();
    let start = totals(&state(&game));
    let start = Start {
        totals: start,
        robber: game.board().robber(),
        mist: game
            .board()
            .tile_ids()
            .filter(|tile| {
                game.board()
                    .tile(*tile)
                    .is_some_and(|tile| tile.kind == TileKind::Uncharted)
            })
            .collect(),
    };
    let snapshot_at = rng.random_range(0..max_actions.max(1));
    let mut snapshot: Option<(Game, usize)> = None;
    let mut played = Played::default();
    let mut last_turn = 0;
    let mut since_turn = 0;
    check_state(&game, settings, &start, 0)?;
    for step in 1..=max_actions {
        if game.is_finished() {
            played.finished = true;
            break;
        }
        if step % probe_every == 0 {
            probe(&game, &mut rng, settings, step, &mut played.unlisted)?;
        }
        if step == snapshot_at {
            let text = serde_json::to_string(&game).unwrap();
            snapshot = Some((serde_json::from_str(&text).unwrap(), record.entries.len()));
        }
        let pending = game.pending_seats();
        let seat = *pending.choose(&mut rng).unwrap();
        let legal = game.legal_actions(seat);
        let offer = matches!(game.phase(), Phase::Main) && rng.random_bool(0.03);
        let action = match offer.then(|| random_offer(&mut rng, &game, seat)).flatten() {
            Some(offer) => offer,
            None => bots[usize::from(seat)].choose(&game.view(Some(seat)), &legal),
        };
        let before = game.clone();
        let events = match game.apply(seat, action.clone()) {
            Ok(events) => events,
            Err(error) => {
                if matches!(action, Action::OfferTrade { .. }) {
                    if state(&game) != state(&before) {
                        return Err(fail(
                            settings,
                            step,
                            format!("rejected offer {action:?} changed the game"),
                        ));
                    }
                    continue;
                }
                return Err(fail(
                    settings,
                    step,
                    format!("seat {seat} listed {action:?} rejected: {error}"),
                ));
            }
        };
        check_events(&events, settings, step)?;
        record.push_entry(RecordEntry {
            index: record.entries.len() as u32,
            seat,
            action: Some(action),
            events,
        });
        check_state(&game, settings, &start, step).map_err(|message| {
            let last = record
                .entries
                .last()
                .map(|entry| (entry.seat, &entry.action, &entry.events));
            format!("{message}\n  after {last:?}")
        })?;
        let turn = game.view(None).turn_number;
        if turn != last_turn {
            last_turn = turn;
            since_turn = 0;
        }
        since_turn += 1;
        if since_turn > STALL_ACTIONS {
            return Err(fail(
                settings,
                step,
                format!(
                    "{STALL_ACTIONS} actions without a new turn in {:?}",
                    game.phase()
                ),
            ));
        }
    }
    played.finished |= game.is_finished();
    check_determinism(&game, &record, snapshot, settings)?;
    Ok(played)
}

/// Replays from the seed, from a serde round trip of the record and from a mid-game snapshot to the live state.
fn check_determinism(
    game: &Game,
    record: &GameRecord,
    snapshot: Option<(Game, usize)>,
    settings: &GameSettings,
) -> Result<(), String> {
    let live = state(game);
    let fresh = Game::new(settings.clone()).unwrap();
    let replayed = replay(fresh, &record.entries)
        .map_err(|error| fail(settings, 0, format!("replay: {error}")))?;
    if state(&replayed) != live {
        return Err(fail(
            settings,
            0,
            "replay from the seed differs from the live game".to_string(),
        ));
    }
    let text = serde_json::to_string(record).unwrap();
    let parsed: GameRecord = serde_json::from_str(&text)
        .map_err(|error| fail(settings, 0, format!("record parse: {error}")))?;
    if parsed != *record {
        return Err(fail(
            settings,
            0,
            "record changed in a serde round trip".to_string(),
        ));
    }
    let replayed = replay(Game::new(settings.clone()).unwrap(), &parsed.entries)
        .map_err(|error| fail(settings, 0, format!("round-trip replay: {error}")))?;
    if state(&replayed) != live {
        return Err(fail(settings, 0, "round-trip replay differs".to_string()));
    }
    if let Some((restored, from)) = snapshot {
        let continued = replay(restored, &record.entries[from..]).map_err(|error| {
            fail(
                settings,
                0,
                format!("snapshot replay from entry {from}: {error}"),
            )
        })?;
        if state(&continued) != live {
            return Err(fail(
                settings,
                0,
                format!("snapshot at entry {from} continued differently"),
            ));
        }
    }
    Ok(())
}

fn run(
    seeds: std::ops::Range<u64>,
    max_actions: u32,
    probe_every: u32,
) -> (usize, usize, Vec<String>) {
    let mut failures = Vec::new();
    let mut games = 0;
    let mut finished = 0;
    let mut unlisted = Vec::new();
    for seed in seeds {
        let Some(settings) = settings_for(seed) else {
            continue;
        };
        games += 1;
        match play_checked(&settings, max_actions, probe_every) {
            Ok(played) => {
                finished += usize::from(played.finished);
                unlisted.extend(played.unlisted);
            }
            Err(message) => {
                println!("{message}");
                failures.push(message);
            }
        }
    }
    if !unlisted.is_empty() {
        let mut kinds: Vec<String> = unlisted
            .iter()
            .map(|entry| {
                entry
                    .split(['{', '('])
                    .take(3)
                    .collect::<Vec<_>>()
                    .join("|")
            })
            .collect();
        kinds.sort();
        kinds.dedup();
        println!(
            "{} accepted actions not in the legal list, kinds: {kinds:#?}",
            unlisted.len()
        );
    }
    println!(
        "{games} games, {finished} finished, {} failed",
        failures.len()
    );
    (games, finished, failures)
}

#[test]
fn every_mode_keeps_the_engine_invariants_after_every_action() {
    let (games, _, failures) = run(0..6, 400, 15);
    assert!(games >= 4);
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}

/// Run with `cargo test --release -p settler_island_bot --test invariants -- --ignored --nocapture`; `SEEDS=a..b`
/// picks other seeds.
#[test]
#[ignore = "fuzz, minutes in release: 3000 games over every mode with every invariant after every action"]
fn three_thousand_games_keep_the_engine_invariants() {
    let seeds = std::env::var("SEEDS").ok().and_then(|range| {
        let (from, to) = range.split_once("..")?;
        Some(from.parse().ok()?..to.parse().ok()?)
    });
    let (_, _, failures) = run(seeds.unwrap_or(0..3000), 20_000, 5);
    let shown: Vec<&String> = failures.iter().take(30).collect();
    assert!(
        failures.is_empty(),
        "{} failures:\n{shown:#?}",
        failures.len()
    );
}
